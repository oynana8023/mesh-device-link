import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'l10n/ui_localizations.dart';
import 'app_theme.dart';
import 'ds_toggle.dart';
import 'glass_panel.dart';
import 'preview_touch_layer.dart';

IconData _roleIcon(PeripheralRole role) => switch (role) {
      PeripheralRole.camera => Icons.videocam,
      PeripheralRole.microphone => Icons.mic,
      PeripheralRole.speaker => Icons.volume_up,
      PeripheralRole.radio => Icons.radio,
      PeripheralRole.extendedScreen => Icons.cast,
    };

/// 外设复用角色卡片：展示角色可用性、连接开关或入站待接纳操作。
class PeripheralCard extends StatelessWidget {
  final PeripheralRole role;
  final bool available;
  final bool active;

  /// 入站会话是否等待本地决策（pending）。
  final bool pending;

  /// 会话状态（在线 / 协商中 / 重连中 / 停止 / 出错）；无会话为 null。
  final PeripheralStreamState? state;

  /// 最近一次链路质量采样；无采样为 null。
  final StreamQualityStats? quality;

  /// 当前视频画质档位文案（如 `JPEG 50% · 8fps`）；非视频会话或未调节为 null。
  final String? tuningLabel;

  /// 链路时延文案（如 `链路延迟 ~120ms`）；音频 sink 还没有采样时为 null。
  ///
  /// 这一行是给真机验收用的：延迟多少是「能不能当音响」的第一判据，
  /// 不让用户凭感觉猜。
  final String? latencyLabel;

  /// 沉默提醒文案：链路通但一段时间没收到数据时显示（音频 / 视频通用）。
  final String? silenceLabel;

  /// 断链恢复进度文案（第几次失败、多久后再试）；没有恢复在跑时为 null。
  final String? recoveryLabel;

  /// 点「立即重试」：手动重发一次启动命令；为 null 时不显示按钮。
  final VoidCallback? onRetry;

  /// 当前链路真正在用的编码（如 `H.264` / `IMA-ADPCM 4:1`）；未知或未协商为 null。
  ///
  /// 这一行是「别骗人」的关键：协商回落、编码器失灵回落，都会在这里如实变字。
  final String? codecLabel;

  /// 会话错误信息；无错误为 null。
  final String? errorMessage;

  /// 协商是否回落到基线规格（编码无交集降级）；用于"已降级"提示。
  final bool fallback;

  /// 禁用原因文案；未提供时按角色默认"当前设备不支持"。
  final String? disabledHint;

  /// 可选择的串流方向；为 null 或仅一项时不显示方向分段（角色方向固定）。
  final List<PeripheralStreamDirection>? directionOptions;

  /// 当前选中的方向；配合 [directionOptions] 高亮对应分段。
  final PeripheralStreamDirection? selectedDirection;

  /// 方向切换回调；方向分段被点击时触发。
  final ValueChanged<PeripheralStreamDirection>? onDirectionChanged;

  final ValueChanged<bool>? onToggle;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  /// 视频预览（投屏 / 摄像头画面）；无帧时为 null，不占位不留白框。
  final Widget? preview;

  /// 视频会话已就绪但尚未收到首帧：显示一行占位提示，避免"连上了却一片空白"。
  final bool awaitingFirstFrame;

  /// 预览单击（归一化坐标 0–1）：把「看到的位置」变成远端指针点按。
  final ValueChanged<Offset>? onPreviewTap;

  /// 预览双击（打开 / 双击左键）。
  final ValueChanged<Offset>? onPreviewDoubleTap;

  /// 预览拖拽分段（'start' / 'move' / 'end' + 归一化坐标）。
  final void Function(String phase, Offset unit)? onPreviewDrag;

  /// 预览滚轮，单位「格」，正数向下。
  final ValueChanged<double>? onPreviewScroll;

  /// 预览区宽高比：优先按会话视频规格（如 1920×1080 → 1.777），缺省 16:10。
  /// 不传就沿用历史默认，行为与旧版本一致。
  final double? previewAspect;

  const PeripheralCard({
    super.key,
    required this.role,
    this.available = false,
    this.active = false,
    this.pending = false,
    this.state,
    this.quality,
    this.tuningLabel,
    this.codecLabel,
    this.latencyLabel,
    this.silenceLabel,
    this.recoveryLabel,
    this.onRetry,
    this.errorMessage,
    this.fallback = false,
    this.disabledHint,
    this.directionOptions,
    this.selectedDirection,
    this.onDirectionChanged,
    this.onToggle,
    this.onAccept,
    this.onReject,
    this.preview,
    this.previewAspect,
    this.awaitingFirstFrame = false,
    this.onPreviewTap,
    this.onPreviewDoubleTap,
    this.onPreviewDrag,
    this.onPreviewScroll,
  });

  /// 状态副标题与配色。
  (String, Color?) _status(ThemeData theme, UiStringsDictionary strings) {
    switch (state) {
      case PeripheralStreamState.negotiating:
        return (strings.statusNegotiating, DSTheme.warning);
      case PeripheralStreamState.active:
        return (
          quality == null ? strings.statusOnline : strings.statusHealthy,
          DSTheme.mint
        );
      case PeripheralStreamState.reconnecting:
        return (strings.statusReconnecting, DSTheme.warning);
      case PeripheralStreamState.stopped:
        return (strings.statusStopped, DSTheme.textSecondary);
      case PeripheralStreamState.error:
        return (errorMessage ?? strings.statusError, DSTheme.danger);
      case PeripheralStreamState.idle:
      case null:
        return (
          available
              ? strings.statusAvailable
              : (disabledHint ?? strings.statusUnsupported),
          DSTheme.textSecondary
        );
    }
  }

  /// 质量摘要行：帧率 / 码率 / 抖动 / 丢包，按观感分级着色。
  Widget? _qualityLine(UiStringsDictionary strings) {
    final q = quality;
    if (q == null || q.fps <= 0) return null;
    final mbps = (q.bytesPerSec * 8 / 1000 / 1000).toStringAsFixed(1);
    final jitter = q.jitterMs.toStringAsFixed(0);
    final segments = <String>[
      '${q.fps.toStringAsFixed(0)} fps',
      '$mbps Mbps',
      strings.jitterLabel(jitter),
    ];
    // 丢包仅在 >0.05% 时上屏，避免零值干扰常态观感。
    if (q.packetLoss > 0.0005) {
      segments.add(
          strings.packetLossLabel((q.packetLoss * 100).toStringAsFixed(1)));
    }
    final color = switch (q.grade) {
      'good' => DSTheme.mint,
      'fair' => DSTheme.warning,
      _ => DSTheme.danger,
    };
    return Text(
      segments.join(' · '),
      style: themeLabel(color),
    );
  }

  /// 降级摘要行：协商回落基线规格时提示，warning 色；未降级为 null。
  Widget? _fallbackLine(UiStringsDictionary strings) {
    if (!fallback) return null;
    return Text(
      strings.statusFallback,
      style: themeLabel(DSTheme.warning),
    );
  }

  TextStyle themeLabel(Color color) =>
      TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w500);

  /// 双向方向分段选择：仅 [directionOptions] 含两个方向时显示。
  Widget? _directionLine(UiStringsDictionary strings) {
    final options = directionOptions;
    if (options == null || options.length < 2) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final dir in options)
            _DirectionPill(
              label: strings.peripheralDirectionLabel(dir),
              selected: selectedDirection == dir,
              enabled: available,
              onTap: available ? () => onDirectionChanged?.call(dir) : null,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final accent = available ? DSTheme.mint : DSTheme.textSecondary;
    final (statusText, statusColor) = _status(theme, strings);
    final subtitle = pending ? strings.pendingSubtitle : statusText;
    final subtitleColor = pending ? DSTheme.textSecondary : statusColor;
    final qualityLine = _qualityLine(strings);

    final row = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(_roleIcon(role), color: accent, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(strings.peripheralRoleLabel(role),
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style:
                    theme.textTheme.labelSmall?.copyWith(color: subtitleColor),
              ),
              _directionLine(strings) ?? const SizedBox.shrink(),
              qualityLine != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: qualityLine,
                    )
                  : const SizedBox.shrink(),
              // 编码：写清这一路到底走的什么，回落时字面会跟着变。
              codecLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        codecLabel!,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: DSTheme.textSecondary),
                      ),
                    )
                  : const SizedBox.shrink(),
              // 时延：音频当音响时最关键的一行，有采样才显示。
              latencyLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        latencyLabel!,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: DSTheme.textSecondary),
                      ),
                    )
                  : const SizedBox.shrink(),
              // 沉默提醒：状态绿着却没声音 / 没画面，问题通常在对面采集侧。
              silenceLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        silenceLabel!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: DSTheme.warning,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
              // 断链恢复进度：别让用户对着「重连中」干等，写清第几次、还剩多久。
              recoveryLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            recoveryLabel!,
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: DSTheme.warning),
                          ),
                          if (onRetry != null)
                            TextButton(
                              onPressed: onRetry,
                              style: TextButton.styleFrom(
                                foregroundColor: DSTheme.primary,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 32),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(strings.retryNow),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
              // 画质档位：让用户知道系统正在自动降 / 升，而不是画面莫名变糊。
              tuningLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        tuningLabel!,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: DSTheme.textSecondary),
                      ),
                    )
                  : const SizedBox.shrink(),
              _fallbackLine(strings) != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _fallbackLine(strings),
                    )
                  : const SizedBox.shrink(),
            ],
          ),
        ),
        if (pending)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: onAccept,
                style: TextButton.styleFrom(
                  foregroundColor: DSTheme.mint,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                ),
                child: Text(strings.accept),
              ),
              TextButton(
                onPressed: onReject,
                style: TextButton.styleFrom(
                  foregroundColor: DSTheme.danger,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                ),
                child: Text(strings.decline),
              ),
            ],
          )
        else
          DSToggle(
            value: active && available,
            onChanged: available ? onToggle : null,
          ),
      ],
    );

    return GlassPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          // 预览横跨整张卡片放在最下方：画面比例随帧变化，不挤右侧控件。
          if (preview == null && awaitingFirstFrame)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                // 最小高度而非固定高度：文案换行或多语种变长时不会截断。
                constraints: const BoxConstraints(minHeight: 56),
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.24)),
                ),
                child: Text(
                  strings.awaitingFirstFrame,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: DSTheme.textSecondary),
                ),
              ),
            ),
          if (preview != null && onPreviewTap != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                strings.previewTouchHint,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: DSTheme.textSecondary),
              ),
            ),
          if (preview != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              // 竖屏源（1080×1920）按 9:16 铺会高过卡片：AspectRatio 在受
              // maxHeight 约束时会等比缩窄，既不留黑边也不撑破布局。
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: AspectRatio(
                      aspectRatio: previewAspect ?? 16 / 10,
                      // 触摸回传：预览不只是画面，在它上面点 / 拖 / 滚就是对端
                      // 的指针动作。回调为空时这层自动不挂手势，不影响纯观看。
                      child: PreviewTouchLayer(
                        onTap: onPreviewTap,
                        onDoubleTap: onPreviewDoubleTap,
                        onDrag: onPreviewDrag,
                        onScroll: onPreviewScroll,
                        child: preview!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 方向分段小药丸按钮：选中态 mint 高亮，禁用态灰化且不响应点击。
class _DirectionPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  const _DirectionPill({
    required this.label,
    required this.selected,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? DSTheme.mint : DSTheme.textSecondary;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: enabled
              ? color.withValues(alpha: selected ? 0.18 : 0.08)
              : DSTheme.textSecondary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: enabled ? color : DSTheme.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
