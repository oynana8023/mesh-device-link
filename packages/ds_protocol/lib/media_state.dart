/// 对端正在播放的媒体会话状态。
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

  const MediaState({
    this.playing = false,
    this.title,
    this.artist,
    this.hasNext = false,
    this.hasPrevious = false,
    this.positionMs,
    this.durationMs,
  });

  Map<String, dynamic> toJson() => {
        'playing': playing,
        'title': title,
        'artist': artist,
        'hasNext': hasNext,
        'hasPrevious': hasPrevious,
        'positionMs': positionMs,
        'durationMs': durationMs,
      };

  factory MediaState.fromJson(Map<String, dynamic> json) => MediaState(
        playing: json['playing'] as bool? ?? false,
        title: json['title'] as String?,
        artist: json['artist'] as String?,
        hasNext: json['hasNext'] as bool? ?? false,
        hasPrevious: json['hasPrevious'] as bool? ?? false,
        positionMs: json['positionMs'] as int?,
        durationMs: json['durationMs'] as int?,
      );
}
