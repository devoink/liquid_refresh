import "dart:math" as math;
import "dart:ui" as ui;

import "package:flutter/animation.dart";
import "package:flutter/foundation.dart";
import "package:flutter/rendering.dart";

import "liquid_refresh_config.dart";
import "liquid_refresh_geometry.dart";

/// 绘制液态主体（顶部水帘 + 圆形凸起/水滴）。
///
/// 纯色填充，无渐变、无投影、无高光；不监听旋转控制器，
/// 刷新阶段旋转图标时不会重绘液态主体。
class LiquidBodyPainter extends CustomPainter {
  LiquidBodyPainter({
    required this.config,
    required this.gap,
    required this.startGap,
    required this.phase,
    required this.detach,
    required this.returnAnim,
  }) : super(
         repaint: Listenable.merge([gap, startGap, phase, detach, returnAnim]),
       );

  final LiquidRefreshConfig config;
  final ValueListenable<double> gap;
  final ValueListenable<double> startGap;
  final ValueListenable<LiquidRefreshPhase> phase;
  final Animation<double> detach;
  final Animation<double> returnAnim;

  final Paint _fillPaint = Paint()..isAntiAlias = true;

  /// 液态黏连用的 Alpha 阈值：高斯模糊后再把 alpha 中值拉成硬边，
  /// 保留纯色填充的同时在液体相接处自然形成细颈与圆角过渡。
  static final ui.Paint _gooeyThresholdPaint = ui.Paint()
    ..colorFilter = const ui.ColorFilter.matrix(<double>[
      1, 0, 0, 0, 0, //
      0, 1, 0, 0, 0, //
      0, 0, 1, 0, 0, //
      0, 0, 0, 30, -3825, //
    ]);

  @override
  void paint(Canvas canvas, Size size) {
    final phaseValue = phase.value;
    if (phaseValue == LiquidRefreshPhase.idle && gap.value <= 0.15) return;

    final pose = computeLiquidPose(
      phase: phaseValue,
      gap: gap.value,
      startGap: startGap.value,
      detachProgress: detach.value,
      returnProgress: returnAnim.value,
      width: size.width,
      config: config,
    );
    if (!pose.visible || pose.opacity <= 0.005) return;

    _fillPaint.color = config.style.color.withValues(alpha: pose.opacity);

    if (pose.connected) {
      final half = pose.halfPoints;
      if (pose.topHalfWidth < 0.25 || half == null || half.length < 4) {
        return;
      }
      canvas.drawPath(
        buildConnectedLiquidPath(width: size.width, pose: pose),
        _fillPaint,
      );
      // 回归融合阶段同时保留顶部宽浅余液，与融合轮廓纯色叠加成一体。
      if (pose.residualDepth > 0.05 && pose.residualCurveHalfWidth > 0.25) {
        canvas.drawPath(
          buildResidualCapPath(width: size.width, pose: pose),
          _fillPaint,
        );
      }
      return;
    }

    // 已分离：顶部余液与独立水滴使用同一纯色分别绘制。
    final topBottom = pose.topTranslateY + pose.residualDepth;
    final drawCap = pose.topHalfWidth > 0.25 && topBottom > -pose.overflowY - 2;
    final drawDrop = pose.dropRadius > 0.2;
    final sigma = pose.gooeySigma;
    if (sigma > 0.05 && pose.opacity > 0.999) {
      // 回归融合：对顶部残液与水滴做模糊 + Alpha 阈值处理，两者靠近时
      // 自然拉出液态细颈并平滑融合，不切换轮廓拓扑也不叠加半透明层。
      final capPath = drawCap
          ? buildResidualCapPath(width: size.width, pose: pose)
          : null;
      final dropPath = drawDrop
          ? buildLiquidDropPath(width: size.width, pose: pose)
          : null;
      Rect? content;
      if (capPath != null) content = capPath.getBounds();
      if (dropPath != null) {
        final dropBounds = dropPath.getBounds();
        content = content == null
            ? dropBounds
            : content.expandToInclude(dropBounds);
      }
      if (content == null || content.isEmpty) return;
      final bounds = content.inflate(sigma * 3.0 + 2.0);
      final solidPaint = ui.Paint()
        ..isAntiAlias = true
        ..color = config.style.color;
      canvas.saveLayer(bounds, _gooeyThresholdPaint);
      canvas.saveLayer(
        bounds,
        ui.Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.decal,
          ),
      );
      if (capPath != null) canvas.drawPath(capPath, solidPaint);
      if (dropPath != null) canvas.drawPath(dropPath, solidPaint);
      canvas.restore();
      canvas.restore();
      return;
    }

    if (drawCap) {
      canvas.drawPath(
        buildResidualCapPath(width: size.width, pose: pose),
        _fillPaint,
      );
    }

    if (drawDrop) {
      canvas.drawPath(
        buildLiquidDropPath(width: size.width, pose: pose),
        _fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant LiquidBodyPainter oldDelegate) {
    return oldDelegate.config != config ||
        oldDelegate.gap != gap ||
        oldDelegate.startGap != startGap ||
        oldDelegate.phase != phase ||
        oldDelegate.detach != detach ||
        oldDelegate.returnAnim != returnAnim;
  }
}

/// 单独绘制圆形水滴下方的状态文案（下拉刷新 / 松开刷新 / 正在刷新...）。
class LiquidLabelPainter extends CustomPainter {
  LiquidLabelPainter({
    required this.config,
    required this.gap,
    required this.startGap,
    required this.phase,
    required this.result,
    required this.detach,
    required this.returnAnim,
    required this.resultAnim,
  }) : super(
         repaint: Listenable.merge([
           gap,
           startGap,
           phase,
           result,
           detach,
           returnAnim,
           resultAnim,
         ]),
       );

  final LiquidRefreshConfig config;
  final ValueListenable<double> gap;
  final ValueListenable<double> startGap;
  final ValueListenable<LiquidRefreshPhase> phase;
  final ValueListenable<LiquidRefreshResult?> result;
  final Animation<double> detach;
  final Animation<double> returnAnim;
  final Animation<double> resultAnim;

  TextPainter? _cachedTextPainter;
  String? _cachedText;
  double? _cachedOpacity;
  Color? _cachedColor;

  /// 释放缓存的 [TextPainter] 原生排版资源。
  void disposeCachedTextPainter() {
    _cachedTextPainter?.dispose();
    _cachedTextPainter = null;
    _cachedText = null;
    _cachedOpacity = null;
    _cachedColor = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final phaseValue = phase.value;
    final text = liquidStatusLabel(
      phase: phaseValue,
      gap: gap.value,
      result: result.value,
      config: config,
    );
    if (text == null) return;

    final hasResult = result.value != null;
    final opacity = liquidStatusLabelOpacity(
      phase: phaseValue,
      gap: gap.value,
      returnProgress: returnAnim.value,
      resultProgress: resultAnim.value,
      hasResult: hasResult,
      config: config,
    );
    if (opacity <= 0.01) return;

    final pose = computeLiquidPose(
      phase: phaseValue,
      gap: gap.value,
      startGap: startGap.value,
      detachProgress: detach.value,
      returnProgress: returnAnim.value,
      width: size.width,
      config: config,
    );
    if (!pose.visible) return;

    final scale = liquidStatusLabelScale(
      phase: phaseValue,
      gap: gap.value,
      returnProgress: returnAnim.value,
      config: config,
    );

    // 文案始终位于圆形水滴正下方并随水滴移动。
    final labelY = pose.dropCenterY + pose.dropRadius + kLiquidLabelGap;
    final color = config.style.color;
    if (_cachedTextPainter == null ||
        _cachedText != text ||
        _cachedOpacity != opacity ||
        _cachedColor != color) {
      _cachedTextPainter?.dispose();
      _cachedTextPainter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color.withValues(alpha: opacity),
            fontSize: kLiquidLabelFontSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            height: kLiquidLabelLineHeight,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      _cachedText = text;
      _cachedOpacity = opacity;
      _cachedColor = color;
    }
    final painter = _cachedTextPainter!;
    // 以文案顶部中心为缩放原点，随液体拉出进度由小放大。
    canvas.save();
    canvas.translate(size.width / 2.0, labelY);
    canvas.scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2.0, 0));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant LiquidLabelPainter oldDelegate) {
    return oldDelegate.config != config ||
        oldDelegate.gap != gap ||
        oldDelegate.startGap != startGap ||
        oldDelegate.phase != phase ||
        oldDelegate.result != result ||
        oldDelegate.detach != detach ||
        oldDelegate.returnAnim != returnAnim ||
        oldDelegate.resultAnim != resultAnim;
  }
}

/// 单独绘制水滴内的刷新/结果图标，与液态主体的重绘解耦。
class LiquidIconPainter extends CustomPainter {
  LiquidIconPainter({
    required this.config,
    required this.gap,
    required this.startGap,
    required this.phase,
    required this.result,
    required this.detach,
    required this.returnAnim,
    required this.resultAnim,
    required this.spin,
  }) : super(
         repaint: Listenable.merge([
           gap,
           startGap,
           phase,
           result,
           detach,
           returnAnim,
           resultAnim,
           spin,
         ]),
       );

  final LiquidRefreshConfig config;
  final ValueListenable<double> gap;
  final ValueListenable<double> startGap;
  final ValueListenable<LiquidRefreshPhase> phase;
  final ValueListenable<LiquidRefreshResult?> result;
  final Animation<double> detach;
  final Animation<double> returnAnim;
  final Animation<double> resultAnim;
  final Animation<double> spin;

  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final phaseValue = phase.value;
    final pose = computeLiquidPose(
      phase: phaseValue,
      gap: gap.value,
      startGap: startGap.value,
      detachProgress: detach.value,
      returnProgress: returnAnim.value,
      width: size.width,
      config: config,
    );
    // 图标始终绘制在圆形水滴内部（随水滴半径缩放），不画在顶部余液/细颈上。
    final alpha = pose.iconOpacity;
    if (!pose.visible || alpha <= 0.01 || pose.dropRadius <= 1.0) {
      return;
    }

    final center = Offset(size.width / 2.0, pose.dropCenterY);
    final style = config.style;
    _strokePaint
      ..color = style.iconColor.withValues(alpha: alpha)
      ..strokeWidth = math.max(2.0, pose.dropRadius * 0.10);

    if (phaseValue == LiquidRefreshPhase.idle) {
      // 下拉阶段：未达阈值箭头朝下，到达阈值箭头翻转朝上。
      _paintPullArrow(
        canvas,
        center,
        pose.dropRadius,
        liquidPullArrowFlip(gap.value, config),
      );
      return;
    }

    if (phaseValue == LiquidRefreshPhase.detaching ||
        phaseValue == LiquidRefreshPhase.refreshing) {
      // 松手触发刷新后：显示旋转的圆形加载指示。
      _paintSpinner(canvas, center, pose.dropRadius, alpha);
      return;
    }

    final resultValue = result.value;
    if (!config.showResultIcons || resultValue == null) return;

    if (resultValue == LiquidRefreshResult.success) {
      _paintCheck(canvas, center, pose.dropRadius, alpha);
    } else if (resultValue == LiquidRefreshResult.failure) {
      _paintCross(canvas, center, pose.dropRadius, alpha);
    }
  }

  void _paintPullArrow(
    Canvas canvas,
    Offset center,
    double dropRadius,
    double flip,
  ) {
    // 下拉箭头：竖向箭杆 + 下方箭头，随水滴半径缩放；
    // flip 从 0 转到 pi 时整个箭头平滑翻转为朝上。
    final s = dropRadius * 0.46;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(flip);
    final path = Path()
      ..moveTo(0, -s * 0.95)
      ..lineTo(0, s * 0.75)
      ..moveTo(-s * 0.62, s * 0.10)
      ..lineTo(0, s * 0.75)
      ..lineTo(s * 0.62, s * 0.10);
    canvas.drawPath(path, _strokePaint);
    canvas.restore();
  }

  void _paintSpinner(
    Canvas canvas,
    Offset center,
    double dropRadius,
    double alpha,
  ) {
    // 简洁圆弧旋转指示，不含箭头；半径和线宽全部随水滴半径等比缩放。
    final r = dropRadius * 0.43;
    final start = -math.pi / 2;
    const sweep = math.pi * 1.5;
    final angle = spin.value * math.pi * 2.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    _strokePaint.color = _strokePaint.color.withValues(alpha: alpha);

    final arcPath = Path()
      ..addArc(Rect.fromCircle(center: Offset.zero, radius: r), start, sweep);
    canvas.drawPath(arcPath, _strokePaint);
    canvas.restore();
  }

  void _paintCheck(
    Canvas canvas,
    Offset center,
    double dropRadius,
    double alpha,
  ) {
    final t = resultAnim.value.clamp(0.0, 1.0);
    if (t <= 0.01) return;
    final pop = Curves.easeOutBack.transform((t / 0.65).clamp(0.0, 1.0));
    final s = dropRadius * 0.54 * (0.7 + 0.3 * pop.clamp(0.0, 1.12));
    final path = Path()
      ..moveTo(center.dx - s * 0.58, center.dy + s * 0.02)
      ..lineTo(center.dx - s * 0.16, center.dy + s * 0.44)
      ..lineTo(center.dx + s * 0.62, center.dy - s * 0.44);
    _strokePaint.color = _strokePaint.color.withValues(
      alpha: alpha * (t / 0.35).clamp(0.0, 1.0),
    );
    canvas.drawPath(path, _strokePaint);
  }

  void _paintCross(
    Canvas canvas,
    Offset center,
    double dropRadius,
    double alpha,
  ) {
    final t = resultAnim.value.clamp(0.0, 1.0);
    if (t <= 0.01) return;
    final pop = Curves.easeOutBack.transform((t / 0.65).clamp(0.0, 1.0));
    final s = dropRadius * 0.36 * (0.7 + 0.3 * pop.clamp(0.0, 1.12));
    final path = Path()
      ..moveTo(center.dx - s, center.dy - s)
      ..lineTo(center.dx + s, center.dy + s)
      ..moveTo(center.dx + s, center.dy - s)
      ..lineTo(center.dx - s, center.dy + s);
    _strokePaint.color = _strokePaint.color.withValues(
      alpha: alpha * (t / 0.35).clamp(0.0, 1.0),
    );
    canvas.drawPath(path, _strokePaint);
  }

  @override
  bool shouldRepaint(covariant LiquidIconPainter oldDelegate) {
    return oldDelegate.config != config ||
        oldDelegate.gap != gap ||
        oldDelegate.startGap != startGap ||
        oldDelegate.phase != phase ||
        oldDelegate.result != result ||
        oldDelegate.detach != detach ||
        oldDelegate.returnAnim != returnAnim ||
        oldDelegate.resultAnim != resultAnim ||
        oldDelegate.spin != spin;
  }
}
