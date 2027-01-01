import 'command.dart';
import 'permission.dart';
import 'peripheral_stream.dart';

/// 各平台原生侧车**已真实落地**的命令 / 编码目录。

/// Android（mobile）已落地命令，对应 `MainActivity.kt` 的命令分发。
/// 与真机验收清单 A-01.3 的 9 项一致。
const Set<DeviceCommand> mobileImplementedCommands = {
  DeviceCommand.volumeSet,
  DeviceCommand.displayBrightnessSet,
  DeviceCommand.flashlightToggle,
  DeviceCommand.ringPhone,
  DeviceCommand.mediaNext,
  DeviceCommand.mediaPrevious,
  DeviceCommand.mediaPlayPause,
  DeviceCommand.mediaStop,
  DeviceCommand.mediaMuteToggle,
  DeviceCommand.peripheralStart,
  DeviceCommand.peripheralStop,
  DeviceCommand.videoQualitySet,
  DeviceCommand.audioOutputList,
  DeviceCommand.audioOutputSet,
  // 指针注入：经无障碍服务 dispatchGesture 实现 tap / swipe，
  // 服务未开启时命令如实回 denied（不声明为「不可用」，否则界面连开关都不给）。
  DeviceCommand.pointerMove,
  DeviceCommand.pointerTap,
  DeviceCommand.pointerDrag,
  DeviceCommand.pointerScroll,
  // 快捷动作：手机端能落地的是「启动应用」（getLaunchIntentForPackage）与
  // 「打开网址」（ACTION_VIEW）；组合键 / 命令没有免无障碍的注入通道，原生回 unsupported。
  DeviceCommand.runQuickAction,
};

/// Windows（desktop）已落地命令。
/// 系统媒体键经 WM_APPCOMMAND 广播到前台媒体会话；主音量经 Core Audio 端点音量；
/// 屏幕亮度经 WMI 内置面板 + DDC/CI 外接屏兜底；指针四件经 SendInput / SetCursorPos
/// 注入鼠标（`dx/dy` 相对位移模型 + `x/y` 归一化绝对定位，后者供投屏预览触摸回传）；
/// 组合快捷键经 SendInput 注入修饰键 + 主键。
/// 会话 / 电源四件（锁屏 / 休眠 / 重启 / 注销）原生侧已实现（`LockWorkStation`、
/// `SetSuspendState`、`ExitWindowsEx`），但它们属高危档，按 §19 规则要专项审批 +
/// 真机验收后才能进对端默认面板，因此暂不列在本目录里。
const Set<DeviceCommand> desktopImplementedCommands = {
  DeviceCommand.mediaPlayPause,
  DeviceCommand.mediaNext,
  DeviceCommand.mediaPrevious,
  DeviceCommand.mediaStop,
  DeviceCommand.mediaMuteToggle,
  DeviceCommand.volumeSet,
  DeviceCommand.displayBrightnessSet,
  // 亮 / 熄屏：广播 WM_SYSCOMMAND + SC_MONITORPOWER（只关显示器，系统照常跑）。
  DeviceCommand.displayPower,
  DeviceCommand.pointerMove,
  DeviceCommand.pointerTap,
  DeviceCommand.pointerScroll,
  DeviceCommand.pointerDrag,
  DeviceCommand.sendShortcut,
  DeviceCommand.keyText,
  // 快捷动作：组合键复用快捷键注入，启动应用 / 打开网址走 ShellExecute；
  // runCommand 白名单未落地，原生如实回 unsupported（不假成功）。
  DeviceCommand.runQuickAction,
  DeviceCommand.peripheralStart,
  DeviceCommand.peripheralStop,
  DeviceCommand.videoQualitySet,
  DeviceCommand.audioOutputList,
  DeviceCommand.audioOutputSet,
};

/// 高危 / 不可逆命令：未经专项审批与真机验收，默认禁止进入任一落地目录。
/// 远程关机（shutdown）按协议红线不提供；此处覆盖其余高风险动作。
const Set<DeviceCommand> dangerousCommands = {
  DeviceCommand.systemRestart,
  DeviceCommand.systemSleep,
  DeviceCommand.systemWake,
  DeviceCommand.systemLock,
  DeviceCommand.systemLogoff,
  DeviceCommand.processLaunch,
  DeviceCommand.processTerminate,
  DeviceCommand.capturePhoto,
};

/// 通道直传可用的兜底编码。
///
/// 音频仍是 PCM16 裸流（Opus/AAC 待编解码器接入）；视频除了裸 YUV 还多了一档
/// MJPEG——不需要硬件编解码器就能出画面（Android 用系统 JPEG 编码，桌面端由
/// Dart 侧 `Image.memory` 直接解码显示），是投屏 / 摄像头预览的第一条真链路。
/// H.264 / H.265 待编码器落地后再进本清单。
const Set<AudioEncoding> baselineAudioEncodings = {
  AudioEncoding.pcm16,
  // ADPCM 是 Dart 侧纯算术编解码，双端同构、不需要平台编码器，因此也进基线。
  AudioEncoding.imaAdpcm,
};
const Set<VideoEncoding> baselineVideoEncodings = {
  VideoEncoding.mjpeg,
  VideoEncoding.rawYuv,
};

/// 平台落地目录校验。
///
/// 返回错误描述列表；空列表表示目录一致、合法：
/// - 目录内每条命令都有权限映射（不悬空）；
/// - 高危命令未混入落地目录；
/// - 高危集合本身只引用合法枚举。
List<String> validatePlatformCatalog() {
  final errors = <String>[];

  const directories = <String, Set<DeviceCommand>>{
    'mobile': mobileImplementedCommands,
    'desktop': desktopImplementedCommands,
  };

  for (final entry in directories.entries) {
    final platform = entry.key;
    for (final command in entry.value) {
      if (!commandPermission.containsKey(command)) {
        errors.add('$platform: 命令 ${command.name} 缺少权限映射');
      }
      if (dangerousCommands.contains(command)) {
        errors.add('$platform: 高危命令 ${command.name} 未审批不得落地');
      }
    }
  }

  for (final command in dangerousCommands) {
    if (!DeviceCommand.values.contains(command)) {
      errors.add('高危集合含未知命令 ${command.name}');
    }
  }

  // 全枚举命令均须登记权限映射；漏配的命令在执行侧会被默认拒绝，
  // 此处提前在静态校验阶段暴露，避免新增命令遗忘授权口径。
  for (final command in DeviceCommand.values) {
    if (!commandPermission.containsKey(command)) {
      errors.add('命令 ${command.name} 缺少权限映射');
    }
  }

  return errors;
}
