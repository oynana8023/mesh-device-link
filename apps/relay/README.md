# apps/relay · 信令与中继服务

## 定位

设备互联的服务端：设备注册/心跳、P2P 信令协商、打洞失败时的加密中继兜底。
**零外部依赖**，仅用 Node.js 内置 `http`，可直接 `node src/index.js` 启动。

## 职责边界

| 职责 | 说明 |
|---|---|
| 设备注册 | 节点上线注册、心跳保活、离线判定（TTL 30s） |
| 信令协商 | 交换 SDP / ICE，辅助 WebRTC 打洞（收件箱中转） |
| 中继兜底 | P2P 不通时加密透传；**不解析、不落地**遥测与文件内容 |
| 不做 | 账号体系、业务数据库、文件存储、设备数据持久化 |

## 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/health` | 健康检查与在线节点数 |
| POST | `/register` | 注册设备 `{deviceId, info}` |
| POST | `/heartbeat` | 心跳 `{deviceId, info?}` |
| GET | `/peers?deviceId=` | 在线设备列表（排除自身） |
| POST | `/signal` | 下发信令 `{from, to, payload}` |
| GET | `/signal?deviceId=` | 长轮询拉取信令收件箱（挂起 25s） |
| POST | `/relay` | 中继透传加密业务载荷 `{from, to, payload}` |
| GET | `/relay?deviceId=` | 长轮询拉取中继收件箱 |

> 生产可把长轮询替换为 WebSocket / MQTT，消息契约保持不变。

## 本地运行

```bash
cd apps/relay
node src/index.js          # 默认端口 8760，可用 PORT 环境变量覆盖
```

## 环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `PORT` | `8760` | 监听端口 |
| `RELAY_TOKEN` | 空 | 可选共享密钥；设置后除 `/health` 外均需携带 `Authorization: Bearer <token>` |
| `RELAY_REQUIRE_TOKEN` | 关 | 强制鉴权开关（`1/true/yes/on` 开启）；开启后未配置 `RELAY_TOKEN` 将拒绝监听并退出，供公网部署兜底 |
| `RELAY_MAX_PEERS` | `256` | 同时在线设备数上限；新设备达上限后 `/register` 返回 `503`，已存在设备续约不受限 |

## Docker 部署

```bash
cd apps/relay

# 构建镜像
docker build -t device-mesh-relay .

# 运行（可选注入密钥）
docker run -d --name device-mesh-relay -p 8760:8760 \
  -e RELAY_TOKEN=your-shared-secret \
  device-mesh-relay
```

> 公网部署请前置 TLS 反代（HTTPS / WSS），并仅对内网或可信客户端开放；当前未内置账号体系，`RELAY_TOKEN` 为共享密钥，不等同于逐用户身份认证。

## 安全要求

- 中继只转发加密载荷，无法解密内容。
- 信令通道上线前走 TLS/WSS。
- 业务数据不落云端，详见 `docs/08-security-permission-model.md`。
- 鉴权头/令牌不得写入访问日志或错误摘要；服务端经 `redactAuthorization` 仅保留方案名。
