# apps/mobile · Android 客户端

Flutter 工程，首发支持 Android 9+。

## 职责

- 本机遥测：电池电量 / 温度、内存占用、进程列表；通知、剪贴板、媒体会话只读读取。
- 被控执行：音量、亮度、闪光灯、响铃、媒体按键（原生已落地 9 个命令，其余回 `unsupported`）。
- 作为控制端查看电脑与其他节点状态并下发指令。

## 端侧通道现状

| 平台能力 | 实现方式 | 状态 |
|---|---|---|
| 电池 / 温度 | Kotlin 通道 + `BatteryManager` | 已接入，待真机核对读数 |
| 内存 / 进程 | `ActivityManager` 枚举 + `Debug.getPss` | 已接入；其余进程无逐进程 PSS 接口，置 0 不估算 |
| 通知 / 剪贴板 / 媒体 | `NotificationListenerService` / `ClipboardManager` / `MediaSessionManager` | 通道已接；后台读取受系统与 ROM 限制，读不到返回空 |
| 权限状态 | `requestRuntimePermissions` / `getPermissionStatus` | 已落地；被拒二次引导待真机验收 |
| 增强：直读 BMS | Shizuku 通道（可选） | 规划中，不在免 Root 主链路 |

## 构建

```bash
cd apps/mobile
flutter pub get
flutter build apk --release
```

> 真实电池 SOH 受系统 API 锁定，免 Root 不可得，详见 `docs/07-risk-and-constraints.md`。
