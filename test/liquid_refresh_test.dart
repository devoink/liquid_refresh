import "dart:async";
import "dart:ui" show PointerDeviceKind;

import "package:liquid_refresh/liquid_refresh.dart";
import "package:liquid_refresh/src/liquid_refresh_geometry.dart";
import "package:liquid_refresh/src/liquid_refresh_painter.dart";
import "package:flutter/widgets.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  const fastConfig = LiquidRefreshConfig(
    detachDuration: Duration(milliseconds: 120),
    returnDuration: Duration(milliseconds: 160),
    cancelReturnDuration: Duration(milliseconds: 100),
    refreshIconPeriod: Duration(milliseconds: 360),
    minimumRefreshDuration: Duration(milliseconds: 20),
    successDuration: Duration(milliseconds: 80),
    failureDuration: Duration(milliseconds: 80),
    enableHaptics: false,
  );

  Future<List<LiquidRefreshPhase>> pumpIndicator(
    WidgetTester tester, {
    required LiquidRefreshCallback onRefresh,
    LiquidRefreshConfig config = fastConfig,
    List<Widget>? slivers,
    double topPadding = 0,
  }) async {
    final phases = <LiquidRefreshPhase>[];
    final Widget app = Directionality(
      textDirection: TextDirection.ltr,
      child: LiquidRefreshIndicator(
        config: config,
        onRefresh: onRefresh,
        onPhaseChanged: phases.add,
        slivers:
            slivers ??
            [
              SliverList.builder(
                itemCount: 40,
                itemBuilder: (_, i) =>
                    SizedBox(height: 64, child: Text("item $i")),
              ),
            ],
      ),
    );
    await tester.pumpWidget(
      topPadding > 0
          ? MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                padding: EdgeInsets.only(top: topPadding),
              ),
              child: app,
            )
          : app,
    );
    await tester.pumpAndSettle();
    return phases;
  }

  Finder scrollView() => find.byType(CustomScrollView);

  testWidgets("达到阈值后展示完整状态机并支持成功刷新", (tester) async {
    var refreshes = 0;
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 360));
    await tester.pump();
    expect(refreshes, 0);
    final bodyPainter =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is LiquidBodyPainter,
                  ),
                )
                .painter!
            as LiquidBodyPainter;
    expect(bodyPainter.gap.value, greaterThan(0));
    expect(bodyPainter.phase.value, LiquidRefreshPhase.idle);

    await gesture.up();
    await tester.pump();
    expect(refreshes, 1);
    expect(phases, contains(LiquidRefreshPhase.detaching));

    await tester.pumpAndSettle();
    expect(
      phases,
      containsAllInOrder([
        LiquidRefreshPhase.detaching,
        LiquidRefreshPhase.refreshing,
        LiquidRefreshPhase.success,
        LiquidRefreshPhase.returning,
        LiquidRefreshPhase.idle,
      ]),
    );
    expect(refreshes, 1);
  });

  testWidgets("失败结果经过 failure 阶段后回归 idle", (tester) async {
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return LiquidRefreshResult.failure;
      },
    );

    await tester.drag(scrollView(), const Offset(0, 360));
    await tester.pumpAndSettle();

    expect(phases, isNot(contains(LiquidRefreshPhase.success)));
    expect(
      phases,
      containsAllInOrder([
        LiquidRefreshPhase.detaching,
        LiquidRefreshPhase.refreshing,
        LiquidRefreshPhase.failure,
        LiquidRefreshPhase.returning,
        LiquidRefreshPhase.idle,
      ]),
    );
  });

  testWidgets("取消刷新时不停留结果图标并直接回归", (tester) async {
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return LiquidRefreshResult.cancel;
      },
    );

    await tester.drag(scrollView(), const Offset(0, 360));
    await tester.pumpAndSettle();

    expect(phases, isNot(contains(LiquidRefreshPhase.success)));
    expect(phases, isNot(contains(LiquidRefreshPhase.failure)));
    expect(
      phases,
      containsAllInOrder([
        LiquidRefreshPhase.detaching,
        LiquidRefreshPhase.refreshing,
        LiquidRefreshPhase.returning,
        LiquidRefreshPhase.idle,
      ]),
    );
  });

  testWidgets("下拉不足阈值不触发刷新且平滑回弹", (tester) async {
    var refreshes = 0;
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        return LiquidRefreshResult.success;
      },
    );

    await tester.drag(scrollView(), const Offset(0, 48));
    await tester.pumpAndSettle();

    expect(refreshes, 0);
    expect(phases, isEmpty);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(position.pixels, 0);
  });

  test("拖拽刚好到达阈值时水滴完成分离并与分离动画首帧衔接", () {
    const config = LiquidRefreshConfig();
    LiquidPose pull(double gap) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: 390,
      config: config,
    );

    final below = pull(config.triggerThreshold - 0.5);
    expect(below.connected, isTrue);
    expect(below.visible, isTrue);

    final armed = pull(config.triggerThreshold);
    expect(armed.connected, isFalse);
    expect(armed.visible, isTrue);
    expect(armed.dropRadius, greaterThan(1));

    final detachStart = computeLiquidPose(
      phase: LiquidRefreshPhase.detaching,
      gap: 0,
      startGap: config.triggerThreshold,
      detachProgress: 0,
      returnProgress: 0,
      width: 390,
      config: config,
    );
    expect(detachStart.connected, isFalse);
    expect(detachStart.dropCenterY, closeTo(armed.dropCenterY, 0.01));
    expect(detachStart.dropRadius, closeTo(armed.dropRadius, 0.01));
    expect(detachStart.residualDepth, closeTo(armed.residualDepth, 0.01));
    expect(
      detachStart.residualCurveHalfWidth,
      closeTo(armed.residualCurveHalfWidth, 0.01),
    );
    // 下拉成形后圆滴内即显示旋转加载图标，分离首帧保持连续。
    expect(detachStart.iconOpacity, closeTo(armed.iconOpacity, 0.01));
    expect(armed.iconOpacity, greaterThan(0.99));

    final connectedPull = pull(config.triggerThreshold * 0.8);
    expect(connectedPull.connected, isTrue);
    expect(connectedPull.iconOpacity, greaterThan(0.99));
    final earlyPull = pull(config.triggerThreshold * 0.25);
    expect(earlyPull.connected, isTrue);
    expect(earlyPull.iconOpacity, lessThan(0.01));

    // 下拉箭头：未达阈值朝下，到达阈值后朝上翻转。
    expect(liquidPullArrowFlip(config.triggerThreshold * 0.6, config), 0);
    expect(
      liquidPullArrowFlip(config.triggerThreshold, config),
      closeTo(3.141592653589793, 0.0001),
    );
  });

  testWidgets("下拉阶段圆滴内显示向下的箭头，达到阈值后翻转向上", (tester) async {
    await pumpIndicator(
      tester,
      onRefresh: () async => LiquidRefreshResult.success,
    );
    const config = LiquidRefreshConfig();
    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    final body =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is LiquidBodyPainter,
                  ),
                )
                .painter!
            as LiquidBodyPainter;
    final gapBelow = body.gap.value;
    expect(gapBelow, greaterThan(0));
    expect(body.phase.value, LiquidRefreshPhase.idle);
    expect(gapBelow, lessThan(config.triggerThreshold));
    expect(liquidPullArrowFlip(gapBelow, config), 0);

    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    expect(body.gap.value, greaterThanOrEqualTo(config.triggerThreshold));
    expect(body.phase.value, LiquidRefreshPhase.idle);
    expect(
      liquidPullArrowFlip(body.gap.value, config),
      closeTo(3.141592653589793, 0.0001),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  test("独立水滴默认直径 40，顶部三角余液宽度减半且居中", () {
    const config = LiquidRefreshConfig();
    const width = 390.0;
    expect(config.effectiveBulbRadius * 2, closeTo(40, 0.01));

    final settled = computeLiquidPose(
      phase: LiquidRefreshPhase.refreshing,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );
    expect(settled.dropRadius * 2, closeTo(40, 0.01));
    // 顶部三角余液半宽 = (390 / 2 + 20) * 0.5 = 107.5。
    expect(settled.topHalfWidth, closeTo(107.5, 0.01));
    expect(settled.residualCurveHalfWidth, closeTo(107.5, 0.01));
    final capBounds = buildResidualCapPath(
      width: width,
      pose: settled,
    ).getBounds();
    // 顶部超薄薄膜肩部被裁掉，只保留有实体厚度的浅弧体。
    expect(capBounds.width, closeTo(76.44, 1.0));
    expect(capBounds.width, lessThan(settled.topHalfWidth * 2));
    expect(capBounds.center.dx, closeTo(width / 2, 0.5));

    final pulling = computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: 60,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );
    expect(pulling.connected, isTrue);
    expect(pulling.topHalfWidth, closeTo(107.5, 0.01));
  });

  test("圆形水滴下方状态文案随阶段切换", () {
    const config = LiquidRefreshConfig();
    String? label(LiquidRefreshPhase phase, double gap) =>
        liquidStatusLabel(phase: phase, gap: gap, config: config);
    expect(label(LiquidRefreshPhase.idle, 0), isNull);
    expect(label(LiquidRefreshPhase.idle, 30), "下拉刷新");
    expect(
      label(LiquidRefreshPhase.idle, config.triggerThreshold - 0.5),
      "下拉刷新",
    );
    expect(label(LiquidRefreshPhase.idle, config.triggerThreshold), "松开刷新");
    expect(label(LiquidRefreshPhase.detaching, 0), "正在刷新...");
    expect(label(LiquidRefreshPhase.refreshing, 0), "正在刷新...");
    expect(label(LiquidRefreshPhase.success, 0), "刷新完成");
    expect(label(LiquidRefreshPhase.failure, 0), "刷新失败");
    expect(
      liquidStatusLabel(
        phase: LiquidRefreshPhase.success,
        gap: 0,
        result: LiquidRefreshResult.success,
        config: config,
      ),
      "刷新完成",
    );
    // 刷新完成后文案保持可见，进入回归阶段再渐隐。
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.success,
        gap: 0,
        returnProgress: 0,
        resultProgress: 0.5,
        hasResult: true,
        config: config,
      ),
      1.0,
    );
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.returning,
        gap: 0,
        returnProgress: 0,
        resultProgress: 1,
        hasResult: true,
        config: config,
      ),
      1.0,
    );

    // 下拉不足时文案随下拉渐显；刷新中完全可见；取消回归时渐隐。
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.idle,
        gap: 10,
        returnProgress: 0,
        resultProgress: 0,
        hasResult: false,
        config: config,
      ),
      lessThan(0.2),
    );
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.refreshing,
        gap: 0,
        returnProgress: 0,
        resultProgress: 0,
        hasResult: false,
        config: config,
      ),
      1.0,
    );
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.returning,
        gap: 0,
        returnProgress: 0.5,
        resultProgress: 0,
        hasResult: false,
        config: config,
      ),
      0.0,
    );

    // 文案缩放：下拉初期由小放大，达到阈值及刷新阶段为 1.0，回归时收缩。
    double scale(LiquidRefreshPhase phase, double gap, double run) =>
        liquidStatusLabelScale(
          phase: phase,
          gap: gap,
          returnProgress: run,
          config: config,
        );
    expect(scale(LiquidRefreshPhase.idle, 0, 0), lessThan(0.6));
    expect(scale(LiquidRefreshPhase.idle, 30, 0), inExclusiveRange(0.55, 1.0));
    expect(
      scale(LiquidRefreshPhase.idle, config.triggerThreshold, 0),
      closeTo(1.0, 0.001),
    );
    expect(scale(LiquidRefreshPhase.refreshing, 0, 0), 1.0);
    expect(scale(LiquidRefreshPhase.success, 0, 0), 1.0);
    expect(scale(LiquidRefreshPhase.returning, 0, 0.22), lessThan(1.0));
  });

  test("细颈拉长只增加下拉细颈高度，不改变水滴直径与顶部宽度", () {
    const config = LiquidRefreshConfig();
    const baseConfig = LiquidRefreshConfig(neckExtraLength: 0.0);
    const width = 390.0;
    const gap = 70.0;
    LiquidPose poseOf(LiquidRefreshConfig cfg) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: cfg,
    );

    final stretched = poseOf(config);
    final base = poseOf(baseConfig);
    expect(stretched.connected, isTrue);
    expect(base.connected, isTrue);
    // 默认细颈拉长距离下，水滴被吊得更低，细颈区域更长
    // （越接近阈值进度越完整，分离瞬间的精确值由下一条测试校验）。
    expect(
      stretched.dropCenterY - base.dropCenterY,
      greaterThan(config.neckExtraLength * 0.5),
    );
    // 水滴半径与顶部三角宽度保持一致。
    expect(stretched.dropRadius, closeTo(base.dropRadius, 0.01));
    expect(stretched.topHalfWidth, closeTo(base.topHalfWidth, 0.01));
  });

  test("细颈拉长距离为像素值：分离瞬间额外下探距离等于 neckExtraLength", () {
    const width = 390.0;
    const extra = 12.0;
    LiquidPose detachPose(LiquidRefreshConfig cfg) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: const LiquidRefreshConfig().triggerThreshold,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: cfg,
    );

    final stretched = detachPose(
      const LiquidRefreshConfig(neckExtraLength: extra),
    );
    final base = detachPose(const LiquidRefreshConfig(neckExtraLength: 0));
    expect(stretched.connected, isFalse);
    expect(stretched.dropCenterY - base.dropCenterY, closeTo(extra, 0.05));
    expect(stretched.dropRadius, closeTo(base.dropRadius, 0.01));
    expect(stretched.topHalfWidth, closeTo(base.topHalfWidth, 0.01));
  });

  test("单独调整水滴半径时整颗水滴（圆球 + 细颈 + 下探距离）等比缩放", () {
    const width = 390.0;
    const gap = 70.0;
    LiquidPose poseOf(double bulbRadius) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      // 关闭固定像素的细颈额外拉长，检验纯比例缩放关系。
      config: LiquidRefreshConfig(bulbRadius: bulbRadius, neckExtraLength: 0),
    );

    final small = poseOf(8.0);
    final large = poseOf(16.0);
    expect(small.connected, isTrue);
    expect(large.connected, isTrue);
    // 圆球半径、水滴下探位置与细颈宽度随 bulbRadius 同比例放大。
    expect(large.dropRadius, closeTo(small.dropRadius * 2.0, 0.05));
    expect(large.dropCenterY, closeTo(small.dropCenterY * 2.0, 0.2));
    final smallNeck = _minNeckFullWidth(small);
    final largeNeck = _minNeckFullWidth(large);
    expect(largeNeck, closeTo(smallNeck * 2.0, 0.1));
    // 顶部液面宽度仍由 topWidthScale 独立控制。
    expect(large.topHalfWidth, closeTo(small.topHalfWidth, 0.01));
  });

  test("刷新结束水滴先与文案上移到顶部附近，再融合收回", () {
    const config = LiquidRefreshConfig();
    const width = 390.0;
    LiquidPose returning(double r) => computeLiquidPose(
      phase: LiquidRefreshPhase.returning,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: r,
      width: width,
      config: config,
    );
    final settled = computeLiquidPose(
      phase: LiquidRefreshPhase.refreshing,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );

    final start = returning(0);
    expect(start.connected, isFalse);
    expect(start.dropCenterY, closeTo(settled.dropCenterY, 0.01));
    expect(start.dropRadius, closeTo(settled.dropRadius, 0.01));
    expect(start.residualDepth, closeTo(settled.residualDepth, 0.01));

    // 抬升阶段：文案缩小淡出的同时，水滴与文案一起向上移动并同步缩小，
    // 仍保持分离态。
    final lifting = returning(0.2);
    expect(lifting.connected, isFalse);
    expect(lifting.dropCenterY, lessThan(start.dropCenterY - 8));
    expect(lifting.dropRadius, lessThan(start.dropRadius));
    expect(lifting.dropRadius, greaterThan(start.dropRadius * 0.70));
    expect(lifting.residualDepth, closeTo(settled.residualDepth, 0.01));
    expect(lifting.iconOpacity, lessThan(start.iconOpacity));
    // 远离顶部时不启用液态黏连，保持干净的独立圆滴。
    expect(lifting.gooeySigma, 0.0);
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.returning,
        gap: 0,
        returnProgress: 0.2,
        resultProgress: 0,
        hasResult: false,
        config: config,
      ),
      inExclusiveRange(0.0, 1.0),
    );
    expect(
      liquidStatusLabelScale(
        phase: LiquidRefreshPhase.returning,
        gap: 0,
        returnProgress: 0.2,
        config: config,
      ),
      inExclusiveRange(0.6, 0.95),
    );
    double clearanceAt(double r) => liquidContentClearance(
      phase: LiquidRefreshPhase.returning,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: r,
      width: width,
      config: config,
    );
    expect(clearanceAt(0.2), lessThan(clearanceAt(0) - 15));

    // 文案缩到最小并淡出时，水滴已抬升到靠近顶部的位置。
    final nearTop = returning(0.36);
    expect(nearTop.connected, isFalse);
    expect(
      liquidStatusLabelOpacity(
        phase: LiquidRefreshPhase.returning,
        gap: 0,
        returnProgress: 0.36,
        resultProgress: 0,
        hasResult: false,
        config: config,
      ),
      0.0,
    );
    final nearTopGap =
        nearTop.dropCenterY - nearTop.dropRadius - nearTop.residualDepth;
    expect(nearTopGap, inExclusiveRange(0.0, 10.0));
    // 水滴在抬升到顶部附近的过程中持续缩小。
    expect(nearTop.dropRadius, lessThan(lifting.dropRadius));
    // 靠近顶部之前水滴保持独立；贴靠拉丝阶段水滴顶部仍在残液下方，
    // 由液态黏连先拉出细颈，随后才真正重叠融入。
    final bridging = returning(0.45);
    expect(
      bridging.dropCenterY - bridging.dropRadius,
      greaterThan(bridging.residualDepth),
    );
    final beforeContact = returning(0.5);
    expect(
      beforeContact.dropCenterY - beforeContact.dropRadius,
      greaterThan(beforeContact.residualDepth),
    );
    final contact = returning(0.6);
    expect(
      contact.dropCenterY - contact.dropRadius,
      lessThan(contact.residualDepth),
    );
    // 靠近顶部时平滑启用液态黏连（模糊 + 阈值），产生细颈与有机融合边界。
    expect(nearTop.gooeySigma, greaterThan(0.0));
    expect(bridging.gooeySigma, greaterThan(nearTop.gooeySigma));
    expect(beforeContact.gooeySigma, greaterThan(bridging.gooeySigma));
    expect(contact.gooeySigma, greaterThan(beforeContact.gooeySigma));
    expect(contact.gooeySigma, closeTo(4.6, 0.05));

    // 融合阶段保持同一套「顶部残液 + 圆滴」几何，不切换轮廓拓扑。
    final merging = returning(0.62);
    expect(merging.connected, isFalse);
    expect(merging.dropCenterY - merging.dropRadius, lessThan(4.0));
    expect(merging.dropCenterY + merging.dropRadius, greaterThan(20.0));
    expect(merging.residualDepth, closeTo(settled.residualDepth, 0.01));
    expect(merging.topTranslateY, 0.0);
    expect(merging.gooeySigma, closeTo(contact.gooeySigma, 0.001));
    // 融合阶段水滴继续缩小，不会突然跳变。
    expect(merging.dropRadius, lessThan(contact.dropRadius));
    expect(merging.dropRadius, greaterThan(contact.dropRadius * 0.5));

    // 圆滴被顶部逐渐吞没：融合后底部连续上升，圆滴完全藏入顶部残液内。
    final absorbed = returning(0.82);
    expect(absorbed.connected, isFalse);
    expect(absorbed.dropRadius, lessThanOrEqualTo(0.01));
    expect(
      absorbed.dropCenterY + absorbed.dropRadius,
      closeTo(absorbed.residualDepth + absorbed.topTranslateY, 0.05),
    );

    // 收尾阶段只剩顶部残液继续向上收回视口外。
    final end = returning(1);
    expect(end.connected, isFalse);
    expect(end.topTranslateY, lessThan(-end.residualDepth));
    expect(
      buildResidualCapPath(width: width, pose: end).getBounds().bottom,
      lessThanOrEqualTo(0.01),
    );
  });

  test("收回过程从细颈回接到完全收回保持连续运动不卡顿", () {
    const config = LiquidRefreshConfig();
    const width = 390.0;
    double clearanceAt(double r) => liquidContentClearance(
      phase: LiquidRefreshPhase.returning,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: r,
      width: width,
      config: config,
    );

    // 模拟 60fps 逐帧采样收回阶段：文字缩回结束后（r > 0.24）到接近收尾前
    // 每一帧液体底部都在连续下降，不会在任何阶段衔接处停顿。
    const durationMs = 560.0;
    const frameMs = 1000 / 60;
    var prev = clearanceAt(0);
    var minStep = double.infinity;
    var stallFrames = 0;
    for (var ms = frameMs; ms <= durationMs + 0.01; ms += frameMs) {
      final r = (ms / durationMs).clamp(0.0, 1.0);
      final current = clearanceAt(r);
      expect(current, lessThanOrEqualTo(prev + 0.01));
      final step = prev - current;
      if (r > 0.24 && r < 0.70) {
        if (step < minStep) minStep = step;
        if (step < 0.8) stallFrames++;
      }
      prev = current;
    }
    expect(stallFrames, 0);
    expect(minStep, greaterThan(0.8));
    // 收尾完全移出视口。
    expect(clearanceAt(1), lessThanOrEqualTo(0));
  });

  ScrollPosition scrollPosition(WidgetTester tester) {
    return tester.state<ScrollableState>(find.byType(Scrollable)).position;
  }

  testWidgets("惯性滑动到顶部不自动触发下拉刷新", (tester) async {
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        return LiquidRefreshResult.success;
      },
    );

    await tester.drag(scrollView(), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(scrollPosition(tester).pixels, greaterThan(100));

    await tester.fling(scrollView(), const Offset(0, 900), 4000);
    await tester.pumpAndSettle();

    expect(scrollPosition(tester).pixels, 0);
    expect(refreshes, 0);
  });

  testWidgets("从列表中间一路拖到顶部不自动触发下拉刷新", (tester) async {
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        return LiquidRefreshResult.success;
      },
    );

    await tester.drag(scrollView(), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(scrollPosition(tester).pixels, greaterThan(100));

    await tester.drag(scrollView(), const Offset(0, 1000));
    await tester.pumpAndSettle();

    expect(scrollPosition(tester).pixels, 0);
    expect(refreshes, 0);
  });

  testWidgets("松手触发刷新后保留刷新组件占位高度，刷新结束再回到顶部", (tester) async {
    final completer = Completer<void>();
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        await completer.future;
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(refreshes, 1);

    // 刷新进行中：列表停留在刷新组件占位区域下方，不会立即回到顶部。
    await tester.pump(const Duration(milliseconds: 700));
    final heldPixels = scrollPosition(tester).pixels;
    final expectedHold = liquidRefreshHoldHeight(
      width: tester.view.physicalSize.width / tester.view.devicePixelRatio,
      config: fastConfig,
    );
    expect(expectedHold, greaterThan(fastConfig.effectiveBulbRadius * 2));
    expect(heldPixels, closeTo(-expectedHold, 2));

    completer.complete();
    await tester.pumpAndSettle();
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("全屏页面保留刷新占位时扣除内容自带的顶部安全区", (tester) async {
    final completer = Completer<void>();
    await pumpIndicator(
      tester,
      onRefresh: () async {
        await completer.future;
        return LiquidRefreshResult.success;
      },
      topPadding: 44,
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final fullHold = liquidRefreshHoldHeight(
      width: tester.view.physicalSize.width / tester.view.devicePixelRatio,
      config: fastConfig,
    );
    expect(scrollPosition(tester).pixels, closeTo(-(fullHold - 44.0), 2));

    completer.complete();
    await tester.pumpAndSettle();
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("刷新进行中锁住顶部越界，继续下拉不会叠加占位", (tester) async {
    final completer = Completer<void>();
    await pumpIndicator(
      tester,
      onRefresh: () async {
        await completer.future;
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    // 等占位弹簧停稳在刷新组件下方。
    await tester.pump(const Duration(milliseconds: 700));
    final held = scrollPosition(tester).pixels;
    expect(held, lessThan(-fastConfig.triggerThreshold * 0.5));

    // 刷新中再次下拉：顶部越界被物理层锁住，列表位置保持不变。
    final drag = await tester.startGesture(tester.getCenter(scrollView()));
    await drag.moveBy(const Offset(0, 240));
    await tester.pump();
    expect(scrollPosition(tester).pixels, closeTo(held, 2));
    await drag.up();
    await tester.pump();
    expect(scrollPosition(tester).pixels, closeTo(held, 2));

    completer.complete();
    await tester.pumpAndSettle();
    expect(scrollPosition(tester).pixels, 0);
  });

  test("相同输入直接复用同一帧几何结果", () {
    const config = LiquidRefreshConfig();
    LiquidPose compute(double gap) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: 390,
      config: config,
    );

    final first = compute(60);
    final second = compute(60);
    expect(identical(first, second), isTrue);
    final third = compute(72);
    expect(identical(second, third), isFalse);
    expect(third.dropCenterY, greaterThan(first.dropCenterY));
  });

  test("宽屏按 420 基准宽度收敛几何，桌面预览与手机保持接近", () {
    const config = LiquidRefreshConfig();
    LiquidPose pose(double width, double gap) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );

    final wide = pose(800, config.triggerThreshold);
    final capped = pose(420, config.triggerThreshold);
    expect(wide.topHalfWidth, closeTo(capped.topHalfWidth, 0.01));
    expect(wide.dropCenterY, closeTo(capped.dropCenterY, 0.01));
    expect(wide.dropRadius, closeTo(capped.dropRadius, 0.01));
    // 420 基准宽度下顶部余液半宽 = (420 / 2 + 20) * 0.5 = 115。
    expect(wide.topHalfWidth, closeTo(115, 0.01));

    final phone = pose(390, config.triggerThreshold);
    expect(phone.topHalfWidth, closeTo(107.5, 0.01));
    // 宽屏水滴分离位置不应再随窗口宽度大幅拉远。
    expect(wide.dropCenterY - phone.dropCenterY, lessThan(8.0));
  });

  test("顶部液面宽度可通过 topWidthScale 配置", () {
    const width = 390.0;
    LiquidPose settled(LiquidRefreshConfig cfg) => computeLiquidPose(
      phase: LiquidRefreshPhase.refreshing,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: cfg,
    );

    // 默认 0.5：半宽 = (390 / 2 + 20) * 0.5 = 107.5。
    final normal = settled(const LiquidRefreshConfig());
    expect(normal.topHalfWidth, closeTo(107.5, 0.01));
    expect(normal.residualCurveHalfWidth, closeTo(107.5, 0.01));
    final normalCap = buildResidualCapPath(
      width: width,
      pose: normal,
    ).getBounds();
    // 裁掉两侧薄膜肩部后，可见浅弧宽度约为 0.5 顶宽 × 0.71。
    expect(normalCap.width, closeTo(76.44, 1.0));

    // 1.0 横贯屏幕：半宽 = 390 / 2 + 20 = 215。
    final full = settled(const LiquidRefreshConfig(topWidthScale: 1.0));
    expect(full.topHalfWidth, closeTo(215, 0.01));
    final fullCap = buildResidualCapPath(
      width: width,
      pose: full,
    ).getBounds();
    expect(fullCap.width, closeTo(152.88, 1.0));
    expect(fullCap.width, closeTo(normalCap.width * 2, 1.0));

    // 0.3 收窄顶部液面。
    final narrow = settled(const LiquidRefreshConfig(topWidthScale: 0.3));
    expect(narrow.topHalfWidth, closeTo(215 * 0.3, 0.01));
    expect(narrow.residualCurveHalfWidth, closeTo(215 * 0.3, 0.01));
    final narrowCap = buildResidualCapPath(
      width: width,
      pose: narrow,
    ).getBounds();
    expect(narrowCap.width, closeTo(fullCap.width * 0.3, 0.5));

    // 下拉阶段顶部宽度同步生效，越界值被限制在 0.1 ~ 1.0。
    final pulling = computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: 60,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: const LiquidRefreshConfig(topWidthScale: 2.0),
    );
    expect(pulling.topHalfWidth, closeTo(215, 0.01));
  });

  test("相连轮廓与残液浅弧不会在顶部两侧拖出薄膜细线", () {
    const config = LiquidRefreshConfig();
    const width = 390.0;
    final pulling = computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: 40,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );
    final pathWidth = buildConnectedLiquidPath(
      width: width,
      pose: pulling,
    ).getBounds().width;
    // 原始展开宽度约 213，薄膜裁切后只保留中间有厚度的轮廓（约 80）。
    expect(pathWidth, closeTo(80.31, 1.0));
    expect(pathWidth, lessThan(pulling.topHalfWidth * 2 * 0.5));

    final settled = computeLiquidPose(
      phase: LiquidRefreshPhase.refreshing,
      gap: 0,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: config,
    );
    final capWidth = buildResidualCapPath(
      width: width,
      pose: settled,
    ).getBounds().width;
    expect(capWidth, lessThan(settled.topHalfWidth * 2 * 0.5));
  });

  test("超过阈值后水滴继续下探的幅度收敛在一个水滴半径内", () {
    const config = LiquidRefreshConfig();
    LiquidPose pose(double gap) => computeLiquidPose(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: 800,
      config: config,
    );

    final atTrigger = pose(config.triggerThreshold);
    final atMaxPull = pose(config.maxPullDistance);
    expect(atMaxPull.connected, isFalse);
    expect(atTrigger.connected, isFalse);
    expect(
      atMaxPull.dropCenterY - atTrigger.dropCenterY,
      lessThan(config.effectiveBulbRadius),
    );
  });

  testWidgets("鼠标按住往下拖可以触发下拉刷新", (tester) async {
    var refreshes = 0;
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(
      tester.getCenter(scrollView()),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 360));
    await tester.pump();
    expect(refreshes, 0);
    final body =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is LiquidBodyPainter,
                  ),
                )
                .painter!
            as LiquidBodyPainter;
    expect(body.gap.value, greaterThan(0));

    await gesture.up();
    await tester.pump();
    expect(refreshes, 1);
    expect(phases, contains(LiquidRefreshPhase.detaching));

    await tester.pumpAndSettle();
    expect(
      phases,
      containsAllInOrder([
        LiquidRefreshPhase.detaching,
        LiquidRefreshPhase.refreshing,
        LiquidRefreshPhase.success,
        LiquidRefreshPhase.returning,
        LiquidRefreshPhase.idle,
      ]),
    );
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("触摸板双指下拉松手可以触发下拉刷新", (tester) async {
    var refreshes = 0;
    final phases = await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes++;
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(
      tester.getCenter(scrollView()),
      kind: PointerDeviceKind.trackpad,
    );
    await gesture.moveBy(const Offset(0, 360));
    await tester.pump();
    expect(refreshes, 0);
    final body =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is LiquidBodyPainter,
                  ),
                )
                .painter!
            as LiquidBodyPainter;
    expect(body.gap.value, greaterThan(0));

    await gesture.up();
    await tester.pump();
    expect(refreshes, 1);
    expect(phases, contains(LiquidRefreshPhase.detaching));

    await tester.pumpAndSettle();
    expect(
      phases,
      containsAllInOrder([
        LiquidRefreshPhase.detaching,
        LiquidRefreshPhase.refreshing,
        LiquidRefreshPhase.success,
        LiquidRefreshPhase.returning,
        LiquidRefreshPhase.idle,
      ]),
    );
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("拖拽下拉时内容区随液体与文案一起被推下", (tester) async {
    await pumpIndicator(
      tester,
      onRefresh: () async => LiquidRefreshResult.success,
    );
    final width = tester.getSize(find.byType(LiquidRefreshIndicator)).width;
    final transformFinder = find.ancestor(
      of: scrollView(),
      matching: find.byType(Transform),
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();

    final gap = -scrollPosition(tester).pixels;
    expect(gap, greaterThan(0));
    final clearance = liquidContentClearance(
      phase: LiquidRefreshPhase.idle,
      gap: gap,
      startGap: 0,
      detachProgress: 0,
      returnProgress: 0,
      width: width,
      config: fastConfig,
    );
    final push = tester
        .widget<Transform>(transformFinder.first)
        .transform
        .storage[13];
    expect(push, greaterThan(0));
    // 内容区顶部 = 滚动越界位移 + 额外推下距离，正好落在液态组件下方。
    expect(gap + push, closeTo(clearance, 0.5));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.widget<Transform>(transformFinder.first).transform.storage[13],
      closeTo(0, 0.01),
    );
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("收回阶段内容区随液态元素同步平滑上移", (tester) async {
    final completer = Completer<void>();
    await pumpIndicator(
      tester,
      onRefresh: () async {
        await completer.future;
        return LiquidRefreshResult.success;
      },
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final hold = -scrollPosition(tester).pixels;
    expect(hold, greaterThan(0));
    completer.complete();

    // 收回过程中滚动占位应逐帧连续减小，而不是等液体消失后才回弹。
    final gaps = <double>[];
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      gaps.add(-scrollPosition(tester).pixels);
    }
    await tester.pumpAndSettle();

    final retracting = gaps.where((g) => g > 1 && g < hold - 5).toList();
    expect(retracting, isNotEmpty);
    for (var i = 1; i < retracting.length; i++) {
      expect(retracting[i], lessThanOrEqualTo(retracting[i - 1] + 0.01));
    }
    expect(scrollPosition(tester).pixels, 0);
  });

  testWidgets("收回阶段整个滚动视图不上移，列表底部不会露出空白", (tester) async {
    final completer = Completer<void>();
    await pumpIndicator(
      tester,
      onRefresh: () async {
        await completer.future;
        return LiquidRefreshResult.success;
      },
    );
    final transformFinder = find.ancestor(
      of: scrollView(),
      matching: find.byType(Transform),
    );

    final gesture = await tester.startGesture(tester.getCenter(scrollView()));
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final hold = -scrollPosition(tester).pixels;
    expect(hold, greaterThan(0));
    completer.complete();

    var minOffset = 0.0;
    var sawRetracting = false;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final offset = tester
          .widget<Transform>(transformFinder.first)
          .transform
          .storage[13];
      if (offset < minOffset) minOffset = offset;
      // 回收阶段滚动占位应随液体一起平滑减小，而不是靠平移整个视口。
      final gap = -scrollPosition(tester).pixels;
      if (gap > 1 && gap < hold - 5) {
        sawRetracting = true;
        expect(offset, closeTo(0, 0.01));
      }
    }
    await tester.pumpAndSettle();
    expect(sawRetracting, isTrue);
    // 全程不允许出现负向平移，否则 ScrollView 底部会上移露出空白。
    expect(minOffset, greaterThanOrEqualTo(-0.01));
    expect(scrollPosition(tester).pixels, 0);
  });
}

/// 相连轮廓中水滴上方细颈的最窄全宽（用于校验比例缩放）。
double _minNeckFullWidth(LiquidPose pose) {
  final half = pose.halfPoints;
  expect(half, isNotNull);
  expect(half!.length, greaterThan(4));
  var minWidth = double.infinity;
  for (final pt in half) {
    if (pt.dy > 5 && pt.dy < pose.dropCenterY) {
      final width = -pt.dx * 2;
      if (width < minWidth) minWidth = width;
    }
  }
  return minWidth;
}
