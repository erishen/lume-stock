import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, required this.code, this.loader});
  final String code;

  /// 取数函数（测试可注入桩；默认走 LumeEngine）。
  final Future<StockDetail?> Function(String code)? loader;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  StockDetail? _d;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = widget.loader != null
          ? await widget.loader!(widget.code)
          : await LumeEngine.loadStock(widget.code);
      if (!mounted) return;
      if (d == null) {
        setState(() {
          _error = 'lume-core 不可用';
          _loading = false;
        });
        return;
      }
      setState(() {
        _d = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_d == null ? widget.code : '${_d!.name} · ${_d!.code}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ErrorBox(message: _error!, onRetry: _load)
          : _detail(_d!),
    );
  }

  Widget _detail(StockDetail d) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      d.perf.close.toStringAsFixed(2),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: upDownColor(d.perf.changePct ?? 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      pct(d.perf.changePct),
                      style: TextStyle(
                        fontSize: 16,
                        color: upDownColor(d.perf.changePct ?? 0),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '截至 ${d.latest}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _perfRow('近5日', pct(d.perf.ret5d), '近20日', pct(d.perf.ret20d)),
                const SizedBox(height: 4),
                _perfRow(
                  '60日高',
                  fmt(d.perf.high60d),
                  '60日低',
                  fmt(d.perf.low60d),
                ),
                const SizedBox(height: 4),
                _perfRow('20日波动率', pct(d.perf.volatility20d), '板块', d.sector),
                const SizedBox(height: 4),
                _perfRow(
                  '最大回撤',
                  pct(d.perf.maxDrawdown),
                  '夏普',
                  fmt(d.perf.sharpe, dec: 1),
                ),
                const SizedBox(height: 4),
                _perfRow(
                  '年化收益',
                  pct(d.perf.annReturn),
                  '样本',
                  '${d.dates.length} 日',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'K线（红涨绿跌 · 蓝MA5 · 紫MA20 · 下方量能 · 绿三角买点/红三角卖点）',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        CandlestickChart(
          dates: d.dates,
          open: d.open,
          high: d.high,
          low: d.low,
          close: d.close,
          ma5: d.ma5,
          ma20: d.ma20,
          volume: d.volume,
          buyMarks: d.buyMarks,
          sellMarks: d.sellMarks,
        ),
        const SizedBox(height: 14),
        Text(
          'RSI(14)',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        SeriesChart(series: d.rsi, color: Colors.amber, minY: 0, maxY: 100),
        const SizedBox(height: 14),
        Text(
          'MACD(12,26,9) 柱',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        SeriesChart(series: d.macd.hist, color: const Color(0xFF26C6DA)),
        const SizedBox(height: 14),
        Text(
          'KDJ(9) K/D',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        SeriesChart(series: d.kdj.k, color: Colors.blueAccent),
        SeriesChart(series: d.kdj.d, color: Colors.pinkAccent, height: 80),
        const SizedBox(height: 14),
        Text(
          'Bollinger(20,2σ)',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        SeriesChart(
          series: d.boll.upper,
          color: Colors.orangeAccent,
          height: 90,
        ),
        SeriesChart(
          series: d.boll.lower,
          color: Colors.greenAccent,
          height: 90,
        ),
        const SizedBox(height: 14),
        Text(
          'OBV',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        SeriesChart(series: d.obv, color: Colors.lightGreenAccent),
        const SizedBox(height: 14),
        _verdict(d.verdict),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _perfRow(String l1, String v1, String l2, String v2) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '$l1  $v1',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
        Expanded(
          child: Text(
            '$l2  $v2',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
      ],
    );
  }

  Widget _verdict(Verdict v) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '当日信号',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: v.signals.isEmpty
                  ? [const Text('无', style: TextStyle(color: Colors.white54))]
                  : v.signals
                        .map(
                          (t) => Chip(
                            label: Text(
                              t,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        )
                        .toList(),
            ),
            const SizedBox(height: 8),
            Text(
              'RSI ${fmt(v.rsi, dec: 1)}（${v.rsiState}） · MACD ${v.macdState} · KDJ ${v.kdjState}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            Text(
              '威廉 ${fmt(v.williamsR, dec: 1)}（${v.willState}） · OBV ${v.obvState} · BOLL ${v.bollState}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}
