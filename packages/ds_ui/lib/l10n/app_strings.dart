/// 集中文案层（F-03）。
///
/// 所有用户可见的 UI 文案在此单一出口定义，避免在组件里散落硬编码中文；
/// 后续接入 ARB / 多语言时，只需替换本层实现，调用方不改动。
///
/// 分组：通用按钮、权限、外设角色、显示器、趋势曲线。
library app_strings;

import 'package:ds_protocol/ds_protocol.dart';

/// 通用按钮与短文案。
abstract final class AppStrings {
  /// 取消。
  static const cancel = '取消';

  /// 确认授权（权限面板二次确认）。
  static const confirmAuthorize = '确认授权';

  /// 同意（外设入站待接纳）。
  static const accept = '同意';

  /// 拒绝（外设入站待接纳）。
  static const decline = '拒绝';

  /// 权限档位授权确认标题：「授予 {level}？」。
  static String confirmTitle(String level) => '授予「$level」？';

  /// 已放行分组后缀。
  static const grantedSuffix = ' · 已放行';

  // ---- 权限风险提示 ----

  static const riskBasic = '不会放行任何控制能力。';
  static const riskStandard = '不含摄像头、外设复用、锁屏注销、输入注入与进程控制。';
  static const riskFull = '将放行电源、会话、输入、进程、外设、摄像头、剪贴板与通知读取等敏感项；远程关机始终禁止。';

  // ---- 外设会话状态 ----

  static const statusNegotiating = '协商中…';
  static const statusOnline = '在线';
  static const statusHealthy = '链路正常';
  static const statusReconnecting = '链路重连中…';
  static const statusStopped = '已停止';
  static const statusError = '会话出错';
  static const statusAvailable = '设备可用';
  static const statusUnsupported = '当前设备不支持';

  /// 入站会话等待本地决策副标题。
  static const pendingSubtitle = '对端请求接入，待本地决策';

  /// 抖动摘要：抖动 {ms} ms。
  static String jitterLabel(String ms) => '抖动 $ms ms';

  /// 丢包摘要：丢包 {pct}%。
  static String packetLossLabel(String pct) => '丢包 $pct%';

  // ---- 显示器 ----

  static const unknownResolution = '分辨率未知';
  static const unnamedDisplay = '显示器';
  static const primaryTag = '主屏';

  /// 亮度：{pct}% 亮度。
  static String brightnessLabel(String pct) => '$pct% 亮度';

  // ---- 趋势曲线 ----

  static const insufficientData = '暂无足够数据';
}

/// 权限位中文标签（ds_protocol 枚举 → 展示文案）。
String permissionLabel(Permission permission) => switch (permission) {
      Permission.viewTelemetry => '查看遥测',
      Permission.controlVolume => '音量控制',
      Permission.controlDisplay => '显示控制',
      Permission.controlProcess => '进程控制',
      Permission.controlAudioDevice => '外接音频',
      Permission.fileRead => '文件浏览',
      Permission.fileCopy => '文件复制',
      Permission.powerSleep => '休眠',
      Permission.powerRestart => '重启',
      Permission.powerWake => '唤醒',
      Permission.controlPhoneLocator => '找手机',
      Permission.controlPhoneFlash => '闪光灯',
      Permission.controlPhoneCamera => '拍照',
      Permission.controlPeripheral => '外设复用',
      Permission.controlMedia => '媒体控制',
      Permission.controlSession => '锁屏 / 注销',
      Permission.controlInput => '输入与动作',
      Permission.clipboardSync => '剪贴板同步',
      Permission.controlDisplaySwitch => '显示器切换',
      Permission.readNotification => '读取通知',
    };

/// 外设角色中文标签。
String peripheralRoleLabel(PeripheralRole role) => switch (role) {
      PeripheralRole.camera => '外置摄像头',
      PeripheralRole.microphone => '外置麦克风',
      PeripheralRole.speaker => '外置喇叭',
      PeripheralRole.radio => '收音机扩展',
      PeripheralRole.extendedScreen => '副屏扩展',
    };
