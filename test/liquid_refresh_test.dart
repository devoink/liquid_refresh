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
    expect(capBounds.width, closeTo(215, 0.5));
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

  test("刷新结束水滴通过融合轮廓重新并入顶部再收回", () {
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

    // 等待阶段结束的瞬间细颈回接，水滴位置与尺寸保持连续。
    final beforeFuse = returning(0.219);
    final fuseStart = returning(0.221);
    expect(fuseStart.connected, isTrue);
    expect(fuseStart.dropCenterY, closeTo(beforeFuse.dropCenterY, 0.5));
    expect(fuseStart.dropRadius, closeTo(beforeFuse.dropRadius, 0.3));
    expect(fuseStart.residualDepth, closeTo(beforeFuse.residualDepth, 0.3));
    expect(fuseStart.iconOpacity, lessThan(0.01));

    // 融合起始时形成极细的液丝细颈，随后细颈逐渐变粗并收回水滴。
    double neckHalfWidth(LiquidPose pose) {
      final half = pose.halfPoints!;
      final cutY = pose.dropCenterY - pose.dropRadius * 0.5;
      var minHalf = double.infinity;
      for (final pt in half) {
        if (pt.dy < cutY && pt.dx.abs() < minHalf) {
          minHalf = pt.dx.abs();
        }
      }
      return minHalf;
    }

    final thinNeck = neckHalfWidth(fuseStart);
    expect(thinNeck, lessThan(2.5));
    final midFuse = returning(0.42);
    expect(midFuse.connected, isTrue);
    expect(neckHalfWidth(midFuse), greaterThan(thinNeck + 2.0));

    // 融合阶段同时保留顶部余液与相连颈部的有机轮廓。
    var sawNeckFusion = false;
    for (var i = 24; i <= 76; i++) {
      final pose = returning(i / 100);
      if (pose.connected &&
          (pose.halfPoints?.length ?? 0) > 4 &&
          pose.residualDepth > 0) {
        sawNeckFusion = true;
        break;
      }
    }
    expect(sawNeckFusion, isTrue);

    // 收尾阶段整条液面完全收回顶部视口之外。
    final end = returning(1);
    expect(end.connected, isTrue);
    expect(end.topTranslateY, lessThan(-end.residualDepth));
    expect(
      buildConnectedLiquidPath(width: width, pose: end).getBounds().bottom,
      lessThanOrEqualTo(0.01),
    );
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

    // 1.0 横贯屏幕：半宽 = 390 / 2 + 20 = 215。
    final full = settled(const LiquidRefreshConfig(topWidthScale: 1.0));
    expect(full.topHalfWidth, closeTo(215, 0.01));
    expect(
      buildResidualCapPath(width: width, pose: full).getBounds().width,
      closeTo(430, 0.5),
    );

    // 0.3 收窄顶部液面。
    final narrow = settled(const LiquidRefreshConfig(topWidthScale: 0.3));
    expect(narrow.topHalfWidth, closeTo(215 * 0.3, 0.01));
    expect(narrow.residualCurveHalfWidth, closeTo(215 * 0.3, 0.01));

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
