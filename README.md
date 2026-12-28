<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/header-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/header-light.png" />
    <img src="assets/header-light.png" alt="liquid_refresh — 液态水滴融合风格的 Flutter 下拉刷新组件" width="520" />
  </picture>
</p>

<p align="center">
  <a href="https://github.com/devoink/liquid_refresh/actions/workflows/ci.yml">
    <img src="https://github.com/devoink/liquid_refresh/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <a href="https://github.com/devoink/liquid_refresh/actions/workflows/deploy-web.yml">
    <img src="https://github.com/devoink/liquid_refresh/actions/workflows/deploy-web.yml/badge.svg" alt="Deploy Web Example" />
  </a>
  <a href="https://devoink.github.io/liquid_refresh/">
    <img src="https://img.shields.io/badge/demo-GitHub%20Pages-399BFD?logo=githubpages&logoColor=white" alt="Live Demo" />
  </a>
  <a href="https://flutter.dev">
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.47-02569B?logo=flutter&logoColor=white" alt="Flutter >= 3.47" />
  </a>
  <a href="https://dart.dev">
    <img src="https://img.shields.io/badge/Dart-%5E3.13-0175C2?logo=dart&logoColor=white" alt="Dart ^3.13" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-22C55E" alt="MIT License" />
  </a>
</p>

顶部液面与圆形水滴通过连续曲率轮廓连接，下拉时拉出细颈、到达阈值后水滴分离并在水滴内展示图标，刷新结束后通过细颈重新融合并收回顶部。纯色填充，无渐变、无阴影。

## 特性

- 有机液态轮廓：曲率连续的顶部液面、细颈与圆形水滴融合。
- 完整状态机：`idle → detaching → refreshing → success/failure → returning → idle`。
- 水滴图标：下拉显示向下箭头，达到阈值翻转向上，刷新中旋转圆环，完成后显示成功/失败图标。
- 状态文案：下方依次展示「下拉刷新」「松开刷新」「正在刷新...」「刷新完成」。
- 占位高度：刷新期间列表保持在刷新组件下方，结束后随水滴收回平滑回到顶部。
- 纯色样式：`LiquidRefreshStyle.ocean`（海洋蓝）、`brand`（品牌红）、`onPrimary`（白色液体），也可自定义配色。
- 宽屏一致：几何按 420 的设计宽度上限收敛并居中，平板 / 桌面窗口下细颈比例与水滴分离距离和手机保持一致。
- 高度可配置：触发阈值、最大下拉距离、阻尼、水滴尺寸、细颈拉长、动画时长、文案和配色等。

## 环境要求

- Flutter `>= 3.47.0`
- Dart SDK `^3.13.0`

组件基于官方 Material UI 包 `material_ui` 实现（Flutter 3.47+ 已将 Material 拆分为独立包）。

## 安装

```yaml
dependencies:
  liquid_refresh:
    git:
      url: https://github.com/devoink/liquid_refresh.git
      ref: main
```

或使用本地路径依赖：

```yaml
dependencies:
  liquid_refresh:
    path: ../liquid_refresh
```

## 使用

```dart
import 'package:liquid_refresh/liquid_refresh.dart';
import 'package:material_ui/material_ui.dart';

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  Future<LiquidRefreshResult> _refresh() async {
    try {
      await loadFeed();
      return LiquidRefreshResult.success;
    } catch (_) {
      return LiquidRefreshResult.failure;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LiquidRefreshIndicator(
      onRefresh: _refresh,
      config: const LiquidRefreshConfig(
        style: LiquidRefreshStyle.ocean,
      ),
      slivers: [
        SliverList.builder(
          itemCount: 60,
          itemBuilder: (_, i) => ListTile(title: Text('item $i')),
        ),
      ],
    );
  }
}
```

### 下拉时露出页面背景

页面从屏幕顶部开始（如全屏插画背景）时，可传入 `overscrollDecoration`，下拉露出的区域会使用相同背景绘制：

```dart
LiquidRefreshIndicator(
  onRefresh: _refresh,
  overscrollDecoration: const BoxDecoration(color: Color(0xFFF04442)),
  slivers: [...],
)
```

### 自定义全部参数

```dart
LiquidRefreshConfig(
  triggerThreshold: 84,
  maxPullDistance: 170,
  damping: 0.95,
  bulbRadius: 20,           // 水滴半径（px，默认直径 40px；细颈/下探比例随其等比缩放）
  neckExtraLength: 8,       // 细颈额外拉长距离（px，分离时水滴额外下探的像素）
  topWidthScale: 0.5,       // 顶部液态主体 / 残液浅弧宽度比例（1.0 横贯屏幕）
  restFlankY: 4,
  settleGap: 8,
  settleCenterY: null,      // 为空时自动对齐阈值分离瞬间的水滴位置
  detachDuration: Duration(milliseconds: 480),
  returnDuration: Duration(milliseconds: 560),
  cancelReturnDuration: Duration(milliseconds: 360),
  holdReleaseDuration: Duration(milliseconds: 280),
  refreshIconPeriod: Duration(milliseconds: 850),
  minimumRefreshDuration: Duration(milliseconds: 420),
  successDuration: Duration(milliseconds: 380),
  failureDuration: Duration(milliseconds: 650),
  showResultIcons: true,
  enableHaptics: true,
  indicatorHeight: 400,
  style: LiquidRefreshStyle.ocean,
)
```

## 在组件内使用

`LiquidRefreshIndicator` 本身是 `CustomScrollView` 容器，直接替代页面中的 `CustomScrollView`：

```dart
LiquidRefreshIndicator(
  onRefresh: _refresh,
  slivers: [
    // 任意 Sliver 列表
  ],
)
```

如果页面顶部还有独立标题栏（不在滚动视图内），可将其放在 `Column` 中，下方用 `Expanded` 包裹 `LiquidRefreshIndicator`；此时顶部占位会保留完整高度。若滚动视图从屏幕最顶端开始，会自动扣除页面内容的 `SafeArea` 顶部留白，避免重复空白。

## API

| 类型 | 说明 |
| --- | --- |
| `LiquidRefreshIndicator` | 下拉刷新容器组件，接收 `onRefresh` 与 `slivers` |
| `LiquidRefreshConfig` | 几何、动画、触发阈值与样式配置 |
| `LiquidRefreshStyle` | 纯色填充与图标配色，内置 `ocean` / `brand` / `onPrimary` |
| `LiquidRefreshResult` | 刷新结果：`success` / `failure` / `cancel` |
| `LiquidRefreshPhase` | 刷新阶段：`idle` / `detaching` / `refreshing` / `success` / `failure` / `returning` |

`onRefresh` 返回 `Future<LiquidRefreshResult>`；抛出异常时按 `failure` 处理。

## 运行示例

```bash
cd example
flutter run            # 默认设备
flutter run -d macos   # macOS 桌面
flutter run -d chrome  # 浏览器
```

示例页支持 macOS / Android / Web，提供长列表 / 短列表 / 空列表场景，以及参数设置面板，可实时调整阈值、阻尼、尺寸、配色和结果类型。

在线体验（GitHub Pages）：<https://devoink.github.io/liquid_refresh/>

## 本地开发与测试

```bash
flutter pub get
flutter analyze
flutter test

cd example
flutter pub get
flutter test
```

CI（GitHub Actions）会自动运行 `flutter analyze`、`dart format` 检查、包测试与示例测试；推送到 `main` 后还会自动构建并发布 Web 示例到 GitHub Pages。

## 许可证

MIT License，见 [LICENSE](LICENSE)。
