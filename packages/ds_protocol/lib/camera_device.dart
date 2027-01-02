import 'enum_decode.dart';

/// 一颗可用摄像头：原生枚举出来的一条记录。
///
/// 为什么需要它：多摄设备（笔记本自带 + 外接 USB + 手机的广角/长焦）以前只能
/// 按序号盲选，选错了画面就换了一颗镜头，用户根本不知道点的是哪个。
/// 这里把「原生给的稳定标识」和「给人看的名字」分开存：
/// - Windows 用设备 friendly name（同一颗摄像头插拔后名字不变）；
/// - Android 用 CameraManager 的 cameraId（同一颗镜头 id 稳定）。
class CameraDeviceInfo {
  /// 原生标识：Windows 为设备名，Android 为 camera id。
  final String id;

  /// 展示名：Windows 为设备描述，Android 为「后置摄像头（ID 0）」这类描述。
  final String label;

  /// 朝向：`front` / `back` / `external` / 空串（桌面摄像头通常为空）。
  final String facing;

  /// 是否为当前正在使用的那一颗。
  final bool active;

  const CameraDeviceInfo({
    required this.id,
    required this.label,
    this.facing = '',
    this.active = false,
  });

  /// 人脸可读的一行：名字 + 朝向/使用中标记。
  String get displayName {
    final marks = <String>[
      if (facing == 'front') '前置',
      if (facing == 'back') '后置',
      if (facing == 'external') '外接',
      if (active) '使用中',
    ];
    return marks.isEmpty ? label : '$label · ${marks.join(' / ')}';
  }

  CameraDeviceInfo copyWith({String? label, String? facing, bool? active}) =>
      CameraDeviceInfo(
        id: id,
        label: label ?? this.label,
        facing: facing ?? this.facing,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'facing': facing,
        'active': active,
      };

  factory CameraDeviceInfo.fromJson(Map<String, dynamic> json) =>
      CameraDeviceInfo(
        id: asStringOrNull(json['id']) ?? '',
        label: asStringOrNull(json['label']) ?? '',
        facing: asStringOrNull(json['facing']) ?? '',
        active: asBoolOr(json['active'], false),
      );

  /// 解析原生回包：接受 `{devices: [...]}` 或裸列表，脏条目直接丢弃。
  static List<CameraDeviceInfo> parseList(Object? raw) {
    final items = raw is Map ? raw['devices'] : raw;
    if (items is! List) return const [];
    final out = <CameraDeviceInfo>[];
    for (final item in items) {
      if (item is! Map) continue;
      final info = CameraDeviceInfo.fromJson(item.cast<String, dynamic>());
      // id 空的条目无法用于选择，留着只会让用户点了没反应。
      if (info.id.isEmpty) continue;
      out.add(info);
    }
    return out;
  }
}
