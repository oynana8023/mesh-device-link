/// 一台显示器的信息（多屏枚举）。
import 'enum_decode.dart';

class DisplayInfo {
  /// 稳定标识。
  final String id;

  /// 显示名称，如 "显示器 1"。
  final String name;

  /// 物理 / 逻辑分辨率宽（像素）。
  final int widthPx;

  /// 物理 / 逻辑分辨率高（像素）。
  final int heightPx;

  /// 是否为主显示器。
  final bool primary;

  /// 亮度百分比（0–100）；不支持为 null。
  final double? brightnessPercent;

  const DisplayInfo({
    required this.id,
    required this.name,
    this.widthPx = 0,
    this.heightPx = 0,
    this.primary = false,
    this.brightnessPercent,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'widthPx': widthPx,
        'heightPx': heightPx,
        'primary': primary,
        'brightnessPercent': brightnessPercent,
      };

  factory DisplayInfo.fromJson(Map<String, dynamic> json) => DisplayInfo(
        id: asStringOrNull(json['id']) ?? '',
        name: asStringOrNull(json['name']) ?? '',
        widthPx: asNonNegativeInt(json['widthPx'], 0),
        heightPx: asNonNegativeInt(json['heightPx'], 0),
        primary: asBoolOr(json['primary'], false),
        brightnessPercent: asNullablePercent(json['brightnessPercent']),
      );
}
