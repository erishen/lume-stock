import 'package:material_ui/material_ui.dart';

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
