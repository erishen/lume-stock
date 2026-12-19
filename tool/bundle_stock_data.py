#!/usr/bin/env python3
"""从 stock-analyzer 库抽取一小撮 A 股样本，打包成 App 可随包分发的 JSON 资产。

产出（assets/data/，均为 ASCII 键名、无路径信息）：
  index.json   —— { generatedAt, latest, stocks: [{code,name,sector,sessions,close,change_pct,amount}] }
  ohlcv.json   —— { <code>: { dates[], open[], high[], low[], close[], volume[], amount[], turnover[] } }

lume-core 只消费这份裸 OHLCV，全部指标（RSI/KDJ/MACD/Bollinger/ATR/OBV/Williams）
由 lume_scripts/*.lume 用内建现算——App 不携带 ETL 的 51 列指标，也不依赖 C 端再算。

默认源按仓库相对路径推断（stock-analyzer 的 data/ 双库），可用 env/参数覆盖：
  STOCK_DB=... ASSET_DB=... python3 tool/bundle_stock_data.py --top 36 --sessions 60
"""
import argparse
import json
import os
import sqlite3
import sys
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
DEFAULT_STOCK_DB = (
    ROOT.parent.parent.parent / "invest-kit" / "apps" / "stock-analyzer" / "data" / "stock_analysis.db"
)
DEFAULT_ASSET_DB = (
    ROOT.parent.parent.parent / "invest-kit" / "apps" / "stock-analyzer" / "data" / "asset_snapshot.db"
)
DEFAULT_OUT = ROOT / "assets" / "data"

# 名称关键词 → 粗板块（仅供 UI 分组，非真实申万行业；半导体/光通信/软件
# 用子行业词拆细，其余归制造/消费/周期/金融）。
_SECTOR_RULES = [
    (("芯", "半导体", "存储", "晶圆", "光刻", "集成", "微电子", "微", "华虹",
      "中芯", "澜起", "瑞芯", "兆易", "长鑫", "寒武纪", "海光"), "半导体"),
    (("旭创", "新易盛", "通信", "光迅", "源杰", "太辰光", "华工", "光电",
      "亨通", "光纤", "天孚"), "通信"),
    (("软件", "信息", "数据", "数码", "计算机", "智能", "网络", "润和",
      "拓维", "神州"), "软件"),
    (("茅台", "白酒", "食品", "饮料", "医药", "医疗", "家电", "零售", "汽车", "消费"), "消费"),
    (("矿业", "能源", "电力", "煤炭", "石油", "钢铁", "化工", "有色", "材料",
      "黄金", "稀土"), "周期"),
    (("银行", "证券", "保险", "信托", "金融", "期货"), "金融"),
    (("制造", "工业", "机械", "电气", "精密", "长虹", "宁德", "富联", "工业"), "制造"),
]


def sector_of(name: str) -> str:
    for keys, label in _SECTOR_RULES:
        if any(k in name for k in keys):
            return label
    return "其他"


def prefixed(code: str) -> str:
    """裸 6 位代码 → 行情库用的 sh/sz 前缀（stock_analysis 只有 sh/sz）。"""
    if code.startswith("6"):
        return "sh" + code
    return "sz" + code


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--stock-db", type=Path, default=DEFAULT_STOCK_DB)
    ap.add_argument("--asset-db", type=Path, default=DEFAULT_ASSET_DB)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--top", type=int, default=36, help="按最新成交额选前 N 只")
    ap.add_argument("--sessions", type=int, default=60, help="每只抽取的交易日数")
    args = ap.parse_args()

    stock_db = args.stock_db
    asset_db = args.asset_db
    if not stock_db.exists():
        print(f"✗ 找不到行情库: {stock_db}", file=sys.stderr)
        return 1
    if not asset_db.exists():
        print(f"✗ 找不到快照库: {asset_db}", file=sys.stderr)
        return 1

    print(f"==> 行情库: {stock_db}")
    print(f"==> 快照库: {asset_db}")

    # 1) 选样：最新快照按成交额降序，取前 N 只（含名称）。
    snap = sqlite3.connect(str(asset_db))
    rows = snap.execute(
        "SELECT code, name, close, change_percent, amount, turnover_rate "
        "FROM asset_snapshot ORDER BY amount DESC LIMIT ?",
        (args.top * 3,),
    ).fetchall()
    snap.close()

    prices = sqlite3.connect(str(stock_db))
    # 最新交易日（全库口径）。
    latest = prices.execute("SELECT MAX(date) FROM stock_analysis").fetchone()[0]

    picked = []  # (code, name, close, change_pct, amount, turnover)
    for code, name, close, chg, amount, turnover in rows:
        pcode = prefixed(code)
        n = prices.execute(
            "SELECT COUNT(*) FROM stock_analysis WHERE code=?", (pcode,)
        ).fetchone()[0]
        if n >= args.sessions:
            picked.append((code, name, close, chg, amount, turnover))
        if len(picked) >= args.top:
            break

    # 2) 逐只抽 OHLCV 序列（升序，只取价量+换手，供 lume 现算指标）。
    ohlcv: dict[str, dict] = {}
    stocks = []
    for code, name, close, chg, amount, turnover in picked:
        seq = prices.execute(
            "SELECT date, open, high, low, close, volume, amount, turnover_rate "
            "FROM stock_analysis WHERE code=? ORDER BY date DESC LIMIT ?",
            (prefixed(code), args.sessions),
        ).fetchall()
        seq.reverse()
        ohlcv[code] = {
            "dates": [r[0] for r in seq],
            "open": [r[1] for r in seq],
            "high": [r[2] for r in seq],
            "low": [r[3] for r in seq],
            "close": [r[4] for r in seq],
            "volume": [r[5] for r in seq],
            "amount": [r[6] for r in seq],
            "turnover": [r[7] for r in seq],
        }
        # 注意：close/change_pct 不落 index——快照可能是不同时点，与 K 线末两日
        # 对不上（实测 300308 快照 440 vs K 线末收 409.6）。涨跌一律由 lume 从
        # 裸 OHLCV 现算（close[-1] vs close[-2]），K 线才是权威。
        stocks.append(
            {
                "code": code,
                "name": name,
                "sector": sector_of(name or ""),
                "sessions": len(seq),
                "amount": amount,
            }
        )
    prices.close()

    # 3) 落盘。
    args.out.mkdir(parents=True, exist_ok=True)
    index = {
        "generatedAt": datetime.now().isoformat(timespec="seconds"),
        "latest": latest,
        "stocks": stocks,
    }
    with open(args.out / "index.json", "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, separators=(",", ":"))
    with open(args.out / "ohlcv.json", "w", encoding="utf-8") as f:
        json.dump(ohlcv, f, ensure_ascii=False, separators=(",", ":"))

    size = sum(p.stat().st_size for p in args.out.glob("*.json"))
    print(f"==> 完成: {len(stocks)} 只 × {args.sessions} 交易日")
    print(f"    最新交易日 {latest}，产物 {args.out}，共 {size / 1024:.1f} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
