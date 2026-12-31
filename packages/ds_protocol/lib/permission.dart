import 'command.dart';
import 'enum_decode.dart';

/// 权限位枚举，与 docs/08-security-permission-model.md 一一对应。
///
/// 永久不开放：文件删除 / 移动 / 重命名 / 写入 / 覆盖、远程关机。
enum Permission {
  /// 查看遥测（默认授予）
  viewTelemetry,

  /// 音量控制
  controlVolume,

  /// 显示控制（亮度 / 饱和度 / 亮熄屏）
  controlDisplay,

  /// 进程控制（启动 / 结束）
  controlProcess,

  /// 外接音频外设控制
  controlAudioDevice,

  /// 文件浏览
  fileRead,

  /// 文件复制
  fileCopy,

  /// 休眠
  powerSleep,

  /// 重启
  powerRestart,

  /// 唤醒（WoL 中继）
  powerWake,

  /// 响铃 / 振动找手机
  controlPhoneLocator,

  /// 闪光灯（手电筒）控制
  controlPhoneFlash,

  /// 拍照与图片回传
  controlPhoneCamera,

  /// 外设角色串流（摄像头 / 麦克风 / 喇叭 / 收音机）
  controlPeripheral,

  /// 媒体控制（播放/暂停/切歌/静音）
  controlMedia,

  /// 会话控制（锁屏 / 注销）
  controlSession,

  /// 输入与快捷动作（快捷键 / 自定义动作 / 定时动作）
  controlInput,

  /// 双向剪贴板同步
  clipboardSync,

  /// 多显示器切换
  controlDisplaySwitch,

  /// 读取对端通知 / 提醒（只读）
  readNotification,
}

/// 授权等级：双向互联时，两端各自把对方授予本机的权限归入下列档位。
///
/// - [basic] 基础访问：只查看基本情况（遥测），双方首次互访需各自确认。
/// - [standard] 二级控制：闪光灯、响铃、音量、亮度 / 显示、外接音频、媒体控制等次要控制。
/// - [full] 全部权限：除架构红线（远程关机）外双向打通；电源、会话、输入、进程、
///   外设、摄像头、剪贴板、通知读取等敏感项仅在此档放行。
enum PermissionLevel {
  basic,
  standard,
  full;

  /// 档位中文名称。
  String get label => switch (this) {
        PermissionLevel.basic => '基础访问',
        PermissionLevel.standard => '二级控制',
        PermissionLevel.full => '全部权限',
      };

  /// 档位说明，供授权面板解释放行范围。
  String get description => switch (this) {
        PermissionLevel.basic => '查看设备基本状态，不做任何控制。',
        PermissionLevel.standard => '允许次要控制：闪光灯、响铃、音量、亮度、音频与媒体。',
        PermissionLevel.full => '除远程关机外，双向打通全部控制与读取能力。',
      };
}

/// 基础档权限：仅查看遥测。
const Set<Permission> _basicPermissions = {Permission.viewTelemetry};

/// 二级档在基础档之上额外放行的权限。
const Set<Permission> _standardExtraPermissions = {
  Permission.controlPhoneFlash,
  Permission.controlPhoneLocator,
  Permission.controlVolume,
  Permission.controlDisplay,
  Permission.controlAudioDevice,
  Permission.controlMedia,
};

/// 全部档：除红线（远程关机）外的全部权限位。
///
/// 协议层本就不提供关机命令，因此这里取全量权限位即满足红线约束。
final Set<Permission> _fullPermissions = {...Permission.values};

/// 取某一等级包含的完整权限集合（低档位包含基础档）。
Set<Permission> permissionsForLevel(PermissionLevel level) => switch (level) {
      PermissionLevel.basic => {..._basicPermissions},
      PermissionLevel.standard => {
          ..._basicPermissions,
          ..._standardExtraPermissions,
        },
      PermissionLevel.full => {..._fullPermissions},
    };

/// 单个权限位所属等级。
PermissionLevel levelOfPermission(Permission permission) {
  if (_basicPermissions.contains(permission)) return PermissionLevel.basic;
  if (_standardExtraPermissions.contains(permission)) {
    return PermissionLevel.standard;
  }
  return PermissionLevel.full;
}

/// 由已授权集合反推其最高等级；空集合返回 null。
PermissionLevel? levelOfSet(Set<Permission> permissions) {
  if (permissions.isEmpty) return null;
  final hasFull =
      permissions.any((p) => levelOfPermission(p) == PermissionLevel.full);
  if (hasFull) return PermissionLevel.full;
  final hasStandard =
      permissions.any((p) => levelOfPermission(p) == PermissionLevel.standard);
  if (hasStandard) return PermissionLevel.standard;
  return PermissionLevel.basic;
}

/// 命令 → 所需权限位的映射表。
/// 执行命令前必须在被控端校验对应权限已授予。
const Map<DeviceCommand, Permission> commandPermission = {
  DeviceCommand.volumeSet: Permission.controlVolume,
  DeviceCommand.displayBrightnessSet: Permission.controlDisplay,
  DeviceCommand.displaySaturationSet: Permission.controlDisplay,
  DeviceCommand.displayPower: Permission.controlDisplay,
  DeviceCommand.processLaunch: Permission.controlProcess,
  DeviceCommand.processTerminate: Permission.controlProcess,
  DeviceCommand.systemSleep: Permission.powerSleep,
  DeviceCommand.systemRestart: Permission.powerRestart,
  DeviceCommand.systemWake: Permission.powerWake,
  DeviceCommand.flashlightToggle: Permission.controlPhoneFlash,
  DeviceCommand.ringPhone: Permission.controlPhoneLocator,
  DeviceCommand.capturePhoto: Permission.controlPhoneCamera,
  DeviceCommand.peripheralStart: Permission.controlPeripheral,
  DeviceCommand.peripheralStop: Permission.controlPeripheral,
  DeviceCommand.mediaPlayPause: Permission.controlMedia,
  DeviceCommand.mediaNext: Permission.controlMedia,
  DeviceCommand.mediaPrevious: Permission.controlMedia,
  DeviceCommand.mediaStop: Permission.controlMedia,
  DeviceCommand.mediaMuteToggle: Permission.controlMedia,
  DeviceCommand.systemLock: Permission.controlSession,
  DeviceCommand.systemLogoff: Permission.controlSession,
  DeviceCommand.sendShortcut: Permission.controlInput,
  DeviceCommand.runQuickAction: Permission.controlInput,
  DeviceCommand.scheduleAction: Permission.controlInput,
  DeviceCommand.clipboardPush: Permission.clipboardSync,
  DeviceCommand.displaySwitch: Permission.controlDisplaySwitch,
  DeviceCommand.pointerMove: Permission.controlInput,
  DeviceCommand.pointerTap: Permission.controlInput,
  DeviceCommand.pointerScroll: Permission.controlInput,
  DeviceCommand.pointerDrag: Permission.controlInput,
  DeviceCommand.keyText: Permission.controlInput,
  DeviceCommand.videoQualitySet: Permission.controlPeripheral,
  DeviceCommand.audioOutputList: Permission.controlPeripheral,
  DeviceCommand.audioOutputSet: Permission.controlPeripheral,
};

/// 一组已授予权限的集合，支持增删查与序列化。
///
/// 新配对设备默认只包含 [Permission.viewTelemetry]。
class PermissionSet {
  final Set<Permission> _permissions;

  const PermissionSet._(this._permissions);

  /// 默认：仅查看遥测。
  factory PermissionSet.defaults() =>
      const PermissionSet._({Permission.viewTelemetry});

  factory PermissionSet.from(Iterable<Permission> permissions) =>
      PermissionSet._(Set.of(permissions));

  /// 按授权等级构造权限集合。
  factory PermissionSet.fromLevel(PermissionLevel level) =>
      PermissionSet._(permissionsForLevel(level));

  /// 当前集合对应的最高等级；空集合为 null。
  PermissionLevel? get level => levelOfSet(_permissions);

  Set<Permission> get values => Set.unmodifiable(_permissions);

  bool contains(Permission permission) => _permissions.contains(permission);

  /// 该命令是否在当前权限允许范围内。
  ///
  /// 命令未登记权限映射时默认拒绝（返回 false），不回落基础权限放行，
  /// 避免新增命令漏配映射后被穿透授权。
  bool canRun(DeviceCommand command) {
    final permission = commandPermission[command];
    if (permission == null) return false;
    return contains(permission);
  }

  PermissionSet grant(Permission permission) =>
      PermissionSet._({..._permissions, permission});

  PermissionSet revoke(Permission permission) =>
      PermissionSet._({..._permissions}..remove(permission));

  Map<String, dynamic> toJson() => {
        'permissions': _permissions.map((p) => p.name).toList(),
      };

  factory PermissionSet.fromJson(Map<String, dynamic> json) {
    final list =
        (json['permissions'] is List ? json['permissions'] as List : const [])
            .map((e) => decodeEnumOrNull(Permission.values, e))
            .whereType<Permission>()
            .toSet();
    // 脏数据 / 空集与默认口径对齐：回落仅查看遥测，避免空权限集合穿透到 UI。
    if (list.isEmpty) return PermissionSet.defaults();
    return PermissionSet._(list);
  }

  @override
  bool operator ==(Object other) =>
      other is PermissionSet &&
      _permissions.length == other._permissions.length &&
      _permissions.containsAll(other._permissions);

  @override
  int get hashCode => Object.hashAll(_permissions);
}
