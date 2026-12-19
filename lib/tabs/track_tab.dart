import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class TrackTab extends StatefulWidget {
  const TrackTab({super.key, this.loader});

  /// 测试注入点：为空时走真实 LumeEngine。
  final Future<TrackData?> Function()? loader;

  @override
  State<TrackTab> createState() => _TrackTabState();
}

class _TrackTabState extends State<TrackTab> {
  static const _signals = [
    'RSI超卖',
    'RSI超买',
    'MACD金叉',
    'KDJ金叉',
    '威廉超卖',
    'OBV放量',
    '破上轨',
    '破下轨',
  ];

  String _signal = 'MACD金叉';
  int _hold = 5;

  @override
  Widget build(BuildContext context) {
    return Loadable<TrackData>(
      load: widget.loader ?? LumeEngine.loadTrack,
      builder: (data) {
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Text(
              '各信号历史表现（前瞻 5 日收益）',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              data.note,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
            const SizedBox(height: 8),
            for (final s in data.signals)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '样本 ${s.n} 次',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            pct(s.avgFwd5),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: upDownColor(s.avgFwd5),
                            ),
                          ),
                          Text(
                            '胜率 ${fmt(s.winRate, dec: 1)}%',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                          Text(
                            '区间 ${pct(s.worst)} ~ ${pct(s.best)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            Text(
              '单信号事件研究回测（CAR）',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '选信号 + 持有 N 日，回测样本内全部触发：平均累计收益路径、胜率、最大回撤、持有期敏感性。',
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    value: _signal,
                    isExpanded: true,
                    isDense: true,
                    items: _signals
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(
                              s,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _signal = v ?? _signal),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<int>(
                    value: _hold,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: 5, child: Text('持有5日')),
                      DropdownMenuItem(value: 10, child: Text('持有10日')),
                      DropdownMenuItem(value: 20, child: Text('持有20日')),
                    ],
                    onChanged: (v) => setState(() => _hold = v ?? _hold),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: () => setState(() {}),
                  child: const Text('回测'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _BacktestResult(signal: _signal, hold: _hold, refreshKey: _hold),
          ],
        );
      },
    );
  }
}

/// 回测结果区：按 signal/hold 加载 backtest.lume，渲染 CAR 曲线 + 统计卡。
class _BacktestResult extends StatefulWidget {
  const _BacktestResult({
    required this.signal,
    required this.hold,
    required this.refreshKey,
  });
  final String signal;
  final int hold;
  final int refreshKey;

  @override
  State<_BacktestResult> createState() => _BacktestResultState();
}

class _BacktestResultState extends State<_BacktestResult> {
  BacktestData? _data;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(covariant _BacktestResult old) {
    super.didUpdateWidget(old);
    if (old.signal != widget.signal || old.hold != widget.hold) _run();
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await LumeEngine.loadBacktest(widget.signal, widget.hold);
      if (!mounted) return;
      setState(() {
        _data = d;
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
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) return ErrorBox(message: _error!, onRetry: _run);
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    if (d.n == 0) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('样本内无该信号触发', style: TextStyle(color: Colors.white54)),
      );
    }
    final pts = d.path.map((p) => p.avgPct).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${d.signal} · 持有 ${d.hold} 日',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '样本 ${d.n} 次',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _stat('平均收益', pct(d.avg), upDownColor(d.avg)),
                    _stat('胜率', '${fmt(d.winRate, dec: 1)}%', Colors.white),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('最大回撤', pct(d.maxDrawdown), Colors.orangeAccent),
                    _stat(
                      '区间',
                      '${pct(d.worst)} ~ ${pct(d.best)}',
                      Colors.white,
                    ),
                  ],
                ),
                if (d.byHold.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '持有期敏感性：5日 ${pct(d.byHold['5'])} · '
                    '10日 ${pct(d.byHold['10'])} · 20日 ${pct(d.byHold['20'])}',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ],
            ),
          ),
        ),
        Text(
          '触发后平均累计收益（t=0..${d.hold}）',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        SeriesChart(
          series: pts,
          color: d.avg >= 0 ? const Color(0xFFE53935) : const Color(0xFF43A047),
          height: 120,
        ),
        Text(
          d.note,
          style: const TextStyle(fontSize: 10, color: Colors.white38),
        ),
      ],
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          children: [
            Text(
              '$label ',
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ─── ⑤ 策略回测页（GBDT 信号 · 单次分割 / walk_forward） ───
