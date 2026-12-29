import "package:liquid_refresh/liquid_refresh.dart";
import "package:material_ui/material_ui.dart";

enum _DemoScenario { longList, shortList, empty }

/// 液态下拉刷新独立演示页：
/// - 支持长列表 / 短列表 / 空列表三种滚动场景；
/// - 可在底部设置面板实时调整触发阈值、阻尼、尺寸、时长与配色；
/// - 可选择刷新成功 / 失败 / 取消结果，验证完整状态机。
class LiquidRefreshDemoPage extends StatefulWidget {
  const LiquidRefreshDemoPage({super.key});

  @override
  State<LiquidRefreshDemoPage> createState() => _LiquidRefreshDemoPageState();
}

class _LiquidRefreshDemoPageState extends State<LiquidRefreshDemoPage> {
  static const Color _accent = Color(0xFF1677FF);
  static const Color _ink = Color(0xFF0F172A);
  static const Color _muted = Color(0xFF64748B);
  static const Color _line = Color(0xFFE5EAF2);
  static const Color _surface = Color(0xFFF5F7FB);

  LiquidRefreshConfig _config = const LiquidRefreshConfig();
  _DemoScenario _scenario = _DemoScenario.longList;
  LiquidRefreshResult _resultMode = LiquidRefreshResult.success;

  final ValueNotifier<String> _status = ValueNotifier<String>("下拉试试");

  String _lastResultLabel = "";

  @override
  void dispose() {
    _status.dispose();
    super.dispose();
  }

  Color get _pageBackground {
    if (_config.style == LiquidRefreshStyle.onPrimary) {
      return const Color(0xFFE60012);
    }
    if (_config.style == LiquidRefreshStyle.brand) {
      return const Color(0xFFFFF6F6);
    }
    return _surface;
  }

  Color get _foreground =>
      _config.style == LiquidRefreshStyle.onPrimary ? Colors.white : _ink;

  Future<LiquidRefreshResult> _handleRefresh() async {
    final mode = _resultMode;
    final delay = mode == LiquidRefreshResult.cancel
        ? const Duration(milliseconds: 900)
        : const Duration(milliseconds: 1500);
    await Future<void>.delayed(delay);
    _lastResultLabel = switch (mode) {
      LiquidRefreshResult.success => "上次：刷新成功",
      LiquidRefreshResult.failure => "上次：刷新失败",
      LiquidRefreshResult.cancel => "上次：已取消",
    };
    return mode;
  }

  void _onPhaseChanged(LiquidRefreshPhase phase) {
    switch (phase) {
      case LiquidRefreshPhase.idle:
        _status.value = _lastResultLabel.isEmpty ? "下拉试试" : _lastResultLabel;
      case LiquidRefreshPhase.detaching:
        _status.value = "水滴分离中…";
      case LiquidRefreshPhase.refreshing:
        _status.value = "刷新中…";
      case LiquidRefreshPhase.success:
        _status.value = "刷新成功";
      case LiquidRefreshPhase.failure:
        _status.value = "刷新失败";
      case LiquidRefreshPhase.returning:
        _status.value = "回归中…";
    }
  }

  Future<void> _openSettings() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void apply(LiquidRefreshConfig next) {
              setState(() => _config = next);
              setSheetState(() {});
            }

            final sheetHeight = MediaQuery.sizeOf(context).height * 0.82;
            return Container(
              height: sheetHeight,
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            "视觉与动画参数",
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => apply(const LiquidRefreshConfig()),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text("恢复默认"),
                          style: TextButton.styleFrom(
                            foregroundColor: _accent,
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                      children: [
                        _sectionTitle("配色风格"),
                        _ChoiceRow<LiquidRefreshStyle>(
                          values: const [
                            LiquidRefreshStyle.ocean,
                            LiquidRefreshStyle.brand,
                            LiquidRefreshStyle.onPrimary,
                          ],
                          selected: _config.style,
                          labelOf: (style) => switch (style) {
                            LiquidRefreshStyle.ocean => "海洋蓝",
                            LiquidRefreshStyle.brand => "品牌红",
                            _ => "白色液体",
                          },
                          accent: _accent,
                          onChanged: (style) =>
                              apply(_config.copyWith(style: style)),
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle("滚动场景（关闭面板后生效）"),
                        _ChoiceRow<_DemoScenario>(
                          values: _DemoScenario.values,
                          selected: _scenario,
                          labelOf: (scenario) => switch (scenario) {
                            _DemoScenario.longList => "长列表",
                            _DemoScenario.shortList => "短列表",
                            _DemoScenario.empty => "空列表",
                          },
                          accent: _accent,
                          onChanged: (scenario) {
                            setState(() => _scenario = scenario);
                            setSheetState(() {});
                          },
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle("刷新结果"),
                        _ChoiceRow<LiquidRefreshResult>(
                          values: const [
                            LiquidRefreshResult.success,
                            LiquidRefreshResult.failure,
                            LiquidRefreshResult.cancel,
                          ],
                          selected: _resultMode,
                          labelOf: (result) => switch (result) {
                            LiquidRefreshResult.success => "成功",
                            LiquidRefreshResult.failure => "失败",
                            LiquidRefreshResult.cancel => "取消",
                          },
                          accent: _accent,
                          onChanged: (result) =>
                              setSheetState(() => _resultMode = result),
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle("几何与物理"),
                        _DemoSlider(
                          label: "触发阈值",
                          valueText: "${_config.triggerThreshold.round()} px",
                          value: _config.triggerThreshold,
                          min: 48,
                          max: 140,
                          divisions: 23,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              triggerThreshold: v.roundToDouble(),
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "下拉阻尼",
                          valueText: _config.damping.toStringAsFixed(2),
                          value: _config.damping,
                          min: 0.5,
                          max: 1.3,
                          divisions: 16,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(damping: (v * 20).round() / 20),
                          ),
                        ),
                        _DemoSlider(
                          label: "最大下拉距离",
                          valueText: "${_config.maxPullDistance.round()} px",
                          value: _config.maxPullDistance,
                          min: 120,
                          max: 200,
                          divisions: 16,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              maxPullDistance: v.roundToDouble(),
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "水滴半径",
                          valueText: "${_config.bulbRadius.round()} px",
                          value: _config.bulbRadius,
                          min: 4,
                          max: 40,
                          divisions: 36,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(bulbRadius: v.roundToDouble()),
                          ),
                        ),
                        _DemoSlider(
                          label: "细颈拉长",
                          valueText: "${_config.neckExtraLength.round()} px",
                          value: _config.neckExtraLength,
                          min: 0,
                          max: 30,
                          divisions: 30,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              neckExtraLength: v.roundToDouble(),
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "顶部液面宽度",
                          valueText:
                              "${(_config.topWidthScale * 100).round()}%",
                          value: _config.topWidthScale,
                          min: 0.2,
                          max: 1.0,
                          divisions: 16,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              topWidthScale: (v * 20).round() / 20,
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "残液弧深",
                          valueText: "${_config.restFlankY.round()} px",
                          value: _config.restFlankY,
                          min: 1,
                          max: 12,
                          divisions: 11,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(restFlankY: v.roundToDouble()),
                          ),
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle("动画时长"),
                        _DemoSlider(
                          label: "分离动画",
                          valueText:
                              "${_config.detachDuration.inMilliseconds} ms",
                          value: _config.detachDuration.inMilliseconds
                              .toDouble(),
                          min: 200,
                          max: 800,
                          divisions: 12,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              detachDuration: Duration(milliseconds: v.round()),
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "回归动画",
                          valueText:
                              "${_config.returnDuration.inMilliseconds} ms",
                          value: _config.returnDuration.inMilliseconds
                              .toDouble(),
                          min: 300,
                          max: 1000,
                          divisions: 14,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              returnDuration: Duration(milliseconds: v.round()),
                            ),
                          ),
                        ),
                        _DemoSlider(
                          label: "图标旋转周期",
                          valueText:
                              "${_config.refreshIconPeriod.inMilliseconds} ms",
                          value: _config.refreshIconPeriod.inMilliseconds
                              .toDouble(),
                          min: 450,
                          max: 1600,
                          divisions: 23,
                          accent: _accent,
                          onChanged: (v) => apply(
                            _config.copyWith(
                              refreshIconPeriod: Duration(
                                milliseconds: v.round(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _line),
                          ),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "震动反馈",
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: _ink,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      "达到阈值时触发轻微震动",
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: _config.enableHaptics,
                                activeTrackColor: _accent,
                                onChanged: (v) =>
                                    apply(_config.copyWith(enableHaptics: v)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: _muted,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  List<Widget> _buildSlivers() {
    final foreground = _foreground;
    final isRed = _config.style == LiquidRefreshStyle.onPrimary;
    final secondary = isRed ? Colors.white.withValues(alpha: 0.82) : _muted;
    final topInset = MediaQuery.maybeOf(context)?.padding.top ?? 0.0;

    final header = SliverToBoxAdapter(
      child: Padding(
        // 液态刷新从页面最顶端生长，标题区需要让出状态栏高度。
        padding: EdgeInsets.fromLTRB(20, topInset + 8, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 页面标题随列表一起被液态组件推下，不再固定遮挡在顶部。
            Text(
              "Liquid Pull-to-Refresh",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
            const SizedBox(height: 2),
            ValueListenableBuilder<String>(
              valueListenable: _status,
              builder: (context, value, _) {
                return Text(
                  value,
                  style: TextStyle(
                    fontSize: 12,
                    color: foreground.withValues(alpha: 0.72),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            Text(
              switch (_scenario) {
                _DemoScenario.longList => "长列表 · 可滚动测试",
                _DemoScenario.shortList => "短列表 · 少量内容",
                _DemoScenario.empty => "空列表 · 仍可下拉",
              },
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "从页面顶部向下拖动，达到阈值后松手，观察液体收窄、水滴分离与回归。",
              style: TextStyle(fontSize: 13, height: 1.5, color: secondary),
            ),
          ],
        ),
      ),
    );

    switch (_scenario) {
      case _DemoScenario.longList:
        return [
          header,
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _DemoListItem(index: index + 1),
                childCount: 56,
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ];
      case _DemoScenario.shortList:
        return [
          header,
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _DemoListItem(index: index + 1),
                childCount: 3,
              ),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Text(
                  "列表很短，但顶部向下拖动依然可以触发刷新。",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: secondary),
                ),
              ),
            ),
          ),
        ];
      case _DemoScenario.empty:
        return [
          header,
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: isRed
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isRed
                              ? Colors.white.withValues(alpha: 0.3)
                              : _line,
                        ),
                      ),
                      child: Icon(
                        Icons.inbox_outlined,
                        size: 34,
                        color: isRed ? Colors.white : _muted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      "这里还没有内容",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "在空列表状态下从顶部下拉，同样可以测试完整的液态刷新流程。",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final background = _pageBackground;
    final foreground = _foreground;

    return Scaffold(
      backgroundColor: background,
      // 不再使用 AppBar：液态下拉刷新占据页面最顶端，标题随内容一起移动。
      body: Stack(
        children: [
          LiquidRefreshIndicator(
            key: ValueKey<_DemoScenario>(_scenario),
            config: _config,
            onRefresh: _handleRefresh,
            onPhaseChanged: _onPhaseChanged,
            overscrollDecoration: BoxDecoration(color: background),
            slivers: _buildSlivers(),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, right: 6),
                child: IconButton(
                  onPressed: _openSettings,
                  tooltip: "参数设置",
                  icon: Icon(Icons.tune, color: foreground),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoListItem extends StatelessWidget {
  const _DemoListItem({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final number = index.toString().padLeft(2, "0");
    return Container(
      key: ValueKey<String>("liquid-demo-item-$index"),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5EAF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1677FF),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "列表项 $number",
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  "向上滚动浏览，回到顶部后再下拉刷新",
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 20, color: Color(0xFFCBD5E1)),
        ],
      ),
    );
  }
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.accent,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final Color accent;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: value == selected ? accent : const Color(0xFFE9EEF6),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                labelOf(value),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: value == selected
                      ? Colors.white
                      : const Color(0xFF334155),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DemoSlider extends StatelessWidget {
  const _DemoSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.accent,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Color accent;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, max);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Text(
                valueText,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1677FF),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: accent,
              inactiveTrackColor: const Color(0xFFDCE4EF),
              thumbColor: accent,
              overlayColor: accent.withValues(alpha: 0.14),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            ),
            child: Slider(
              value: clamped,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
