/// 跨设备命令枚举。
///
/// 注意：协议层**禁止**远程关机（`shutdown`），见 docs/07 与 docs/08。
/// 被控端不实现、不暴露关机命令；只允许休眠与重启。
///
/// 触摸 / 指针命令参数口径（relative 增量模型，非归一化绝对坐标）：
/// - `dx` / `dy`：相对上次位置的像素增量，数值为普通数值型，缺失按 0；
/// - `button`：`left` / `right` / `middle`；
/// - `phase`（拖拽）：`start` / `move` / `end`；
/// - `keyText` 的 `text`：待输入字符串，走 IME，不走按键映射。
enum DeviceCommand {
  /// 调节音量
  volumeSet,

  /// 调节显示器亮度
  displayBrightnessSet,

  /// 调节饱和度
  displaySaturationSet,

  /// 亮屏 / 熄屏
  displayPower,

  /// 启动指定进程 / 应用
  processLaunch,

  /// 结束指定进程
  processTerminate,

  /// 休眠
  systemSleep,

  /// 重启（重启后按用户设置决定是否自启回连）
  systemRestart,

  /// 经中继 WoL 唤醒
  systemWake,

  /// 开关闪光灯（手电筒）
  flashlightToggle,

  /// 响铃 / 振动，便于寻找手机
  ringPhone,

  /// 触发拍照并回传图片
  capturePhoto,

  /// 启动外设角色串流（摄像头 / 麦克风 / 喇叭 / 收音机）
  peripheralStart,

  /// 停止外设角色串流
  peripheralStop,

  /// 媒体：播放 / 暂停切换
  mediaPlayPause,

  /// 媒体：下一首
  mediaNext,

  /// 媒体：上一首
  mediaPrevious,

  /// 媒体：停止
  mediaStop,

  /// 媒体：静音切换
  mediaMuteToggle,

  /// 锁屏（不注销、不关机）
  systemLock,

  /// 注销当前用户
  systemLogoff,

  /// 发送组合快捷键（如 Alt+Tab、Win+D、Ctrl+C）
  sendShortcut,

  /// 执行一条自定义快捷动作（启动应用 / 打开网址 / 脚本）
  runQuickAction,

  /// 端侧定时执行动作（如 N 分钟后休眠）
  scheduleAction,

  /// 把本机剪贴板内容推送给对端
  clipboardPush,

  /// 切换 / 指定显示器（多屏）
  displaySwitch,

  /// 指针相对移动（dx / dy 位移，相对上次位置）
  pointerMove,

  /// 指针点击（左键 / 右键 / 中键，可选双击）
  pointerTap,

  /// 滚轮滚动（dx / dy 滚动量）
  pointerScroll,

  /// 指针按下并拖拽（button + 位移 + 阶段 start/move/end）
  pointerDrag,

  /// 向对端输入一段文本（IME 安全，不走按键映射）
  keyText,

  /// 调整对端采集画质（JPEG 质量 + 帧率上限），由接收端按链路情况自动下发
  videoQualitySet,

  /// 列出对端可用的音频输出端点（音响 / 蓝牙音箱 / HDMI 副屏喇叭）
  audioOutputList,

  /// 指定对端声音从哪个音频端点输出；空串表示跟随系统默认端点
  audioOutputSet,
}
