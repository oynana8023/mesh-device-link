import 'enum_decode.dart';

/// 剪贴板内容类型。
enum ClipboardKind { text, image, link, unknown }

/// 一条跨设备剪贴板条目。
///
/// 仅在 [Permission.clipboardSync] 授予后同步；图片以引用标识传递，
/// 实际数据走文件通道，不在信令里内嵌大图。
class ClipboardEntry {
  final int timestamp;
  final String deviceId;
  final ClipboardKind kind;

  /// 文本内容（文本 / 链接类型）。
  final String? text;

  /// 图片引用标识（图片类型）。
  final String? imageRef;

  /// 短预览，便于列表展示。
  final String? preview;

  const ClipboardEntry({
    required this.timestamp,
    required this.deviceId,
    this.kind = ClipboardKind.unknown,
    this.text,
    this.imageRef,
    this.preview,
  });

  ClipboardEntry copyWith({
    int? timestamp,
    String? deviceId,
    ClipboardKind? kind,
    String? text,
    String? imageRef,
    String? preview,
  }) =>
      ClipboardEntry(
        timestamp: timestamp ?? this.timestamp,
        deviceId: deviceId ?? this.deviceId,
        kind: kind ?? this.kind,
        text: text ?? this.text,
        imageRef: imageRef ?? this.imageRef,
        preview: preview ?? this.preview,
      );

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'deviceId': deviceId,
        'kind': kind.name,
        'text': text,
        'imageRef': imageRef,
        'preview': preview,
      };

  factory ClipboardEntry.fromJson(Map<String, dynamic> json) => ClipboardEntry(
        timestamp: asNonNegativeInt(json['timestamp'], 0),
        deviceId: asStringOrNull(json['deviceId']) ?? '',
        kind: decodeEnum(
          ClipboardKind.values,
          asStringOrNull(json['kind']),
          ClipboardKind.unknown,
        ),
        text: asStringOrNull(json['text']),
        imageRef: asStringOrNull(json['imageRef']),
        preview: asStringOrNull(json['preview']),
      );
}
