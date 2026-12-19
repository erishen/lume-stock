import 'package:flutter_test/flutter_test.dart';
import 'package:lume_stock/services/data_models.dart';
import 'package:lume_stock/tabs/about_tab.dart';
import 'package:lume_stock/tabs/compare_tab.dart';
import 'package:lume_stock/tabs/pit_tab.dart';
import 'package:lume_stock/tabs/sector_tab.dart';
import 'package:lume_stock/tabs/strategy_tab.dart';
import 'package:lume_stock/tabs/track_tab.dart';
import 'package:lume_stock/widgets/charts.dart';
import 'package:material_ui/material_ui.dart';

/// 各 Tab 的渲染冒烟测试：注入固定数据，断言关键字段真的画出来了。
/// 真实 LumeEngine 不参与（那需要 lume-core 二进制与数据文件），
/// 这里只守住「数据 → UI」这一段，防止拆分/重构时把渲染逻辑改坏。

StockSignal _sig(String code, String name) => StockSignal(
  code,
  name,
  '其他',
  1e9,
  10.0,
  1.0,
  50.0,
  '中性',
  '多头',
  '中性',
  -40.0,
  '中性',
  '中性',
  '中性',
  const [],
  0,
);

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('SectorTab：渲染板块名与样本数', (tester) async {
    final data = SectorData.fromMap({
      'ok': true,
      'latest': '2026-12-07',
      'count': 1,
      'sectors': [
        {
          'sector': '半导体',
          'n': 7,
          'avg_change_pct': -1.2,
          'avg_ret_5d': 3.5,
          'avg_ret_20d': 10.34,
          'top': [
            {'code': 'c1', 'name': '香农芯创', 'close': 60.0, 'change_pct': 1.08},
          ],
        },
      ],
    });
    await tester.pumpWidget(_host(SectorTab(loader: () async => data)));
    await tester.pump();
    expect(find.text('半导体'), findsOneWidget);
    expect(find.text('7 只'), findsOneWidget);
  });

  testWidgets('TrackTab：渲染信号名与触发次数', (tester) async {
    final data = TrackData.fromMap({
      'ok': true,
      'latest': '2026-12-07',
      'count': 1,
      'signals': [
        {
          'name': '破上轨',
          'n': 66,
          'win_rate': 54.55,
          'avg_fwd5': 7.39,
          'best': 30.0,
          'worst': -5.0,
        },
      ],
    });
    await tester.pumpWidget(_host(TrackTab(loader: () async => data)));
    await tester.pump();
    expect(find.text('破上轨'), findsOneWidget);
  });

  testWidgets('StrategyTab：渲染 IC 与收益统计', (tester) async {
    final data = StrategyData.fromMap({
      'ok': true,
      'latest': '2026-12-07',
      'n_train': 756,
      'n_test': 504,
      'top_n': 5,
      'ic': 0.0601,
      'metrics': {
        'days': 14,
        'win_rate': 57.14,
        'total_ret': 26.76,
        'bench_ret': 9.21,
        'max_drawdown': 6.55,
        'daily_avg': 1.79,
        'daily_bench': 0.74,
      },
      'equity': [
        {'t': 40, 'nav': 1.02, 'bench': 1.01},
        {'t': 54, 'nav': 1.2676, 'bench': 1.0921},
      ],
    });
    await tester.pumpWidget(_host(StrategyTab(loader: () async => data)));
    await tester.pump();
    expect(find.textContaining('IC'), findsWidgets);
  });

  testWidgets('PitTab：渲染 PIT 回测标题与结果', (tester) async {
    final data = PitLowturnData.fromMap({
      'ok': true,
      'mode': 'pit_lowturn',
      'universe': 488,
      'top_n': 5,
      'rebal': 10,
      'cost_bps': 10,
      'n_days': 72,
      'total_ret': 53.8128,
      'bench_ret': 72.4798,
      'max_dd': -10.9821,
      'win_rate': 52.7778,
      'eq': [
        {'t': 20, 'nav': 0.9925, 'bench': 0.9665},
        {'t': 40, 'nav': 1.0239, 'bench': 0.9279},
      ],
    });
    await tester.pumpWidget(_host(PitTab(loader: () async => data)));
    await tester.pump();
    expect(find.textContaining('PIT 低换手回测'), findsOneWidget);
  });

  testWidgets('CompareTab：股票池就绪后渲染 3 个选择器与对比按钮', (tester) async {
    final pool = [
      _sig('600839', '四川长虹'),
      _sig('600410', '华胜天成'),
      _sig('300308', '中际旭创'),
      _sig('002384', '东山精密'),
    ];
    await tester.pumpWidget(_host(CompareTab(poolLoader: () async => pool)));
    await tester.pump();
    expect(find.text('对比'), findsOneWidget);
    expect(find.text('标的 1'), findsOneWidget);
    expect(find.text('标的 3'), findsOneWidget);
  });

  testWidgets('AboutTab：渲染引擎说明与免责声明', (tester) async {
    await tester.pumpWidget(_host(const AboutTab()));
    expect(find.text('计算引擎'), findsOneWidget);
    // 免责声明在列表底部，滚到底再断言。
    await tester.scrollUntilVisible(
      find.textContaining('免责声明'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('免责声明'), findsOneWidget);
  });

  testWidgets('CompareTab：点「对比」后渲染归一化曲线与逐股统计', (tester) async {
    final pool = [
      _sig('600839', '四川长虹'),
      _sig('600410', '华胜天成'),
      _sig('300308', '中际旭创'),
    ];
    final data = CompareData.fromMap({
      'ok': true,
      'latest': '2026-12-07',
      'dates': ['2026-11-03', '2026-12-07'],
      'series': [
        {
          'code': '600839',
          'name': '四川长虹',
          'sector': '制造',
          'values': [100.0, 133.429],
          'ret_5d': 5.0,
          'ret_20d': 82.64,
          'vol_20d': 5.31,
          'last': 9.26,
        },
      ],
    });
    await tester.pumpWidget(
      _host(
        CompareTab(
          poolLoader: () async => pool,
          compareLoader: (_) async => data,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('对比'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('归一化累计收益'), findsOneWidget);
    expect(find.byType(MultiSeriesChart), findsOneWidget);
    expect(find.textContaining('四川长虹'), findsWidgets);
  });

  // ── 错误态：loader 抛异常时应渲染 ErrorBox + 重试按钮，而不是白屏 ──

  testWidgets('SectorTab：loader 抛异常 → ErrorBox + 重试', (tester) async {
    await tester.pumpWidget(
      _host(SectorTab(loader: () async => throw Exception('板块加载失败'))),
    );
    await tester.pump();
    expect(find.textContaining('板块加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('TrackTab：loader 抛异常 → ErrorBox + 重试', (tester) async {
    await tester.pumpWidget(
      _host(TrackTab(loader: () async => throw Exception('追踪加载失败'))),
    );
    await tester.pump();
    expect(find.textContaining('追踪加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('StrategyTab：loader 抛异常 → ErrorBox + 重试', (tester) async {
    await tester.pumpWidget(
      _host(StrategyTab(loader: () async => throw Exception('策略加载失败'))),
    );
    await tester.pump();
    expect(find.textContaining('策略加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('PitTab：loader 抛异常 → ErrorBox + 重试', (tester) async {
    await tester.pumpWidget(
      _host(PitTab(loader: () async => throw Exception('PIT 加载失败'))),
    );
    await tester.pump();
    expect(find.textContaining('PIT 加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('CompareTab：poolLoader 抛异常 → ErrorBox + 重试', (tester) async {
    await tester.pumpWidget(
      _host(CompareTab(poolLoader: () async => throw Exception('股票池加载失败'))),
    );
    await tester.pump();
    expect(find.textContaining('股票池加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });
}
