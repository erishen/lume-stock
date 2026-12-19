import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class CompareTab extends StatefulWidget {
  const CompareTab({super.key, this.poolLoader, this.compareLoader});

  /// 测试注入点：为空时走真实 LumeEngine（股票池 / 对比结果两段）。
  final Future<List<StockSignal>?> Function()? poolLoader;
  final Future<CompareData?> Function(List<String>)? compareLoader;

  @override
  State<CompareTab> createState() => _CompareTabState();
}

class _CompareTabState extends State<CompareTab> {
  List<StockSignal>? _pool;
  final List<String?> _codes = List.filled(3, null);
  CompareData? _data;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPool();
  }

  Future<void> _loadPool() async {
    try {
      final stocks = await (widget.poolLoader ?? LumeEngine.loadUniverse)();
      if (!mounted) return;
      if (stocks == null || stocks.isEmpty) return;
      setState(() {
        _pool = stocks;
        for (var i = 0; i < _codes.length; i++) {
          _codes[i] = stocks[i].code;
        }
      });
    } catch (e) {
      // 池加载失败必须落到错误态：否则异常逃逸，界面永远停在 spinner。
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _run() async {
    final picked = _codes.whereType<String>().toList();
    if (picked.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await (widget.compareLoader ?? LumeEngine.loadCompare)(picked);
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
    final pool = _pool;
    if (pool == null) {
      // 池加载失败时给错误态，而不是无限转圈。
      if (_error != null) return ErrorBox(message: _error!, onRetry: _loadPool);
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < _codes.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: _CodePicker(
                        label: '标的 ${i + 1}',
                        pool: pool,
                        value: _codes[i],
                        onChanged: (v) => setState(() => _codes[i] = v),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: _loading ? null : _run,
              child: const Text('对比'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null) ErrorBox(message: _error!, onRetry: _run),
        if (_data != null && !_loading) _compareResult(_data!),
      ],
    );
  }

  Widget _compareResult(CompareData d) {
    if (d.series.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('无对比数据（代码缺失或样本过短）'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '归一化累计收益（首日=100） · 截至 ${d.latest}',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 8),
        MultiSeriesChart(
          series: [
            for (var i = 0; i < d.series.length; i++)
              MultiLine(
                d.series[i].name,
                _lineColors[i % _lineColors.length],
                d.series[i].values,
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < d.series.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              '${d.series[i].name} · 近20日 ${pct(d.series[i].ret20d)} · '
              '20日波动率 ${pct(d.series[i].vol20d)}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
      ],
    );
  }

  static const _lineColors = [
    Color(0xFFE53935),
    Color(0xFF43A047),
    Color(0xFF42A5F5),
    Color(0xFFAB47BC),
  ];
}

class _CodePicker extends StatelessWidget {
  const _CodePicker({
    required this.label,
    required this.pool,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final List<StockSignal> pool;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
        Expanded(
          child: DropdownButton<String>(
            value: value,
            isExpanded: true,
            isDense: true,
            items: pool
                .map(
                  (s) => DropdownMenuItem(
                    value: s.code,
                    child: Text(
                      '${s.name} · ${s.code}',
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// ─── ④ 信号追踪页 ───
/// ─── ④ 信号追踪页（历史统计 + 单信号事件研究回测） ───
