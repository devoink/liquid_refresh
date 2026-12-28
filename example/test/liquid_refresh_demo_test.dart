import "package:liquid_refresh/liquid_refresh.dart";
import "package:liquid_refresh_example/liquid_refresh_demo_page.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";

void main() {
  testWidgets("Demo 页面包含可滚动列表与参数设置面板", (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LiquidRefreshDemoPage()));
    await tester.pumpAndSettle();

    expect(find.text("Liquid Pull-to-Refresh"), findsOneWidget);
    expect(find.byType(LiquidRefreshIndicator), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>("liquid-demo-item-1")),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.text("视觉与动画参数"), findsOneWidget);
    expect(find.text("触发阈值"), findsOneWidget);
    expect(find.text("下拉阻尼"), findsOneWidget);

    // 关闭设置面板，确认返回列表。
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text("视觉与动画参数"), findsNothing);
  });
}
