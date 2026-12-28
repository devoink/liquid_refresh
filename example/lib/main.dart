import "package:material_ui/material_ui.dart";

import "liquid_refresh_demo_page.dart";

void main() {
  runApp(const LiquidRefreshExampleApp());
}

class LiquidRefreshExampleApp extends StatelessWidget {
  const LiquidRefreshExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Liquid Refresh Demo",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1677FF)),
      ),
      home: const LiquidRefreshDemoPage(),
    );
  }
}
