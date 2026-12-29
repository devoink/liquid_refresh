import "dart:math" as math;
import "dart:ui" show PointerDeviceKind;

import "package:flutter/foundation.dart";
import "package:flutter/services.dart";
import "package:flutter/widgets.dart";

import "liquid_refresh_config.dart";
import "liquid_refresh_geometry.dart";
import "liquid_refresh_painter.dart";

/// 刷新回调：返回本次刷新的结果（成功 / 失败 / 取消）。
typedef LiquidRefreshCallback = Future<LiquidRefreshResult> Function();

/// 记录当前这一次拖拽手势的状态。
/// 只有「从顶部开始、手指真正往下拖」的手势才允许顶部越界触发下拉刷新，
/// 惯性滑动到顶部、或从列表中间一路划到顶部都不允许越界。
class _PullGestureState {
  bool active = false;
  bool fromTop = false;

  /// 刷新进行中锁定顶部越界，避免用户继续下拉与占位回弹竞争。
  bool topLocked = false;

  /// 刷新进行中需要保留的顶部越界占位高度（为 null 表示正常回弹）。
  double? holdGap;

  /// 回归阶段由动画逐帧直接控制滚动位置（让内容随液体同步收回且不露出
  /// 视口底部空白），期间禁止物理回弹与用户拖拽干预。
  bool manualReturn = false;

  bool get allowTopOverscroll => active && fromTop && !topLocked;
}

/// 自定义 ScrollPhysics：
/// - 只在从顶部开始的真实拖拽中允许顶部越界；
/// - 松手后通过弹簧回弹到顶部，不使用惯性继续越界；
/// - 触发刷新后保持占位高度，刷新组件收回后再释放回弹。
class TopBouncePhysics extends BouncingScrollPhysics {
  // ignore: prefer_const_constructors_in_immutables
  TopBouncePhysics({super.parent}) : _gesture = _PullGestureState();

  const TopBouncePhysics._shared(this._gesture, {super.parent});

  final _PullGestureState _gesture;

  /// 刷新期间是否锁定顶部越界。
  bool get topLocked => _gesture.topLocked;
  set topLocked(bool value) => _gesture.topLocked = value;

  /// 触发刷新后列表需要保持的顶部占位高度；设为 null 恢复正常回弹。
  double? get holdGap => _gesture.holdGap;
  set holdGap(double? value) => _gesture.holdGap = value;

  /// 回归阶段是否由动画逐帧接管滚动位置。
  bool get manualReturn => _gesture.manualReturn;
  set manualReturn(bool value) => _gesture.manualReturn = value;

  @override
  TopBouncePhysics applyTo(ScrollPhysics? ancestor) {
    return TopBouncePhysics._shared(_gesture, parent: buildParent(ancestor));
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (_gesture.manualReturn) return 0.0;
    if (!_gesture.active) {
      _gesture.active = true;
      _gesture.fromTop = position.pixels <= position.minScrollExtent + 0.5;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    // 底部保持不回弹。
    if (value > position.pixels &&
        position.pixels >= position.maxScrollExtent) {
      return value - position.pixels;
    }
    if (position.pixels < position.maxScrollExtent &&
        position.maxScrollExtent < value) {
      return value - position.maxScrollExtent;
    }
    // 顶部只有在真正从顶部往下拖的手势里才允许越界，其余情况（惯性滑动到顶、
    // 从列表中间划到顶、松手后的回弹）一律夹在顶部，避免自动触发下拉刷新。
    if (!_gesture.allowTopOverscroll) {
      if (value < position.pixels &&
          position.pixels <= position.minScrollExtent) {
        return value - position.pixels;
      }
      if (value < position.minScrollExtent &&
          position.minScrollExtent < position.pixels) {
        return value - position.minScrollExtent;
      }
    }
    return 0;
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    // 松手后本次拖拽手势结束。
    _gesture.active = false;
    _gesture.fromTop = false;
    // 回归阶段滚动位置由动画逐帧控制，不启动物理回弹。
    if (_gesture.manualReturn) return null;

    final tolerance = toleranceFor(position);
    final hold = _gesture.holdGap;
    if (hold != null) {
      // 刷新期间保留占位高度：列表停在刷新组件下方，不直接弹回顶部。
      return ScrollSpringSimulation(
        BouncingScrollPhysics.rubberBandSpring,
        position.pixels,
        position.minScrollExtent - hold,
        0.0,
        tolerance: tolerance,
      );
    }
    if (position.pixels < position.minScrollExtent) {
      final returnVelocity = velocity > 0.0 ? velocity : 0.0;
      return ScrollSpringSimulation(
        BouncingScrollPhysics.rubberBandSpring,
        position.pixels,
        position.minScrollExtent,
        returnVelocity,
        tolerance: tolerance,
      );
    }
    if (position.pixels >= position.maxScrollExtent && velocity >= 0) {
      return null;
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

/// 顶部下拉时露出的背景延展，用绘制而不是布局，避免下拉过程触发布局刷新。
/// [boxPainter] 由外部按 [decoration] 缓存并负责释放，避免每帧重建。
class CpGapBackgroundPainter extends CustomPainter {
  CpGapBackgroundPainter({
    required this.gap,
    required this.boxPainter,
    required this.decoration,
    required this.textDirection,
  }) : super(repaint: gap);

  final ValueListenable<double> gap;
  final BoxPainter boxPainter;
  final Decoration decoration;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final extent = gap.value;
    if (extent <= 0.01) return;
    final paintSize = Size(size.width, math.min(extent, size.height));
    boxPainter.paint(
      canvas,
      Offset.zero,
      ImageConfiguration(size: paintSize, textDirection: textDirection),
    );
  }

  @override
  bool shouldRepaint(covariant CpGapBackgroundPainter oldDelegate) {
    return oldDelegate.gap != gap ||
        oldDelegate.boxPainter != boxPainter ||
        oldDelegate.decoration != decoration ||
        oldDelegate.textDirection != textDirection;
  }
}

/// 可复用的液态下拉刷新组件。
///
/// 作为滚动容器使用：包裹 [slivers]，内部由 [CustomScrollView] +
/// [TopBouncePhysics] 获取真实下拉越界距离，再由真实距离驱动液态轮廓；
/// 松手达到阈值后触发连接处收窄、水滴分离、图标旋转与弹性回归的完整状态机。
class LiquidRefreshIndicator extends StatefulWidget {
  const LiquidRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.slivers,
    this.config = const LiquidRefreshConfig(),
    this.overscrollDecoration,
    this.onPhaseChanged,
    this.physics,
    this.scrollCacheExtent = const ScrollCacheExtent.pixels(1400),
  });

  final LiquidRefreshCallback onRefresh;
  final List<Widget> slivers;
  final LiquidRefreshConfig config;

  /// 下拉时顶部露出的背景，用于和页面顶部内容（如首页插画背景）无缝衔接。
  final Decoration? overscrollDecoration;

  /// 阶段变化回调，便于外部联动（如展示日志或测试状态）。
  final ValueChanged<LiquidRefreshPhase>? onPhaseChanged;

  /// 可选的自定义滚动物理；默认使用 [TopBouncePhysics]。
  final ScrollPhysics? physics;

  final ScrollCacheExtent scrollCacheExtent;

  @override
  State<LiquidRefreshIndicator> createState() => _LiquidRefreshIndicatorState();
}

class _LiquidRefreshIndicatorState extends State<LiquidRefreshIndicator>
    with TickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late final TopBouncePhysics _physics = TopBouncePhysics(
    parent: const AlwaysScrollableScrollPhysics(),
  );

  late final AnimationController _detach;
  late final AnimationController _returnAnim;
  late final AnimationController _spin;
  late final AnimationController _resultAnim;

  /// 用控制器计时，保证阶段停留动画连续且组件销毁时自动取消。
  late final AnimationController _timing;

  /// 当前顶部越界距离，驱动背景与液态轮廓重绘，不触发整页重建。
  final ValueNotifier<double> _gap = ValueNotifier<double>(0);
  final ValueNotifier<double> _startGap = ValueNotifier<double>(0);
  final ValueNotifier<LiquidRefreshPhase> _phase =
      ValueNotifier<LiquidRefreshPhase>(LiquidRefreshPhase.idle);
  final ValueNotifier<LiquidRefreshResult?> _result =
      ValueNotifier<LiquidRefreshResult?>(null);

  bool _pulling = false;
  bool _armedHaptic = false;
  bool _refreshInFlight = false;

  /// 从 MediaQuery 读取的窗口宽度与顶部安全区，在 didChangeDependencies 中更新，
  /// 避免在滚动回调里查询 InheritedWidget 并注册额外依赖。
  double _mediaWidth = 0.0;
  double _mediaTopInset = 0.0;

  /// 占位高度缓存：拖拽越界期间每帧读取，但只在宽度、安全区、视口贴顶状态或配置变化时重算。
  double? _holdHeightCache;
  double? _holdWidthCache;
  double? _holdTopInsetCache;
  bool? _holdAtTopCache;

  /// 下拉露出背景的 BoxPainter 按 decoration 缓存，避免每帧创建与销毁。
  BoxPainter? _gapBoxPainter;
  Decoration? _gapBoxPainterDecoration;

  /// 文案 painter 持有用于复用的 TextPainter 缓存，在重建或销毁时释放。
  LiquidLabelPainter? _labelPainter;

  /// 视口贴顶时内容首部的安全区留白；仅在占位 / 内容下推时用于扣除，
  /// 避免状态栏留白被重复叠加到液态组件下方。
  double _resolveTopInsetTrim() {
    final topInset = _mediaTopInset;
    if (topInset <= 0.0) return 0.0;
    final box = context.findRenderObject();
    final atTop =
        box is! RenderBox ||
        !box.hasSize ||
        box.localToGlobal(Offset.zero).dy <= 0.5;
    return atTop ? topInset : 0.0;
  }

  /// 刷新组件区域的占位高度（顶部余液 + 水滴 + 下方文字）。
  double _holdHeight() {
    final width = context.size?.width ?? _mediaWidth;
    final topInset = _mediaTopInset;
    final box = context.findRenderObject();
    // 视口从屏幕最顶端开始时（box 缺失也按贴顶处理，与旧行为一致），
    // 内容首部通常自带 SafeArea 顶部留白，占位需扣除状态栏高度，避免重复叠加。
    final atTop =
        box is! RenderBox ||
        !box.hasSize ||
        box.localToGlobal(Offset.zero).dy <= 0.5;
    final cached = _holdHeightCache;
    if (cached != null &&
        _holdWidthCache == width &&
        _holdTopInsetCache == topInset &&
        _holdAtTopCache == atTop) {
      return cached;
    }

    final height = liquidRefreshHoldHeight(width: width, config: widget.config);
    final resolved = (atTop && topInset > 0.0)
        ? math.max(0.0, height - topInset)
        : height;
    _holdWidthCache = width;
    _holdTopInsetCache = topInset;
    _holdAtTopCache = atTop;
    _holdHeightCache = resolved;
    return resolved;
  }

  BoxPainter _resolveGapBoxPainter(Decoration decoration) {
    final cached = _gapBoxPainter;
    if (cached != null && _gapBoxPainterDecoration == decoration) {
      return cached;
    }
    cached?.dispose();
    final created = decoration.createBoxPainter(() {});
    _gapBoxPainter = created;
    _gapBoxPainterDecoration = decoration;
    return created;
  }

  @override
  void initState() {
    super.initState();
    final config = widget.config;
    _detach = AnimationController(vsync: this, duration: config.detachDuration);
    _returnAnim = AnimationController(
      vsync: this,
      duration: config.returnDuration,
    );
    _spin = AnimationController(
      vsync: this,
      duration: config.refreshIconPeriod,
    );
    _resultAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _timing = AnimationController(vsync: this);
    _returnAnim.addListener(_syncReturnScroll);
  }

  /// 回归阶段：按当前液态元素实际可见高度同步滚动越界，让内容区随液体
  /// 一起收回，同时保持 ScrollView 占满视口，避免平移整个视口露出底部空白。
  void _syncReturnScroll() {
    if (!mounted ||
        !_scroll.hasClients ||
        _phase.value != LiquidRefreshPhase.returning) {
      return;
    }
    final width = context.size?.width ?? _mediaWidth;
    final trim = _resolveTopInsetTrim();
    final clearance = math.max(
      0.0,
      liquidContentClearance(
            phase: LiquidRefreshPhase.returning,
            gap: 0,
            startGap: _startGap.value,
            detachProgress: _detach.value,
            returnProgress: _returnAnim.value,
            width: width,
            config: widget.config,
          ) -
          trim,
    );
    final position = _scroll.position;
    final target = position.minScrollExtent - clearance;
    if ((position.pixels - target).abs() > 0.01) {
      position.jumpTo(target);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mediaQuery = MediaQuery.maybeOf(context);
    _mediaWidth = mediaQuery?.size.width ?? 0.0;
    _mediaTopInset = mediaQuery?.padding.top ?? 0.0;
    _holdHeightCache = null;
  }

  @override
  void didUpdateWidget(covariant LiquidRefreshIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config != widget.config) {
      _holdHeightCache = null;
    }
    if (oldWidget.overscrollDecoration != widget.overscrollDecoration) {
      _gapBoxPainter?.dispose();
      _gapBoxPainter = null;
      _gapBoxPainterDecoration = null;
    }
    if (oldWidget.config.detachDuration != widget.config.detachDuration) {
      _detach.duration = widget.config.detachDuration;
    }
    if (oldWidget.config.returnDuration != widget.config.returnDuration) {
      _returnAnim.duration = widget.config.returnDuration;
    }
    if (oldWidget.config.refreshIconPeriod != widget.config.refreshIconPeriod) {
      _spin.duration = widget.config.refreshIconPeriod;
      if (_spin.isAnimating) {
        _spin.repeat();
      }
    }
  }

  @override
  void dispose() {
    _gapBoxPainter?.dispose();
    _gapBoxPainter = null;
    _gapBoxPainterDecoration = null;
    _labelPainter?.disposeCachedTextPainter();
    _labelPainter = null;
    _returnAnim.removeListener(_syncReturnScroll);
    _detach.dispose();
    _returnAnim.dispose();
    _spin.dispose();
    _resultAnim.dispose();
    _timing.dispose();
    _scroll.dispose();
    _gap.dispose();
    _startGap.dispose();
    _phase.dispose();
    _result.dispose();
    super.dispose();
  }

  Future<void> _wait(Duration duration) async {
    if (!mounted || duration <= Duration.zero) return;
    _timing.duration = duration;
    try {
      await _timing.forward(from: 0).orCancel;
    } on TickerCanceled {
      // 组件已销毁。
    }
  }

  void _setPhase(LiquidRefreshPhase next) {
    if (_phase.value == next) return;
    _phase.value = next;
    widget.onPhaseChanged?.call(next);
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final metrics = notification.metrics;
    final gap = metrics.pixels < 0 ? -metrics.pixels : 0.0;
    final trigger = widget.config.triggerThreshold;

    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null &&
          metrics.extentBefore <= 0.5 &&
          !_refreshInFlight) {
        _pulling = true;
        _armedHaptic = false;
      }
    } else if (notification is ScrollUpdateNotification) {
      if (_pulling && gap >= trigger) {
        if (!_armedHaptic) {
          _armedHaptic = true;
          if (widget.config.enableHaptics) {
            HapticFeedback.mediumImpact();
          }
        }
      } else if (gap < trigger * 0.86) {
        _armedHaptic = false;
      }
    }

    // 拖拽达到阈值时预先准备占位目标：松手触发刷新后由物理回弹保持该高度；
    // 若未达阈值或回拉到阈值以下则清除，保证正常回弹到顶部。
    if (_pulling && !_refreshInFlight) {
      if (gap >= trigger - 0.001) {
        _physics.holdGap = _holdHeight();
      } else {
        _physics.holdGap = null;
      }
    }

    if ((_gap.value - gap).abs() > 0.01) {
      _gap.value = gap;
    }
    return false;
  }

  /// 手指抬起时结算：达到阈值才触发刷新，未达到则让列表自然回弹。
  void _finishPull({bool cancel = false}) {
    if (!_pulling) return;
    _pulling = false;
    _armedHaptic = false;
    if (cancel || _refreshInFlight) {
      if (!_refreshInFlight) _physics.holdGap = null;
      return;
    }
    if (_gap.value >= widget.config.triggerThreshold) {
      _beginRefresh();
    } else {
      _physics.holdGap = null;
    }
  }

  Future<void> _beginRefresh() async {
    if (_refreshInFlight) return;
    _refreshInFlight = true;
    // 刷新与回归期间锁住顶部越界，避免继续下拉与占位回弹/收回动画竞争。
    _physics.topLocked = true;
    final config = widget.config;
    final start = math.max(config.triggerThreshold, _gap.value);
    _startGap.value = start;
    // 刷新期间保留刷新组件区域的占位高度，避免列表立即回到顶部。
    _physics.holdGap = _holdHeight();
    _result.value = null;
    _detach.value = 0;
    _returnAnim.duration = config.returnDuration;
    _returnAnim.value = 0;
    _resultAnim.value = 0;
    _spin.value = 0;
    _spin.repeat();
    _setPhase(LiquidRefreshPhase.detaching);

    // 立即开始刷新请求，不阻塞分离动画；任何异常按失败处理。
    final resultFuture = Future<LiquidRefreshResult>.sync(widget.onRefresh)
        .catchError((Object error, StackTrace stack) {
          if (kDebugMode) {
            debugPrint("[liquid_refresh] refresh failed: $error\n$stack");
          }
          return LiquidRefreshResult.failure;
        });

    try {
      await _detach.forward(from: 0).orCancel;
      if (!mounted) return;

      _setPhase(LiquidRefreshPhase.refreshing);
      final spinStarted = DateTime.now();
      final result = await resultFuture;
      if (!mounted) return;

      final elapsed = DateTime.now().difference(spinStarted);
      if (elapsed < config.minimumRefreshDuration) {
        await _wait(config.minimumRefreshDuration - elapsed);
        if (!mounted) return;
      }

      _spin.stop();
      if (result == LiquidRefreshResult.success ||
          result == LiquidRefreshResult.failure) {
        _result.value = result;
        _setPhase(
          result == LiquidRefreshResult.success
              ? LiquidRefreshPhase.success
              : LiquidRefreshPhase.failure,
        );
        if (config.showResultIcons) {
          _resultAnim.forward(from: 0);
        }
        await _wait(
          result == LiquidRefreshResult.success
              ? config.successDuration
              : config.failureDuration,
        );
        if (!mounted) return;
      } else {
        _result.value = null;
      }

      _setPhase(LiquidRefreshPhase.returning);
      // 回归阶段改由动画逐帧同步滚动位置：内容区随液态元素一起收回，
      // 且 ScrollView 始终占满视口，不会平移露出底部空白。
      _physics.manualReturn = true;
      _physics.holdGap = null;
      _returnAnim.duration = result == LiquidRefreshResult.cancel
          ? config.cancelReturnDuration
          : config.returnDuration;
      await _returnAnim.forward(from: 0).orCancel;
      if (!mounted) return;
      _physics.manualReturn = false;
      // 水滴融合收回后释放顶部占位高度，列表平滑回到顶部。
      await _releaseHold(config);
      if (!mounted) return;
    } on TickerCanceled {
      return;
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint("[liquid_refresh] unexpected error: $error\n$stack");
      }
    } finally {
      if (mounted) {
        // 异常路径下若占位尚未释放，先让列表回到顶部再结束刷新阶段。
        if (_physics.holdGap != null ||
            _physics.manualReturn ||
            (_scroll.hasClients &&
                _scroll.position.pixels <
                    _scroll.position.minScrollExtent - 0.5)) {
          await _releaseHold(config);
        }
        if (mounted) {
          _spin.stop();
          _spin.value = 0;
          _detach.value = 0;
          _resultAnim.value = 0;
          _result.value = null;
          _physics.holdGap = null;
          _physics.manualReturn = false;
          _physics.topLocked = false;
          // 先切回 idle 再清零回归进度，避免同步滚动监听把列表再次拉回占位。
          _setPhase(LiquidRefreshPhase.idle);
          _returnAnim.value = 0;
          _refreshInFlight = false;
        }
      }
    }
  }

  /// 释放刷新期间保留的顶部占位高度，列表平滑回到顶部。
  Future<void> _releaseHold(LiquidRefreshConfig config) async {
    _physics.holdGap = null;
    _physics.manualReturn = false;
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final target = position.minScrollExtent;
    if (position.pixels >= target - 0.5) return;
    try {
      await position.animateTo(
        target,
        duration: config.holdReleaseDuration,
        curve: Curves.easeOutCubic,
      );
    } on Object {
      // 滚动位置被手势打断时交由后续手势处理。
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final textDirection = Directionality.of(context);
    final decoration = widget.overscrollDecoration;
    // 桌面端默认的滚动行为不接受鼠标拖拽；这里补充 mouse 设备，
    // 让「按住鼠标往下拖」与触屏 / 触摸板一样可以驱动下拉刷新。
    final inheritedBehavior = ScrollConfiguration.of(context);
    final dragDevices = <PointerDeviceKind>{
      ...inheritedBehavior.dragDevices,
      PointerDeviceKind.mouse,
    };
    final scrollBehavior = inheritedBehavior.copyWith(dragDevices: dragDevices);
    // 重建时释放旧文案 painter 的 TextPainter 缓存，再创建新的缓存实例。
    _labelPainter?.disposeCachedTextPainter();
    _labelPainter = LiquidLabelPainter(
      config: config,
      gap: _gap,
      startGap: _startGap,
      phase: _phase,
      result: _result,
      detach: _detach,
      returnAnim: _returnAnim,
      resultAnim: _resultAnim,
    );
    final labelPainter = _labelPainter!;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (decoration != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: CpGapBackgroundPainter(
                    gap: _gap,
                    boxPainter: _resolveGapBoxPainter(decoration),
                    decoration: decoration,
                    textDirection: textDirection,
                  ),
                ),
              ),
            ),
          ),
        Listener(
          onPointerUp: (_) => _finishPull(),
          onPointerCancel: (_) => _finishPull(cancel: true),
          // 触控板双指手势抬起时发出的是 PointerPanZoomEndEvent，而不是
          // PointerUpEvent；不监听它会导致下拉后松手无法结算刷新。
          onPointerPanZoomEnd: (_) => _finishPull(),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth = constraints.maxWidth;
              return AnimatedBuilder(
                animation: Listenable.merge([
                  _gap,
                  _startGap,
                  _phase,
                  _detach,
                  _returnAnim,
                ]),
                // CustomScrollView 作为 child 只构建一次，动画帧仅更新位移。
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: ScrollConfiguration(
                    behavior: scrollBehavior,
                    child: CustomScrollView(
                      controller: _scroll,
                      physics: widget.physics ?? _physics,
                      scrollCacheExtent: widget.scrollCacheExtent,
                      slivers: widget.slivers,
                    ),
                  ),
                ),
                builder: (context, child) {
                  final gap = _gap.value;
                  final phase = _phase.value;
                  final trim = _resolveTopInsetTrim();
                  final clearance = math.max(
                    0.0,
                    liquidContentClearance(
                          phase: phase,
                          gap: gap,
                          startGap: _startGap.value,
                          detachProgress: _detach.value,
                          returnProgress: _returnAnim.value,
                          width: contentWidth,
                          config: config,
                        ) -
                        trim,
                  );
                  // 滚动越界已把内容推下 gap，这里补足液体 / 文案超出的部分，
                  // 让内容区始终紧贴液态指示器底部，不被悬浮层覆盖。
                  // 回归阶段由 _syncReturnScroll 直接驱动滚动位置，无需负向平移，
                  // 避免整个 ScrollView 上移后底部露出空白。
                  final push = math.max(0.0, clearance - gap);
                  return Transform.translate(
                    offset: Offset(0, push),
                    child: child,
                  );
                },
              );
            },
          ),
        ),
        Positioned(
          // 从视口最顶端（状态栏位置也算视口内）生长出来，顶部固定，
          // 底部水滴随下拉被拉下来，不被状态栏区域的背景挡住。
          top: 0,
          left: 0,
          right: 0,
          height: config.indicatorHeight,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: LiquidBodyPainter(
                          config: config,
                          gap: _gap,
                          startGap: _startGap,
                          phase: _phase,
                          detach: _detach,
                          returnAnim: _returnAnim,
                        ),
                      ),
                    ),
                    RepaintBoundary(child: CustomPaint(painter: labelPainter)),
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: LiquidIconPainter(
                          config: config,
                          gap: _gap,
                          startGap: _startGap,
                          phase: _phase,
                          result: _result,
                          detach: _detach,
                          returnAnim: _returnAnim,
                          resultAnim: _resultAnim,
                          spin: _spin,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
