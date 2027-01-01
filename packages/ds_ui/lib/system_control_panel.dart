import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 系统控制面板：音量 / 亮度 / 闪光灯 / 响铃 / 媒体停止。
///
/// 回调由应用层接到控制通道；每个控件按对端能力声明独立判定可用性，
/// 对端不支持时置灰，不暴露未落地入口。音量 / 亮度的当前档位由对端遥测
/// 读数传入（[volume] / [brightness]，0-100）；未收到读数时保留占位值，
/// 用户正在拖动期间不被外部刷新打断。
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

  /// 亮屏 / 熄屏命令是否可下发（只有 Windows 对端认；只关显示器）。
  final bool canDisplayPower;

  /// 对端当前音量档位（0-100）；未收到遥测读数为 null。
  final int? volume;

  /// 对端当前亮度档位（0-100）；未收到遥测读数为 null。
  final int? brightness;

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

  /// 亮屏 / 熄屏回调；参数为 true 表示点亮。
  final void Function(bool on)? onDisplayPower;

  const SystemControlPanel({
    super.key,
    this.canVolume = false,
    this.canBrightness = false,
    this.canFlashlight = false,
    this.canRing = false,
    this.canStop = false,
    this.canDisplayPower = false,
    this.volume,
    this.brightness,
    this.onVolume,
    this.onBrightness,
    this.onFlashlight,
    this.onRing,
    this.onStop,
    this.onDisplayPower,
  });

  @override
  State<SystemControlPanel> createState() => _SystemControlPanelState();
}

class _SystemControlPanelState extends State<SystemControlPanel> {
  /// 音量档位（0-100）；收到对端遥测读数前为占位 50。
  late int _volume = widget.volume ?? 50;

  /// 亮度档位（0-100）；收到对端遥测读数前为占位 50。
  late int _brightness = widget.brightness ?? 50;

  /// 闪光灯本地开关态。
  bool _flashlightOn = false;

  /// 熄屏本地开关态（默认「亮着」，避免一进来就以为已经把对端屏关了）。
  bool _screenOff = false;

  /// 音量滑块是否正在被拖动；拖动期间不被外部遥测刷新打断。
  bool _volumeDragging = false;

  /// 亮度滑块是否正在被拖动；拖动期间不被外部遥测刷新打断。
  bool _brightnessDragging = false;

  @override
  void didUpdateWidget(covariant SystemControlPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_volumeDragging && widget.volume != null && widget.volume != _volume) {
      _volume = widget.volume!;
    }
    if (!_brightnessDragging &&
        widget.brightness != null &&
        widget.brightness != _brightness) {
      _brightness = widget.brightness!;
    }
  }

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
            onChanged: (v) {
              _volumeDragging = true;
              setState(() => _volume = v.round());
            },
            onEnd: (v) {
              _volumeDragging = false;
              setState(() => _volume = v.round());
              widget.onVolume?.call(v.round());
            },
          ),
          const SizedBox(height: 10),
          _SliderRow(
            icon: Icons.brightness_medium,
            label: strings.sysBrightness,
            note: strings.sysVolumeNote,
            value: _brightness.toDouble(),
            enabled: widget.canBrightness,
            onChanged: (v) {
              _brightnessDragging = true;
              setState(() => _brightness = v.round());
            },
            onEnd: (v) {
              _brightnessDragging = false;
              setState(() => _brightness = v.round());
              widget.onBrightness?.call(v.round() / 100.0);
            },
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
              // 熄屏 / 亮屏：只有对端声明了 displayPower 才给；点一下切换，
              // 图标与文案跟着变，用户不用猜当前是哪一态。
              _ActionButton(
                icon: _screenOff
                    ? Icons.brightness_2_outlined
                    : Icons.brightness_5,
                label:
                    _screenOff ? strings.sysDisplayOn : strings.sysDisplayOff,
                active: _screenOff,
                enabled: widget.canDisplayPower,
                onTap: widget.canDisplayPower && widget.onDisplayPower != null
                    ? () {
                        final next = !_screenOff;
                        setState(() => _screenOff = next);
                        widget.onDisplayPower!(!next);
                      }
                    : null,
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
