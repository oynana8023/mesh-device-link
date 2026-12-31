import 'package:ds_protocol/ds_protocol.dart';

import 'ds_control.dart';

/// 命令执行器：由通道/原生侧实现，返回执行回执。
typedef CommandExecutor = Future<CommandReceipt> Function(
  DeviceCommand command,
  Map<String, dynamic> args,
);

/// 审计回调：写入一条端侧审计记录。
typedef AuditSink = void Function(AuditEntry entry);

/// 无参 / 开关型命令：不校验入参，触发即执行。
///
/// 其余命令在 [CommandDispatcher._validateArgs] 内显式校验；未列入本集合、
/// 又未定义校验规则的命令会被拒绝，避免后续新增命令被 default 分支静默放行。
const Set<DeviceCommand> noParamCommands = {
  DeviceCommand.systemSleep,
  DeviceCommand.systemRestart,
  DeviceCommand.systemWake,
  DeviceCommand.ringPhone,
  DeviceCommand.capturePhoto,
  DeviceCommand.flashlightToggle,
  DeviceCommand.mediaPlayPause,
  DeviceCommand.mediaNext,
  DeviceCommand.mediaPrevious,
  DeviceCommand.mediaStop,
  DeviceCommand.mediaMuteToggle,
  DeviceCommand.systemLock,
  DeviceCommand.systemLogoff,
};

/// 指针 / 滚轮单次位移绝对值上限（像素）。真实手势单次增量远小于此；
/// 拒绝有限但量级荒谬（如 1e200）的位移透传到原生注入层。
const double pointerDeltaLimit = 100000;

/// 定时动作最大延时：24 小时（毫秒）。超出视为脏参数，不排入超长定时器。
const int maxScheduleDelayMs = 86400000;

/// 可识别的进程号上限：对齐 Linux `pid_max` 常见上限，拒绝荒谬大 PID。
const int maxPid = 4194304;

/// 命令调度器：权限校验 → 参数校验 → 执行 → 回执 + 审计。
///
/// 协议层禁止远程关机；关机命令根本不在枚举内，调度器不提供透传入口。
class CommandDispatcher {
  /// 本机授予该对端的权限集合。
  final PermissionSet permissions;

  /// 实际执行命令的执行器（通道 / 原生侧）。
  final CommandExecutor executor;

  /// 审计写入出口。
  final AuditSink? onAudit;

  /// 本机设备 ID（审计目标）。
  final String localDeviceId;

  /// 对端设备 ID（审计发起方）。
  final String peerDeviceId;

  /// 审计记录的渠道标签（如 relay / lan）。
  final String channelLabel;

  CommandDispatcher({
    required this.permissions,
    required this.executor,
    required this.localDeviceId,
    required this.peerDeviceId,
    this.onAudit,
    this.channelLabel = 'unknown',
  });

  /// 下发并调度一条命令。[requestId] 用于幂等与审计追溯。
  Future<CommandReceipt> dispatch(
    DeviceCommand command,
    Map<String, dynamic> args,
    String requestId,
  ) async {
    // 1. 权限校验。
    final required = commandPermission[command];
    if (required != null && !permissions.contains(required)) {
      _audit(command, AuditResult.denied, CommandError.denied,
          '未授予权限 ${required.name}', requestId);
      return CommandReceipt.failed(
          CommandError.denied, '未授予权限 ${required.name}');
    }

    // 2. 参数基础校验。
    final argError = _validateArgs(command, args);
    if (argError != null) {
      _audit(command, AuditResult.denied, CommandError.invalidArg, argError,
          requestId);
      return CommandReceipt.failed(CommandError.invalidArg, argError);
    }

    // 3. 执行并落审计。
    try {
      final receipt = await executor(command, args);
      final result = receipt.success
          ? AuditResult.success
          : receipt.errorCode == CommandError.denied
              ? AuditResult.denied
              : AuditResult.failed;
      _audit(
        command,
        result,
        receipt.errorCode,
        receipt.message,
        requestId,
      );
      return receipt;
    } catch (error) {
      _audit(command, AuditResult.failed, CommandError.failed, error.toString(),
          requestId);
      return CommandReceipt.failed(CommandError.failed, error.toString());
    }
  }

  String? _validateArgs(DeviceCommand command, Map<String, dynamic> args) {
    double? asNum(String key) => switch (args[key]) {
          final num v when v.isFinite => v.toDouble(),
          _ => null,
        };

    /// 指针 / 位移类数值：必须为有限数且绝对值不超上限，
    /// 拒绝 NaN / Infinity 以及量级荒谬的位移透传到原生注入。
    bool deltaOk(Object? v) =>
        v is num && v.isFinite && v.abs() <= pointerDeltaLimit;

    String? asString(String key) => switch (args[key]) {
          final String v when v.trim().isNotEmpty => v.trim(),
          _ => null,
        };
    final peripherals = PeripheralRole.values.map((e) => e.name).toSet();

    switch (command) {
      case DeviceCommand.volumeSet:
        final v = asNum('volume');
        if (v == null || v < 0 || v > 100) return '音量需在 0–100 之间';
      case DeviceCommand.displayBrightnessSet:
        final v = asNum('brightness');
        if (v == null || v < 0 || v > 100) return '亮度需在 0–100 之间';
      case DeviceCommand.displaySaturationSet:
        final v = asNum('saturation');
        if (v == null || v < 0 || v > 100) return '饱和度需在 0–100 之间';
      case DeviceCommand.displayPower:
        final on = args['on'];
        if (on is! bool) return '亮熄屏需给出布尔值 on';
      case DeviceCommand.processLaunch:
        if (asString('package') == null && asString('name') == null) {
          return '启动进程缺少包名或应用名';
        }
      case DeviceCommand.processTerminate:
        final pid = asNum('pid');
        final hasTarget = (pid != null && pid > 0 && pid <= maxPid) ||
            asString('package') != null ||
            asString('name') != null;
        if (!hasTarget) return '结束进程缺少有效 pid / 包名 / 应用名';
      case DeviceCommand.flashlightToggle:
        final on = args['on'];
        if (on != null && on is! bool) return '闪光灯开关 on 需为布尔值';
      case DeviceCommand.peripheralStart:
      case DeviceCommand.peripheralStop:
        final peripheral = args['peripheral'];
        if (peripheral is! String || !peripherals.contains(peripheral)) {
          return '外设类型需为 camera / microphone / speaker / radio / extendedScreen';
        }
        final direction = args['direction'];
        if (direction != null) {
          final dirValid = direction is String &&
              PeripheralStreamDirection.values.any((e) => e.name == direction);
          if (!dirValid) return '方向需为 source / sink';
        }
        for (final specKey in const ['spec', 'videoSpec']) {
          final spec = args[specKey];
          if (spec != null && spec is! Map) {
            return '$specKey 需为音频 / 视频规范对象';
          }
        }
      case DeviceCommand.clipboardPush:
        final text = args['text'] ?? args['content'];
        if (text is! String || text.isEmpty) return '剪贴板内容不能为空';
      case DeviceCommand.sendShortcut:
        final chord = args['chord'];
        final key = args['key'];
        if (chord is! Map && (key is! String || key.trim().isEmpty)) {
          return '快捷键缺少组合键定义';
        }
        final modifiers = args['modifiers'];
        if (modifiers != null &&
            (modifiers is! List || modifiers.any((m) => m is! String))) {
          return '快捷键修饰键需为字符串列表';
        }
      case DeviceCommand.runQuickAction:
        final id = args['actionId'];
        final target = args['target'];
        final idOk = id is String && id.trim().isNotEmpty;
        final targetOk = target is String && target.trim().isNotEmpty;
        if (!idOk && !targetOk) {
          return '快捷动作缺少动作标识或目标';
        }
      case DeviceCommand.scheduleAction:
        final delay = asNum('delayMs');
        if (delay == null || delay <= 0 || delay > maxScheduleDelayMs) {
          return '定时动作需给出 0–24 小时内的正延时（毫秒）';
        }
        if (args['action'] == null) return '定时动作缺少要执行的动作';
      case DeviceCommand.displaySwitch:
        final id = args['displayId'];
        final trimmed = id is String ? id.trim() : null;
        if (trimmed == null || trimmed.isEmpty) {
          return '切换显示器缺少显示器标识';
        }
      case DeviceCommand.pointerMove:
        if (!deltaOk(args['dx']) || !deltaOk(args['dy'])) {
          return '指针移动缺少位移 dx / dy';
        }
      case DeviceCommand.pointerTap:
        final button = args['button'];
        if (button is! String ||
            !const {'left', 'right', 'middle'}.contains(button)) {
          return '点击按键需为 left / right / middle';
        }
        final doubleTap = args['doubleTap'];
        if (doubleTap != null && doubleTap is! bool) {
          return '双击标记 doubleTap 需为布尔值';
        }
      case DeviceCommand.pointerScroll:
        if (!deltaOk(args['dx']) || !deltaOk(args['dy'])) {
          return '滚轮滚动缺少 dx / dy 滚动量';
        }
      case DeviceCommand.pointerDrag:
        final button = args['button'];
        final phase = args['phase'];
        if (button is! String ||
            !const {'left', 'right', 'middle'}.contains(button)) {
          return '拖拽按键需为 left / right / middle';
        }
        if (phase is! String ||
            !const {'start', 'move', 'end'}.contains(phase)) {
          return '拖拽阶段需为 start / move / end';
        }
        if (!deltaOk(args['dx']) || !deltaOk(args['dy'])) {
          return '拖拽缺少位移 dx / dy';
        }
      case DeviceCommand.videoQualitySet:
        final quality = args['quality'];
        final maxFps = args['maxFps'];
        if (quality is! int || quality < 1 || quality > 100) {
          return '画质 quality 需为 1–100 的整数';
        }
        if (maxFps is! int || maxFps < 1 || maxFps > 60) {
          return '帧率上限 maxFps 需为 1–60 的整数';
        }
      case DeviceCommand.audioOutputSet:
        if (!args.containsKey('deviceId')) {
          return '缺少 deviceId（空串表示跟随系统默认输出）';
        }
        final deviceId = args['deviceId'];
        // Windows 端点 ID 是字符串，Android 是端点编号整数；空串 = 回系统默认。
        final numeric = deviceId is int;
        if (deviceId is! String && !numeric) {
          return 'deviceId 需为字符串或端点编号';
        }
        if (numeric && deviceId < 0) return 'deviceId 需为非负端点编号';
      case DeviceCommand.keyText:
        final text = args['text'];
        if (text is! String || text.isEmpty) return '输入文本不能为空';
      default:
        // 无参/开关型命令不校验参数；其余未定义规则的命令显式报错，
        // 避免后续新增命令被 default 静默放行。
        if (noParamCommands.contains(command)) return null;
        return '命令参数规则未定义';
    }
    return null;
  }

  void _audit(
    DeviceCommand command,
    AuditResult result,
    String? errorCode,
    String? message,
    String requestId,
  ) {
    onAudit?.call(
      AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: peerDeviceId,
        targetDeviceId: localDeviceId,
        action: command.name,
        permission: commandPermission[command]?.name,
        result: result,
        errorCode: errorCode,
        channel: channelLabel,
        summary: message,
        requestId: requestId,
      ),
    );
  }
}

/// 回执 → 可读提示文案；成功返回 null（不弹提示）。
///
/// 失败 / 超时 / 无响应 / 权限不足 / 不支持 / 参数越界分别给出对应文案，
/// 供双端 UI 统一呈现可见反馈。
String? receiptMessage(CommandReceipt receipt) {
  if (receipt.success) return null;
  switch (receipt.errorCode) {
    case CommandError.timeout:
      return '命令超时：对端无响应或网络延迟过高';
    case CommandError.denied:
      return '权限不足：尚未获得对应控制授权';
    case CommandError.unsupported:
      return '当前平台不支持该操作';
    case CommandError.invalidArg:
      return '参数无效：${receipt.message ?? ''}';
    default:
      return '操作失败：${receipt.message ?? '未知错误'}';
  }
}
