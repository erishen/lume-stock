import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class PitTab extends StatefulWidget {
  const PitTab({super.key, this.loader});

  /// 测试注入点：为空时走真实 LumeEngine。
  final Future<PitLowturnData?> Function()? loader;

  @override
  State<PitTab> createState() => _PitTabState();
}

class _PitTabState extends State<PitTab> {
  int _topN = 5;
  int _rebal = 10;
  int _recalc = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(
            children: [
              _paramDrop(
                'topN',
                const [3, 5, 10, 20],
                _topN,
                (v) => setState(() => _topN = v),
              ),
              const SizedBox(width: 8),
              _paramDrop(
                '调仓',
                const [5, 10, 20],
                _rebal,
                (v) => setState(() => _rebal = v),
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
        Expanded(
          child: Loadable<PitLowturnData>(
            key: ValueKey('$_topN-$_rebal-$_recalc'),
            load:
                widget.loader ??
                () => LumeEngine.loadPitLowturn(topN: _topN, rebal: _rebal),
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

  Widget _buildResult(PitLowturnData d) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'PIT 低换手回测（每期当时成交额 top300）',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '${d.universe} 只宽池 × 近 750 日（≈3 年，stock_klines 复权 close + '
          '未复权 amount/turnover）· 每 ${d.rebal} 日从「当时成交额 top300」选 '
          '20 日均换手最低 top${d.topN} 等权持有 · 换手成本 2×单边 bps。',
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
                    _stat('0 成本', pct(d.totalRet), upDownColor(d.totalRet)),
                    _stat(
                      '${d.costBps}bps',
                      pct(d.totalRetC1),
                      upDownColor(d.totalRetC1),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat(
                      '50bps',
                      pct(d.totalRetC2),
                      upDownColor(d.totalRetC2),
                    ),
                    _stat('PIT 基准', pct(d.benchRet), upDownColor(d.benchRet)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('期胜率', '${fmt(d.winRate, dec: 1)}%', Colors.white),
                    _stat('最大回撤', pct(d.maxDd), Colors.orangeAccent),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '样本 ${d.nDays} 个调仓期 · PIT 基准 = 当期 top300 等权',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                Text(
                  '诚实说明：本页是「当前 top600 幸存者池」的近似 PIT——池只含'
                  '当前活跃股，剔除历史活跃但现已边缘的股票，故基准偏乐观、'
                  '结论与精确 PIT 相反（近似 0 成本 ${pct(d.totalRet)} ≤ 池内基准 '
                  '${pct(d.benchRet)}）。精确 PIT（研究级，全市场 5329 只、'
                  '每期当时 top300）显示低换手 +41.9% vs top300 基准 -38.6% → '
                  '跑赢 +80pp（10bps 后 +36.3% 仍大幅跑赢）——低换手效应近年'
                  '并非衰减，而是 top300 宇宙整体大跌、低换手避开最差。'
                  '精确 PIT 数据（52MB/2019 只）超 App 承载（lume 16MB 上限 + '
                  '977s 计算 > 60s 预算），App 无法精确显现。',
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.orangeAccent,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Text(
          '净值曲线（红=低换手策略 · 绿=PIT 基准）',
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        if (d.equity.length >= 2)
          MultiSeriesChart(
            series: [
              MultiLine(
                '策略',
                const Color(0xFFE53935),
                d.equity.map((e) => e.nav * 100).toList(),
              ),
              MultiLine(
                '基准',
                const Color(0xFF43A047),
                d.equity.map((e) => e.bench * 100).toList(),
              ),
            ],
            height: 220,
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

/// ─── ⑦ 关于页（数据源 / 方法论 / 免责） ───
