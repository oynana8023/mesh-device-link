/// 一台显示器的信息（多屏枚举）。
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
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        widthPx: (json['widthPx'] as num? ?? 0).toInt(),
        heightPx: (json['heightPx'] as num? ?? 0).toInt(),
        primary: json['primary'] as bool? ?? false,
        brightnessPercent: (json['brightnessPercent'] as num?)?.toDouble(),
      );
}
