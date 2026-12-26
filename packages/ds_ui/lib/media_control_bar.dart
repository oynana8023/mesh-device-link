import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 毫秒时长格式化为 `m:ss`；null / 非正返回空串，展示层据此跳过。
String formatMediaMs(int? ms) {
  if (ms == null || ms <= 0) return '';
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// 媒体控制条：曲目信息 + 上一首 / 播放暂停 / 下一首 / 静音。
///
/// 回调由应用层接到控制通道；无媒体会话时展示占位。
class MediaControlBar extends StatelessWidget {
  final MediaState? state;
  final VoidCallback? onPrev;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onMute;

  /// 该对端是否有在途命令；为 true 时主按钮显示控制中进度。
  final bool busy;

  const MediaControlBar({
    super.key,
    this.state,
    this.onPrev,
    this.onPlayPause,
    this.onNext,
    this.onMute,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final playing = state?.playing ?? false;
    final elapsed = [
      formatMediaMs(state?.positionMs),
      formatMediaMs(state?.durationMs),
    ].where((s) => s.isNotEmpty).join(' / ');

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state?.title ?? strings.mediaTitleEmpty,
                  style: theme.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  state?.artist ?? strings.mediaArtistEmpty,
                  style: theme.textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (elapsed.isNotEmpty)
                  Text(
                    elapsed,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: Icons.skip_previous,
            tooltip: strings.mediaPrev,
            onTap: onPrev,
            enabled: state?.hasPrevious ?? false,
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: playing ? Icons.pause : Icons.play_arrow,
            tooltip: playing ? strings.mediaPause : strings.mediaPlay,
            primary: true,
            busy: busy,
            onTap: onPlayPause,
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: Icons.skip_next,
            tooltip: strings.mediaNext,
            onTap: onNext,
            enabled: state?.hasNext ?? false,
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: (state?.muted ?? false) ? Icons.volume_off : Icons.volume_up,
            tooltip: (state?.muted ?? false)
                ? strings.mediaUnmute
                : strings.mediaMute,
            onTap: onMute,
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool primary;
  final bool enabled;
  final bool busy;
  final String? tooltip;

  const _RoundButton({
    required this.icon,
    this.onTap,
    this.primary = false,
    this.enabled = true,
    this.busy = false,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final clickable = onTap != null && enabled;
    final bg = primary
        ? DSTheme.primary.withValues(alpha: 0.16)
        : DSTheme.glassOf(context);
    final fg = primary ? DSTheme.primary : DSTheme.textSecondary;

    return Tooltip(
      message: tooltip ?? '',
      child: Opacity(
        opacity: clickable ? 1 : 0.35,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: clickable ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(fg),
                      ),
                    )
                  : Icon(icon, color: fg, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}
