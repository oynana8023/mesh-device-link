/// 对端可用的一条音频输出端点（音响 / 蓝牙音箱 / HDMI 副屏喇叭）。
///
/// [id] 保留原样类型：Windows 是端点 GUID 字符串（`{0.0.0.00000000}.{...}`），
/// Android 是 `AudioDeviceInfo.id` 整数。原样回传，别在两端之间转来转去。
class AudioOutputEndpoint {
  final Object id;
  final String name;
  final bool isDefault;

  const AudioOutputEndpoint({
    required this.id,
    required this.name,
    this.isDefault = false,
  });

  /// 用于比较 / 去重的稳定键。
  String get key => id.toString();

  /// 展示名：名称缺失时用端点键兜底，不给空白行。
  String get label => name.trim().isEmpty ? key : name.trim();

  @override
  String toString() => 'AudioOutputEndpoint($key, $label)';
}

/// 解析回执里的端点清单；结构非法时返回空表，不抛异常也不编造端点。
List<AudioOutputEndpoint> parseAudioOutputEndpoints(Object? data) {
  if (data is! Map) return const [];
  final raw = data['outputs'];
  if (raw is! List) return const [];
  final out = <AudioOutputEndpoint>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id'];
    if (id == null) continue;
    final name = item['name'];
    out.add(AudioOutputEndpoint(
      id: id,
      name: name is String ? name : '',
      isDefault: item['default'] == true,
    ));
  }
  return out;
}
