import 'package:flutter_test/flutter_test.dart';
import 'package:lume_stock/main.dart';
import 'package:lume_stock/screens/stock_screen.dart';
import 'package:lume_stock/tabs/scan_tab.dart';
import 'package:lume_stock/services/data_models.dart';
import 'package:material_ui/material_ui.dart';

StockSignal _sig(
  String code,
  String name,
  double close,
  double change,
  List<String> signals,
) {
  return StockSignal(
    code,
    name,
    '其他',
    1e9,
    close,
    change,
    50.0,
    '中性',
    '多头',
    '中性',
    -40.0,
    '中性',
    '中性',
    '中性',
    signals,
    signals.length,
  );
}

void main() {
  testWidgets('扫描页注入桩：首帧加载 → 渲染信号列表', (tester) async {
    final stocks = [
      _sig('300308', '中际旭创', 409.6, -6.91, ['威廉超卖']),
      _sig('002384', '东山精密', 72.85, -9.59, ['KDJ死叉', 'OBV放量']),
      _sig('600519', '贵州茅台', 1500.0, 1.2, ['MACD金叉']),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScanTab(
            loader: () async => stocks,
            watchLoader: () async => {},
          ),
        ),
      ),
    );
    // 首帧：加载中。
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // 桩返回立即完成 → 渲染列表。
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('中际旭创'), findsOneWidget);
    expect(find.text('东山精密'), findsOneWidget);
    expect(find.text('贵州茅台'), findsOneWidget);
    expect(find.textContaining('样本 3 只'), findsOneWidget);
  });

  testWidgets('个股详情页注入桩：渲染绩效与信号卡', (tester) async {
    final d = StockDetail.fromMap({
      'ok': true,
      'code': '300308',
      'name': '中际旭创',
      'sector': '其他',
      'latest': '2026-12-07',
      'dates': ['2026-12-04', '2026-12-07'],
      'open': [400.0, 405.0],
      'high': [412.0, 409.6],
      'low': [398.0, 402.0],
      'volume': [1000.0, 1200.0],
      'close': [400.0, 409.6],
      'ma5': [null, 405.0],
      'ma20': [null, 398.0],
      'ma60': [null, null],
      'rsi': [null, 38.2],
      'kdj': {
        'rsv': [90.0, 88.0],
        'k': [88.0, 89.0],
        'd': [87.0, 88.0],
        'j': [89.0, 91.0],
      },
      'macd': {
        'dif': [1.0, 1.2],
        'dea': [0.9, 1.0],
        'hist': [0.1, 0.2],
      },
      'boll': {
        'mid': [400.0, 401.0],
        'upper': [420.0, 421.0],
        'lower': [380.0, 381.0],
      },
      'atr': [null, 8.0],
      'obv': [100.0, 120.0],
      'williams_r': [null, -80.0],
      'verdict': {
        'signals': ['威廉超卖'],
        'rsi': 38.2,
        'rsi_state': '中性',
        'macd_state': '多头',
        'kdj_state': '中性',
        'williams_r': -80.0,
        'will_state': '超卖',
        'obv_state': '中性',
        'boll_state': '中性',
      },
      'perf': {
        'close': 409.6,
        'change_pct': 2.4,
        'ret_5d': -23.04,
        'ret_20d': -9.39,
        'high_60d': 974.99,
        'low_60d': 377.96,
        'volatility_20d': 7.96,
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StockScreen(code: '300308', loader: (_) async => d),
      ),
    );
    await tester.pumpAndSettle();
    // 首屏顶部：AppBar 标题 + 绩效卡收盘价。
    expect(find.textContaining('中际旭创'), findsOneWidget);
    expect(find.text('409.60'), findsOneWidget);
    // 下方信号卡（ListView 懒加载，滚动到可见再断言）。
    await tester.scrollUntilVisible(
      find.text('当日信号'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('当日信号'), findsOneWidget);
    expect(find.textContaining('威廉超卖'), findsWidgets);
  });

  testWidgets('App 入口：main() 存在且外壳可构建', (tester) async {
    // 拆分 main.dart 时曾漏掉顶层 main()，analyze 与既有测试都没发现，
    // 直到真机启动才暴露（isolate 起不来）。这条测试专门守住入口。
    await tester.pumpWidget(const LumeStockApp());
    expect(find.byType(HomeShell), findsOneWidget);
  });
}
