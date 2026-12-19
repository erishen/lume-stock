import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class StrategyTab extends StatefulWidget {
  const StrategyTab({super.key, this.loader});

  /// 测试注入点：覆盖 split / walkforward 两种模式。
  final Future<StrategyData?> Function()? loader;

  @override
  State<StrategyTab> createState() => _StrategyTabState();
}

class _StrategyTabState extends State<StrategyTab> {
  String _mode = 'split'; // 'split' | 'wf'
  int _topN = 5;
  int _window = 120;
  int _rebal = 5;
  int _retrain = 15;
  bool _crossZs = false; // 横截面中性化（实验：IC 对样本敏感，默认关）
  int _recalc = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(
            children: [
              const Text(
                '方法',
                style: TextStyle(fontSize: 12, color: Colors.white54),
              ),
              const SizedBox(width: 10),
              ChoiceChip(
                label: const Text('时间分割', style: TextStyle(fontSize: 12)),
                selected: _mode == 'split',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _mode = 'split'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text(
                  'Walk-Forward',
                  style: TextStyle(fontSize: 12),
                ),
                selected: _mode == 'wf',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _mode = 'wf'),
              ),
            ],
          ),
        ),
        // walk_forward 参数面板（重跑 lume 看参数敏感性）。
        if (_mode == 'wf')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                _paramDrop(
                  'topN',
                  const [3, 5, 8],
                  _topN,
                  (v) => setState(() => _topN = v),
                ),
                const SizedBox(width: 8),
                _paramDrop(
                  '窗口',
                  const [60, 120, 180],
                  _window,
                  (v) => setState(() => _window = v),
                ),
                const SizedBox(width: 8),
                _paramDrop(
                  '调仓',
                  const [5, 10],
                  _rebal,
                  (v) => setState(() => _rebal = v),
                ),
                const SizedBox(width: 8),
                _paramDrop(
                  '重训',
                  const [10, 15, 30],
                  _retrain,
                  (v) => setState(() => _retrain = v),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '重新计算',
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: () => setState(() => _recalc++),
                ),
              ],
            ),
          ),
        // 横截面中性化开关（信号质量：z-score 特征 + 相对收益标签，消除市场
        // 系统性成分；300 只时 IC 显著为正，是信号质量关键改进）。
        if (_mode == 'wf')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(
              children: [
                const Icon(Icons.tune, size: 14, color: Colors.white54),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '横截面中性化',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ),
                Switch(
                  value: _crossZs,
                  onChanged: (v) => setState(() {
                    _crossZs = v;
                    _recalc++;
                  }),
                ),
              ],
            ),
          ),
        Expanded(
          child: Loadable<StrategyData>(
            key: ValueKey('$_mode-$_recalc'),
            load: _mode == 'wf'
                ? (widget.loader ??
                      () => LumeEngine.loadWalkforward(
                        topN: _topN,
                        window: _window,
                        rebal: _rebal,
                        retrainEvery: _retrain,
                        crossZs: _crossZs,
                      ))
                : (widget.loader ?? LumeEngine.loadStrategy),
            builder: (data) => _buildResult(data),
          ),
        ),
      ],
    );
  }

  Widget _paramDrop(
    String label,
    List<int> options,
    int value,
    ValueChanged<int> onChanged,
  ) {
    return Expanded(
      child: DropdownButton<int>(
        value: value,
        isDense: true,
        isExpanded: true,
        items: options
            .map(
              (o) => DropdownMenuItem(
                value: o,
                child: Text('$label$o', style: const TextStyle(fontSize: 11)),
              ),
            )
            .toList(),
        onChanged: (v) => onChanged(v ?? value),
      ),
    );
  }

  Widget _buildResult(StrategyData data) {
    final m = data.metrics;
    final isWf = data.mode == 'walk_forward';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          isWf
              ? '机器学习信号回测（GBDT · walk_forward 样本外）'
              : '机器学习信号回测（GBDT · 时间分割样本外）',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          isWf
              ? '${data.universe > 0 ? '${data.universe} 只股票池 · ' : ''}滚动 ${data.window} 日训练窗口 / '
                    '每 ${data.retrainEvery} 日重训（共 ${data.retrains} 次）→ '
                    '每 ${data.rebal} 日调仓持有至下次 · 样本外 ${data.nDays} 日 · 等权 top${data.topN} · '
                    '组合约束（行业≤40%/单票≤25%）· 诚实执行（T+1 开盘成交 + 涨跌停可买过滤）· '
                    '定期重训适应市场，规避时序漂移。'
              : '${data.universe > 0 ? '${data.universe} 只股票池 · ' : ''}技术面 7 维特征 → gbdt_fit 训练 → '
                    '前 60% 训练 / 后 40% 样本外 · 等权 top${data.topN}'
                    ' 每日再平衡。与 stock-algo-lume 同口径（无财务/成本）。',
          style: const TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 8),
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
                      'IC ${fmt(data.ic, dec: 3)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.cyanAccent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      isWf
                          ? '样本外 ${data.nDays} 日 · 重训 ${data.retrains} 次'
                          : '样本 训练${data.nTrain} / 测试${data.nTest}',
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
                    _stat('策略总收益', pct(m.totalRet), upDownColor(m.totalRet)),
                    _stat('基准总收益', pct(m.benchRet), upDownColor(m.benchRet)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('日胜率', '${fmt(m.winRate, dec: 1)}%', Colors.white),
                    _stat('最大回撤', pct(m.maxDrawdown), Colors.orangeAccent),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '日收益 ${pct(m.dailyAvg)} vs 基准 ${pct(m.dailyBench)} · ${m.days} 个交易日',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                if (isWf && data.significance != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'IC 显著性（bootstrap ${data.significance!.nBoot}）：'
                    '95% CI [${fmt(data.significance!.ciLow, dec: 3)}, '
                    '${fmt(data.significance!.ciHigh, dec: 3)}] · '
                    'p(IC≤0)=${fmt(data.significance!.pLeZero, dec: 2)} · '
                    '${data.significance!.significant ? '显著' : '不显著'}',
                    style: TextStyle(
                      fontSize: 11,
                      color: data.significance!.significant
                          ? Colors.greenAccent
                          : Colors.orangeAccent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    data.crossZs
                        ? '横截面中性化（z-score + 相对收益标签）消除市场系统性成分。'
                              '实验：IC 对样本敏感（12-08 样本 p=0.004 显著，12-09 样本'
                              ' p=0.72 不显著）——非稳健 alpha，仅作探索。'
                        : '原始特征（无中性化）：当前样本 IC 不显著，无法区分稳定预测力'
                              '与运气（样本外仅 ${data.nDays} 个观测点）。',
                    style: const TextStyle(fontSize: 10, color: Colors.white38),
                  ),
                ],
                if (isWf && data.costSensitivity.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '成本敏感性（单边 bps）：'
                    '${data.costSensitivity.map((c) => '${c.cost} → ${pct(c.totalRet)}').join(' · ')}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.amberAccent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    '每次调仓扣 2×成本，高频调仓成本侵蚀显著（对齐 stock-algo-lume 三档敏感性）。',
                    style: const TextStyle(fontSize: 10, color: Colors.white38),
                  ),
                ],
                if (isWf && data.featureIc.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '特征归因（单特征横截面 IC）：'
                    '${data.featureIc.map((f) => '${f.name} ${fmt(f.ic, dec: 3)}').join(' · ')}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.lightBlueAccent,
                    ),
                  ),
                  Text(
                    '低波动(vol)负 IC 相对最强、sector 板块正 IC 次之——描述性归因；'
                    '但整体 IC 当前样本不显著，归因仅供参考，不构成稳定信号。',
                    style: const TextStyle(fontSize: 10, color: Colors.white38),
                  ),
                ],
              ],
            ),
          ),
        ),
        Text(
          '净值曲线（红=策略 · 绿=基准）',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        if (data.equity.length >= 2)
          MultiSeriesChart(
            series: [
              MultiLine(
                '策略',
                const Color(0xFFE53935),
                data.equity.map((e) => e.nav * 100).toList(),
              ),
              MultiLine(
                '基准',
                const Color(0xFF43A047),
                data.equity.map((e) => e.bench * 100).toList(),
              ),
            ],
            height: 200,
          ),
        const SizedBox(height: 8),
        Text(
          data.note,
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

/// ─── ⑥ PIT 低换手回测（PIT universe，消除固定池幸存者偏差） ───
