import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../services/watchlist_store.dart';
import '../screens/stock_screen.dart';
import '../widgets/common.dart';

class ScanTab extends StatefulWidget {
  const ScanTab({super.key, this.loader, this.watchLoader});
  final Future<List<StockSignal>?> Function()? loader;

  /// 自选加载桩（测试注入，避免 path_provider 在 fake-async 下挂起）。
  final Future<Set<String>> Function()? watchLoader;

  @override
  State<ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends State<ScanTab> {
  List<StockSignal>? _stocks;
  bool _loading = true;
  String? _error;

  // 表现层状态：自选、信号筛选、排序、只看自选。
  Set<String> _watch = {};
  String? _filter;
  int _sort = 0; // 0=信号数 1=涨幅 2=成交额
  bool _onlyWatch = false;

  static const _allSignals = [
    'RSI超买',
    'RSI超卖',
    'MACD金叉',
    'MACD死叉',
    'KDJ金叉',
    'KDJ死叉',
    '威廉超卖',
    '威廉超买',
    'OBV放量',
    '破上轨',
    '破下轨',
  ];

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
      final stocks = widget.loader != null
          ? await widget.loader!()
          : await LumeEngine.loadUniverse();
      if (!mounted) return;
      if (stocks == null) {
        setState(() {
          _error = 'lume-core 不可用：未找到可执行文件';
          _loading = false;
        });
        return;
      }
      final sorted = [...stocks]..sort((a, b) => b.score.compareTo(a.score));
      final watch = widget.watchLoader != null
          ? await widget.watchLoader!()
          : await WatchlistStore.instance.load();
      if (!mounted) return;
      setState(() {
        _stocks = sorted;
        _watch = watch;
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

  List<StockSignal> get _visible {
    final all = _stocks ?? const <StockSignal>[];
    var list = all.where((s) {
      if (_onlyWatch && !_watch.contains(s.code)) return false;
      if (_filter != null && !s.signals.contains(_filter)) return false;
      return true;
    }).toList();
    list.sort((a, b) {
      switch (_sort) {
        case 1:
          return b.changePct.compareTo(a.changePct);
        case 2:
          return b.amount.compareTo(a.amount);
        default:
          return b.score.compareTo(a.score);
      }
    });
    return list;
  }

  Future<void> _toggleWatch(String code) async {
    final on = await WatchlistStore.instance.toggle(code);
    if (!mounted) return;
    setState(() {
      if (on) {
        _watch.add(code);
      } else {
        _watch.remove(code);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorBox(message: _error!, onRetry: _load);
    final stocks = _visible;
    final total = _stocks?.length ?? 0;
    return Column(
      children: [
        // 工具行：样本数 + 只看自选 + 刷新。
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
          child: Row(
            children: [
              Text(
                '样本 ${_onlyWatch ? stocks.length : total} 只'
                '${_onlyWatch ? ' / 自选' : ''}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const Spacer(),
              Text(
                '只看自选',
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
              Switch(
                value: _onlyWatch,
                onChanged: (v) => setState(() => _onlyWatch = v),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _loading ? null : _load,
              ),
            ],
          ),
        ),
        // 信号类型筛选（横向滚动）。
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              _filterChip(null, '全部'),
              for (final sig in _allSignals) _filterChip(sig, sig),
            ],
          ),
        ),
        // 排序切换。
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              _sortButton(0, '信号数'),
              _sortButton(1, '涨幅'),
              _sortButton(2, '成交额'),
            ],
          ),
        ),
        Expanded(
          child: stocks.isEmpty
              ? const Center(
                  child: Text(
                    '无匹配（可切换筛选/只看自选）',
                    style: TextStyle(color: Colors.white38),
                  ),
                )
              : ListView.builder(
                  itemCount: stocks.length,
                  itemBuilder: (context, i) => _StockRow(
                    s: stocks[i],
                    isWatch: _watch.contains(stocks[i].code),
                    onToggleWatch: () => _toggleWatch(stocks[i].code),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => StockScreen(code: stocks[i].code),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _filterChip(String? sig, String label) {
    final active = _filter == sig;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: active,
        onSelected: (_) => setState(() => _filter = sig),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Widget _sortButton(int idx, String label) {
    final active = _sort == idx;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: active,
        onSelected: (_) => setState(() => _sort = idx),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow({
    required this.s,
    required this.onTap,
    required this.isWatch,
    required this.onToggleWatch,
  });
  final StockSignal s;
  final VoidCallback onTap;
  final bool isWatch;
  final VoidCallback onToggleWatch;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              // 自选星标。
              InkWell(
                onTap: onToggleWatch,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    isWatch ? Icons.star : Icons.star_border,
                    size: 20,
                    color: isWatch ? Colors.amber : Colors.white38,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${s.code} · ${s.sector}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: s.signals.isEmpty
                          ? [
                              const Text(
                                '无信号',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white38,
                                ),
                              ),
                            ]
                          : s.signals
                                .map(
                                  (t) => Chip(
                                    label: Text(
                                      t,
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                )
                                .toList(),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    s.close.toStringAsFixed(2),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: upDownColor(s.changePct),
                    ),
                  ),
                  Text(
                    pct(s.changePct),
                    style: TextStyle(
                      fontSize: 12,
                      color: upDownColor(s.changePct),
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (s.rsi != null)
                    Text(
                      'RSI ${s.rsi!.toStringAsFixed(1)}',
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
    );
  }
}

/// ─── ② 板块轮动页 ───
