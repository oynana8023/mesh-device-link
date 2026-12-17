import 'package:ds_protocol/ds_protocol.dart';

/// 自适应档位：一组目标编码 / 传输参数。
///
/// 档位只给建议目标值；真实编码器、分辨率切换、缓冲深度生效由侧车
/// 采集 / 回放轨道承接。本类不假设链路已具备对应编码器。
class StreamTier {
  const StreamTier({
    required this.label,
    required this.bitrateKbps,
    required this.maxFps,
    required this.maxWidth,
    required this.bufferDepthMs,
  });

  /// 档位标识：high / medium / low。
  final String label;

  /// 目标码率（kbps）。
  final int bitrateKbps;

  /// 目标最高帧率。
  final int maxFps;

  /// 目标画面最大宽度（像素）。
  final int maxWidth;

  /// 建议接收缓冲深度（毫秒）。
  final int bufferDepthMs;

  /// 高码率 / 高帧率档。
  static const high = StreamTier(
    label: 'high',
    bitrateKbps: 2000,
    maxFps: 30,
    maxWidth: 1280,
    bufferDepthMs: 80,
  );

  /// 均衡档。
  static const medium = StreamTier(
    label: 'medium',
    bitrateKbps: 1000,
    maxFps: 24,
    maxWidth: 960,
    bufferDepthMs: 120,
  );

  /// 低码率 / 低帧率档，弱网兜底。
  static const low = StreamTier(
    label: 'low',
    bitrateKbps: 500,
    maxFps: 15,
    maxWidth: 640,
    bufferDepthMs: 160,
  );

  /// 由档位序号取档；越界就近回落。
  static StreamTier byIndex(int index) {
    switch (index) {
      case 2:
        return high;
      case 1:
        return medium;
      default:
        return low;
    }
  }
}

/// 建议动作：保持当前档 / 降一档 / 升一档。
enum AdaptAction { keep, downgrade, upgrade }

/// 自适应建议结果。
class AdaptiveRecommendation {
  const AdaptiveRecommendation({
    required this.action,
    required this.targetTier,
    required this.reason,
  });

  final AdaptAction action;
  final StreamTier targetTier;

  /// 人可读的判定原因，便于诊断面板呈现。
  final String reason;
}

/// 档位序号映射，便于升降档时上下移动一档。
int _tierIndex(StreamTier tier) {
  switch (tier.label) {
    case 'high':
      return 2;
    case 'medium':
      return 1;
    default:
      return 0;
  }
}

/// 依据链路质量统计给出单步自适应建议。
///
/// 判定阈值与 [StreamQualityStats.grade] 对齐：
/// - poor（丢包 ≥ 5% 或抖动 ≥ 80ms）：降一档；
/// - fair（丢包 ≥ 1% 或抖动 ≥ 40ms）：保持；
/// - good：可升一档。
///
/// 本函数只给单步建议，不做滞回防抖；反复横跳的抑制由上层状态维护。
AdaptiveRecommendation recommendAdaptive(
  StreamQualityStats stats,
  StreamTier current,
) {
  final index = _tierIndex(current);
  final grade = stats.grade;

  if (grade == 'poor') {
    if (index == 0) {
      return AdaptiveRecommendation(
        action: AdaptAction.keep,
        targetTier: StreamTier.low,
        reason: '链路较差但已处最低档，维持低码率',
      );
    }
    final target = StreamTier.byIndex(index - 1);
    return AdaptiveRecommendation(
      action: AdaptAction.downgrade,
      targetTier: target,
      reason: '丢包 ${(stats.packetLoss * 100).toStringAsFixed(1)}% / '
          '抖动 ${stats.jitterMs.toStringAsFixed(0)}ms 超标，降一档',
    );
  }

  if (grade == 'fair') {
    return AdaptiveRecommendation(
      action: AdaptAction.keep,
      targetTier: current,
      reason: '链路一般，维持当前档',
    );
  }

  // good：链路良好，可向上提一档；已处最高档则保持。
  if (index == 2) {
    return AdaptiveRecommendation(
      action: AdaptAction.keep,
      targetTier: StreamTier.high,
      reason: '链路良好且已处最高档',
    );
  }
  final target = StreamTier.byIndex(index + 1);
  return AdaptiveRecommendation(
    action: AdaptAction.upgrade,
    targetTier: target,
    reason: '链路稳定，可提升一档',
  );
}
