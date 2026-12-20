/**
 * Relay 服务端自动化测试（零依赖，Node 内置 node:test + http）。
 *
 * 覆盖：注册互见与自身排除、未注册发送方拒绝、非法/超长标识 400、info 类型回落、
 * 投递与收件箱取走、未注册设备不被自动登记、健康检查。
 *
 * 运行：node --test test/index.test.js
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const {
  createServer,
  isTrustedLocalAddress,
  validateTokenConfig,
  redactAuthorization,
  isPeerCapacityReached,
  createRateLimiter,
  payloadByteSize,
  normalizeInfo,
  MAX_MESSAGE_PAYLOAD_BYTES,
  envInt,
  validId,
  normalizeAddr,
  safeEqual,
  isTruthy,
} = require('../src/index.js');

/** 起一个随机端口的隔离实例，执行用例后关闭。 */
async function withServer(fn, options) {
  const server = createServer(options);
  await new Promise((resolve) => server.listen(0, resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    await fn(base);
  } finally {
    if (typeof server.closeAllConnections === 'function') {
      server.closeAllConnections();
    }
    await new Promise((resolve) => server.close(resolve));
  }
}

/** 原生 http 请求；body 为字符串时原样发送，否则按 JSON 序列化。 */
function request(method, base, path, body, headers = {}) {
  return new Promise((resolve, reject) => {
    const url = new URL(base + path);
    const payload =
      typeof body === 'string' ? body : body ? JSON.stringify(body) : null;
    const req = http.request(
      {
        method,
        hostname: url.hostname,
        port: url.port,
        path: url.pathname + url.search,
        headers: {
          ...(payload
            ? {
                'Content-Type': 'application/json',
                'Content-Length': Buffer.byteLength(payload),
              }
            : {}),
          ...headers,
        },
      },
      (res) => {
        let raw = '';
        res.on('data', (chunk) => {
          raw += chunk;
        });
        res.on('end', () => {
          res.destroy();
          let json = {};
          try {
            json = raw ? JSON.parse(raw) : {};
          } catch {
            json = {};
          }
          resolve({ status: res.statusCode, json });
        });
      },
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

const post = (base, path, body) => request('POST', base, path, body);
const get = (base, path) => request('GET', base, path);

test('两台注册设备互见，在线列表排除自身', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a', info: { name: 'A' } });
    await post(base, '/register', { deviceId: 'dev-b', info: { name: 'B' } });

    const seenByA = await get(base, '/peers?deviceId=dev-a');
    assert.equal(seenByA.status, 200);
    assert.deepEqual(
      seenByA.json.peers.map((p) => p.deviceId),
      ['dev-b'],
    );
    assert.equal(seenByA.json.peers[0].online, true);

    const seenByB = await get(base, '/peers?deviceId=dev-b');
    assert.deepEqual(
      seenByB.json.peers.map((p) => p.deviceId),
      ['dev-a'],
    );
  });
});

test('未注册设备作为发送方投递被拒绝（403），不冒充身份', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    const res = await post(base, '/signal', {
      from: 'ghost',
      to: 'dev-a',
      payload: { x: 1 },
    });
    assert.equal(res.status, 403);
    assert.match(res.json.error, /not registered/);
  });
});

test('非法或超长的标识返回 400', async () => {
  await withServer(async (base) => {
    // 空串 / 纯空白设备标识
    const badId = await post(base, '/register', { deviceId: '   ' });
    assert.equal(badId.status, 400);

    // 非字符串标识
    const nonString = await post(base, '/register', { deviceId: 123 });
    assert.equal(nonString.status, 400);

    // 投递方 / 接收方标识超长
    const longId = 'x'.repeat(129);
    const longFrom = await post(base, '/signal', {
      from: longId,
      to: 'dev-a',
    });
    assert.equal(longFrom.status, 400);

    await post(base, '/register', { deviceId: 'dev-a' });
    const longTo = await post(base, '/signal', {
      from: 'dev-a',
      to: longId,
    });
    assert.equal(longTo.status, 400);
  });
});

test('info 非普通对象时回落空对象，不保留脏类型', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a', info: ['not', 'object'] });
    await post(base, '/register', { deviceId: 'dev-b', info: 42 });

    const peers = await get(base, '/peers?deviceId=dev-a');
    const entries = Object.fromEntries(peers.json.peers.map((p) => [p.deviceId, p.info]));
    assert.deepEqual(entries['dev-b'], {});
  });
});

test('info 仅保留标量字段，嵌套对象/数组丢弃，超长串截断', async () => {
  await withServer(async (base) => {
    const long = 'x'.repeat(200);
    await post(base, '/register', {
      deviceId: 'dev-c',
      info: {
        name: 'C',
        online: true,
        score: 7,
        nested: { a: 1 },
        tags: ['a', 'b'],
        note: long,
      },
    });
    await post(base, '/register', { deviceId: 'dev-d' });
    const peers = await get(base, '/peers?deviceId=dev-d');
    const entry = peers.json.peers.find((p) => p.deviceId === 'dev-c');
    assert.deepEqual(entry.info, {
      name: 'C',
      online: true,
      score: 7,
      note: 'x'.repeat(128),
    });
  });
});

test('normalizeInfo：布尔/有限数保留，NaN/Infinity 与嵌套脏类型丢弃', () => {
  const out = normalizeInfo({
    name: 'C',
    online: true,
    score: 7,
    nan: Number.NaN,
    inf: Number.POSITIVE_INFINITY,
    negInf: Number.NEGATIVE_INFINITY,
    nested: { a: 1 },
    tags: ['a'],
    nil: null,
  });
  assert.deepEqual(out, { name: 'C', online: true, score: 7 });
});

test('消息投入对端收件箱，拉取后取走，身份与载荷回写', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });

    const delivered = await post(base, '/signal', {
      from: 'dev-a',
      to: 'dev-b',
      kind: 'telemetry',
      payload: { cpu: 37 },
    });
    assert.equal(delivered.status, 200);
    assert.equal(delivered.json.delivered, true);

    const inbox = await get(base, '/signal?deviceId=dev-b');
    assert.equal(inbox.status, 200);
    assert.equal(inbox.json.messages.length, 1);
    const msg = inbox.json.messages[0];
    assert.equal(msg.from, 'dev-a');
    assert.equal(msg.kind, 'telemetry');
    assert.deepEqual(msg.payload, { cpu: 37 });
  });
});

test('kind 非字符串 / 空白时回落默认类型，不把脏类型带进信封', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });

    for (const badKind of [{}, 5, '', '   ', null]) {
      const delivered = await post(base, '/signal', {
        from: 'dev-a',
        to: 'dev-b',
        kind: badKind,
        payload: { v: 1 },
      });
      assert.equal(delivered.json.delivered, true);
    }

    const inbox = await get(base, '/signal?deviceId=dev-b');
    const messages = inbox.json.messages;
    assert.equal(messages.length, 5);
    for (const msg of messages) {
      assert.equal(msg.kind, 'signal');
    }
  });
});

test('超长 kind 标签截断到上限，不带超长串进收件箱', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });
    const longKind = 'k'.repeat(64);
    const delivered = await post(base, '/signal', {
      from: 'dev-a',
      to: 'dev-b',
      kind: longKind,
      payload: { v: 1 },
    });
    assert.equal(delivered.json.delivered, true);
    const inbox = await get(base, '/signal?deviceId=dev-b');
    const msg = inbox.json.messages[0];
    assert.equal(msg.kind.length, 32);
    assert.equal(msg.kind, 'k'.repeat(32));
  });
});

test('收件箱超出上限时丢弃最旧条目，保留最新 N 条', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });

    // MAX_INBOX = 200；投递 201 条，最旧的一条应被挤出。
    for (let n = 1; n <= 201; n++) {
      await post(base, '/signal', {
        from: 'dev-a',
        to: 'dev-b',
        kind: 'telemetry',
        payload: { n },
      });
    }

    const inbox = await get(base, '/signal?deviceId=dev-b');
    assert.equal(inbox.json.messages.length, 200);
    assert.equal(inbox.json.messages[0].payload.n, 2);
    assert.equal(inbox.json.messages[199].payload.n, 201);
  });
});

test('payload 缺省时回落 data 字段，身份与载荷回写', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });

    await post(base, '/signal', {
      from: 'dev-a',
      to: 'dev-b',
      data: { mode: 'fallback' },
    });

    const inbox = await get(base, '/signal?deviceId=dev-b');
    assert.equal(inbox.json.messages.length, 1);
    assert.deepEqual(inbox.json.messages[0].payload, { mode: 'fallback' });
  });
});

test('投递到离线 / 未注册设备时回执 delivered=false，不冒充投递成功', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });

    const res = await post(base, '/signal', {
      from: 'dev-a',
      to: 'ghost',
      payload: { x: 1 },
    });
    assert.equal(res.status, 200);
    assert.equal(res.json.delivered, false);
  });
});

test('单条消息 payload 超序列化上限时拒绝投递，返回 413', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    await post(base, '/register', { deviceId: 'dev-b' });

    const huge = { blob: 'x'.repeat(MAX_MESSAGE_PAYLOAD_BYTES) };
    assert.ok(payloadByteSize(huge) > MAX_MESSAGE_PAYLOAD_BYTES);

    const res = await post(base, '/signal', {
      from: 'dev-a',
      to: 'dev-b',
      payload: huge,
    });
    assert.equal(res.status, 413);

    const inbox = await get(base, '/signal?deviceId=dev-b');
    assert.deepEqual(inbox.json.messages, []);
  });
});

test('未注册设备长轮询返回空，且不会被自动登记进在线表', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });

    const poll = await get(base, '/signal?deviceId=ghost');
    assert.equal(poll.status, 200);
    assert.deepEqual(poll.json.messages, []);

    const peers = await get(base, '/peers?deviceId=dev-a');
    assert.deepEqual(
      peers.json.peers.map((p) => p.deviceId),
      [],
    );
  });
});

test('健康检查返回 200 与当前在线条目数', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    const health = await get(base, '/health');
    assert.equal(health.status, 200);
    assert.equal(health.json.ok, true);
    assert.equal(health.json.peers, 1);
  });
});

test('非法 JSON 请求体返回 400，不回落为 500', async () => {
  await withServer(async (base) => {
    const res = await post(base, '/register', '{"deviceId": "dev-a", broken');
    assert.equal(res.status, 400);
    assert.match(res.json.error, /invalid JSON/);
  });
});

test('配置共享密钥后：缺 / 错 token 返回 401，正确 token 放行', async () => {
  await withServer(async (base) => {
    const noAuth = await request('GET', base, '/peers');
    assert.equal(noAuth.status, 401);

    const wrong = await request('GET', base, '/peers', null, {
      Authorization: 'Bearer wrong',
    });
    assert.equal(wrong.status, 401);

    const ok = await request('GET', base, '/peers', null, {
      Authorization: 'Bearer secret',
    });
    assert.equal(ok.status, 200);
  }, { token: 'secret' });
});

test('超长请求体被丢弃，不返回 200', async () => {
  await withServer(async (base) => {
    const big = JSON.stringify({
      deviceId: 'dev-a',
      blob: 'x'.repeat(300 * 1024),
    });
    let settled;
    try {
      const res = await request('POST', base, '/register', big);
      settled = res.status;
    } catch {
      settled = 'destroyed';
    }
    assert.ok(settled === 413 || settled === 'destroyed');
    assert.notEqual(settled, 200);
  });
});

test('Bearer 前缀大小写 / 多余空格兼容，非 Bearer 方案拒绝', async () => {
  await withServer(async (base) => {
    const lower = await request('GET', base, '/peers', null, {
      Authorization: 'bearer secret',
    });
    assert.equal(lower.status, 200);

    const spaced = await request('GET', base, '/peers', null, {
      Authorization: 'Bearer   secret',
    });
    assert.equal(spaced.status, 200);

    const basic = await request('GET', base, '/peers', null, {
      Authorization: 'Basic secret',
    });
    assert.equal(basic.status, 401);
  }, { token: 'secret' });
});

test('未配置令牌时为宽松模式，免授权访问（仅限可信内网部署）', async () => {
  await withServer(async (base) => {
    const res = await request('GET', base, '/peers');
    assert.equal(res.status, 200);
  });
});

test('可信本地/内网地址判定：公网地址不被信任', () => {
  const trusted = [
    '127.0.0.1',
    '::1',
    '::ffff:127.0.0.1',
    '10.0.0.5',
    '192.168.1.20',
    '172.16.4.8',
    '172.31.9.1',
    '169.254.1.10',
    'fe80::1',
    'fd00::1',
  ];
  const untrusted = [
    '8.8.8.8',
    '203.0.113.9',
    '198.51.100.4',
    '172.15.0.1',
    '172.32.0.1',
    '2606:4700:4700::1111',
    '',
    null,
  ];
  for (const a of trusted) assert.ok(isTrustedLocalAddress(a), `应可信: ${a}`);
  for (const a of untrusted) assert.ok(!isTrustedLocalAddress(a), `不应信任: ${a}`);
});

test('宽松模式：公网远端 401，内网来源放行', async () => {
  await withServer(async (base) => {
    const remote = await request('GET', base, '/peers');
    assert.equal(remote.status, 401);
  }, { remoteAddress: '203.0.113.9' });

  await withServer(async (base) => {
    const local = await request('GET', base, '/peers');
    assert.equal(local.status, 200);
  }, { remoteAddress: '192.168.1.20' });
});

test('强制令牌模式：未配密钥拒绝启动，配了密钥放行', () => {
  const missing = validateTokenConfig({ token: '', requireToken: true });
  assert.equal(missing.ok, false);
  assert.ok(missing.error);

  const present = validateTokenConfig({ token: 'secret', requireToken: true });
  assert.equal(present.ok, true);

  const loose = validateTokenConfig({ token: '', requireToken: false });
  assert.equal(loose.ok, true);
});

test('Authorization 头脱敏：只保留方案名，不回显令牌', () => {
  assert.equal(redactAuthorization('Bearer secret-abc-123'), 'Bearer ***');
  assert.equal(redactAuthorization('Basic Z2Vlc2VjcmV0'), 'Basic ***');
  assert.equal(redactAuthorization('bearer   spaced-token'), 'bearer ***');
  assert.equal(redactAuthorization(''), '');
  assert.equal(redactAuthorization(null), '');
  // 原始令牌不得出现在脱敏结果中
  assert.ok(!redactAuthorization('Bearer secret-abc-123').includes('secret-abc-123'));
});

test('容量上限纯函数：未满放行，新设备满员拒绝，已存在续约不算超限', () => {
  const peers = new Map([['dev-a', {}]]);
  assert.equal(isPeerCapacityReached(peers, 2, 'dev-b'), false);
  assert.equal(isPeerCapacityReached(peers, 1, 'dev-b'), true);
  assert.equal(isPeerCapacityReached(peers, 1, 'dev-a'), false);
});

test('设备标识校验：非空字符串且长度受限，空白 / 超长 / 非字符串拒绝', () => {
  assert.equal(validId('dev-a'), true);
  assert.equal(validId('  dev-b  '), true);
  assert.equal(validId(''), false);
  assert.equal(validId('   '), false);
  assert.equal(validId(null), false);
  assert.equal(validId(123), false);
  assert.equal(validId('x'.repeat(129)), false);
  assert.equal(validId('x'.repeat(128)), true);
});

test('地址规范化：剥离 IPv4-mapped IPv6 前缀，空值回落空串', () => {
  assert.equal(normalizeAddr('::ffff:192.168.1.1'), '192.168.1.1');
  assert.equal(normalizeAddr('127.0.0.1'), '127.0.0.1');
  assert.equal(normalizeAddr(''), '');
  assert.equal(normalizeAddr(null), '');
});

test('常量时间比较：等长相等为真，长度或内容不符为假', () => {
  assert.equal(safeEqual('secret', 'secret'), true);
  assert.equal(safeEqual('secret', 'wrong'), false);
  assert.equal(safeEqual('a', 'aa'), false);
  assert.equal(safeEqual('', ''), true);
});

test('truthy 环境解析：仅 1/true/yes/on（大小写与首尾空格）为真，其余为假', () => {
  for (const v of ['1', 'true', 'yes', 'on', 'TRUE', ' Yes ', 'ON']) {
    assert.equal(isTruthy(v), true, v);
  }
  for (const v of ['0', 'false', 'no', 'off', '', '2', 1, 0, null, true]) {
    assert.equal(isTruthy(v), false, String(v));
  }
});

test('在线设备达上限后，新注册返回 503；已存在设备续约仍放行', async () => {
  await withServer(async (base) => {
    const first = await post(base, '/register', { deviceId: 'dev-a' });
    assert.equal(first.status, 200);

    const overflow = await post(base, '/register', { deviceId: 'dev-b' });
    assert.equal(overflow.status, 503);
    assert.match(overflow.json.error, /capacity exhausted/);

    // 已存在设备续约不应被容量上限拦截
    const renew = await post(base, '/register', { deviceId: 'dev-a' });
    assert.equal(renew.status, 200);
  }, { maxPeers: 1 });
});

test('限流纯函数：窗口内超限拒绝，窗口重置后放行，不同 key 独立计数', () => {
  let now = 1000;
  const limiter = createRateLimiter({
    maxPerWindow: 2,
    windowMs: 1000,
    now: () => now,
  });
  assert.equal(limiter.allow('a'), true);
  assert.equal(limiter.allow('a'), true);
  assert.equal(limiter.allow('a'), false); // 窗口内超限
  // 不同来源 key 不受同一桶计数影响
  assert.equal(limiter.allow('b'), true);
  // 时钟推进到新窗口后重置，再放行
  now += 1000;
  assert.equal(limiter.allow('a'), true);
});

test('限流 sweep 清理过期桶，过期后 allow 按新窗口重置', () => {
  let now = 0;
  const limiter = createRateLimiter({
    maxPerWindow: 1,
    windowMs: 1000,
    now: () => now,
  });
  limiter.allow('a');
  now = 1001;
  limiter.sweep();
  assert.equal(limiter.allow('a'), true);
});

test('速率限流：超阈值请求返回 429，已放行请求不受影响', async () => {
  await withServer(async (base) => {
    const first = await get(base, '/health');
    assert.equal(first.status, 200);
    const second = await get(base, '/health');
    assert.equal(second.status, 200);
    const third = await get(base, '/health');
    assert.equal(third.status, 429);
    assert.match(third.json.error, /rate limit/);
  }, { rateLimitPerWindow: 2, rateLimitWindowMs: 60_000 });
});

test('envInt 缺省 / 非有限 / 越界回落 fallback，合法值保留', () => {
  delete process.env.RELAY_TEST_INT;
  assert.equal(envInt('RELAY_TEST_INT', 256, 1), 256);

  process.env.RELAY_TEST_INT = 'abc';
  assert.equal(envInt('RELAY_TEST_INT', 256, 1), 256);

  process.env.RELAY_TEST_INT = '-5';
  assert.equal(envInt('RELAY_TEST_INT', 256, 1), 256);

  process.env.RELAY_TEST_INT = '70000';
  assert.equal(envInt('RELAY_TEST_INT', 8760, 1, 65535), 8760);

  process.env.RELAY_TEST_INT = '480';
  assert.equal(envInt('RELAY_TEST_INT', 256, 1), 480);

  delete process.env.RELAY_TEST_INT;
});

test('payloadByteSize：正常对象按序列化字节数，null/undefined 回落，循环引用记 Infinity', () => {
  assert.equal(
    payloadByteSize({ a: 1 }),
    Buffer.byteLength(JSON.stringify({ a: 1 })),
  );
  assert.equal(payloadByteSize(null), Buffer.byteLength('null'));
  assert.equal(payloadByteSize(undefined), Buffer.byteLength('null'));

  const cyclic = {};
  cyclic.self = cyclic;
  assert.equal(payloadByteSize(cyclic), Number.POSITIVE_INFINITY);
});

test('未知路由返回 404', async () => {
  await withServer(async (base) => {
    const res = await get(base, '/nope');
    assert.equal(res.status, 404);
  });
});

test('heartbeat 续约 200，非法标识 400', async () => {
  await withServer(async (base) => {
    const ok = await post(base, '/heartbeat', { deviceId: 'dev-a' });
    assert.equal(ok.status, 200);
    const bad = await post(base, '/heartbeat', { deviceId: '' });
    assert.equal(bad.status, 400);
  });
});

test('投递未注册对端返回 delivered=false，不自动登记', async () => {
  await withServer(async (base) => {
    await post(base, '/register', { deviceId: 'dev-a' });
    const res = await post(base, '/signal', {
      from: 'dev-a',
      to: 'ghost',
      payload: { v: 1 },
    });
    assert.equal(res.status, 200);
    assert.equal(res.json.delivered, false);

    // 未注册对端不进在线列表。
    const peers = await get(base, '/peers?deviceId=dev-a');
    assert.equal(peers.json.peers.length, 0);
  });
});

test('长轮询未注册设备即时返回空收件箱，不挂起', async () => {
  await withServer(async (base) => {
    const res = await get(base, '/signal?deviceId=ghost');
    assert.equal(res.status, 200);
    assert.deepEqual(res.json.messages, []);
  });
});

test('已注册设备空收件箱：长轮询挂起到短超时后返回空', async () => {
  await withServer(
    async (base) => {
      await post(base, '/register', { deviceId: 'dev-a' });

      const started = Date.now();
      const poll = await get(base, '/signal?deviceId=dev-a');
      const waited = Date.now() - started;

      assert.equal(poll.status, 200);
      assert.deepEqual(poll.json.messages, []);
      assert.ok(waited >= 20, '应挂起至超时而非即时返回');
    },
    { longPollMs: 30 },
  );
});

test('过期设备被清扫时唤醒挂起的长轮询，不空等到长轮询超时', async () => {
  await withServer(
    async (base) => {
      await post(base, '/register', { deviceId: 'dev-a' });

      // 挂起的长轮询（先不 await），等待过期 TTL 与清扫周期过去。
      const pollPromise = get(base, '/signal?deviceId=dev-a');
      await new Promise((resolve) => setTimeout(resolve, 120));

      const poll = await pollPromise;
      assert.equal(poll.status, 200);
      assert.deepEqual(poll.json.messages, []);

      // 过期条目已被清扫，不在在线列表内。
      const peers = await get(base, '/peers?deviceId=dev-a');
      assert.deepEqual(peers.json.peers, []);
    },
    { heartbeatTtlMs: 30, cleanupIntervalMs: 20 },
  );
});

test('OPTIONS 预检在授权与限流之前返回 204 与 CORS 放行头', async () => {
  await withServer(async (base) => {
    const res = await new Promise((resolve, reject) => {
      const u = new URL(base + '/signal');
      const req = http.request(
        {
          method: 'OPTIONS',
          hostname: u.hostname,
          port: u.port,
          path: u.pathname,
        },
        (r) => {
          r.resume();
          resolve({ status: r.statusCode, headers: r.headers });
        },
      );
      req.on('error', reject);
      req.end();
    });

    assert.equal(res.status, 204);
    assert.equal(res.headers['access-control-allow-origin'], '*');
    assert.match(res.headers['access-control-allow-methods'], /OPTIONS/);
  });
});
