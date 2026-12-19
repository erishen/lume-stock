import 'package:material_ui/material_ui.dart';

import 'services/data_models.dart';
import 'tabs/about_tab.dart';
import 'tabs/compare_tab.dart';
import 'tabs/pit_tab.dart';
import 'tabs/scan_tab.dart';
import 'tabs/sector_tab.dart';
import 'tabs/strategy_tab.dart';
import 'tabs/track_tab.dart';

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
