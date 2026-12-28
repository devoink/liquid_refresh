import "dart:ui" show Color;

import "package:flutter/foundation.dart" show immutable;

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
  const LiquidRefreshStyle({required this.color, required this.iconColor});

  /// 液态主体与水滴统一使用的纯色。
  final Color color;

  /// 刷新/结果图标颜色。
  final Color iconColor;

  /// 参考图同款海洋蓝。
  static const LiquidRefreshStyle ocean = LiquidRefreshStyle(
    color: Color(0xFF399BFD),
    iconColor: Color(0xFFFFFFFF),
  );

  /// 品牌红。
  static const LiquidRefreshStyle brand = LiquidRefreshStyle(
    color: Color(0xFFE60012),
    iconColor: Color(0xFFFFFFFF),
  );

  /// 红色插画背景上使用的白色液体。
  static const LiquidRefreshStyle onPrimary = LiquidRefreshStyle(
    color: Color(0xFFFFFFFF),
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
    // 水滴直径 = 2 * bulbRadius = 40px，作为默认基准尺寸。
    this.bulbRadius = 20.0,
    this.neckExtraLength = 8.0,
    this.topWidthScale = 0.5,
    this.topOverhang = 20.0,
    this.topOverflowY = 24.0,
    this.restFlankY = 4.0,
    this.settleGap = 8.0,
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

  /// 底部圆形凸起 / 独立水滴的半径（逻辑像素，默认 20 → 直径 40px）。
  /// 细颈宽度、下探行程等水滴区域的几何比例会随该值等比缩放，
  /// 调整它相当于调整水滴整体尺寸；顶部液面宽度仍由 [topWidthScale] 独立控制。
  final double bulbRadius;

  /// 细颈额外拉长距离（逻辑像素，默认 8px）。
  /// 指下拉到触发阈值、水滴即将分离时，细颈使水滴中心比基准形态额外下探的
  /// 像素距离；它只拉长细颈区域，不改变水滴直径与顶部三角宽度。
  final double neckExtraLength;

  /// 顶部液态主体 / 顶部残液的横向宽度比例（相对基准宽度展开后的总宽）。
  /// 1.0 表示横贯屏幕（含 [topOverhang]），默认 0.5 即缩小一半居中。
  final double topWidthScale;

  /// 顶部液态主体超出屏幕左右两侧的宽度，保证顶边与屏幕两侧自然衔接。
  final double topOverhang;

  /// 顶部液态主体向视口上方延伸的缓冲高度，避免顶边出现缝隙。
  final double topOverflowY;

  /// 分离后顶部残液浅弧在中央的深度（逻辑像素，默认 4px）。
  final double restFlankY;

  /// 独立水滴顶部与顶部残液最低点之间的留白（逻辑像素）。
  final double settleGap;

  /// 独立水滴悬浮时的圆心高度（逻辑像素）；为空时自动对齐阈值分离瞬间的水滴位置。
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

  /// 实际水滴半径（直接使用 [bulbRadius]）。
  double get effectiveBulbRadius => bulbRadius;

  /// 限制后的细颈额外拉长距离：不能为负，过大会破坏水滴比例。
  double get effectiveNeckExtraLength => neckExtraLength.clamp(0.0, 120.0);

  /// 实际顶部残液浅弧深度（直接使用 [restFlankY]）。
  double get effectiveRestFlankY => restFlankY;

  /// 独立水滴悬浮圆心高度（显式指定或默认配置下的估算值）。
  double get effectiveSettleCenterY =>
      settleCenterY ?? (restFlankY + settleGap + bulbRadius);

  /// 视觉映射后的触发距离。
  double get effectiveTriggerDistance => triggerThreshold * damping;

  /// 限制后的顶部宽度比例：至少保留可见细颈，最多横贯屏幕。
  double get effectiveTopWidthScale => topWidthScale.clamp(0.1, 1.0);

  LiquidRefreshConfig copyWith({
    double? triggerThreshold,
    double? maxPullDistance,
    double? damping,
    double? bulbRadius,
    double? neckExtraLength,
    double? topWidthScale,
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
      bulbRadius: bulbRadius ?? this.bulbRadius,
      neckExtraLength: neckExtraLength ?? this.neckExtraLength,
      topWidthScale: topWidthScale ?? this.topWidthScale,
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
            other.bulbRadius == bulbRadius &&
            other.neckExtraLength == neckExtraLength &&
            other.topWidthScale == topWidthScale &&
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
    bulbRadius,
    neckExtraLength,
    topWidthScale,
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
