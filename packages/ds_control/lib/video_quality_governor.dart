/// 视频画质自适应：把「链路观测」翻译成「采集端实际能执行的参数」。
///
/// 为什么单独一个类：`recommendAdaptive` 只给「建议档位」，而档位（码率 / 宽度）
/// 得靠编码器兑现，MJPEG 这条路根本没有码率目标可设。采集端真正能立刻生效的
/// 只有两个旋钮——**JPEG 质量**和**最小帧间隔（帧率上限）**。本类只在这两个
/// 旋钮上做单步调整，并带滞回，避免画面在好坏之间反复抖。
///
/// 触发条件都用相对值，不看绝对码率——1080p 桌面和 480p 摄像头没有可比的码率线。
class VideoQualityPlan {
  const VideoQualityPlan({required this.jpegQuality, required this.maxFps});

  /// JPEG 质量（0–100）。
  final int jpegQuality;

  /// 上行帧率上限。
  final int maxFps;

  /// 质量降到 / 升到目标时给诊断面板的人话说明。
  String get label => 'JPEG $jpegQuality% · ${maxFps}fps';

  @override
  bool operator ==(Object other) =>
      other is VideoQualityPlan &&
      other.jpegQuality == jpegQuality &&
      other.maxFps == maxFps;

  @override
  int get hashCode => Object.hash(jpegQuality, maxFps);

  @override
  String toString() => 'VideoQualityPlan($jpegQuality%, ${maxFps}fps)';
}

/// 画质调节器：每喂一次链路采样，最多走一步。
class VideoQualityGovernor {
  VideoQualityGovernor({
    int jpegQuality = 60,
    int maxFps = 10,
    this.confirmations = 3,
  })  : _plan = VideoQualityPlan(jpegQuality: jpegQuality, maxFps: maxFps),
        assert(confirmations >= 1);

  /// 下限：再低画面就成了马赛克，不如让用户看到「卡」。
  static const int minQuality = 30;

  /// 上限：MJPEG 92% 已接近无损，再高只是白烧 CPU 和带宽。
  static const int maxQuality = 80;

  /// 帧率下限：低于 6fps 投屏基本没法操作。
  static const int minFps = 6;

  /// 帧率上限。
  static const int maxFpsCeiling = 15;

  /// 降档一次扣多少质量 / 帧率。
  static const int qualityStep = 10;
  static const int fpsStep = 2;

  /// 升档一次加多少质量 / 帧率（升得比降慢，防止追着抖动跑）。
  static const int qualityUpStep = 5;
  static const int fpsUpStep = 1;

  /// 连续多少次「坏」采样才降档；升档要求 [confirmations] × 2 次「好」。
  final int confirmations;

  VideoQualityPlan _plan;
  int _badStreak = 0;
  int _goodStreak = 0;

  /// 当前生效的画质计划。
  VideoQualityPlan get plan => _plan;

  /// 喂一次链路采样。
  ///
  /// 返回需要下发给采集端的新计划；不需要改动时返回 null。
  /// [fps] 是实测帧率，[dropRate] 是缺帧率 0..1（序号缺口估算，含主动丢帧）。
  VideoQualityPlan? observe({
    required double fps,
    required double dropRate,
  }) {
    final plan = _plan;
    // 「坏」：明显掉帧（实测不到目标的 60%）或者持续缺帧。
    final bad = dropRate >= 0.05 || fps < plan.maxFps * 0.6;
    // 「好」：几乎不缺帧、且实测帧率已经贴着上限。
    final good = dropRate <= 0.01 && fps >= plan.maxFps * 0.9;

    if (bad) {
      _goodStreak = 0;
      _badStreak++;
      if (_badStreak < confirmations) return null;
      _badStreak = 0;
      final next = VideoQualityPlan(
        jpegQuality:
            (plan.jpegQuality - qualityStep).clamp(minQuality, maxQuality),
        maxFps: (plan.maxFps - fpsStep).clamp(minFps, maxFpsCeiling),
      );
      if (next == plan) return null; // 已到地板，不再下发
      _plan = next;
      return next;
    }

    if (good) {
      _badStreak = 0;
      _goodStreak++;
      if (_goodStreak < confirmations * 2) return null;
      _goodStreak = 0;
      final next = VideoQualityPlan(
        jpegQuality:
            (plan.jpegQuality + qualityUpStep).clamp(minQuality, maxQuality),
        maxFps: (plan.maxFps + fpsUpStep).clamp(minFps, maxFpsCeiling),
      );
      if (next == plan) return null; // 已到天花板
      _plan = next;
      return next;
    }

    // 中间地带：两边计数都衰减，别把偶发抖动攒成一次降档。
    _badStreak = 0;
    _goodStreak = 0;
    return null;
  }

  /// 回到初始计划（新一段码流开始时调用）。
  void reset({int? jpegQuality, int? maxFps}) {
    _plan = VideoQualityPlan(
      jpegQuality: jpegQuality ?? _plan.jpegQuality,
      maxFps: maxFps ?? _plan.maxFps,
    );
    _badStreak = 0;
    _goodStreak = 0;
  }
}

/// 一次采集启动时的默认画质（与侧车默认值一致：60% / 100ms 一帧）。
const VideoQualityPlan kDefaultVideoQuality =
    VideoQualityPlan(jpegQuality: 60, maxFps: 10);
