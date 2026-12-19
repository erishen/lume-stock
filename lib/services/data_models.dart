/// 从 dynamic 安全解析可空 double：null / NaN / Infinity / 非法串一律 → null。
double? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : null;
  }
  if (v is String) {
    if (v == 'NaN' || v == 'Infinity' || v == '-Infinity') return null;
    final d = double.tryParse(v);
    return (d != null && d.isFinite) ? d : null;
  }
  return null;
}

List<double?> _series(dynamic v) {
  if (v is! List) return const [];
  return v.map((e) => _num(e)).toList(growable: false);
}

List<String> _strList(dynamic v) {
  if (v is! List) return const [];
  return v.map((e) => e.toString()).toList(growable: false);
}

/// universe.lume 输出的单只股票信号行。
class StockSignal {
  StockSignal(
    this.code,
    this.name,
    this.sector,
    this.amount,
    this.close,
    this.changePct,
    this.rsi,
    this.rsiState,
    this.macdState,
    this.kdjState,
    this.williamsR,
    this.willState,
    this.obvState,
    this.bollState,
    this.signals,
    this.signalCount,
  );

  final String code;
  final String name;
  final String sector;
  final double amount;
  final double close;
  final double changePct;
  final double? rsi;
  final String rsiState;
  final String macdState;
  final String kdjState;
  final double? williamsR;
  final String willState;
  final String obvState;
  final String bollState;
  final List<String> signals;
  final int signalCount;

  /// 排序分数：信号数为主，其次当日 |涨跌|（lume 已算出 score）。
  double get score => signalCount * 10000.0 + changePct.abs();

  factory StockSignal.fromMap(Map<String, dynamic> m) => StockSignal(
    m['code']?.toString() ?? '',
    m['name']?.toString() ?? '',
    m['sector']?.toString() ?? '',
    _num(m['amount']) ?? 0,
    _num(m['close']) ?? 0,
    _num(m['change_pct']) ?? 0,
    _num(m['rsi']),
    m['rsi_state']?.toString() ?? '中性',
    m['macd_state']?.toString() ?? '中性',
    m['kdj_state']?.toString() ?? '中性',
    _num(m['williams_r']),
    m['will_state']?.toString() ?? '中性',
    m['obv_state']?.toString() ?? '中性',
    m['boll_state']?.toString() ?? '中性',
    _strList(m['signals']),
    (m['signal_count'] is num) ? (m['signal_count'] as num).toInt() : 0,
  );
}

/// universe.lume 输出。
class UniverseData {
  UniverseData(this.latest, this.stocks);
  final String latest;
  final List<StockSignal> stocks;

  factory UniverseData.fromMap(Map<String, dynamic> m) {
    final list = (m['stocks'] as List? ?? const [])
        .map((e) => StockSignal.fromMap(e as Map<String, dynamic>))
        .toList();
    return UniverseData(m['latest']?.toString() ?? '', list);
  }
}

class KdjSeries {
  KdjSeries(this.k, this.d, this.j);
  final List<double?> k;
  final List<double?> d;
  final List<double?> j;
}

class MacdSeries {
  MacdSeries(this.dif, this.dea, this.hist);
  final List<double?> dif;
  final List<double?> dea;
  final List<double?> hist;
}

class BollSeries {
  BollSeries(this.mid, this.upper, this.lower);
  final List<double?> mid;
  final List<double?> upper;
  final List<double?> lower;
}

class Verdict {
  Verdict(
    this.signals,
    this.rsi,
    this.rsiState,
    this.macdState,
    this.kdjState,
    this.williamsR,
    this.willState,
    this.obvState,
    this.bollState,
  );
  final List<String> signals;
  final double? rsi;
  final String rsiState;
  final String macdState;
  final String kdjState;
  final double? williamsR;
  final String willState;
  final String obvState;
  final String bollState;

  factory Verdict.fromMap(Map<String, dynamic> m) => Verdict(
    _strList(m['signals']),
    _num(m['rsi']),
    m['rsi_state']?.toString() ?? '中性',
    m['macd_state']?.toString() ?? '中性',
    m['kdj_state']?.toString() ?? '中性',
    _num(m['williams_r']),
    m['will_state']?.toString() ?? '中性',
    m['obv_state']?.toString() ?? '中性',
    m['boll_state']?.toString() ?? '中性',
  );
}

class Perf {
  Perf(
    this.close,
    this.changePct,
    this.ret5d,
    this.ret20d,
    this.high60d,
    this.low60d,
    this.volatility20d,
    this.maxDrawdown,
    this.sharpe,
    this.annReturn,
  );
  final double close;
  final double? changePct;
  final double? ret5d;
  final double? ret20d;
  final double? high60d;
  final double? low60d;
  final double? volatility20d;
  final double? maxDrawdown;
  final double? sharpe;
  final double? annReturn;

  factory Perf.fromMap(Map<String, dynamic> m) => Perf(
    _num(m['close']) ?? 0,
    _num(m['change_pct']),
    _num(m['ret_5d']),
    _num(m['ret_20d']),
    _num(m['high_60d']),
    _num(m['low_60d']),
    _num(m['volatility_20d']),
    _num(m['max_drawdown']),
    _num(m['sharpe']),
    _num(m['ann_return']),
  );
}

/// sector.lume 输出的单板块行。
class SectorRow {
  SectorRow(
    this.sector,
    this.n,
    this.avgChangePct,
    this.avgRet5d,
    this.avgRet20d,
    this.top,
  );
  final String sector;
  final int n;
  final double avgChangePct;
  final double avgRet5d;
  final double avgRet20d;
  final List<SectorTop> top;

  factory SectorRow.fromMap(Map<String, dynamic> m) {
    final list = (m['top'] as List? ?? const [])
        .map((e) => SectorTop.fromMap(e as Map<String, dynamic>))
        .toList();
    return SectorRow(
      m['sector']?.toString() ?? '',
      (m['n'] is num) ? (m['n'] as num).toInt() : 0,
      _num(m['avg_change_pct']) ?? 0,
      _num(m['avg_ret_5d']) ?? 0,
      _num(m['avg_ret_20d']) ?? 0,
      list,
    );
  }
}

class SectorTop {
  SectorTop(this.code, this.name, this.close, this.changePct);
  final String code;
  final String name;
  final double close;
  final double changePct;

  factory SectorTop.fromMap(Map<String, dynamic> m) => SectorTop(
    m['code']?.toString() ?? '',
    m['name']?.toString() ?? '',
    _num(m['close']) ?? 0,
    _num(m['change_pct']) ?? 0,
  );
}

class SectorData {
  SectorData(this.latest, this.sectors);
  final String latest;
  final List<SectorRow> sectors;

  factory SectorData.fromMap(Map<String, dynamic> m) {
    final list =
        (m['sectors'] as List? ?? const [])
            .map((e) => SectorRow.fromMap(e as Map<String, dynamic>))
            .toList()
          ..sort((a, b) => b.avgRet20d.compareTo(a.avgRet20d));
    return SectorData(m['latest']?.toString() ?? '', list);
  }
}

/// compare.lume 输出的单只对比序列。
class CompareSeries {
  CompareSeries(
    this.code,
    this.name,
    this.sector,
    this.values,
    this.ret5d,
    this.ret20d,
    this.vol20d,
    this.last,
  );
  final String code;
  final String name;
  final String sector;
  final List<double?> values;
  final double ret5d;
  final double ret20d;
  final double vol20d;
  final double last;

  factory CompareSeries.fromMap(Map<String, dynamic> m) => CompareSeries(
    m['code']?.toString() ?? '',
    m['name']?.toString() ?? '',
    m['sector']?.toString() ?? '',
    _series(m['values']),
    _num(m['ret_5d']) ?? 0,
    _num(m['ret_20d']) ?? 0,
    _num(m['vol_20d']) ?? 0,
    _num(m['last']) ?? 0,
  );
}

class CompareData {
  CompareData(this.latest, this.dates, this.series);
  final String latest;
  final List<String> dates;
  final List<CompareSeries> series;

  factory CompareData.fromMap(Map<String, dynamic> m) {
    final list = (m['series'] as List? ?? const [])
        .map((e) => CompareSeries.fromMap(e as Map<String, dynamic>))
        .toList();
    return CompareData(
      m['latest']?.toString() ?? '',
      _strList(m['dates']),
      list,
    );
  }
}

/// track.lume 输出的单信号统计。
class TrackSignal {
  TrackSignal(
    this.name,
    this.n,
    this.winRate,
    this.avgFwd5,
    this.best,
    this.worst,
  );
  final String name;
  final int n;
  final double winRate;
  final double avgFwd5;
  final double best;
  final double worst;

  factory TrackSignal.fromMap(Map<String, dynamic> m) => TrackSignal(
    m['name']?.toString() ?? '',
    (m['n'] is num) ? (m['n'] as num).toInt() : 0,
    _num(m['win_rate']) ?? 0,
    _num(m['avg_fwd5']) ?? 0,
    _num(m['best']) ?? 0,
    _num(m['worst']) ?? 0,
  );
}

class TrackData {
  TrackData(this.latest, this.signals, this.note);
  final String latest;
  final List<TrackSignal> signals;
  final String note;

  factory TrackData.fromMap(Map<String, dynamic> m) {
    final list =
        (m['signals'] as List? ?? const [])
            .map((e) => TrackSignal.fromMap(e as Map<String, dynamic>))
            .toList()
          ..sort((a, b) => b.n.compareTo(a.n));
    return TrackData(
      m['latest']?.toString() ?? '',
      list,
      m['note']?.toString() ?? '',
    );
  }
}

/// backtest.lume 输出的 CAR 路径点。
class BacktestPoint {
  BacktestPoint(this.t, this.avgPct);
  final int t;
  final double avgPct;

  factory BacktestPoint.fromMap(Map<String, dynamic> m) => BacktestPoint(
    (m['t'] is num) ? (m['t'] as num).toInt() : 0,
    _num(m['avg_pct']) ?? 0,
  );
}

/// backtest.lume 输出的单信号事件研究回测。
class BacktestData {
  BacktestData(
    this.latest,
    this.signal,
    this.hold,
    this.n,
    this.winRate,
    this.avg,
    this.best,
    this.worst,
    this.maxDrawdown,
    this.path,
    this.byHold,
    this.note,
  );
  final String latest;
  final String signal;
  final int hold;
  final int n;
  final double winRate;
  final double avg;
  final double best;
  final double worst;
  final double maxDrawdown;
  final List<BacktestPoint> path;

  /// 持有期敏感性：{"5":.., "10":.., "20":..}（可能为 null）。
  final Map<String, double?> byHold;
  final String note;

  factory BacktestData.fromMap(Map<String, dynamic> m) {
    final byHold = <String, double?>{};
    final bh = m['by_hold'];
    if (bh is Map) {
      for (final k in bh.keys) {
        byHold[k.toString()] = _num(bh[k]);
      }
    }
    return BacktestData(
      m['latest']?.toString() ?? '',
      m['signal']?.toString() ?? '',
      (m['hold'] is num) ? (m['hold'] as num).toInt() : 0,
      (m['n'] is num) ? (m['n'] as num).toInt() : 0,
      _num(m['win_rate']) ?? 0,
      _num(m['avg']) ?? 0,
      _num(m['best']) ?? 0,
      _num(m['worst']) ?? 0,
      _num(m['max_drawdown']) ?? 0,
      (m['path'] as List? ?? const [])
          .map((e) => BacktestPoint.fromMap(e as Map<String, dynamic>))
          .toList(),
      byHold,
      m['note']?.toString() ?? '',
    );
  }
}

/// strategy.lume / walkforward.lume 输出的机器学习信号回测。
class StrategyData {
  StrategyData(
    this.latest,
    this.nTrain,
    this.nTest,
    this.topN,
    this.ic,
    this.metrics,
    this.equity,
    this.note, {
    this.mode = 'split',
    this.window = 0,
    this.rebal = 0,
    this.retrainEvery = 0,
    this.retrains = 0,
    this.nDays = 0,
    this.universe = 0,
    this.crossZs = false,
    this.featureIc = const [],
    this.costSensitivity = const [],
    this.significance,
  });
  final String latest;
  final int nTrain;
  final int nTest;
  final int topN;
  final double ic;
  final StrategyMetrics metrics;
  final List<EquityPoint> equity;
  final String note;
  final String mode; // 'split'（单次分割）| 'walk_forward'
  final int window;
  final int rebal;
  final int retrainEvery;
  final int retrains;
  final int nDays;
  final int universe; // 股票池大小（大样本自适应抽稀依据）
  final bool crossZs; // 横截面中性化（z-score 特征 + 相对收益标签）
  final List<FeatureIc> featureIc; // 单特征横截面 IC（归因）
  final List<CostPoint> costSensitivity;
  final SignificanceData? significance;

  factory StrategyData.fromMap(Map<String, dynamic> m) => StrategyData(
    m['latest']?.toString() ?? '',
    (m['n_train'] is num) ? (m['n_train'] as num).toInt() : 0,
    (m['n_test'] is num) ? (m['n_test'] as num).toInt() : 0,
    (m['top_n'] is num) ? (m['top_n'] as num).toInt() : 0,
    _num(m['ic']) ?? 0,
    StrategyMetrics.fromMap(asMap(m['metrics'])),
    (m['equity'] as List? ?? const [])
        .map((e) => EquityPoint.fromMap(e as Map<String, dynamic>))
        .toList(),
    m['note']?.toString() ?? '',
    mode: m['mode']?.toString() ?? 'split',
    window: (m['window'] is num) ? (m['window'] as num).toInt() : 0,
    rebal: (m['rebal'] is num) ? (m['rebal'] as num).toInt() : 0,
    retrainEvery: (m['retrain_every'] is num)
        ? (m['retrain_every'] as num).toInt()
        : 0,
    retrains: (m['retrains'] is num) ? (m['retrains'] as num).toInt() : 0,
    nDays: (m['n_days'] is num) ? (m['n_days'] as num).toInt() : 0,
    universe: (m['universe'] is num) ? (m['universe'] as num).toInt() : 0,
    crossZs: m['cross_zs'] == true,
    featureIc: (m['feature_ic'] as List? ?? const [])
        .map((f) => FeatureIc.fromMap(f as Map<String, dynamic>))
        .toList(),
    costSensitivity: (m['cost_sensitivity'] as List? ?? const [])
        .map((c) => CostPoint.fromMap(c as Map<String, dynamic>))
        .toList(),
    significance: (m['significance'] is Map)
        ? SignificanceData.fromMap(m['significance'] as Map<String, dynamic>)
        : null,
  );

  static Map<String, dynamic> asMap(dynamic v) => v is Map
      ? v.map((k, v) => MapEntry(k.toString(), v))
      : <String, dynamic>{};
}

/// walk_forward 特征归因（单特征横截面 IC）。
class FeatureIc {
  FeatureIc(this.name, this.ic);
  final String name;
  final double ic;

  factory FeatureIc.fromMap(Map<String, dynamic> m) =>
      FeatureIc(m['name']?.toString() ?? '', _num(m['ic']) ?? 0);
}

/// walk_forward 成本敏感性（三档单边成本）。
class CostPoint {
  CostPoint(this.cost, this.totalRet, this.nav);
  final int cost;
  final double totalRet;
  final double nav;

  factory CostPoint.fromMap(Map<String, dynamic> m) => CostPoint(
    (m['cost'] is num) ? (m['cost'] as num).toInt() : 0,
    _num(m['total_ret']) ?? 0,
    _num(m['nav']) ?? 0,
  );
}

/// walk_forward bootstrap IC 显著性检验（对齐 stock-algo-lume bootstrap_ic）。
class SignificanceData {
  SignificanceData(
    this.nIc,
    this.nBoot,
    this.icMean,
    this.ciLow,
    this.ciHigh,
    this.pLeZero,
    this.significant,
  );
  final int nIc;
  final int nBoot;
  final double icMean;
  final double ciLow;
  final double ciHigh;
  final double pLeZero;
  final bool significant;

  factory SignificanceData.fromMap(Map<String, dynamic> m) => SignificanceData(
    (m['n_ic'] is num) ? (m['n_ic'] as num).toInt() : 0,
    (m['n_boot'] is num) ? (m['n_boot'] as num).toInt() : 0,
    _num(m['ic_mean']) ?? 0,
    _num(m['ci_low']) ?? 0,
    _num(m['ci_high']) ?? 0,
    _num(m['p_le_zero']) ?? 0,
    m['significant'] == true,
  );
}

class StrategyMetrics {
  StrategyMetrics(
    this.days,
    this.winRate,
    this.totalRet,
    this.benchRet,
    this.maxDrawdown,
    this.dailyAvg,
    this.dailyBench,
  );
  final int days;
  final double winRate;
  final double totalRet;
  final double benchRet;
  final double maxDrawdown;
  final double dailyAvg;
  final double dailyBench;

  factory StrategyMetrics.fromMap(Map<String, dynamic> m) => StrategyMetrics(
    (m['days'] is num) ? (m['days'] as num).toInt() : 0,
    _num(m['win_rate']) ?? 0,
    _num(m['total_ret']) ?? 0,
    _num(m['bench_ret']) ?? 0,
    _num(m['max_drawdown']) ?? 0,
    _num(m['daily_avg']) ?? 0,
    _num(m['daily_bench']) ?? 0,
  );
}

class EquityPoint {
  EquityPoint(this.t, this.nav, this.bench);
  final int t;
  final double nav;
  final double bench;

  factory EquityPoint.fromMap(Map<String, dynamic> m) => EquityPoint(
    (m['t'] is num) ? (m['t'] as num).toInt() : 0,
    _num(m['nav']) ?? 0,
    _num(m['bench']) ?? 0,
  );
}

/// lowturn_pit.lume 输出：PIT（每期当时成交额 top300）低换手回测。
/// PIT universe 消除「当前 top300 固定池」幸存者偏差——这是回测正确性演示，
/// 不是 alpha 生成：近 3 年低换手已衰减，通常跑输 PIT 基准。
class PitLowturnData {
  PitLowturnData(
    this.universe,
    this.topN,
    this.rebal,
    this.costBps,
    this.nDays,
    this.totalRet,
    this.totalRetC1,
    this.totalRetC2,
    this.benchRet,
    this.maxDd,
    this.winRate,
    this.equity,
  );
  final int universe;
  final int topN;
  final int rebal;
  final int costBps;
  final int nDays;
  final double totalRet; // 0 成本
  final double totalRetC1; // cost_bps（默认 10）
  final double totalRetC2; // 50 bps
  final double benchRet;
  final double maxDd;
  final double winRate;
  final List<EquityPoint> equity;

  factory PitLowturnData.fromMap(Map<String, dynamic> m) => PitLowturnData(
    (m['universe'] is num) ? (m['universe'] as num).toInt() : 0,
    (m['top_n'] is num) ? (m['top_n'] as num).toInt() : 0,
    (m['rebal'] is num) ? (m['rebal'] as num).toInt() : 0,
    (m['cost_bps'] is num) ? (m['cost_bps'] as num).toInt() : 0,
    (m['n_days'] is num) ? (m['n_days'] as num).toInt() : 0,
    _num(m['total_ret']) ?? 0,
    _num(m['total_ret_c1']) ?? 0,
    _num(m['total_ret_c2']) ?? 0,
    _num(m['bench_ret']) ?? 0,
    _num(m['max_dd']) ?? 0,
    _num(m['win_rate']) ?? 0,
    (m['eq'] as List? ?? const [])
        .map((e) => EquityPoint.fromMap(e as Map<String, dynamic>))
        .toList(),
  );
}

/// stock.lume 输出。
class StockDetail {
  StockDetail(
    this.code,
    this.name,
    this.sector,
    this.latest,
    this.dates,
    this.open,
    this.high,
    this.low,
    this.volume,
    this.close,
    this.ma5,
    this.ma20,
    this.ma60,
    this.rsi,
    this.kdj,
    this.macd,
    this.boll,
    this.atr,
    this.obv,
    this.williamsR,
    this.verdict,
    this.perf,
    this.marks,
  );

  final String code;
  final String name;
  final String sector;
  final String latest;
  final List<String> dates;
  final List<double?> open;
  final List<double?> high;
  final List<double?> low;
  final List<double?> volume;
  final List<double?> close;
  final List<double?> ma5;
  final List<double?> ma20;
  final List<double?> ma60;
  final List<double?> rsi;
  final KdjSeries kdj;
  final MacdSeries macd;
  final BollSeries boll;
  final List<double?> atr;
  final List<double?> obv;
  final List<double?> williamsR;
  final Verdict verdict;
  final Perf perf;
  final List<SignalMark> marks;

  /// 买点信号（绿三角标注）：RSI超卖 / MACD金叉 / KDJ金叉 / 威廉超卖 / 破下轨。
  static const _buySignals = {'RSI超卖', 'MACD金叉', 'KDJ金叉', '威廉超卖', '破下轨'};

  /// 卖点信号（红三角标注）：RSI超买 / 破上轨 / 威廉超买 / MACD死叉 / KDJ死叉。
  static const _sellSignals = {'RSI超买', '破上轨', '威廉超买', 'MACD死叉', 'KDJ死叉'};

  /// 历史买点索引（升序，每日最多一个，买点优先）。
  List<int> get buyMarks => _aggMarks(_buySignals);

  /// 历史卖点索引（升序，已标记买点的日不重复计卖点）。
  List<int> get sellMarks {
    final buy = buyMarks.toSet();
    return _aggMarks(_sellSignals).where((i) => !buy.contains(i)).toList();
  }

  List<int> _aggMarks(Set<String> wanted) {
    final out = <int>{};
    for (final m in marks) {
      if (wanted.contains(m.signal)) out.add(m.i);
    }
    final list = out.toList()..sort();
    return list;
  }

  factory StockDetail.fromMap(Map<String, dynamic> m) {
    Map<String, dynamic> asMap(dynamic v) => v is Map
        ? v.map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    return StockDetail(
      m['code']?.toString() ?? '',
      m['name']?.toString() ?? '',
      m['sector']?.toString() ?? '',
      m['latest']?.toString() ?? '',
      _strList(m['dates']),
      _series(m['open']),
      _series(m['high']),
      _series(m['low']),
      _series(m['volume']),
      _series(m['close']),
      _series(m['ma5']),
      _series(m['ma20']),
      _series(m['ma60']),
      _series(m['rsi']),
      KdjSeries(
        _series(asMap(m['kdj'])['k']),
        _series(asMap(m['kdj'])['d']),
        _series(asMap(m['kdj'])['j']),
      ),
      MacdSeries(
        _series(asMap(m['macd'])['dif']),
        _series(asMap(m['macd'])['dea']),
        _series(asMap(m['macd'])['hist']),
      ),
      BollSeries(
        _series(asMap(m['boll'])['mid']),
        _series(asMap(m['boll'])['upper']),
        _series(asMap(m['boll'])['lower']),
      ),
      _series(m['atr']),
      _series(m['obv']),
      _series(m['williams_r']),
      Verdict.fromMap(asMap(m['verdict'])),
      Perf.fromMap(asMap(m['perf'])),
      (m['marks'] as List? ?? const [])
          .map((e) => SignalMark.fromMap(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// stock.lume 输出的单个历史信号触发点。
class SignalMark {
  SignalMark(this.i, this.signal);
  final int i;
  final String signal;

  factory SignalMark.fromMap(Map<String, dynamic> m) => SignalMark(
    (m['i'] is num) ? (m['i'] as num).toInt() : -1,
    m['signal']?.toString() ?? '',
  );
}
