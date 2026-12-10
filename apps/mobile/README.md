# apps/mobile · Android 客户端

Flutter 工程，首发支持 Android 9+。

## 职责

- 本机遥测：设备信息、电池/温度、内存/存储、已装应用与权限概览。
- 被控执行：音量、亮度、进程启停（能力范围内）。
- 作为控制端查看电脑状态并下发指令。

## 端侧通道（待实现）

| 平台能力 | 实现方式 | 状态 |
|---|---|---|
| 电池/温度/电量 | Kotlin 通道 + `BatteryManager` | 待接入 |
| 内存/存储 | `ActivityManager` / 存储统计 | 待接入 |
| 应用与权限 | `PackageManager` | 待接入 |
| 增强：直读 BMS | Shizuku 通道（可选） | 规划中 |

## 构建

```bash
cd apps/mobile
flutter pub get
flutter build apk --release
```

> 真实电池 SOH 受系统 API 锁定，免 Root 不可得，详见 `docs/07-risk-and-constraints.md`。
