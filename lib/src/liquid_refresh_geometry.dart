import "dart:math" as math;

import "package:flutter/animation.dart" show Cubic, Curves;
import "package:flutter/painting.dart" show Offset, Path, Rect;

import "liquid_refresh_config.dart";

// 顶部残液弧形参考轮廓（与 canvas 参考稿同一套 SVG 路径比例）。
// 以中轴 x=0 为原点，原始 viewBox 宽度 136、中心 x=68。
const double _svgA = 68.0;
const double _svgC1 = 35.788401;
const double _svgC2 = 24.856675;
const double _svgC2y = 2.65552122;
const double _svgD = 15.0;
const double _svgDy = 7.74456522;
const double _svgQ0x = 10.295;
const double _svgQ0y = 10.1738;
const double _svgR0x = 5.1475;
const double _svgBottom = 11.3883463;

/// 拖拽进度到该值后开始拉丝收口，刚好到达阈值时完成分离。
const double _kPinchStartProgress = 0.70;

/// 回归阶段分段（按 returnProgress 0..1 划分）：
/// 0 ~ liftEnd：水滴与文案一起向上抬升到靠近顶部，文案缩小淡出、图标淡出；
/// liftEnd ~ contactEnd：顶部液态黏连介入，水滴缓缓贴近顶部，拉出细颈并相接；
/// contactEnd ~ absorbEnd：水滴向上融进顶部残液并被逐渐吞没；
/// absorbEnd ~ 1：只剩顶部液面继续向上收回视口外。
const double _kReturnLiftEnd = 0.32;

/// 抬升结束时水滴顶部与顶部残液底部之间的间隙（逻辑像素）。
const double _kReturnBridgeGap = 8.0;

/// 水滴半径在抬升结束 / 相接时的缩放比例（相对初始半径）：
/// 上移过程中同步收缩，融合阶段继续收小直至被顶部完全吞没。
const double _kReturnLiftRadiusScale = 0.74;
const double _kReturnContactRadiusScale = 0.60;

/// 水滴与顶部残液相接的进度节点。
const double _kReturnContactEnd = 0.55;

/// 水滴完全融入顶部残液的进度节点。
const double _kReturnAbsorbEnd = 0.82;

/// 抬升曲线：前期柔和加速、临近顶部自然减速，末端保留速度与贴靠衔接。
const Cubic _kReturnLiftCurve = Cubic(0.28, 0.248, 0.45, 0.756);

/// 贴靠拉丝曲线：缓慢靠近顶部，让细颈有足够时间逐步拉长、变粗。
const Cubic _kReturnBridgeCurve = Cubic(0.30, 0.302, 0.50, 0.425);

/// 融合吸收曲线：承接贴靠速度缓慢起步，中段加速吸回，末端柔和贴近顶部。
const Cubic _kReturnAbsorbCurve = Cubic(0.30, 0.081, 0.50, 0.9055);

/// 顶部液面收尾曲线：承接水滴融入后的余速继续向上收走，再柔和减速结束。
const Cubic _kReturnRetractCapCurve = Cubic(0.25, 0.25, 0.50, 1.0);

/// 回归末帧顶部液面底部的目标位置：略微越过视口顶部，确保完全移出裁剪区域。
const double _kReturnExitBottom = -1.0;

/// 回归融合阶段液态黏连的高斯模糊半径（逻辑像素）。
/// 水滴顶部距顶部残液底部小于 [_kReturnGooeyStartGap] 时开始平滑介入，
/// 借助模糊 + 阈值生成细颈与圆滑过渡，使圆滴与顶部残液自然融成一体。
const double _kReturnGooeySigma = 4.6;
const double _kReturnGooeyStartGap = 12.0;

/// 几何基准宽度上限：手机等窄屏按真实宽度等比缩放；平板 / 桌面等更宽的
/// 窗口下几何仍按该宽度计算并居中，避免细颈长度、水滴分离距离随窗口宽度
/// 一起放大，导致宽屏出现拐点与水滴离顶部过远。
const double _kDesignMaxWidth = 420.0;

/// 参考稿 136 viewBox 中的水滴基准半径（参考稿尺寸）。
/// 细颈宽度、纵向行程等内部几何比例都按 `bulbRadius / _kReferenceBulbRadius`
/// 与水滴半径等比缩放，保证只调整 [LiquidRefreshConfig.bulbRadius] 时
/// 整颗水滴（细颈 + 圆球）保持同一形态比例，而不是只放大圆球。
const double _kReferenceBulbRadius = 56.0;

/// 超过阈值后的额外下探衰减系数：收敛松手前水滴继续远离顶部的幅度。
const double _kOverPullDropFactor = 0.5;

/// 刚好到达分离阈值时 shrink 的固定值（1 - 0.18）。
const double _kDetachShrink = 0.82;

/// 分离瞬间「额外拉伸倍率 → 水滴中心下探距离」的系数：
/// 细颈项 (5 + 16)k 与圆心项 10k，合计 31k。
const double _kNeckDetachKFactor = 31.0;

/// 由水滴半径推出的内部几何比例（与参考稿 scale 含义一致）：
/// 默认 bulbRadius=20 时等于 40/112，与参考稿 40px 水滴尺寸一致。
double _geometryBaseScale(LiquidRefreshConfig cfg) {
  return cfg.effectiveBulbRadius / _kReferenceBulbRadius;
}

/// 将配置的细颈额外拉长像素距离换算为相对基准（1.0 = 无额外拉长）的倍率，
/// 使分离瞬间细颈额外下探的距离正好等于 [LiquidRefreshConfig.neckExtraLength]。
double _neckStretchOf(double width, LiquidRefreshConfig cfg) {
  final detachK =
      _geometryWidth(width) *
      0.84 /
      136.0 *
      _geometryBaseScale(cfg) *
      _kDetachShrink;
  final extra = cfg.effectiveNeckExtraLength;
  if (detachK <= 1e-6) return 1.0;
  return 1.0 + extra / (_kNeckDetachKFactor * detachK);
}

/// 参与几何计算的基准宽度（实际绘制宽度仍由调用方决定，用于水平居中）。
double _geometryWidth(double width) {
  return math.min(width, _kDesignMaxWidth);
}

/// 顶部液态主体半宽（由 [LiquidRefreshConfig.topWidthScale] 控制相对展开宽度）。
double _topHalfWidth(double width, LiquidRefreshConfig cfg) {
  final designWidth = _geometryWidth(width);
  return (designWidth / 2.0 + cfg.topOverhang) * cfg.effectiveTopWidthScale;
}

/// 一帧液态轮廓的完整几何描述，由真实下拉距离与阶段动画实时求出。
class LiquidPose {
  const LiquidPose({
    required this.visible,
    required this.connected,
    required this.opacity,
    required this.topHalfWidth,
    required this.overflowY,
    required this.dropCenterY,
    required this.dropRadius,
    required this.iconOpacity,
    required this.topTranslateY,
    required this.residualDepth,
    required this.residualCurveHalfWidth,
    required this.wobbleA2,
    required this.wobbleA3,
    this.halfPoints,
    this.gooeySigma = 0.0,
  });

  /// 是否需要绘制。
  final bool visible;

  /// true 表示顶部主体与底部凸起连成单条连续 Path；false 表示已分离。
  final bool connected;

  /// 整体透明度（起步阶段从无到有）。
  final double opacity;

  /// 顶部液态主体半宽（会略微超出屏幕两侧，由 ClipRect 裁剪）。
  final double topHalfWidth;

  /// 顶部向视口上方延伸的高度。
  final double overflowY;

  /// 相连阶段圆球圆心 / 分离阶段独立水滴圆心。
  final double dropCenterY;

  /// 圆球 / 独立水滴半径。
  final double dropRadius;

  /// 刷新/结果图标透明度。
  final double iconOpacity;

  /// 回归阶段顶部主体向上滑动位移。
  final double topTranslateY;

  /// 分离后顶部残液浅弧在中央的深度。
  final double residualDepth;

  /// 分离后顶部残液弧形肩部的水平半宽（回弹阶段会由窄变宽）。
  final double residualCurveHalfWidth;

  /// 自由水滴的勒让德极坐标形变系数（表面张力回弹振荡）。
  final double wobbleA2;
  final double wobbleA3;

  /// 相连阶段从左侧顶部外沿到中轴底部采样点的半边轮廓。
  final List<Offset>? halfPoints;

  /// 回归融合阶段的液态黏连模糊半径（逻辑像素）；0 表示按普通纯色路径绘制。
  /// 水滴靠近顶部时启用，通过高斯模糊 + 阈值让顶部残液与水滴像真实液体一样
  /// 拉出细颈并平滑融合。
  final double gooeySigma;
}

/// 下拉阶段圆滴内箭头的翻转角度：0 朝下，pi 朝上；接近并到达阈值时平滑翻转。
double liquidPullArrowFlip(double gap, LiquidRefreshConfig config) {
  final raw = math.max(0.0, gap);
  final triggerVisual = math.max(1.0, config.effectiveTriggerDistance);
  final visual = math.min(raw * config.damping, config.maxPullDistance);
  final p = _clamp01(visual / triggerVisual);
  return math.pi * _smooth(0.82, 1.0, p);
}

/// 圆形水滴下方状态文案：
/// 下拉阶段「下拉刷新」→ 达到阈值「松开刷新」→ 刷新中「正在刷新...」
/// → 完成「刷新完成」/ 失败「刷新失败」。
String? liquidStatusLabel({
  required LiquidRefreshPhase phase,
  required double gap,
  LiquidRefreshResult? result,
  required LiquidRefreshConfig config,
}) {
  switch (phase) {
    case LiquidRefreshPhase.idle:
      if (gap <= 0.15) return null;
      return gap >= config.triggerThreshold - 0.001 ? "松开刷新" : "下拉刷新";
    case LiquidRefreshPhase.detaching:
    case LiquidRefreshPhase.refreshing:
      return "正在刷新...";
    case LiquidRefreshPhase.success:
      return "刷新完成";
    case LiquidRefreshPhase.failure:
      return "刷新失败";
    case LiquidRefreshPhase.returning:
      if (result == LiquidRefreshResult.failure) return "刷新失败";
      if (result == LiquidRefreshResult.success) return "刷新完成";
      return "正在刷新...";
  }
}

/// 状态文案与水滴底部的间距。
const double kLiquidLabelGap = 10.0;

/// 状态文案字号与行高。
const double kLiquidLabelFontSize = 13.0;
const double kLiquidLabelLineHeight = 1.2;

/// 文案底部到页面内容之间的留白。
const double _kHoldBottomGap = 4.0;

/// 刷新期间列表顶部需要保留的占位高度：
/// 覆盖顶部余液、独立水滴及其下方文案，避免刷新组件悬浮在页面内容上。
double liquidRefreshHoldHeight({
  required double width,
  required LiquidRefreshConfig config,
}) {
  final pose = _settledPose(width, config);
  final labelBottom =
      pose.dropCenterY +
      pose.dropRadius +
      kLiquidLabelGap +
      kLiquidLabelFontSize * kLiquidLabelLineHeight;
  return labelBottom + _kHoldBottomGap;
}

/// 当前帧液态轮廓（圆滴 / 残液 / 相连轮廓）可见部分的底部位置。
double _poseLiquidBottom(LiquidPose pose) {
  final wobbleScale = 1.0 + pose.wobbleA2.abs() + pose.wobbleA3.abs();
  var bottom = pose.dropCenterY + pose.dropRadius * wobbleScale;
  final capBottom = pose.topTranslateY + pose.residualDepth;
  if (capBottom > bottom) bottom = capBottom;
  final half = pose.halfPoints;
  if (half != null && half.isNotEmpty) {
    final contourBottom = pose.topTranslateY + half.last.dy;
    if (contourBottom > bottom) bottom = contourBottom;
  }
  return bottom;
}

/// 液态元素底部 + 状态文案按透明度加权后的可见底部高度。
double _poseBottomWithLabel({
  required LiquidPose pose,
  required double labelOpacity,
  required double labelScale,
  required double bottomGap,
}) {
  final liquidBottom = _poseLiquidBottom(pose);
  if (labelOpacity <= 0.001) return liquidBottom;
  final labelBottom =
      pose.dropCenterY +
      pose.dropRadius +
      kLiquidLabelGap +
      kLiquidLabelFontSize * kLiquidLabelLineHeight * labelScale +
      bottomGap;
  final weighted = liquidBottom + (labelBottom - liquidBottom) * labelOpacity;
  return weighted > liquidBottom ? weighted : liquidBottom;
}

/// 内容区顶部需要为液态指示器让出的最小距离（逻辑像素）。
///
/// 下拉阶段液体与文案本身会伸出到滚动越界位移之外，仅靠 ScrollView 的
/// 越界位移内容区会被画到水滴 / 文案下面；该值给出内容区顶部应达到的最小
/// 偏移，由组件据此平滑下推内容。
/// 回归阶段则跟随当前帧液态元素的可见底部实时收缩，使内容区随液体一起
/// 收回，而不是等液体完全消失后再单独回弹。
double liquidContentClearance({
  required LiquidRefreshPhase phase,
  required double gap,
  required double startGap,
  required double detachProgress,
  required double returnProgress,
  required double width,
  required LiquidRefreshConfig config,
}) {
  switch (phase) {
    case LiquidRefreshPhase.detaching:
    case LiquidRefreshPhase.refreshing:
    case LiquidRefreshPhase.success:
    case LiquidRefreshPhase.failure:
      return liquidRefreshHoldHeight(width: width, config: config);
    case LiquidRefreshPhase.idle:
    case LiquidRefreshPhase.returning:
      final pose = computeLiquidPose(
        phase: phase,
        gap: gap,
        startGap: startGap,
        detachProgress: detachProgress,
        returnProgress: returnProgress,
        width: width,
        config: config,
      );
      if (!pose.visible || pose.opacity <= 0.005) return 0.0;
      final labelOpacity = liquidStatusLabelOpacity(
        phase: phase,
        gap: gap,
        returnProgress: returnProgress,
        resultProgress: 0.0,
        hasResult: false,
        config: config,
      );
      final labelScale = liquidStatusLabelScale(
        phase: phase,
        gap: gap,
        returnProgress: returnProgress,
        config: config,
      );
      return _poseBottomWithLabel(
        pose: pose,
        labelOpacity: labelOpacity,
        labelScale: labelScale,
        bottomGap: _kHoldBottomGap,
      );
  }
}

/// 圆形水滴下方状态文案的缩放比例。
/// 下拉阶段随拉出进度由小放大（缩放原点在文案顶部中心），
/// 刷新与结果阶段保持原始大小，回归渐隐时同步略微收缩。
double liquidStatusLabelScale({
  required LiquidRefreshPhase phase,
  required double gap,
  required double returnProgress,
  required LiquidRefreshConfig config,
}) {
  switch (phase) {
    case LiquidRefreshPhase.idle:
      final raw = math.max(0.0, gap);
      final triggerVisual = math.max(1.0, config.effectiveTriggerDistance);
      final visual = math.min(raw * config.damping, config.maxPullDistance);
      final p = _clamp01(visual / triggerVisual);
      return 0.55 + 0.45 * _smooth(0.10, 0.55, p);
    case LiquidRefreshPhase.detaching:
    case LiquidRefreshPhase.refreshing:
    case LiquidRefreshPhase.success:
    case LiquidRefreshPhase.failure:
      return 1.0;
    case LiquidRefreshPhase.returning:
      return 1.0 - 0.50 * _smooth(0.0, _kReturnLiftEnd, returnProgress);
  }
}

/// 圆形水滴下方状态文案透明度。
double liquidStatusLabelOpacity({
  required LiquidRefreshPhase phase,
  required double gap,
  required double returnProgress,
  required double resultProgress,
  required bool hasResult,
  required LiquidRefreshConfig config,
}) {
  switch (phase) {
    case LiquidRefreshPhase.idle:
      final raw = math.max(0.0, gap);
      final triggerVisual = math.max(1.0, config.effectiveTriggerDistance);
      final visual = math.min(raw * config.damping, config.maxPullDistance);
      final p = _clamp01(visual / triggerVisual);
      return _smooth(0.15, 0.40, p);
    case LiquidRefreshPhase.detaching:
    case LiquidRefreshPhase.refreshing:
    case LiquidRefreshPhase.success:
    case LiquidRefreshPhase.failure:
      return 1.0;
    case LiquidRefreshPhase.returning:
      return 1.0 - _smooth(0.0, _kReturnLiftEnd, returnProgress);
  }
}

/// 单帧几何缓存：液体主体、文案与图标三个 painter 在同一帧以完全相同的
/// 参数调用 [computeLiquidPose]，命中缓存后只有第一次真正采样轮廓。
class _PoseMemo {
  const _PoseMemo({
    required this.phase,
    required this.gap,
    required this.startGap,
    required this.detachProgress,
    required this.returnProgress,
    required this.width,
    required this.config,
    required this.pose,
  });

  final LiquidRefreshPhase phase;
  final double gap;
  final double startGap;
  final double detachProgress;
  final double returnProgress;
  final double width;
  final LiquidRefreshConfig config;
  final LiquidPose pose;

  bool matches({
    required LiquidRefreshPhase phase,
    required double gap,
    required double startGap,
    required double detachProgress,
    required double returnProgress,
    required double width,
    required LiquidRefreshConfig config,
  }) {
    return this.phase == phase &&
        this.gap == gap &&
        this.startGap == startGap &&
        this.detachProgress == detachProgress &&
        this.returnProgress == returnProgress &&
        this.width == width &&
        (identical(config, this.config) || this.config == config);
  }
}

_PoseMemo? _lastPoseMemo;

/// 根据阶段与进度计算当前帧的液态几何。
LiquidPose computeLiquidPose({
  required LiquidRefreshPhase phase,
  required double gap,
  required double startGap,
  required double detachProgress,
  required double returnProgress,
  required double width,
  required LiquidRefreshConfig config,
}) {
  final cached = _lastPoseMemo;
  if (cached != null &&
      cached.matches(
        phase: phase,
        gap: gap,
        startGap: startGap,
        detachProgress: detachProgress,
        returnProgress: returnProgress,
        width: width,
        config: config,
      )) {
    return cached.pose;
  }

  final LiquidPose pose = switch (phase) {
    LiquidRefreshPhase.idle => _pullPose(gap, width, config),
    LiquidRefreshPhase.detaching => _detachPose(
      startGap,
      detachProgress,
      width,
      config,
    ),
    LiquidRefreshPhase.refreshing ||
    LiquidRefreshPhase.success ||
    LiquidRefreshPhase.failure => _settledPose(width, config),
    LiquidRefreshPhase.returning => _returnPose(width, returnProgress, config),
  };
  _lastPoseMemo = _PoseMemo(
    phase: phase,
    gap: gap,
    startGap: startGap,
    detachProgress: detachProgress,
    returnProgress: returnProgress,
    width: width,
    config: config,
    pose: pose,
  );
  return pose;
}

double _clamp01(double v) => v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _smooth(double a, double b, double x) {
  final t = _clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

Offset _cubic(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final u = 1 - t;
  final uu = u * u;
  final tt = t * t;
  return Offset(
    uu * u * p0.dx + 3 * uu * t * p1.dx + 3 * u * tt * p2.dx + tt * t * p3.dx,
    uu * u * p0.dy + 3 * uu * t * p1.dy + 3 * u * tt * p2.dy + tt * t * p3.dy,
  );
}

/// 手指拖拽 / 拉丝阶段共用的参数集合（移植自 canvas 参考实现）。
class _HangParams {
  const _HangParams({
    required this.k,
    required this.aw,
    required this.squeeze,
    required this.tau,
    required this.shrink,
    required this.radius,
    required this.delta,
    required this.n,
    required this.yn,
    required this.yc,
    required this.pl,
  });

  /// 纵向 / 水滴尺寸的统一画布比例（参考稿 k = W * 0.84 / 136）。
  final double k;

  /// 顶部半宽（横贯屏幕并带少量 overhang）。
  final double aw;

  /// 0..1：0 仅顶部蓄水浅弧，1 水滴完全挤出。
  final double squeeze;

  /// 0..1：拉丝收口进度，1 表示细颈被拉到极细。
  final double tau;

  /// 顶部弧面随拉伸收窄的比例系数。
  final double shrink;

  final double radius;
  final double delta;
  final double n;
  final double yn;
  final double yc;
  final Offset pl;
}

_HangParams _hangingParams({
  required double width,
  required LiquidRefreshConfig cfg,
  required double rawGap,
  double tau = 0.0,
  double? progressOverride,
}) {
  final triggerVisual = math.max(1.0, cfg.effectiveTriggerDistance);
  final visual = math.min(
    math.max(0.0, rawGap) * cfg.damping,
    cfg.maxPullDistance,
  );
  final p = progressOverride != null
      ? _clamp01(progressOverride)
      : _clamp01(visual / triggerVisual);
  final overSpan = math.max(1.0, cfg.maxPullDistance - triggerVisual);
  final overT = progressOverride != null
      ? 0.0
      : _clamp01((visual - triggerVisual) / overSpan);

  // 从无到有：顶部宽度与整体比例在起步阶段平滑长出。
  final grow = progressOverride != null
      ? 1.0
      : Curves.easeOutCubic.transform(_clamp01(rawGap / 48.0));
  final squeeze = _smooth(0.0, 1.0, p);
  final shrink = 1.0 - 0.18 * _smooth(0.25, 0.95, p);
  final topHalf = _topHalfWidth(width, cfg);
  final baseK = _geometryWidth(width) * 0.84 / 136.0 * _geometryBaseScale(cfg);
  final k = baseK * grow * shrink;
  final aw = topHalf * grow;

  // 水滴半径随 squeeze 从 0 长到 bulbRadius。
  final radius = cfg.effectiveBulbRadius * (2.0 + 26.0 * squeeze) / 28.0;
  final delta = 0.58 * _smooth(0.25, 0.80, squeeze);

  final remaining = math.pow(1.0 - tau, 0.7).toDouble();
  final n =
      (15.0 * k * (1.0 - 0.15 * squeeze) * remaining + 0.6 * tau * k) *
      (1.0 - 0.12 * overT);
  // 细颈额外拉长距离换算出的倍率：仅放大颈部与吊滴的纵向行程，
  // 水滴半径、颈部宽度与顶部宽度保持不变。
  final neckStretch = _neckStretchOf(width, cfg);
  final baseYn = _svgDy * k;
  final neckExtra =
      ((5.0 * squeeze + 16.0 * tau) * k + 0.25 * radius * (1.0 - tau)) *
      neckStretch;
  final overPull = overT * _kOverPullDropFactor;
  final yn = baseYn + neckExtra + 6.0 * k * overPull * neckStretch;
  final yc =
      yn + 1.10 * radius + (10.0 * k * tau + 10.0 * k * overPull) * neckStretch;
  final pl = Offset(-radius * math.cos(delta), yc - radius * math.sin(delta));

  return _HangParams(
    k: k,
    aw: aw,
    squeeze: squeeze,
    tau: tau,
    shrink: shrink,
    radius: radius,
    delta: delta,
    n: n,
    yn: yn,
    yc: yc,
    pl: pl,
  );
}

/// 独立水滴悬浮时的圆心高度。
/// 未显式指定 [LiquidRefreshConfig.settleCenterY] 时，
/// 与下拉到达阈值瞬间的分离水滴位置完全对齐，保证分离与回收衔接无跳变。
double _resolveSettleCenterY(double width, LiquidRefreshConfig cfg) {
  if (cfg.settleCenterY != null) {
    return cfg.settleCenterY!;
  }
  return _hangingParams(
    width: width,
    cfg: cfg,
    rawGap: math.max(cfg.triggerThreshold, 48.0),
    tau: 1.0,
  ).yc;
}

/// 断开瞬间顶部余液的深度与弧形半宽（拖拽越阈值时与分离动画首帧完全一致）。
double _breakResidualDepth(_HangParams split, LiquidRefreshConfig cfg) {
  final restDepth = cfg.effectiveRestFlankY;
  if (restDepth < 1e-6) return 0.0;
  final ratio = (_svgDy * split.k / restDepth).clamp(0.25, 1.6).toDouble();
  return restDepth * ratio;
}

double _breakCurveHalfWidth(
  _HangParams split,
  double width,
  LiquidRefreshConfig cfg,
) {
  return _topHalfWidth(width, cfg) * 0.92 * split.shrink;
}

/// 手指拖拽阶段：完全由真实下拉距离驱动。
/// 拖拽后半段同步拉丝收口，刚好到达可刷新阈值时水滴已完成分离。
LiquidPose _pullPose(double gap, double width, LiquidRefreshConfig cfg) {
  final raw = math.max(0.0, gap);
  final triggerVisual = math.max(1.0, cfg.effectiveTriggerDistance);
  final visual = math.min(raw * cfg.damping, cfg.maxPullDistance);
  final p = _clamp01(visual / triggerVisual);
  final tau = _clamp01(
    (p - _kPinchStartProgress) / (1.0 - _kPinchStartProgress),
  );
  final params = _hangingParams(width: width, cfg: cfg, rawGap: raw, tau: tau);

  // 到达阈值即分离：展示顶部余液 + 独立水滴，与松手后的分离动画首帧一致。
  if (raw >= cfg.triggerThreshold - 0.001) {
    final fullHalf = _topHalfWidth(width, cfg);
    final visible = params.aw > 0.25 && params.k > 0.05;
    return LiquidPose(
      visible: visible,
      connected: false,
      opacity: 1.0,
      topHalfWidth: fullHalf,
      overflowY: cfg.topOverflowY,
      dropCenterY: params.yc,
      dropRadius: params.radius,
      iconOpacity: 1.0,
      topTranslateY: 0,
      residualDepth: _breakResidualDepth(params, cfg),
      residualCurveHalfWidth: _breakCurveHalfWidth(params, width, cfg),
      wobbleA2: 0,
      wobbleA3: 0,
    );
  }

  final halfPoints = _traceHangingHalf(params);
  final visible =
      raw > 0.15 &&
      params.aw > 0.25 &&
      params.k > 0.05 &&
      halfPoints.length > 4;

  // 下拉过程中，圆球成形后即在圆形水滴内显示旋转加载图标。
  final iconOpacity = _smooth(0.42, 0.68, p);

  return LiquidPose(
    visible: visible,
    connected: true,
    opacity: _clamp01(raw / 10.0),
    topHalfWidth: params.aw,
    overflowY: cfg.topOverflowY,
    dropCenterY: params.yc,
    dropRadius: params.radius,
    iconOpacity: iconOpacity,
    topTranslateY: 0,
    residualDepth: 0,
    residualCurveHalfWidth: 0,
    wobbleA2: 0,
    wobbleA3: 0,
    halfPoints: halfPoints,
  );
}

/// 松手触发刷新后的分离收尾：顶部余液弹性回弹、水滴表面张力振荡落位。
/// 细颈收口在拖拽阶段已经完成，这里首帧紧接阈值处的分离形态。
LiquidPose _detachPose(
  double startGap,
  double progress,
  double width,
  LiquidRefreshConfig cfg,
) {
  final qRaw = progress.clamp(0.0, 1.0);
  final rawStart = math.max(startGap, cfg.triggerThreshold);
  final split = _hangingParams(
    width: width,
    cfg: cfg,
    rawGap: rawStart,
    tau: 1.0,
  );
  final settleY = _resolveSettleCenterY(width, cfg);

  // 顶部余液：从断开瞬间较窄较浅的形态弹性铺开成浅弧。
  final rebound =
      math.exp(-9.0 * 0.6 * qRaw) * (1.0 - _smooth(0.70, 1.0, qRaw));
  final restDepth = cfg.effectiveRestFlankY;
  final startDepth = _breakResidualDepth(split, cfg);
  final startRatio = restDepth < 1e-6
      ? 1.0
      : (startDepth / restDepth).toDouble();
  final osc = 0.75 + 0.25 * math.cos(10.0 * 0.6 * qRaw);
  final residualDepth = restDepth * (1.0 + (startRatio - 1.0) * rebound * osc);
  final fullHalf = _topHalfWidth(width, cfg);
  final startCurveScale = 0.92 * split.shrink;
  final residualCurveHalf =
      fullHalf * (1.0 - (1.0 - startCurveScale) * rebound);

  // 自由水滴：勒让德极坐标形变模拟表面张力回弹振荡（首帧无形变，避免跳变）。
  final wobbleEnv = _smooth(0.0, 0.12, qRaw);
  final damp = 1.0 - _smooth(0.45, 1.0, qRaw);
  final a2 =
      0.10 *
      wobbleEnv *
      math.exp(-3.0 * qRaw) *
      math.cos(2 * math.pi * 1.15 * qRaw) *
      damp;
  final a3 =
      -0.12 *
      wobbleEnv *
      math.exp(-6.0 * qRaw) *
      math.cos(2 * math.pi * 1.85 * qRaw) *
      damp;
  final norm = math.sqrt(1.0 + (a2 * a2 + a3 * a3) * 0.5);
  final dropR = (split.radius / norm).clamp(0.0, double.infinity);
  final dropY = _lerp(split.yc, settleY, Curves.easeOutCubic.transform(qRaw));
  // 拖拽阶段圆滴内已显示加载图标，分离瞬间保持可见不闪烁。
  const iconOpacity = 1.0;

  return LiquidPose(
    visible: true,
    connected: false,
    opacity: 1.0,
    topHalfWidth: fullHalf,
    overflowY: cfg.topOverflowY,
    dropCenterY: dropY,
    dropRadius: dropR,
    iconOpacity: iconOpacity,
    topTranslateY: 0,
    residualDepth: residualDepth,
    residualCurveHalfWidth: residualCurveHalf,
    wobbleA2: a2,
    wobbleA3: a3,
  );
}

/// 刷新中 / 结果停留：顶部余液保持静止浅弧，水滴独立悬浮。
LiquidPose _settledPose(double width, LiquidRefreshConfig cfg) {
  return LiquidPose(
    visible: true,
    connected: false,
    opacity: 1.0,
    topHalfWidth: _topHalfWidth(width, cfg),
    overflowY: cfg.topOverflowY,
    dropCenterY: _resolveSettleCenterY(width, cfg),
    dropRadius: cfg.effectiveBulbRadius,
    iconOpacity: 1.0,
    topTranslateY: 0,
    residualDepth: cfg.effectiveRestFlankY,
    residualCurveHalfWidth: _topHalfWidth(width, cfg),
    wobbleA2: 0,
    wobbleA3: 0,
  );
}

/// 刷新完成后的回归动画：
/// 1. 水滴与下方文案一起向上抬升到靠近页面顶部的位置，同时水滴与文案一起
///    缩小（文案淡出、图标淡出）；
/// 2. 水滴贴近顶部残液后，绘制层通过 [LiquidPose.gooeySigma] 启用液态黏连，
///    顶部残液向下拉出细颈与水滴融合，圆滴边收缩边被顶部逐渐吞没；
/// 3. 顶部液面继续向上收回视口外，内容区随液态底部一起回到顶部。
/// 全程由同一套「顶部残液 + 圆滴」几何连续变化，没有轮廓形态突变。
LiquidPose _returnPose(double width, double progress, LiquidRefreshConfig cfg) {
  final r = progress.clamp(0.0, 1.0);
  final settleY = _resolveSettleCenterY(width, cfg);
  final baseRadius = cfg.effectiveBulbRadius;
  final restDepth = cfg.effectiveRestFlankY;
  final fullHalf = _topHalfWidth(width, cfg);
  final settleTop = settleY - baseRadius;

  // 图标在开始抬升的初期先柔和淡出。
  final iconOpacity = 1.0 - _smooth(0.0, _kReturnLiftEnd * 0.85, r);

  double radius;
  final double translateY;
  final double dropCenterY;
  if (r < _kReturnAbsorbEnd) {
    if (r < _kReturnLiftEnd) {
      // 抬升：水滴与文案一起上移，同时半径同步收缩。
      final q = (r / _kReturnLiftEnd).clamp(0.0, 1.0);
      final t = _kReturnLiftCurve.transform(q);
      radius = _lerp(
        baseRadius,
        baseRadius * _kReturnLiftRadiusScale,
        t,
      );
      final top = _lerp(settleTop, restDepth + _kReturnBridgeGap, t);
      translateY = 0.0;
      dropCenterY = top + radius;
    } else if (r < _kReturnContactEnd) {
      // 贴靠：水滴继续收缩并缓慢贴近顶部，顶部拉出细颈与水滴相接。
      final q =
          ((r - _kReturnLiftEnd) / (_kReturnContactEnd - _kReturnLiftEnd))
              .clamp(0.0, 1.0);
      final t = _kReturnBridgeCurve.transform(q);
      radius = _lerp(
        baseRadius * _kReturnLiftRadiusScale,
        baseRadius * _kReturnContactRadiusScale,
        t,
      );
      final top = _lerp(
        restDepth + _kReturnBridgeGap,
        restDepth,
        t,
      );
      translateY = 0.0;
      dropCenterY = top + radius;
    } else {
      // 融合吸收：水滴继续缩小、圆心向上收进顶部，直至完全被吞没。
      final q =
          ((r - _kReturnContactEnd) / (_kReturnAbsorbEnd - _kReturnContactEnd))
              .clamp(0.0, 1.0);
      final contactRadius = baseRadius * _kReturnContactRadiusScale;
      final offset =
          contactRadius * (1.0 - _kReturnAbsorbCurve.transform(q));
      radius = contactRadius * (1.0 - _smooth(0.0, 1.0, q));
      translateY = 0.0;
      dropCenterY = restDepth + offset;
    }
  } else {
    // 水滴已完全融入顶部，只剩顶部残液继续向上收回视口外。
    radius = 0.0;
    final q =
        ((r - _kReturnAbsorbEnd) / (1.0 - _kReturnAbsorbEnd)).clamp(0.0, 1.0);
    translateY = _lerp(
      0.0,
      _kReturnExitBottom - restDepth,
      _kReturnRetractCapCurve.transform(q),
    );
    // 已隐藏的圆滴跟随顶部一起上移，避免收尾时重新露出来。
    dropCenterY = restDepth - radius + translateY;
  }

  // 水滴顶部接近顶部残液底部时平滑启用液态黏连，拉开细颈并让融合边界圆润。
  final gap = dropCenterY - radius - (restDepth + translateY);
  final gooeySigma =
      _kReturnGooeySigma *
      _smooth(
        0.0,
        1.0,
        _clamp01((_kReturnGooeyStartGap - gap) / _kReturnGooeyStartGap),
      );

  return LiquidPose(
    visible: true,
    connected: false,
    opacity: 1.0,
    topHalfWidth: fullHalf,
    overflowY: cfg.topOverflowY,
    dropCenterY: dropCenterY,
    dropRadius: radius,
    iconOpacity: iconOpacity,
    topTranslateY: translateY,
    residualDepth: restDepth,
    residualCurveHalfWidth: fullHalf,
    wobbleA2: 0,
    wobbleA3: 0,
    gooeySigma: gooeySigma,
  );
}

/// 相连阶段的半边轮廓：移植 canvas 参考实现
/// `traceHanging`（顶部浅弧 ↔ 经角度积分的光滑手臂 ↔ 细颈 ↔ 圆润水滴）。
List<Offset> _traceHangingHalf(_HangParams pr) {
  final k = pr.k;
  if (k <= 1e-5 || pr.aw <= 1e-4) return const <Offset>[];
  final kx = pr.aw / _svgA;
  final a = Offset(-pr.aw, 0);
  final c1 = Offset(-_svgC1 * kx, 0);
  final c2 = Offset(-_svgC2 * kx, _svgC2y * k);
  final d = Offset(-_svgD * kx, _svgDy * k);
  final q0 = Offset(-_svgQ0x * kx, _svgQ0y * k);
  final r0 = Offset(-_svgR0x * kx, _svgBottom * k);
  final m = Offset(0, _svgBottom * k);

  final svg = <Offset>[];
  for (var i = 0; i <= 32; i++) {
    svg.add(_cubic(a, c1, c2, d, i / 32));
  }
  for (var i = 1; i <= 40; i++) {
    svg.add(_cubic(d, q0, r0, m, i / 40));
  }

  final blend = _smooth(0.0, 0.10, pr.squeeze);
  if (blend < 0.001) return svg;

  // 手臂先按参考稿比例生成，再仅沿水平方向向外拉伸到屏幕两侧：
  // 纵向轮廓与曲率分布完全保留参考稿的有机形态，同时顶部横贯屏幕。
  final armCanvas = _buildArm(Offset(-_svgA * k, 0), pr.n, pr.yn, pr.k);
  final canvasSpan = _svgA * k - pr.n;
  final fullSpan = pr.aw - pr.n;
  final stretchX = canvasSpan > 1e-4 ? fullSpan / canvasSpan : 1.0;
  final arm = <Offset>[
    for (final pt in armCanvas)
      Offset(-pr.n + (pt.dx + pr.n) * stretchX, pt.dy),
  ];
  final drop = <Offset>[...arm];
  final dy = pr.pl.dy - pr.yn;
  final l3 = 0.45 * dy;
  final l4 = 0.45 * dy;
  final nPoint = Offset(-pr.n, pr.yn);
  final c3 = Offset(-pr.n, pr.yn + l3);
  final c4 = Offset(
    pr.pl.dx + l4 * math.sin(pr.delta),
    pr.pl.dy - l4 * math.cos(pr.delta),
  );
  for (var i = 1; i <= 20; i++) {
    drop.add(_cubic(nPoint, c3, c4, pr.pl, i / 20));
  }
  for (var i = 1; i <= 48; i++) {
    final th = math.pi + pr.delta - (i / 48) * (math.pi / 2 + pr.delta);
    drop.add(
      Offset(pr.radius * math.cos(th), pr.yc + pr.radius * math.sin(th)),
    );
  }

  final sigma = 0.12 * (1.0 - _smooth(0.30, 0.75, pr.squeeze));
  final smoothed = sigma > 0.001
      ? _smoothAngleProfile(
          _resample(drop, 120),
          sigma,
          pr.aw,
          pr.yc + pr.radius,
        )
      : drop;

  final aPts = _resample(svg, 120);
  final bPts = _resample(smoothed, 120);
  final e = 1.6 * (1.0 - _smooth(0.0, 0.75, pr.squeeze));
  // 完全融合后无需逐点混合，直接返回水滴轮廓。
  if (blend >= 0.999 && e < 0.001) {
    return bPts;
  }

  final out = <Offset>[];
  for (var i = 0; i < aPts.length; i++) {
    final u = i / (aPts.length - 1);
    final base = u * u * (3 - 2 * u);
    final mix = blend * (base > 0 ? math.pow(base, e).toDouble() : 0.0);
    out.add(
      Offset(
        _lerp(aPts[i].dx, bPts[i].dx, mix),
        _lerp(aPts[i].dy, bPts[i].dy, mix),
      ),
    );
  }
  return out;
}

/// 曲率连续的上臂：起点水平相切于顶部边界，终点竖直相切于细颈最窄点。
List<Offset> _buildArm(Offset a, double n, double yn, double k) {
  final spanX = -n - a.dx;
  final spanY = yn;
  if (spanX < 1 || spanY < 1) {
    return [a, Offset(a.dx, 0), Offset(-n, yn * 0.5), Offset(-n, yn)];
  }
  const th = math.pi / 2;
  double theta(double u, double s0, double s1) {
    return th * (3 * u * u - 2 * u * u * u) +
        s0 * u * (1 - u) * (1 - u) +
        s1 * u * u * (u - 1);
  }

  const steps = 120;
  const h = 1.0 / steps;
  final s0 =
      (0.0017 / math.max(0.0001, k) * math.sqrt(spanX * spanX + spanY * spanY))
          .clamp(0.0, 0.8);
  final target = spanY / spanX;

  double ratioOf(double s1) {
    var ix = 0.0;
    var iy = 0.0;
    for (var i = 0; i < steps; i++) {
      final u = (i + 0.5) * h;
      final angle = theta(u, s0, s1);
      ix += math.cos(angle) * h;
      iy += math.sin(angle) * h;
    }
    return ix.abs() < 1e-9 ? double.infinity : iy / ix;
  }

  var lo = -6.0;
  var hi = 20.0;
  for (var it = 0; it < 28; it++) {
    final mid = (lo + hi) / 2;
    if (ratioOf(mid) > target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final s1 = math.max(0.0, (lo + hi) / 2);

  var iy = 0.0;
  for (var i = 0; i < steps; i++) {
    final u = (i + 0.5) * h;
    final angle = theta(u, s0, s1);
    iy += math.sin(angle) * h;
  }
  final length = spanY / (iy.abs() < 1e-9 ? 1e-9 : iy);

  final pts = <Offset>[a];
  var x = a.dx;
  var y = 0.0;
  for (var i = 0; i < steps; i++) {
    final u = (i + 0.5) * h;
    final angle = theta(u, s0, s1);
    x += length * math.cos(angle) * h;
    y += length * math.sin(angle) * h;
    pts.add(Offset(x, y));
  }
  final fx = (-n - x) / (pts.length - 1);
  final fy = (yn - y) / (pts.length - 1);
  for (var i = 0; i < pts.length; i++) {
    pts[i] = Offset(pts[i].dx + fx * i, pts[i].dy + fy * i);
  }
  return pts;
}

List<Offset> _resample(List<Offset> pts, int n) {
  if (pts.isEmpty) return const <Offset>[];
  if (pts.length == 1) return List<Offset>.filled(n, pts.first);
  final cum = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    cum.add(cum[i - 1] + (pts[i] - pts[i - 1]).distance);
  }
  final total = cum.last <= 0 ? 1.0 : cum.last;
  final out = <Offset>[];
  var j = 0;
  for (var i = 0; i < n; i++) {
    final target = total * i / (n - 1);
    while (j < cum.length - 2 && cum[j + 1] < target) {
      j++;
    }
    final seg = cum[j + 1] - cum[j];
    final f = seg <= 0 ? 0.0 : (target - cum[j]) / seg;
    out.add(Offset.lerp(pts[j], pts[j + 1], f) ?? pts[j]);
  }
  return out;
}

/// 对切线角沿弧长做高斯平滑（奇对称延拓保证两端水平且底部圆润），
/// 再积分回轮廓并精确命中两端点，使曲率均匀分布避免急转。
List<Offset> _smoothAngleProfile(
  List<Offset> pts,
  double sigma,
  double spanX,
  double spanY,
) {
  final n = pts.length;
  if (n < 2) return pts;
  final ang = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final a = pts[math.max(0, i - 1)];
    final b = pts[math.min(n - 1, i + 1)];
    ang[i] = math.atan2(b.dy - a.dy, b.dx - a.dx);
  }
  if (sigma > 0.001) {
    final rad = (3 * sigma * (n - 1)).ceil();
    final ker = <double>[];
    var sum = 0.0;
    for (var k = -rad; k <= rad; k++) {
      final w = math.exp(-0.5 * math.pow(k / (sigma * (n - 1)), 2));
      ker.add(w);
      sum += w;
    }
    final sm = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      var acc = 0.0;
      for (var j = 0; j < ker.length; j++) {
        final idx = i + j - rad;
        final double v;
        if (idx < 0) {
          v = -ang[-idx];
        } else if (idx >= n) {
          v = -ang[2 * (n - 1) - idx];
        } else {
          v = ang[idx];
        }
        acc += ker[j] * v;
      }
      sm[i] = acc / sum;
    }
    for (var i = 0; i < n; i++) {
      ang[i] = sm[i];
    }
  }
  final target = spanY / spanX;
  double ratioOf(double c) {
    var ix = 0.0;
    var iy = 0.0;
    for (var i = 0; i < n - 1; i++) {
      ix += math.cos(ang[i] * c);
      iy += math.sin(ang[i] * c);
    }
    return iy / ix;
  }

  var lo = 0.2;
  var hi = 3.0;
  for (var it = 0; it < 30; it++) {
    final mid = (lo + hi) / 2;
    if (ratioOf(mid) < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final c = (lo + hi) / 2;
  var ix = 0.0;
  for (var i = 0; i < n - 1; i++) {
    ix += math.cos(ang[i] * c);
  }
  final length = spanX / ix;
  final out = <Offset>[pts[0]];
  var x = pts[0].dx;
  var y = pts[0].dy;
  for (var i = 0; i < n - 1; i++) {
    final theta = ang[i] * c;
    x += length * math.cos(theta);
    y += length * math.sin(theta);
    out.add(Offset(x, y));
  }
  return out;
}

/// 相连阶段轮廓顶部的超薄液膜厚度阈值（逻辑像素）。
/// 轮廓在顶部接近水平相切，直接按 `topHalfWidth` 展开会在两侧形成只有
/// 1~2px 厚的细线；裁掉这部分薄膜后，让可见顶边落在已有实际厚度的曲线上。
const double _kTopFilmTrimDepth = 1.6;

/// 相连阶段的单一连续轮廓（真实水滴融合形态）。
Path buildConnectedLiquidPath({
  required double width,
  required LiquidPose pose,
}) {
  final half = pose.halfPoints;
  if (half == null || half.length < 4) return Path();
  final overflowY = pose.overflowY;
  final bottomDepth = half.last.dy;
  final trimDepth = math.min(
    _kTopFilmTrimDepth,
    math.max(0.0, bottomDepth * 0.35),
  );
  // 找到轮廓下降出顶部薄膜后的第一个点，作为可见顶边的肩部。
  var shoulder = 0;
  while (shoulder < half.length - 2 && half[shoulder].dy < trimDepth) {
    shoulder++;
  }
  final topHalf = -half[shoulder].dx;
  final shoulderY = half[shoulder].dy;
  final path = Path()
    ..moveTo(-topHalf, -overflowY)
    ..lineTo(topHalf, -overflowY)
    ..lineTo(topHalf, 0)
    ..lineTo(topHalf, shoulderY);
  // 右侧半边：镜像半边轮廓并正向走到底部中心。
  for (var i = shoulder + 1; i < half.length; i++) {
    path.lineTo(-half[i].dx, half[i].dy);
  }
  // 左侧半边：由底部中心镜像回到顶部左侧。
  for (var i = half.length - 2; i >= shoulder; i--) {
    path.lineTo(half[i].dx, half[i].dy);
  }
  path
    ..lineTo(-topHalf, 0)
    ..close();
  return path.shift(Offset(width / 2.0, pose.topTranslateY));
}

/// 在三次贝塞尔参数 [t] 处切分，返回后半段曲线的四个控制点。
List<Offset> _splitCubicTail(
  Offset p0,
  Offset p1,
  Offset p2,
  Offset p3,
  double t,
) {
  final a = Offset.lerp(p0, p1, t)!;
  final b = Offset.lerp(p1, p2, t)!;
  final c = Offset.lerp(p2, p3, t)!;
  final d = Offset.lerp(a, b, t)!;
  final e = Offset.lerp(b, c, t)!;
  final f = Offset.lerp(d, e, t)!;
  return [f, e, c, p3];
}

/// 分离后的顶部余液：居中的浅弧，随回弹由窄变宽；顶部薄膜肩部会被裁掉，
/// 只保留有实体厚度的弧体，避免两端出现细线。
Path buildResidualCapPath({required double width, required LiquidPose pose}) {
  final depth = pose.residualDepth;
  final curveHalf = pose.residualCurveHalfWidth;
  if (depth <= 0.05 || curveHalf <= 0.25) return Path();
  final overflowY = pose.overflowY;
  final kx = curveHalf / _svgA;
  final ky = depth / _svgBottom;

  // 与参考稿一致的两段三次贝塞尔：右半段 (curveHalf, 0) → (0, depth)。
  final d = Offset(_svgD * kx, _svgDy * ky);
  final seg1 = [
    Offset(curveHalf, 0),
    Offset(_svgC1 * kx, 0),
    Offset(_svgC2 * kx, _svgC2y * ky),
    d,
  ];
  final seg2 = [
    d,
    Offset(_svgQ0x * kx, _svgQ0y * ky),
    Offset(_svgR0x * kx, _svgBottom * ky),
    Offset(0, depth),
  ];

  // 浅弧本身非常扁平，顶部两侧会拖出薄膜细线：
  // 裁掉厚度不足 [trimDepth] 的部分，只保留有实体厚度的弧体。
  final trimDepth = math.min(_kTopFilmTrimDepth, depth * 0.35);
  final onFirst = trimDepth <= d.dy;
  final seg = onFirst ? seg1 : seg2;
  var lo = 0.0;
  var hi = 1.0;
  for (var i = 0; i < 24; i++) {
    final mid = (lo + hi) / 2;
    if (_cubic(seg[0], seg[1], seg[2], seg[3], mid).dy < trimDepth) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final t = (lo + hi) / 2;
  final tip = _cubic(seg[0], seg[1], seg[2], seg[3], t);
  if (tip.dx <= 0.25) return Path();

  // 裁切后的右半轮廓：切点处沿原曲线继续到弧底，再镜像拼出左半。
  final tail = <List<Offset>>[
    _splitCubicTail(seg[0], seg[1], seg[2], seg[3], t),
    if (onFirst) seg2,
  ];
  final path = Path()
    ..moveTo(-tip.dx, -overflowY)
    ..lineTo(tip.dx, -overflowY)
    ..lineTo(tip.dx, tip.dy);
  for (final s in tail) {
    path.cubicTo(s[1].dx, s[1].dy, s[2].dx, s[2].dy, s[3].dx, s[3].dy);
  }
  for (var i = tail.length - 1; i >= 0; i--) {
    final s = tail[i];
    path.cubicTo(-s[2].dx, s[2].dy, -s[1].dx, s[1].dy, -s[0].dx, s[0].dy);
  }
  path
    ..lineTo(-tip.dx, 0)
    ..close();
  return path.shift(Offset(width / 2.0, pose.topTranslateY));
}

/// 独立水滴：无振荡时为标准圆，分离/回归瞬间带表面张力极坐标形变。
Path buildLiquidDropPath({required double width, required LiquidPose pose}) {
  final cx = width / 2.0;
  final cy = pose.dropCenterY;
  final r = pose.dropRadius;
  if (r <= 0.2) return Path();
  final a2 = pose.wobbleA2;
  final a3 = pose.wobbleA3;
  if (a2.abs() < 1e-4 && a3.abs() < 1e-4) {
    return Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
  }
  const samples = 96;
  final path = Path();
  for (var i = 0; i <= samples; i++) {
    final th = i / samples * math.pi * 2;
    final u = th - math.pi / 2;
    final rad = r * (1 + a2 * math.cos(2 * u) + a3 * math.cos(3 * u));
    final x = cx + rad * math.cos(th);
    final y = cy + rad * math.sin(th);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}
