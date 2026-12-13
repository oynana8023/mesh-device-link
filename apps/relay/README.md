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
| `RELAY_TOKEN` | 空 | 可选共享密钥；设置后除 `/health` 外均需携带 `Authorization: Bearer <token>`，令牌比对走常量时间比较 |
| `RELAY_REQUIRE_TOKEN` | 关 | 强制鉴权开关（`1/true/yes/on` 开启）；开启后未配置 `RELAY_TOKEN` 将拒绝监听并退出，供公网部署兜底 |
| `RELAY_MAX_PEERS` | `256` | 同时在线设备数上限；新设备达上限后 `/register` 返回 `503`，已存在设备续约不受限 |
| `RELAY_RATE_LIMIT` | `300` | 固定窗口内单来源（按远端地址）最大请求数；超限返回 `429` |
| `RELAY_RATE_WINDOW_MS` | `60000` | 限流窗口长度（毫秒） |

### 内置常量（硬编码，不经环境变量覆盖）

| 常量 | 值 | 说明 |
|---|---|---|
| 心跳 TTL | `30000 ms` | 超过未心跳判定离线，定时清理与 `/peers` 均按此阈值过滤 |
| 长轮询挂起 | `25000 ms` | `/signal`、`/relay` GET 无消息时挂起时长 |
| 清理周期 | `15000 ms` | 过期节点与过期限流桶的扫描间隔 |
| 请求体上限 | `256 KiB` | 超出即 `413` 并销毁连接 |
| 单设备收件箱上限 | `200` 条 | 超出丢弃最旧，防止内存膨胀 |
| 标识长度上限 | `128` 字符 | 设备 ID / 收发方标识最大长度 |

## 响应状态码

| 状态码 | 触发条件 |
|---|---|
| `204` | `OPTIONS` 预检放行 |
| `400` | `deviceId`/`from`/`to` 缺失或非法；请求体非合法 JSON |
| `401` | 未通过鉴权（缺/错令牌，或宽松模式下来源为公网地址） |
| `403` | 发送方未在本机注册，禁止冒充未注册设备投递 |
| `404` | 未匹配路径 |
| `413` | 请求体超过 `256 KiB` |
| `429` | 单来源超过限流阈值 |
| `503` | 在线设备数达 `RELAY_MAX_PEERS` 上限，拒绝新注册 |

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

## 鉴权模式

- **令牌模式（配置 `RELAY_TOKEN`）**：除 `/health` 外所有请求需 `Authorization: Bearer <token>`；令牌经常量时间比较（`timingSafeEqual`），避免时序侧信道。
- **宽松模式（未配置 `RELAY_TOKEN`）**：仅放行可信本地 / 内网来源，公网远端一律 `401`。可信范围覆盖回环（`127.0.0.1`/`::1`）、RFC1918 私网（`10.`/`172.16–31.`/`192.168.`）、链路本地 `169.254.`/`fe80:`、IPv6 ULA `fd`；其余地址视为公网。
- **强制令牌兜底（`RELAY_REQUIRE_TOKEN=1`）**：开启但未配置 `RELAY_TOKEN` 时进程拒绝监听并退出，避免运维遗漏把无鉴权实例暴露到公网。
- **身份防冒充**：`/signal`、`/relay` 投递前校验发送方已注册，未注册来源 `403`。

## 已知边界（当前实现）

- **明文 HTTP**：服务端未内置 TLS，公网暴露必须前置 HTTPS/WSS 反向代理。
- **限流为单机内存态**：计数存于进程内存，多实例之间不共享；实例重启计数清零。
- **收件箱在内存**：消息不持久化，实例重启后未拉取的消息即丢失；不提供业务数据库/文件存储。
- **无内置账号体系**：`RELAY_TOKEN` 是共享密钥，不区分逐设备 / 逐用户身份。
- **长轮询替代 WebSocket**：当前用 HTTP 长轮询实现信令等价能力；生产可替换为 WebSocket / MQTT，消息契约不变。

## 运维排障

| 现象 | 排查 |
|---|---|
| 客户端频繁 `401` | 令牌缺失/不一致；宽松模式下来源是否为公网地址；反代是否透传真实 `X-Forwarded-For` 之外的鉴权头 |
| 新注册 `503` | 在线设备达 `RELAY_MAX_PEERS`；确认是否有掉线设备未清理（心跳 TTL 30s），或上调上限 |
| 客户端 `429` | 单来源超过 `RELAY_RATE_LIMIT`/`RELAY_RATE_WINDOW_MS`；核对心跳/轮询频率是否过高，或按需放宽窗口 |
| `/health` 正常但设备互不可见 | 核对 `/peers?deviceId=` 是否返回对端；对端是否在 30s 心跳 TTL 内；发送方是否已注册（`403`） |
| 实例重启后历史消息消失 | 属预期：收件箱仅内存态，不持久化 |

健康检查：`GET /health` 返回 `{ ok: true, peers: <当前在线数> }`，可接入负载均衡 / 监控探活。

## 安全要求

- 中继只转发加密载荷，无法解密内容。
- 信令通道上线前走 TLS/WSS。
- 业务数据不落云端，详见 `docs/08-security-permission-model.md`。
- 鉴权头/令牌不得写入访问日志或错误摘要；服务端经 `redactAuthorization` 仅保留方案名。

## 测试

```bash
cd apps/relay
npm test -- --test-force-exit
```

> 直接 `node --test` 会因长轮询句柄挂起，必须带 `--test-force-exit`。
