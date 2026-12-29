/// 液态水滴风格下拉刷新组件（Liquid Pull-to-Refresh）。
///
/// 公开 API：
/// - [LiquidRefreshIndicator]：可复用的下拉刷新容器组件；
/// - [LiquidRefreshConfig]：触发阈值、最大距离、阻尼、动画时长、几何参数与配色；
/// - [LiquidRefreshStyle]：纯色填充与图标配色；
/// - [LiquidRefreshResult]：成功 / 失败 / 取消结果；
/// - [LiquidRefreshPhase]：阶段状态。
library;

export "src/liquid_refresh_config.dart";
export "src/liquid_refresh_geometry.dart" show liquidRefreshHoldHeight;
export "src/liquid_refresh_indicator.dart";
