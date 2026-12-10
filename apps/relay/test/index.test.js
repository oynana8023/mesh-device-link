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
const { createServer } = require('../src/index.js');

/** 起一个随机端口的隔离实例，执行用例后关闭。 */
async function withServer(fn) {
  const server = createServer();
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
function request(method, base, path, body) {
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
        headers: payload
          ? {
              'Content-Type': 'application/json',
              'Content-Length': Buffer.byteLength(payload),
            }
          : {},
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
