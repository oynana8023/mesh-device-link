/// 对端正在播放的媒体会话状态。
import 'enum_decode.dart';

class MediaState {
  /// 是否正在播放。
  final bool playing;

  /// 曲目 / 标题。
  final String? title;

  /// 艺术家 / 作者。
  final String? artist;

  /// 是否可切到下一首。
  final bool hasNext;

  /// 是否可切到上一首。
  final bool hasPrevious;

  /// 当前播放位置（毫秒）；未知为 null。
  final int? positionMs;

  /// 总时长（毫秒）；未知为 null。
  final int? durationMs;

  /// 当前是否已静音。
  final bool muted;

  const MediaState({
    this.playing = false,
    this.title,
    this.artist,
    this.hasNext = false,
    this.hasPrevious = false,
    this.positionMs,
    this.durationMs,
    this.muted = false,
  });

  Map<String, dynamic> toJson() => {
        'playing': playing,
        'title': title,
        'artist': artist,
        'hasNext': hasNext,
        'hasPrevious': hasPrevious,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'muted': muted,
      };

  factory MediaState.fromJson(Map<String, dynamic> json) => MediaState(
        playing: asBoolOr(json['playing'], false),
        title: asStringOrNull(json['title']),
        artist: asStringOrNull(json['artist']),
        hasNext: asBoolOr(json['hasNext'], false),
        hasPrevious: asBoolOr(json['hasPrevious'], false),
        positionMs: (json['positionMs'] is num
            ? (json['positionMs'] as num).toInt()
            : null),
        durationMs: (json['durationMs'] is num
            ? (json['durationMs'] as num).toInt()
            : null),
        muted: asBoolOr(json['muted'], false),
      );
}
