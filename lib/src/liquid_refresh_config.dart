import "package:material_ui/material_ui.dart";

/// 下拉刷新默认触发阈值（逻辑像素）。
const double kLiquidRefreshTrigger = 84.0;

/// 刷新回调的结果，决定完成阶段的水滴表现。
enum LiquidRefreshResult {
  /// 刷新成功。
  success,

  /// 刷新失败（例如网络异常）。
  failure,

  /// 刷新被取消，直接平滑回归，不展示结果图标。
  cancel,
}

/// 液态下拉刷新所处阶段。
enum LiquidRefreshPhase {
  /// 静止或手指拖拽中，由真实下拉距离驱动。
  idle,

  /// 松手后达到阈值：连接处收窄、水滴分离。
  detaching,

  /// 水滴独立悬浮，内部刷新图标持续旋转。
  refreshing,

  /// 刷新成功，短暂停留。
  success,

  /// 刷新失败，短暂停留。
  failure,

  /// 水滴回归顶部主体，主体以弹性动画恢复。
  returning,
}

/// 液态指示器的纯色配色参数。
@immutable
class LiquidRefreshStyle {
  const LiquidRefreshStyle({
    required this.color,
    required this.iconColor,
  });

  /// 液态主体与水滴统一使用的纯色。
  final Color color;

  /// 刷新/结果图标颜色。
  final Color iconColor;

  /// 参考图同款海洋蓝。
  static const LiquidRefreshStyle ocean = LiquidRefreshStyle(
    color: Color(0xFF399BFD),
    iconColor: Colors.white,
  );

  /// 品牌红。
  static const LiquidRefreshStyle brand = LiquidRefreshStyle(
    color: Color(0xFFE60012),
    iconColor: Colors.white,
  );

  /// 红色插画背景上使用的白色液体。
  static const LiquidRefreshStyle onPrimary = LiquidRefreshStyle(
    color: Colors.white,
    iconColor: Color(0xFFE60012),
  );

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LiquidRefreshStyle &&
            other.color == color &&
            other.iconColor == iconColor;
  }

  @override
  int get hashCode => Object.hash(color, iconColor);
}

/// 液态下拉刷新的可配置参数。
@immutable
class LiquidRefreshConfig {
  const LiquidRefreshConfig({
    this.triggerThreshold = kLiquidRefreshTrigger,
    this.maxPullDistance = 170.0,
    this.damping = 0.95,
    // 水滴直径 = 2 * bulbRadius * scale = 40px。
    this.scale = 40.0 / 112.0,
    this.bulbRadius = 56.0,
    this.neckStretch = 2.0,
    this.topOverhang = 20.0,
    this.topOverflowY = 24.0,
    this.restFlankY = 28.0,
    this.settleGap = 54.0,
    this.settleCenterY,
    this.detachDuration = const Duration(milliseconds: 480),
    this.returnDuration = const Duration(milliseconds: 560),
    this.cancelReturnDuration = const Duration(milliseconds: 360),
    this.holdReleaseDuration = const Duration(milliseconds: 280),
    this.refreshIconPeriod = const Duration(milliseconds: 850),
    this.minimumRefreshDuration = const Duration(milliseconds: 420),
    this.successDuration = const Duration(milliseconds: 380),
    this.failureDuration = const Duration(milliseconds: 650),
    this.showResultIcons = true,
    this.enableHaptics = true,
    this.indicatorHeight = 400.0,
    this.style = LiquidRefreshStyle.ocean,
  });

  /// 触发刷新所需的下拉距离（原始越界像素，松手时判断）。
  final double triggerThreshold;

  /// 下拉形变的最大可视距离，防止越界过远。
  final double maxPullDistance;

  /// 阻尼系数：实际视觉拉伸 = 越界距离 × damping，并受 [maxPullDistance] 限制。
  final double damping;

  /// 整体视觉缩放系数，同时作用于水滴、细颈高度与顶部弧形深度。
  /// 窄屏下顶部横向随屏幕宽度变化；平板 / 桌面等更宽窗口下几何按 420 的
  /// 基准宽度收敛并居中，保持与手机一致的细颈比例和水滴分离距离。
  final double scale;

  /// 底部圆形凸起/独立水滴的基准半径（实际尺寸乘以 [scale]）。
  final double bulbRadius;

  /// 下拉阶段细颈 / 吊滴的纵向拉伸倍率，只拉长细颈区域高度，
  /// 不改变水滴直径与顶部三角宽度。默认 2.0，允许下拉时细颈更长。
  final double neckStretch;

  /// 顶部液态主体超出屏幕左右两侧的宽度，保证顶边与屏幕两侧自然衔接。
  final double topOverhang;

  /// 顶部液态主体向视口上方延伸的缓冲高度，避免顶边出现缝隙。
  final double topOverflowY;

  /// 分离后顶部残液浅弧在中央的深度。
  final double restFlankY;

  /// 独立水滴顶部与顶部残液最低点之间的留白。
  final double settleGap;

  /// 独立水滴悬浮时的圆心高度；为空时自动对齐阈值分离瞬间的水滴位置。
  final double? settleCenterY;

  /// 连接处收窄并分离的动画时长。
  final Duration detachDuration;

  /// 刷新完成/失败后水滴回归并与主体融合的动画时长。
  final Duration returnDuration;

  /// 取消刷新时的回归时长。
  final Duration cancelReturnDuration;

  /// 水滴融合收回后，列表释放刷新占位高度并平滑回到顶部的时长。
  final Duration holdReleaseDuration;

  /// 刷新图标旋转一圈的时长。
  final Duration refreshIconPeriod;

  /// 刷新阶段至少展示的时长，避免请求过快时一闪而过。
  final Duration minimumRefreshDuration;

  /// 成功结果图标停留时长。
  final Duration successDuration;

  /// 失败结果图标停留时长。
  final Duration failureDuration;

  /// 是否在成功/失败时展示简洁的结果图标。
  final bool showResultIcons;

  /// 是否在达到阈值时触发轻微震动反馈。
  final bool enableHaptics;

  /// 液态层绘制区域高度。
  final double indicatorHeight;

  /// 纯色配色。
  final LiquidRefreshStyle style;

  /// 缩放后的水滴半径。
  double get effectiveBulbRadius => bulbRadius * scale;

  /// 缩放后的顶部残液浅弧深度。
  double get effectiveRestFlankY => restFlankY * scale;

  /// 缩放后的独立水滴悬浮圆心高度（显式指定或默认配置下的估算值）。
  double get effectiveSettleCenterY =>
      (settleCenterY ?? (restFlankY + settleGap + bulbRadius)) * scale;

  /// 视觉映射后的触发距离。
  double get effectiveTriggerDistance => triggerThreshold * damping;

  LiquidRefreshConfig copyWith({
    double? triggerThreshold,
    double? maxPullDistance,
    double? damping,
    double? scale,
    double? bulbRadius,
    double? neckStretch,
    double? topOverhang,
    double? topOverflowY,
    double? restFlankY,
    double? settleGap,
    double? settleCenterY,
    Duration? detachDuration,
    Duration? returnDuration,
    Duration? cancelReturnDuration,
    Duration? holdReleaseDuration,
    Duration? refreshIconPeriod,
    Duration? minimumRefreshDuration,
    Duration? successDuration,
    Duration? failureDuration,
    bool? showResultIcons,
    bool? enableHaptics,
    double? indicatorHeight,
    LiquidRefreshStyle? style,
  }) {
    return LiquidRefreshConfig(
      triggerThreshold: triggerThreshold ?? this.triggerThreshold,
      maxPullDistance: maxPullDistance ?? this.maxPullDistance,
      damping: damping ?? this.damping,
      scale: scale ?? this.scale,
      bulbRadius: bulbRadius ?? this.bulbRadius,
      neckStretch: neckStretch ?? this.neckStretch,
      topOverhang: topOverhang ?? this.topOverhang,
      topOverflowY: topOverflowY ?? this.topOverflowY,
      restFlankY: restFlankY ?? this.restFlankY,
      settleGap: settleGap ?? this.settleGap,
      settleCenterY: settleCenterY ?? this.settleCenterY,
      detachDuration: detachDuration ?? this.detachDuration,
      returnDuration: returnDuration ?? this.returnDuration,
      cancelReturnDuration: cancelReturnDuration ?? this.cancelReturnDuration,
      holdReleaseDuration: holdReleaseDuration ?? this.holdReleaseDuration,
      refreshIconPeriod: refreshIconPeriod ?? this.refreshIconPeriod,
      minimumRefreshDuration:
          minimumRefreshDuration ?? this.minimumRefreshDuration,
      successDuration: successDuration ?? this.successDuration,
      failureDuration: failureDuration ?? this.failureDuration,
      showResultIcons: showResultIcons ?? this.showResultIcons,
      enableHaptics: enableHaptics ?? this.enableHaptics,
      indicatorHeight: indicatorHeight ?? this.indicatorHeight,
      style: style ?? this.style,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LiquidRefreshConfig &&
            other.triggerThreshold == triggerThreshold &&
            other.maxPullDistance == maxPullDistance &&
            other.damping == damping &&
            other.scale == scale &&
            other.bulbRadius == bulbRadius &&
            other.neckStretch == neckStretch &&
            other.topOverhang == topOverhang &&
            other.topOverflowY == topOverflowY &&
            other.restFlankY == restFlankY &&
            other.settleGap == settleGap &&
            other.settleCenterY == settleCenterY &&
            other.detachDuration == detachDuration &&
            other.returnDuration == returnDuration &&
            other.cancelReturnDuration == cancelReturnDuration &&
            other.holdReleaseDuration == holdReleaseDuration &&
            other.refreshIconPeriod == refreshIconPeriod &&
            other.minimumRefreshDuration == minimumRefreshDuration &&
            other.successDuration == successDuration &&
            other.failureDuration == failureDuration &&
            other.showResultIcons == showResultIcons &&
            other.enableHaptics == enableHaptics &&
            other.indicatorHeight == indicatorHeight &&
            other.style == style;
  }

  @override
  int get hashCode => Object.hashAll([
        triggerThreshold,
        maxPullDistance,
        damping,
        scale,
        bulbRadius,
        neckStretch,
        topOverhang,
        topOverflowY,
        restFlankY,
        settleGap,
        settleCenterY,
        detachDuration,
        returnDuration,
        cancelReturnDuration,
        holdReleaseDuration,
        refreshIconPeriod,
        minimumRefreshDuration,
        successDuration,
        failureDuration,
        showResultIcons,
        enableHaptics,
        indicatorHeight,
        style,
      ]);
}
