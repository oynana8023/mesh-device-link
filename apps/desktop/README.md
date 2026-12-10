# apps/desktop · Windows 客户端

Flutter 工程，首发支持 Windows 10/11。

## 职责

- 本机遥测：CPU/GPU/内存/温度/风扇/功耗/磁盘 SMART/进程占用。
- 被控执行：音量、亮度、进程启停、休眠、重启（**不提供关机**）。
- 作为控制端查看手机状态并下发指令。

## 端侧通道（待实现）

| 平台能力 | 实现方式 | 状态 |
|---|---|---|
| 传感器（温度/风扇/电压/功耗） | 原生侧车读取系统传感器接口 | 待接入 |
| 磁盘 SMART | 存储控制器 SMART 读取 | 待接入 |
| 进程/服务枚举 | 系统进程枚举 + 占用快照 | 待接入 |
| 音量/亮度控制 | 系统音频/显示接口 | 待接入 |

## 构建

> **Windows 包必须在 Windows 环境构建**：Flutter 不支持在 Linux / macOS 交叉编译出 Windows `.exe`（需要 MSVC / Visual Studio C++ 工具链）。本仓库的 Linux 云端环境只产出 Android APK，不出 Windows exe。

### 1. 前置环境（仅 Windows 机器）

1. 安装 Flutter SDK（与移动端一致的 3.50.x），并把 `flutter\bin` 加入 `PATH`。
2. 安装 **Visual Studio 2022 Community**，安装时勾选「**使用 C++ 的桌面开发**」工作负载（含 MSVC 工具集、CMake、Windows 10/11 SDK）。
3. 打开 PowerShell / 终端执行 `flutter doctor`，确认 **Windows toolchain** 一项为 ✓。

### 2. 构建命令

```bash
cd apps/desktop
flutter pub get
flutter build windows --release
```

调试运行：

```bash
flutter run -d windows
```

### 3. 产物位置

Release 产物位于：

```
apps/desktop/build/windows/x64/runner/Release/
├── DeviceMesh.exe          # 主程序
├── flutter_windows.dll     # Flutter 桌面运行时
├── data/                   # AOT 原生库
└── flutter_assets/         # 字体 / 图片等资源
```

分发时需把 **整个 `Release` 目录**一起拷贝（exe 依赖同目录的 dll 与资源），不能只单独拷 `DeviceMesh.exe`。当前为免安装绿色目录形态；如需 `.msix` / 安装包，后续可用 `flutter_distributor` 或 Inno Setup 打包（尚未配置）。

### 4. 已知限制

Windows 原生侧车（传感器、磁盘 SMART、进程枚举、音量/亮度控制）尚未实现；exe 启动后本机采集分区为真实空态，中继对端视图可用。真实 Windows 读数与控制需在侧车落地后于真机验收。
