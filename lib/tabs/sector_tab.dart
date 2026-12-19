import 'package:material_ui/material_ui.dart';

import '../services/data_models.dart';
import '../services/lume_engine.dart';
import '../screens/stock_screen.dart';
import '../widgets/common.dart';

class SectorTab extends StatelessWidget {
  const SectorTab({super.key, this.loader});

  /// 测试注入点：为空时走真实 LumeEngine。
  final Future<SectorData?> Function()? loader;

  @override
  Widget build(BuildContext context) {
    return Loadable<SectorData>(
      load: loader ?? LumeEngine.loadSector,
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
                          pct(s.avgRet20d),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: upDownColor(s.avgRet20d),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '近5日 ${pct(s.avgRet5d)} · 近20日 ${pct(s.avgRet20d)}',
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
                                  '${t.name} ${pct(t.changePct)}',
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
