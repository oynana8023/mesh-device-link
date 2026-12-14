import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 系统控制面板：音量 / 亮度 / 闪光灯 / 响铃 / 媒体停止。
///
/// 回调由应用层接到控制通道；每个控件按对端能力声明独立判定可用性，
/// 对端不支持时置灰，不暴露未落地入口。音量 / 亮度以目标值下发，当前未
/// 同步对端实时值，滑块初始位置仅为占位，不代表对端当前档位。
class SystemControlPanel extends StatefulWidget {
  /// 音量命令是否可下发。
  final bool canVolume;

  /// 亮度命令是否可下发。
  final bool canBrightness;

  /// 闪光灯命令是否可下发。
  final bool canFlashlight;

  /// 响铃寻机命令是否可下发。
  final bool canRing;

  /// 媒体停止命令是否可下发。
  final bool canStop;

  /// 音量（0-100）下发回调；仅在拖动结束时触发。
  final void Function(int volume)? onVolume;

  /// 亮度（0-1）下发回调；仅在拖动结束时触发。
  final void Function(double brightness)? onBrightness;

  /// 闪光灯开关回调；参数为新状态。
  final void Function(bool on)? onFlashlight;

  /// 响铃寻机回调。
  final VoidCallback? onRing;

  /// 媒体停止回调。
  final VoidCallback? onStop;

  const SystemControlPanel({
    super.key,
    this.canVolume = false,
    this.canBrightness = false,
    this.canFlashlight = false,
    this.canRing = false,
    this.canStop = false,
    this.onVolume,
    this.onBrightness,
    this.onFlashlight,
    this.onRing,
    this.onStop,
  });

  @override
  State<SystemControlPanel> createState() => _SystemControlPanelState();
}

class _SystemControlPanelState extends State<SystemControlPanel> {
  /// 音量占位档位（0-100）；未同步对端当前值。
  int _volume = 50;

  /// 亮度占位档位（0-100）；未同步对端当前值。
  int _brightness = 50;

  /// 闪光灯本地开关态。
  bool _flashlightOn = false;

  @override
  Widget build(BuildContext context) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _SliderRow(
            icon: Icons.volume_up,
            label: strings.sysVolume,
            note: strings.sysVolumeNote,
            value: _volume.toDouble(),
            enabled: widget.canVolume,
            onChanged: (v) => setState(() => _volume = v.round()),
            onEnd: (v) => widget.onVolume?.call(v.round()),
          ),
          const SizedBox(height: 10),
          _SliderRow(
            icon: Icons.brightness_medium,
            label: strings.sysBrightness,
            note: strings.sysVolumeNote,
            value: _brightness.toDouble(),
            enabled: widget.canBrightness,
            onChanged: (v) => setState(() => _brightness = v.round()),
            onEnd: (v) => widget.onBrightness?.call(v.round() / 100.0),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _ActionButton(
                icon: Icons.flashlight_on,
                label: strings.sysFlashlight,
                active: _flashlightOn,
                enabled: widget.canFlashlight,
                onTap: widget.canFlashlight && widget.onFlashlight != null
                    ? () {
                        final next = !_flashlightOn;
                        setState(() => _flashlightOn = next);
                        widget.onFlashlight!.call(next);
                      }
                    : null,
              ),
              _ActionButton(
                icon: Icons.ring_volume,
                label: strings.sysRing,
                enabled: widget.canRing,
                onTap: widget.canRing ? widget.onRing : null,
              ),
              _ActionButton(
                icon: Icons.stop_circle_outlined,
                label: strings.mediaStop,
                enabled: widget.canStop,
                onTap: widget.canStop ? widget.onStop : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 音量 / 亮度滑块行：图标 + 标签 + 滑块 + 档位百分比。
class _SliderRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String note;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onEnd;

  const _SliderRow({
    required this.icon,
    required this.label,
    required this.note,
    required this.value,
    required this.enabled,
    required this.onChanged,
    required this.onEnd,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = value.round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: DSTheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: theme.textTheme.titleMedium),
            ),
            Text('$pct%', style: theme.textTheme.labelMedium),
          ],
        ),
        Slider(
          value: value,
          min: 0,
          max: 100,
          divisions: 100,
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onEnd : null,
        ),
        Text(
          note,
          style: theme.textTheme.labelSmall
              ?.copyWith(color: DSTheme.textSecondary),
        ),
      ],
    );
  }
}

/// 动作按钮：闪光灯 / 响铃 / 停止。
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    this.active = false,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = active ? DSTheme.primary : DSTheme.textSecondary;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: GlassPanel(
        onTap: onTap,
        pressedFeedback: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Text(label, style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
