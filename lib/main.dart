import 'package:material_ui/material_ui.dart';

import 'services/data_models.dart';
import 'services/lume_engine.dart';
import 'services/watchlist_store.dart';
import 'widgets/charts.dart';

void main() {
  runApp(const LumeStockApp());
}

class LumeStockApp extends StatelessWidget {
  const LumeStockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'lume_stock',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E88E5),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF121212),
      ),
      home: const HomeShell(),
    );
  }
}

/// 涨跌颜色（A 股：红涨绿跌）。
Color _upDownColor(double v) => v > 0
    ? const Color(0xFFE53935)
    : (v < 0 ? const Color(0xFF43A047) : Colors.white70);

String _fmt(double? v, {int dec = 2}) =>
    v == null ? '—' : v.toStringAsFixed(dec);

String _pct(double? v) =>
    v == null ? '—' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(2)}%';

/// 主页外壳：底部导航 + IndexedStack 页签。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.universeLoader});

  /// 扫描页取数桩（测试注入；默认走 LumeEngine）。
  final Future<List<StockSignal>?> Function()? universeLoader;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final List<Widget> _tabs;

  static const _titles = [
    '信号扫描',
    '板块轮动',
    '对比',
    '信号追踪',
    '策略回测',
    'PIT 低换手',
    '关于',
  ];

  @override
  void initState() {
    super.initState();
    _tabs = [
      ScanTab(loader: widget.universeLoader),
      const SectorTab(),
      const CompareTab(),
      const TrackTab(),
      const StrategyTab(),
      const PitTab(),
      const AboutTab(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_index])),
      body: IndexedStack(index: _index, children: _tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.radar), label: '扫描'),
          NavigationDestination(icon: Icon(Icons.donut_large), label: '板块'),
          NavigationDestination(icon: Icon(Icons.compare_arrows), label: '对比'),
          NavigationDestination(icon: Icon(Icons.query_stats), label: '追踪'),
          NavigationDestination(
            icon: Icon(Icons.candlestick_chart),
            label: '策略',
          ),
          NavigationDestination(icon: Icon(Icons.hub_outlined), label: 'PIT'),
          NavigationDestination(icon: Icon(Icons.info_outline), label: '关于'),
        ],
      ),
    );
  }
}

/// 通用异步加载包装：loading / error(重试) / data(builder)。
class _Loadable<T> extends StatefulWidget {
  const _Loadable({
    super.key,
    required this.load,
    required this.builder,
    this.autoLoad = true,
  });
  final Future<T?> Function() load;
  final Widget Function(T data) builder;
  final bool autoLoad;

  @override
  State<_Loadable<T>> createState() => _LoadableState<T>();
}

class _LoadableState<T> extends State<_Loadable<T>> {
  T? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await widget.load();
      // 加载可能耗时数十秒（lume 现算），期间用户切页会让本 widget 被 dispose；
      // 此时再 setState 会抛 "setState() called after dispose()"。
      if (!mounted) return;
      if (d == null) {
        setState(() {
          _error = 'lume-core 不可用：未找到可执行文件';
          _loading = false;
        });
      } else {
        setState(() {
          _data = d;
          _loading = false;
        });
      }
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _ErrorBox(message: _error!, onRetry: _load);
    }
    return widget.builder(_data as T);
  }
}

/// ─── ① 信号扫描页 ───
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
    if (_error != null) return _ErrorBox(message: _error!, onRetry: _load);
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
                      color: _upDownColor(s.changePct),
                    ),
                  ),
                  Text(
                    _pct(s.changePct),
                    style: TextStyle(
                      fontSize: 12,
                      color: _upDownColor(s.changePct),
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
class SectorTab extends StatelessWidget {
  const SectorTab({super.key});

  @override
  Widget build(BuildContext context) {
    return _Loadable<SectorData>(
      load: LumeEngine.loadSector,
      builder: (data) {
        if (data.sectors.isEmpty) {
          return const Center(child: Text('暂无板块数据'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: data.sectors.length,
          itemBuilder: (context, i) {
            final s = data.sectors[i];
            return Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          s.sector,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${s.n} 只',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white54,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _pct(s.avgRet20d),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _upDownColor(s.avgRet20d),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '近5日 ${_pct(s.avgRet5d)} · 近20日 ${_pct(s.avgRet20d)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: s.top
                          .map(
                            (t) => InkWell(
                              // 钻取：点领涨股进个股详情。
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => StockScreen(code: t.code),
                                ),
                              ),
                              borderRadius: BorderRadius.circular(8),
                              child: Chip(
                                label: Text(
                                  '${t.name} ${_pct(t.changePct)}',
                                  style: const TextStyle(fontSize: 10),
                                ),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// ─── ③ 多股对比页 ───
class CompareTab extends StatefulWidget {
  const CompareTab({super.key});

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
    final stocks = await LumeEngine.loadUniverse();
    if (!mounted) return;
    if (stocks == null || stocks.isEmpty) return;
    setState(() {
      _pool = stocks;
      for (var i = 0; i < _codes.length; i++) {
        _codes[i] = stocks[i].code;
      }
    });
  }

  Future<void> _run() async {
    final picked = _codes.whereType<String>().toList();
    if (picked.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await LumeEngine.loadCompare(picked);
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
        if (_error != null) _ErrorBox(message: _error!, onRetry: _run),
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
              '${d.series[i].name} · 近20日 ${_pct(d.series[i].ret20d)} · '
              '20日波动率 ${_pct(d.series[i].vol20d)}',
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
class TrackTab extends StatefulWidget {
  const TrackTab({super.key});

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
    return _Loadable<TrackData>(
      load: LumeEngine.loadTrack,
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
                            _pct(s.avgFwd5),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: _upDownColor(s.avgFwd5),
                            ),
                          ),
                          Text(
                            '胜率 ${_fmt(s.winRate, dec: 1)}%',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                          Text(
                            '区间 ${_pct(s.worst)} ~ ${_pct(s.best)}',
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
    if (_error != null) return _ErrorBox(message: _error!, onRetry: _run);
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
                    _stat('平均收益', _pct(d.avg), _upDownColor(d.avg)),
                    _stat('胜率', '${_fmt(d.winRate, dec: 1)}%', Colors.white),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('最大回撤', _pct(d.maxDrawdown), Colors.orangeAccent),
                    _stat(
                      '区间',
                      '${_pct(d.worst)} ~ ${_pct(d.best)}',
                      Colors.white,
                    ),
                  ],
                ),
                if (d.byHold.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '持有期敏感性：5日 ${_pct(d.byHold['5'])} · '
                    '10日 ${_pct(d.byHold['10'])} · 20日 ${_pct(d.byHold['20'])}',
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
class StrategyTab extends StatefulWidget {
  const StrategyTab({super.key});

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
          child: _Loadable<StrategyData>(
            key: ValueKey('$_mode-$_recalc'),
            load: _mode == 'wf'
                ? () => LumeEngine.loadWalkforward(
                    topN: _topN,
                    window: _window,
                    rebal: _rebal,
                    retrainEvery: _retrain,
                    crossZs: _crossZs,
                  )
                : LumeEngine.loadStrategy,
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
                      'IC ${_fmt(data.ic, dec: 3)}',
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
                    _stat('策略总收益', _pct(m.totalRet), _upDownColor(m.totalRet)),
                    _stat('基准总收益', _pct(m.benchRet), _upDownColor(m.benchRet)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('日胜率', '${_fmt(m.winRate, dec: 1)}%', Colors.white),
                    _stat('最大回撤', _pct(m.maxDrawdown), Colors.orangeAccent),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '日收益 ${_pct(m.dailyAvg)} vs 基准 ${_pct(m.dailyBench)} · ${m.days} 个交易日',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                if (isWf && data.significance != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'IC 显著性（bootstrap ${data.significance!.nBoot}）：'
                    '95% CI [${_fmt(data.significance!.ciLow, dec: 3)}, '
                    '${_fmt(data.significance!.ciHigh, dec: 3)}] · '
                    'p(IC≤0)=${_fmt(data.significance!.pLeZero, dec: 2)} · '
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
                    '${data.costSensitivity.map((c) => '${c.cost} → ${_pct(c.totalRet)}').join(' · ')}',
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
                    '${data.featureIc.map((f) => '${f.name} ${_fmt(f.ic, dec: 3)}').join(' · ')}',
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
class PitTab extends StatefulWidget {
  const PitTab({super.key});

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
          child: _Loadable<PitLowturnData>(
            key: ValueKey('$_topN-$_rebal-$_recalc'),
            load: () => LumeEngine.loadPitLowturn(topN: _topN, rebal: _rebal),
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
                    _stat('0 成本', _pct(d.totalRet), _upDownColor(d.totalRet)),
                    _stat(
                      '${d.costBps}bps',
                      _pct(d.totalRetC1),
                      _upDownColor(d.totalRetC1),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat(
                      '50bps',
                      _pct(d.totalRetC2),
                      _upDownColor(d.totalRetC2),
                    ),
                    _stat('PIT 基准', _pct(d.benchRet), _upDownColor(d.benchRet)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _stat('期胜率', '${_fmt(d.winRate, dec: 1)}%', Colors.white),
                    _stat('最大回撤', _pct(d.maxDd), Colors.orangeAccent),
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
                  '结论与精确 PIT 相反（近似 0 成本 ${_pct(d.totalRet)} ≤ 池内基准 '
                  '${_pct(d.benchRet)}）。精确 PIT（研究级，全市场 5329 只、'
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
class AboutTab extends StatelessWidget {
  const AboutTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '数据源',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          '样本取自 invest-kit/apps/stock-analyzer 的全市场库（stock_analysis.db + '
          'asset_snapshot.db），由 tool/bundle_stock_data.py 按最新成交额选前 36 只 × 60 交易日，'
          '打包为裸 OHLCV 的 assets/data/{index,ohlcv}.json。名称与粗板块取自 asset_snapshot。',
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.5),
        ),
        const SizedBox(height: 16),
        const Text(
          '计算引擎',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          'lume-core（C11 语言解释器，自研）以 liblume.so 形态内嵌，由 lume_scripts/*.lume '
          '用量化内建（rsi/macd/bollinger/kdj/williams_r/atr/obv）从裸 OHLCV 现算全部指标。'
          '口径与 lume-scanner 一致：RSI 超卖<30/超买>70；MACD 金叉=hist 上穿 0；KDJ 金叉=K 上穿 D；'
          '威廉超卖<-80；OBV 放量=OBV>MA10；BOLL 破上/下轨。改脚本无需重编译 App。',
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.5),
        ),
        const SizedBox(height: 16),
        const Text(
          '局限性',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          '· 样本仅 36 只 × 60 交易日，信号/板块/追踪统计是小样本演示，不具备统计功效；\n'
          '· 板块按名称关键词粗分类，非真实申万行业；\n'
          '· iOS 未接入（禁止执行随包外部二进制）；\n'
          '· 数据不随真实行情更新，需 make data 重抽。',
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.5),
        ),
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 8),
        const Text(
          '免责声明：本项目为量化研究/工程演示工具，全部信号、指标与统计结果仅供参考，'
          '不构成投资建议。历史表现不代表未来收益。',
          style: TextStyle(fontSize: 12, color: Colors.white54, height: 1.5),
        ),
      ],
    );
  }
}

/// ─── 个股详情页（推送路由） ───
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
          ? _ErrorBox(message: _error!, onRetry: _load)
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
                        color: _upDownColor(d.perf.changePct ?? 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _pct(d.perf.changePct),
                      style: TextStyle(
                        fontSize: 16,
                        color: _upDownColor(d.perf.changePct ?? 0),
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
                _perfRow(
                  '近5日',
                  _pct(d.perf.ret5d),
                  '近20日',
                  _pct(d.perf.ret20d),
                ),
                const SizedBox(height: 4),
                _perfRow(
                  '60日高',
                  _fmt(d.perf.high60d),
                  '60日低',
                  _fmt(d.perf.low60d),
                ),
                const SizedBox(height: 4),
                _perfRow('20日波动率', _pct(d.perf.volatility20d), '板块', d.sector),
                const SizedBox(height: 4),
                _perfRow(
                  '最大回撤',
                  _pct(d.perf.maxDrawdown),
                  '夏普',
                  _fmt(d.perf.sharpe, dec: 1),
                ),
                const SizedBox(height: 4),
                _perfRow(
                  '年化收益',
                  _pct(d.perf.annReturn),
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
              'RSI ${_fmt(v.rsi, dec: 1)}（${v.rsiState}） · MACD ${v.macdState} · KDJ ${v.kdjState}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            Text(
              '威廉 ${_fmt(v.williamsR, dec: 1)}（${v.willState}） · OBV ${v.obvState} · BOLL ${v.bollState}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 40,
              color: Colors.orangeAccent,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
