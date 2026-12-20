/**
 * DeviceMesh 信令 / 中继服务（零依赖，Node.js 内置 http）。
 *
 * 职责：
 *  1. 设备注册与在线心跳（出站连接，不要求暴露入站端口）。
 *  2. 信令交换：SDP / ICE candidate 通过收件箱中转（P2P 打洞）。
 *  3. 中继透传：P2P 失败时加密业务数据经收件箱转发；服务端不解析、不落地业务内容。
 *
 * 传输说明：Node 无内置 WebSocket 服务端，这里用 HTTP 长轮询 + 收件箱实现等价信令；
 * 生产可替换为 WebSocket / MQTT，消息契约保持不变。
 *
 * 启动：node src/index.js  （端口可用环境变量 PORT 覆盖，默认 8760）
 *
 * 可测性：createServer() 每次返回持有独立在线表的实例，测试可在随机端口起隔离实例；
 * 默认导出的实例仅在被直接运行时监听端口。
 */

'use strict';

const http = require('http');
const crypto = require('crypto');
const { URL } = require('url');

const PORT = envInt('PORT', 8760, 1, 65535);
const HEARTBEAT_TTL_MS = 30 * 1000;
const LONG_POLL_MS = 25 * 1000;
const CLEANUP_INTERVAL_MS = 15 * 1000;

/** 可选共享密钥：设置后除 /health 外均需 `Authorization: Bearer <token>`。 */
const DEFAULT_RELAY_TOKEN = process.env.RELAY_TOKEN || '';
/** 单请求体上限（字节），超出即丢弃连接。 */
const MAX_BODY_BYTES = 256 * 1024;
/** 单设备收件箱保留条数上限，超出丢弃最旧，防止内存膨胀。 */
const MAX_INBOX = 200;
/** 设备 ID / 收发方标识最大长度，防止 Map key 异常膨胀。 */
const MAX_ID_LENGTH = 128;
/** info 内单个字符串值最大长度，防止超长串在 peers 间重复分发。 */
const MAX_INFO_VALUE_LENGTH = 128;
/** 消息 kind 分类标签最大长度，防止超长标签随收件箱重复分发。 */
const MAX_KIND_LENGTH = 32;
/** 单条中继消息 payload 序列化字节上限；超出拒绝投递，防止大载荷在收件箱累积。 */
const MAX_MESSAGE_PAYLOAD_BYTES = 64 * 1024;
/** 在线设备数默认上限，防止 peers Map 失控膨胀；可由 RELAY_MAX_PEERS 覆盖。 */
const MAX_PEERS = envInt('RELAY_MAX_PEERS', 256, 1, 1024);
/** 速率限流：固定窗口内每来源最大请求数；可由 RELAY_RATE_LIMIT 覆盖。 */
const RATE_LIMIT_MAX = envInt('RELAY_RATE_LIMIT', 300, 1, 1000000);
/** 限流窗口（毫秒）；可由 RELAY_RATE_WINDOW_MS 覆盖。 */
const RATE_LIMIT_WINDOW_MS = envInt('RELAY_RATE_WINDOW_MS', 60 * 1000, 1000, 3600000);

/**
 * 环境变量整数解析：缺省 / 空串回落 fallback；非有限数（NaN、Infinity）或
 * 低于下限 / 高于上限时回落 fallback，避免脏配置让容量、限流、端口上限失效。
 */
function envInt(name, fallback, min, max) {
  const raw = process.env[name];
  if (raw == null || String(raw).trim() === '') return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n) || n < min || (max != null && n > max)) return fallback;
  return Math.floor(n);
}

/** 环境变量真值解析：1/true/yes/on（忽略大小写与空白）视为开启。 */
function isTruthy(value) {
  return (
    typeof value === 'string' &&
    new Set(['1', 'true', 'yes', 'on']).has(value.trim().toLowerCase())
  );
}

/**
 * 部署配置校验：强制令牌模式（`RELAY_REQUIRE_TOKEN`）下，未配置共享密钥
 * 不得监听，避免运维遗漏把无鉴权实例暴露到公网。纯函数，便于单测。
 */
function validateTokenConfig({ token, requireToken }) {
  if (requireToken && !token) {
    return {
      ok: false,
      error: 'RELAY_REQUIRE_TOKEN 已开启但未配置 RELAY_TOKEN；拒绝监听。公网部署必须设置共享密钥。',
    };
  }
  return { ok: true };
}

/**
 * 固定窗口限流器工厂（纯函数 + 可注入时钟）。
 * `allow(key)` 在当前窗口内未超阈值返回 true，超限返回 false；窗口到期自动重置。
 * `sweep()` 清理过期桶，防止不同来源 key 导致 Map 无限增长。
 */
function createRateLimiter({ maxPerWindow, windowMs, now = Date.now }) {
  const buckets = new Map();
  function sweep() {
    const t = now();
    for (const [key, bucket] of buckets) {
      if (t - bucket.windowStart >= windowMs) buckets.delete(key);
    }
  }
  return {
    allow(key) {
      const t = now();
      let bucket = buckets.get(key);
      if (!bucket || t - bucket.windowStart >= windowMs) {
        bucket = { windowStart: t, count: 0 };
        buckets.set(key, bucket);
      }
      bucket.count += 1;
      return bucket.count <= maxPerWindow;
    },
    sweep,
  };
}

/**
 * 脱敏 Authorization 头：仅保留认证方案名（Bearer/Basic…），令牌一律替换为 `***`。
 * 任何访问日志 / 错误摘要都应走此函数，不得回显原始令牌。
 */
function redactAuthorization(header) {
  if (!header) return '';
  const match = /^(\S+)/.exec(header.trim());
  return match ? `${match[1]} ***` : '***';
}

/**
 * 判断新设备是否触发在线容量上限；已存在设备续约不算超限。
 * peers 为 Map，maxPeers 为上限，deviceId 为待注册标识。返回 true 表示应拒绝新注册。
 */
function isPeerCapacityReached(peers, maxPeers, deviceId) {
  if (peers.has(deviceId)) return false;
  return peers.size >= maxPeers;
}

/** 校验设备标识：非空字符串且长度受限。 */
function validId(value) {
  return (
    typeof value === 'string' &&
    value.trim().length > 0 &&
    value.trim().length <= MAX_ID_LENGTH
  );
}

/**
 * 规范化设备 info：仅接受普通对象；逐字段收敛为标量（字符串 / 数字 / 布尔），
 * 对象 / 数组 / null 丢弃，字符串截断到长度上限，避免嵌套脏对象在 peers 间膨胀分发。
 */
function normalizeInfo(info) {
  if (!info || typeof info !== 'object' || Array.isArray(info)) return {};
  const out = {};
  for (const [key, value] of Object.entries(info)) {
    if (typeof value === 'string') {
      out[key] = value.slice(0, MAX_INFO_VALUE_LENGTH);
    } else if (typeof value === 'boolean') {
      out[key] = value;
    } else if (typeof value === 'number' && Number.isFinite(value)) {
      out[key] = value;
    }
  }
  return out;
}

/** 计算消息 payload 序列化后的字节数；循环引用 / 不可序列化内容按超限处理。 */
function payloadByteSize(payload) {
  try {
    return Buffer.byteLength(JSON.stringify(payload ?? null));
  } catch (_) {
    return Number.POSITIVE_INFINITY;
  }
}

/** 常量时间字符串比较，避免 token 比对产生时序侧信道。 */
function safeEqual(a, b) {
  const bufA = Buffer.from(a);
  const bufB = Buffer.from(b);
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

/** 去掉 IPv4-mapped IPv6 前缀，便于按 IPv4 规则判定。 */
function normalizeAddr(addr) {
  if (!addr) return '';
  return addr.replace(/^::ffff:/, '');
}

/**
 * 判断来源地址是否属于可信本地 / 内网范围。
 * 覆盖回环、RFC1918 私网、链路本地与 IPv6 唯一本地地址（ULA）；
 * 公网地址一律返回 false，供宽松模式拒绝远端访问。
 */
function isTrustedLocalAddress(addr) {
  const a = normalizeAddr(addr);
  if (!a) return false;
  if (a === '127.0.0.1' || a === '::1' || a === 'localhost') return true;
  if (a.startsWith('10.')) return true;
  if (a.startsWith('192.168.')) return true;
  if (a.startsWith('169.254.')) return true;
  if (/^172\.(1[6-9]|2\d|3[01])\./.test(a)) return true;
  if (a.startsWith('fe80:')) return true;
  if (/^fd/i.test(a)) return true;
  return false;
}

/**
 * 鉴权校验。
 *
 * 配置密钥后，除 /health 外均需 `Authorization: Bearer <token>`。
 * 未配置密钥为宽松模式：仅放行可信本地 / 内网来源，公网远端一律 401；
 * 公网部署必须设置 RELAY_TOKEN。
 */
function isAuthorized(req, token, remoteOverride) {
  if (token) {
    const header = req.headers.authorization || '';
    const match = /^Bearer\s+(.+)$/i.exec(header);
    if (!match) return false;
    return safeEqual(match[1], token);
  }
  const remote = remoteOverride || (req.socket && req.socket.remoteAddress);
  return isTrustedLocalAddress(remote);
}

function sendJson(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    let settled = false;
    const fail = (status, message) => {
      if (settled) return;
      settled = true;
      const err = new Error(message);
      err.status = status;
      reject(err);
    };
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > MAX_BODY_BYTES) {
        fail(413, 'request body exceeds size limit');
        req.destroy();
      }
    });
    req.on('end', () => {
      if (settled) return;
      if (!raw) return resolve({});
      try {
        resolve(JSON.parse(raw));
      } catch (e) {
        const bad = new Error('invalid JSON body');
        bad.status = 400;
        reject(bad);
      }
    });
    req.on('error', (e) => fail(e.status || 500, String((e && e.message) || e)));
  });
}

/** 创建持有独立在线表的服务器实例；不自动监听端口。 */
function createServer(options = {}) {
  /** 实例级共享密钥；缺省回落环境变量，便于测试注入。 */
  const relayToken = options.token || DEFAULT_RELAY_TOKEN;
  /** 测试注入的远端地址覆盖；正常运行取 socket.remoteAddress。 */
  const remoteOverride = options.remoteAddress || null;
  /** 在线设备数上限，可由 options.maxPeers 覆盖，缺省走 MAX_PEERS。 */
  const maxPeers = options.maxPeers || MAX_PEERS;
  /** 速率限流阈值/窗口，可由 options 注入便于测试，缺省走环境变量与默认值。 */
  const rateLimitMax = options.rateLimitPerWindow || RATE_LIMIT_MAX;
  const rateLimitWindow = options.rateLimitWindowMs || RATE_LIMIT_WINDOW_MS;
  /** 长轮询挂起上限 / 心跳 TTL / 过期清扫周期，可注入便于测试短超时。 */
  const longPollMs = options.longPollMs || LONG_POLL_MS;
  const heartbeatTtlMs = options.heartbeatTtlMs || HEARTBEAT_TTL_MS;
  const cleanupIntervalMs = options.cleanupIntervalMs || CLEANUP_INTERVAL_MS;
  const limiter = createRateLimiter({
    maxPerWindow: rateLimitMax,
    windowMs: rateLimitWindow,
  });
  /** deviceId -> { info, lastSeen, inbox: [], waiters: Set<Function> } */
  const peers = new Map();
  /** 当前挂起的长轮询定时器，关闭实例时统一清理，避免句柄泄漏。 */
  const pollTimers = new Set();

  function touchPeer(deviceId, info) {
    const existing = peers.get(deviceId);
    peers.set(deviceId, {
      info: info || existing?.info || {},
      lastSeen: Date.now(),
      inbox: existing?.inbox || [],
      waiters: existing?.waiters || new Set(),
    });
    return peers.get(deviceId);
  }

  function dropExpired() {
    const now = Date.now();
    for (const [id, peer] of peers) {
      if (now - peer.lastSeen > heartbeatTtlMs) {
        // 唤醒仍挂起的长轮询，避免请求空等到长轮询超时才结束。
        for (const waiter of peer.waiters) {
          peer.waiters.delete(waiter);
          waiter();
        }
        peers.delete(id);
      }
    }
    // 顺带清理过期限流桶，避免不同来源 key 导致 Map 膨胀。
    limiter.sweep();
  }

  /** 把消息投入目标设备收件箱，并唤醒挂起的长轮询。 */
  function deliver(deviceId, message) {
    const peer = peers.get(deviceId);
    if (!peer) return false;
    peer.inbox.push(message);
    while (peer.inbox.length > MAX_INBOX) peer.inbox.shift();
    for (const waiter of peer.waiters) {
      peer.waiters.delete(waiter);
      waiter();
    }
    return true;
  }

  /** 长轮询：挂起至有消息或超时。仅查询已注册条目，未注册设备不自动登记。 */
  function longPoll(deviceId, res) {
    const peer = peers.get(deviceId);
    if (!peer) return sendJson(res, 200, { messages: [] });
    if (peer.inbox.length > 0) {
      const messages = peer.inbox.splice(0, peer.inbox.length);
      return sendJson(res, 200, { messages });
    }
    const clearTimer = () => pollTimers.delete(timer);
    const timer = setTimeout(() => {
      clearTimer();
      peer.waiters.delete(wake);
      sendJson(res, 200, { messages: [] });
    }, longPollMs);
    pollTimers.add(timer);
    const wake = () => {
      clearTimeout(timer);
      clearTimer();
      const messages = peer.inbox.splice(0, peer.inbox.length);
      sendJson(res, 200, { messages });
    };
    peer.waiters.add(wake);
  }

  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const { pathname } = url;

    if (req.method === 'OPTIONS') {
      return sendJson(res, 204, {});
    }

    if (!isAuthorized(req, relayToken, remoteOverride)) {
      return sendJson(res, 401, { error: 'unauthorized' });
    }

    const remote =
      remoteOverride || (req.socket && req.socket.remoteAddress) || 'unknown';
    if (!limiter.allow(remote)) {
      return sendJson(res, 429, { error: 'rate limit exceeded' });
    }

    try {
      // 健康检查
      if (req.method === 'GET' && pathname === '/health') {
        return sendJson(res, 200, { ok: true, peers: peers.size });
      }

      // 注册设备
      if (req.method === 'POST' && pathname === '/register') {
        const body = await readBody(req);
        if (!validId(body.deviceId)) {
          return sendJson(res, 400, { error: 'deviceId required' });
        }
        if (isPeerCapacityReached(peers, maxPeers, body.deviceId)) {
          return sendJson(res, 503, { error: 'peer capacity exhausted' });
        }
        touchPeer(body.deviceId, normalizeInfo(body.info));
        return sendJson(res, 200, {
          ok: true,
          heartbeatTtlMs: heartbeatTtlMs,
        });
      }

      // 心跳
      if (req.method === 'POST' && pathname === '/heartbeat') {
        const body = await readBody(req);
        if (!validId(body.deviceId)) {
          return sendJson(res, 400, { error: 'deviceId required' });
        }
        touchPeer(body.deviceId, normalizeInfo(body.info));
        return sendJson(res, 200, { ok: true, now: Date.now() });
      }

      // 在线设备列表（排除自身）；返回前即时过滤过期条目，不依赖定时清理周期。
      if (req.method === 'GET' && pathname === '/peers') {
        const self = url.searchParams.get('deviceId');
        const selfId = validId(self) ? self : null;
        const now = Date.now();
        const list = [...peers.entries()]
          .filter(
            ([id, p]) => id !== selfId && now - p.lastSeen <= heartbeatTtlMs,
          )
          .map(([id, p]) => ({
            deviceId: id,
            info: p.info,
            // 能留在内存中的条目均在心跳 TTL 内，标记为在线。
            online: true,
            lastSeen: p.lastSeen,
          }));
        return sendJson(res, 200, { peers: list });
      }

      // 下发信令 / 中继消息到对端收件箱
      if (req.method === 'POST' && (pathname === '/signal' || pathname === '/relay')) {
        const body = await readBody(req);
        const bodyObj = body || {};
        const { from, to } = bodyObj;
        if (!validId(from) || !validId(to)) {
          return sendJson(res, 400, { error: 'from/to required' });
        }
        // 身份校验：发送方必须已在本机注册，禁止冒充未注册设备投递消息。
        if (!peers.has(from)) {
          return sendJson(res, 403, { error: 'unknown sender: device not registered' });
        }
        const payload = bodyObj.payload ?? bodyObj.data;
        if (payloadByteSize(payload) > MAX_MESSAGE_PAYLOAD_BYTES) {
          return sendJson(res, 413, { error: 'message payload too large' });
        }
        const requestedKind = bodyObj.kind;
        let kind =
          typeof requestedKind === 'string' ? requestedKind.trim() : '';
        if (kind.length > MAX_KIND_LENGTH) kind = kind.slice(0, MAX_KIND_LENGTH);
        if (kind.length === 0) {
          kind = pathname === '/relay' ? 'relay' : 'signal';
        }
        const delivered = deliver(to, {
          from,
          kind,
          payload,
          at: Date.now(),
        });
        return sendJson(res, 200, { ok: true, delivered });
      }

      // 拉取收件箱（长轮询）
      if (req.method === 'GET' && (pathname === '/signal' || pathname === '/relay')) {
        const deviceId = url.searchParams.get('deviceId');
        if (!validId(deviceId)) {
          return sendJson(res, 400, { error: 'deviceId required' });
        }
        return longPoll(deviceId, res);
      }

      sendJson(res, 404, { error: 'not found' });
    } catch (e) {
      const code = e.status || 500;
      sendJson(res, code, { error: String((e && e.message) || e) });
    }
  });

  const cleanupTimer = setInterval(dropExpired, cleanupIntervalMs);
  server.on('close', () => {
    clearInterval(cleanupTimer);
    for (const timer of pollTimers) clearTimeout(timer);
    pollTimers.clear();
  });

  return server;
}

const server = createServer();

if (require.main === module) {
  const requireToken = isTruthy(process.env.RELAY_REQUIRE_TOKEN);
  const config = validateTokenConfig({
    token: DEFAULT_RELAY_TOKEN,
    requireToken,
  });
  if (!config.ok) {
    console.error(`[device-mesh-relay] ${config.error}`);
    process.exit(1);
  }
  server.listen(PORT, () => {
    if (DEFAULT_RELAY_TOKEN) {
      console.log('[device-mesh-relay] 鉴权已启用：除 /health 外需 Bearer 令牌。');
    } else {
      console.warn(
        '[device-mesh-relay] 未配置 RELAY_TOKEN：宽松模式，仅可信本地/内网来源可访问，公网暴露前务必设置令牌或开启 RELAY_REQUIRE_TOKEN。',
      );
    }
    console.log(`[device-mesh-relay] 信令/中继已启动 :::${PORT}`);
  });
}

module.exports = server;
module.exports.createServer = createServer;
module.exports.isTrustedLocalAddress = isTrustedLocalAddress;
module.exports.validateTokenConfig = validateTokenConfig;
module.exports.redactAuthorization = redactAuthorization;
module.exports.isPeerCapacityReached = isPeerCapacityReached;
module.exports.createRateLimiter = createRateLimiter;
module.exports.payloadByteSize = payloadByteSize;
module.exports.normalizeInfo = normalizeInfo;
module.exports.MAX_MESSAGE_PAYLOAD_BYTES = MAX_MESSAGE_PAYLOAD_BYTES;
module.exports.MAX_KIND_LENGTH = MAX_KIND_LENGTH;
module.exports.envInt = envInt;
module.exports.validId = validId;
module.exports.normalizeAddr = normalizeAddr;
module.exports.safeEqual = safeEqual;
module.exports.isTruthy = isTruthy;
