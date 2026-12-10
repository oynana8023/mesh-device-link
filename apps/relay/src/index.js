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
 */

'use strict';

const http = require('http');
const { URL } = require('url');

const PORT = Number(process.env.PORT || 8760);
const HEARTBEAT_TTL_MS = 30 * 1000;
const LONG_POLL_MS = 25 * 1000;
const CLEANUP_INTERVAL_MS = 15 * 1000;

/** 可选共享密钥：设置后除 /health 外均需 `Authorization: Bearer <token>`。 */
const RELAY_TOKEN = process.env.RELAY_TOKEN || '';
/** 单请求体上限（字节），超出即丢弃连接。 */
const MAX_BODY_BYTES = 256 * 1024;
/** 单设备收件箱保留条数上限，超出丢弃最旧，防止内存膨胀。 */
const MAX_INBOX = 200;

/** 鉴权校验；未配置密钥时放行。 */
function isAuthorized(req) {
  if (!RELAY_TOKEN) return true;
  const header = req.headers.authorization || '';
  return header === `Bearer ${RELAY_TOKEN}`;
}

/** deviceId -> { info, lastSeen, inbox: [], waiters: Set<Function> } */
const peers = new Map();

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
    if (now - peer.lastSeen > HEARTBEAT_TTL_MS) peers.delete(id);
  }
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
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > MAX_BODY_BYTES) req.destroy();
    });
    req.on('end', () => {
      if (!raw) return resolve({});
      try {
        resolve(JSON.parse(raw));
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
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

/** 长轮询：挂起至有消息或超时。 */
function longPoll(deviceId, res) {
  const peer = touchPeer(deviceId, {});
  if (peer.inbox.length > 0) {
    const messages = peer.inbox.splice(0, peer.inbox.length);
    return sendJson(res, 200, { messages });
  }
  const timer = setTimeout(() => {
    peer.waiters.delete(wake);
    sendJson(res, 200, { messages: [] });
  }, LONG_POLL_MS);
  const wake = () => {
    clearTimeout(timer);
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

  if (!isAuthorized(req)) {
    return sendJson(res, 401, { error: 'unauthorized' });
  }

  try {
    // 健康检查
    if (req.method === 'GET' && pathname === '/health') {
      return sendJson(res, 200, { ok: true, peers: peers.size });
    }

    // 注册设备
    if (req.method === 'POST' && pathname === '/register') {
      const body = await readBody(req);
      if (!body.deviceId) return sendJson(res, 400, { error: 'deviceId required' });
      touchPeer(body.deviceId, body.info || {});
      return sendJson(res, 200, {
        ok: true,
        heartbeatTtlMs: HEARTBEAT_TTL_MS,
      });
    }

    // 心跳
    if (req.method === 'POST' && pathname === '/heartbeat') {
      const body = await readBody(req);
      if (!body.deviceId) return sendJson(res, 400, { error: 'deviceId required' });
      touchPeer(body.deviceId, body.info);
      return sendJson(res, 200, { ok: true, now: Date.now() });
    }

    // 在线设备列表（排除自身）
    if (req.method === 'GET' && pathname === '/peers') {
      const self = url.searchParams.get('deviceId');
      const list = [...peers.entries()]
        .filter(([id]) => id !== self)
        .map(([id, p]) => ({
          deviceId: id,
          info: p.info,
          // 能留在内存中的条目均在心跳 TTL 内，标记为在线；过期条目已被 dropExpired 淘汰。
          online: true,
          lastSeen: p.lastSeen,
        }));
      return sendJson(res, 200, { peers: list });
    }

    // 下发信令 / 中继消息到对端收件箱
    if (req.method === 'POST' && (pathname === '/signal' || pathname === '/relay')) {
      const body = await readBody(req);
      const bodyObj = body || {};
      const { from, to, payload, kind } = bodyObj;
      if (!from || !to) return sendJson(res, 400, { error: 'from/to required' });
      const delivered = deliver(to, {
        from,
        kind: kind || (pathname === '/relay' ? 'relay' : 'signal'),
        payload: payload ?? bodyObj.data,
        at: Date.now(),
      });
      return sendJson(res, 200, { ok: true, delivered });
    }

    // 拉取收件箱（长轮询）
    if (req.method === 'GET' && (pathname === '/signal' || pathname === '/relay')) {
      const deviceId = url.searchParams.get('deviceId');
      if (!deviceId) return sendJson(res, 400, { error: 'deviceId required' });
      return longPoll(deviceId, res);
    }

    sendJson(res, 404, { error: 'not found' });
  } catch (e) {
    sendJson(res, 500, { error: String((e && e.message) || e) });
  }
});

setInterval(dropExpired, CLEANUP_INTERVAL_MS);

server.listen(PORT, () => {
  console.log(`[device-mesh-relay] 信令/中继已启动 :::${PORT}`);
});

module.exports = server;
