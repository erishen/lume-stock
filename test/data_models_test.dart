import 'package:flutter_test/flutter_test.dart';
import 'package:lume_stock/services/data_models.dart';

void main() {
  group('StockSignal.fromMap', () {
    test('解析 universe 行（含信号/指标）', () {
      final s = StockSignal.fromMap({
        'code': '300308',
        'name': '中际旭创',
        'sector': '其他',
        'amount': 2.5e10,
        'close': 409.6,
        'change_pct': -6.91,
        'rsi': 38.3,
        'rsi_state': '中性',
        'macd_state': '多头',
        'kdj_state': '中性',
        'williams_r': -80.77,
        'will_state': '超卖',
        'obv_state': '中性',
        'boll_state': '中性',
        'signals': ['威廉超卖'],
        'signal_count': 1,
      });
      expect(s.code, '300308');
      expect(s.name, '中际旭创');
      expect(s.close, 409.6);
      expect(s.changePct, -6.91);
      expect(s.rsi, 38.3);
      expect(s.signals, ['威廉超卖']);
      expect(s.signalCount, 1);
      // score = signal_count * 10000 + |change_pct|
      expect(s.score, closeTo(10000 + 6.91, 1e-6));
    });

    test('NaN/Infinity/缺失字段安全降级', () {
      final s = StockSignal.fromMap({
        'code': '600000',
        'name': '浦发银行',
        'sector': '金融',
        'amount': 1.0,
        'close': 10.0,
        'change_pct': 0.0,
        'rsi': 'NaN', // 非法值 → null
        'rsi_state': '中性',
        'macd_state': '中性',
        'kdj_state': '中性',
        'williams_r': null,
        'will_state': '中性',
        'obv_state': '中性',
        'boll_state': '中性',
        'signals': [],
        'signal_count': 0,
      });
      expect(s.rsi, isNull);
      expect(s.williamsR, isNull);
      expect(s.signalCount, 0);
      expect(s.signals, isEmpty);
    });
  });

  group('StockDetail.fromMap', () {
    test('解析 stock.lume 输出（序列 + 指标 + 绩效）', () {
      final d = StockDetail.fromMap({
        'ok': true,
        'code': '300308',
        'name': '中际旭创',
        'sector': '其他',
        'latest': '2026-12-07',
        'dates': ['2026-12-04', '2026-12-07'],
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
      expect(d.code, '300308');
      expect(d.close.length, 2);
      expect(d.close[1], 409.6);
      expect(d.ma5[0], isNull);
      expect(d.rsi[1], 38.2);
      expect(d.kdj.k[1], 89.0);
      expect(d.macd.hist[1], 0.2);
      expect(d.boll.upper[1], 421.0);
      expect(d.verdict.signals, ['威廉超卖']);
      expect(d.verdict.willState, '超卖');
      expect(d.perf.ret5d, -23.04);
      expect(d.perf.volatility20d, 7.96);
    });

    test('解析 marks 并聚合买/卖点（买点优先、每日一次）', () {
      final d = StockDetail.fromMap({
        'ok': true,
        'code': '300308',
        'name': '中际旭创',
        'sector': '其他',
        'latest': '2026-12-07',
        'dates': ['2026-12-04', '2026-12-07'],
        'close': [400.0, 409.6],
        'open': [400.0, 405.0],
        'high': [412.0, 409.6],
        'low': [398.0, 402.0],
        'volume': [1000.0, 1200.0],
        'verdict': {
          'signals': [],
          'rsi_state': '中性',
          'macd_state': '中性',
          'kdj_state': '中性',
          'will_state': '中性',
          'obv_state': '中性',
          'boll_state': '中性',
        },
        'perf': {'close': 409.6, 'change_pct': 2.4},
        'marks': [
          {'i': 10, 'signal': 'MACD金叉'}, // 买点
          {'i': 10, 'signal': 'OBV放量'}, // 同日，非买点 → 不应成为卖点
          {'i': 20, 'signal': '破上轨'}, // 卖点
          {'i': 20, 'signal': 'RSI超买'}, // 同日重复卖点 → 去重
          {'i': 30, 'signal': '威廉超买'}, // 卖点
        ],
      });
      expect(d.marks.length, 5);
      expect(d.buyMarks, [10]);
      expect(d.sellMarks, [20, 30]); // i=20 无买点信号，算卖点；10 同日有买点不重复计卖点
    });
  });

  group('UniverseData.fromMap', () {
    test('解析 universe 输出', () {
      final u = UniverseData.fromMap({
        'ok': true,
        'latest': '2026-12-07',
        'count': 2,
        'stocks': [
          {
            'code': 'a',
            'name': 'A',
            'close': 1.0,
            'change_pct': 0.0,
            'signals': [],
            'signal_count': 0,
          },
          {
            'code': 'b',
            'name': 'B',
            'close': 2.0,
            'change_pct': 0.0,
            'signals': [],
            'signal_count': 1,
          },
        ],
      });
      expect(u.latest, '2026-12-07');
      expect(u.stocks.length, 2);
      expect(u.stocks[1].signalCount, 1);
    });
  });

  group('SectorData.fromMap', () {
    test('解析 sector.lume 输出（按 avg_ret_20d 降序）', () {
      final s = SectorData.fromMap({
        'ok': true,
        'latest': '2026-12-07',
        'count': 2,
        'sectors': [
          {
            'sector': '半导体',
            'n': 7,
            'avg_change_pct': -1.2,
            'avg_ret_5d': 3.5,
            'avg_ret_20d': 10.34,
            'top': [
              {'code': 'c1', 'name': '香农芯创', 'close': 60.0, 'change_pct': 1.08},
              {'code': 'c2', 'name': '华虹宏力', 'close': 50.0, 'change_pct': 0.18},
            ],
          },
          {
            'sector': '软件',
            'n': 2,
            'avg_change_pct': 2.0,
            'avg_ret_5d': 8.0,
            'avg_ret_20d': 46.46,
            'top': [
              {'code': 's1', 'name': '神州数码', 'close': 40.0, 'change_pct': 2.06},
            ],
          },
        ],
      });
      // 排序：软件(46.46) 在 半导体(10.34) 前。
      expect(s.sectors.length, 2);
      expect(s.sectors[0].sector, '软件');
      expect(s.sectors[1].sector, '半导体');
      expect(s.sectors[0].top[0].name, '神州数码');
      expect(s.sectors[1].n, 7);
    });
  });

  group('CompareData.fromMap', () {
    test('解析 compare.lume 输出', () {
      final c = CompareData.fromMap({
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
      expect(c.series.length, 1);
      expect(c.series[0].values[1], 133.429);
      expect(c.series[0].ret20d, 82.64);
      expect(c.series[0].vol20d, 5.31);
    });
  });

  group('TrackData.fromMap', () {
    test('解析 track.lume 输出（按 n 降序）', () {
      final t = TrackData.fromMap({
        'ok': true,
        'latest': '2026-12-07',
        'count': 2,
        'signals': [
          {
            'name': '破上轨',
            'n': 66,
            'win_rate': 54.55,
            'avg_fwd5': 7.39,
            'best': 30.0,
            'worst': -5.0,
          },
          {
            'name': 'OBV放量',
            'n': 496,
            'win_rate': 49.6,
            'avg_fwd5': 1.83,
            'best': 25.0,
            'worst': -8.0,
          },
        ],
        'note': '小样本',
      });
      // 排序：OBV放量(496) 在 破上轨(66) 前。
      expect(t.signals.length, 2);
      expect(t.signals[0].name, 'OBV放量');
      expect(t.signals[0].n, 496);
      expect(t.signals[1].avgFwd5, 7.39);
      expect(t.note, '小样本');
    });
  });

  group('BacktestData.fromMap', () {
    test('解析 backtest.lume 输出（CAR 路径 + 持有期）', () {
      final b = BacktestData.fromMap({
        'ok': true,
        'latest': '2026-12-07',
        'signal': 'MACD金叉',
        'hold': 5,
        'n': 63,
        'win_rate': 46.03,
        'avg': -0.39,
        'best': 20.5,
        'worst': -18.2,
        'max_drawdown': 1.08,
        'path': [
          {'t': 0, 'avg_pct': 0.0},
          {'t': 1, 'avg_pct': -0.1},
          {'t': 2, 'avg_pct': -1.08},
        ],
        'by_hold': {'5': -0.39, '10': 0.5, '20': 2.1},
        'note': '小样本',
      });
      expect(b.signal, 'MACD金叉');
      expect(b.hold, 5);
      expect(b.n, 63);
      expect(b.winRate, 46.03);
      expect(b.avg, -0.39);
      expect(b.maxDrawdown, 1.08);
      expect(b.path.length, 3);
      expect(b.path[2].avgPct, -1.08);
      expect(b.byHold['10'], 0.5);
      expect(b.byHold['20'], 2.1);
    });
  });

  group('StrategyData.fromMap', () {
    test('解析 strategy.lume 输出（GBDT + 净值/IC）', () {
      final s = StrategyData.fromMap({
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
        'note': '小样本',
      });
      expect(s.nTrain, 756);
      expect(s.nTest, 504);
      expect(s.topN, 5);
      expect(s.ic, 0.0601);
      expect(s.metrics.totalRet, 26.76);
      expect(s.metrics.benchRet, 9.21);
      expect(s.metrics.winRate, 57.14);
      expect(s.equity.length, 2);
      expect(s.equity[1].nav, 1.2676);
      expect(s.equity[1].bench, 1.0921);
    });

    test('解析 walkforward.lume 输出（mode/窗口/重训）', () {
      final s = StrategyData.fromMap({
        'ok': true,
        'latest': '2026-12-07',
        'mode': 'walk_forward',
        'window': 120,
        'rebal': 5,
        'retrain_every': 15,
        'top_n': 5,
        'n_days': 105,
        'retrains': 11,
        'universe': 36,
        'cross_zs': true,
        'feature_ic': [
          {'name': 'vol', 'ic': -0.1176},
          {'name': 'sector', 'ic': 0.0547},
        ],
        'ic': 0.0043,
        'metrics': {
          'days': 105,
          'win_rate': 44.76,
          'total_ret': -36.62,
          'bench_ret': -28.99,
          'max_drawdown': 54.91,
          'daily_avg': -0.35,
          'daily_bench': -0.27,
        },
        'equity': [
          {'t': 140, 'nav': 0.99, 'bench': 1.0},
          {'t': 244, 'nav': 0.6338, 'bench': 0.7101},
        ],
        'cost_sensitivity': [
          {'cost': 0, 'total_ret': -53.72, 'nav': 0.4628},
          {'cost': 10, 'total_ret': -55.62, 'nav': 0.4438},
          {'cost': 50, 'total_ret': -62.48, 'nav': 0.3752},
        ],
        'significance': {
          'ok': true,
          'n_ic': 20,
          'n_boot': 500,
          'seed': 20261128,
          'ic_mean': -0.0177,
          'ci_low': -0.1051,
          'ci_high': 0.0638,
          'p_le_zero': 0.6607,
          'significant': false,
        },
        'note': '小样本',
      });
      expect(s.mode, 'walk_forward');
      expect(s.window, 120);
      expect(s.rebal, 5);
      expect(s.retrainEvery, 15);
      expect(s.retrains, 11);
      expect(s.nDays, 105);
      expect(s.universe, 36);
      expect(s.crossZs, true);
      expect(s.featureIc.length, 2);
      expect(s.featureIc[0].name, 'vol');
      expect(s.featureIc[0].ic, -0.1176);
      expect(s.nTest, 0); // walk_forward 无 n_test
      expect(s.equity[1].nav, 0.6338);
      expect(s.costSensitivity.length, 3);
      expect(s.costSensitivity[1].cost, 10);
      expect(s.costSensitivity[2].totalRet, -62.48);
      expect(s.significance!.nBoot, 500);
      expect(s.significance!.ciHigh, 0.0638);
      expect(s.significance!.significant, false);
    });
  });

  group('PitLowturnData.fromMap', () {
    test('解析 lowturn_pit.lume 输出（PIT 低换手 + 成本/基准/净值）', () {
      final d = PitLowturnData.fromMap({
        'ok': true,
        'mode': 'pit_lowturn',
        'universe': 488,
        'top_n': 5,
        'rebal': 10,
        'cost_bps': 10,
        'n_days': 72,
        'total_ret': 53.8128,
        'total_ret_c1': 51.6734,
        'total_ret_c2': 43.3952,
        'bench_ret': 72.4798,
        'max_dd': -10.9821,
        'win_rate': 52.7778,
        'eq': [
          {'t': 20, 'nav': 0.9925, 'bench': 0.9665},
          {'t': 30, 'nav': 0.9929, 'bench': 0.9511},
          {'t': 40, 'nav': 1.0239, 'bench': 0.9279},
        ],
      });
      expect(d.universe, 488);
      expect(d.topN, 5);
      expect(d.rebal, 10);
      expect(d.costBps, 10);
      expect(d.nDays, 72);
      expect(d.totalRet, 53.8128);
      expect(d.totalRetC1, 51.6734);
      expect(d.totalRetC2, 43.3952);
      expect(d.benchRet, 72.4798);
      expect(d.maxDd, -10.9821);
      expect(d.winRate, 52.7778);
      expect(d.equity.length, 3);
      expect(d.equity[0].nav, 0.9925);
      expect(d.equity[2].bench, 0.9279);
    });
  });
}
