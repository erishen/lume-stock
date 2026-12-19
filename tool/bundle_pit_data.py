#!/usr/bin/env python3
"""抽取 PIT 近似宽池数据打包到 assets/data/pit.json。

PIT（Point-in-Time）架构目的：让 App 回测「每期当时的成交额 top300」而非
「当前 top300 固定池」——后者是幸存者偏差（用最终赢家回溯历史）。

本脚本从 `quant/stock-algo-lume/research/data/history/stock_klines.db`（全市场
5485 只 × 13 年，复权 close + 未复权 amount/turnover）抽取「当前成交额 top600」
的近 `--sessions` 交易日（默认 750，约 3 年），只保留 PIT 低换手策略需要的
close/amount/turnover（含复权 close 用于收益，amount/turnover 未复权用于选股）。

数据量约束：lume `read_file()` 上限 16 MiB——top600 × 750 日实测 12 MiB 达标。
输出结构（`lowturn_pit.lume` 读取）：
  {code: {"dates": [...], "close": [...], "amount": [...], "turnover": [...]}}

用法：python3 tool/bundle_pit_data.py [--top 600] [--sessions 750] [--out ...]
"""
import argparse
import json
import sqlite3
import sys
import time
from pathlib import Path

# 项目根（individular-invest）：tool/ -> lume_stock -> flutter -> work -> root。
ROOT = Path(__file__).resolve().parents[4]
HISTORY_DB = ROOT / "quant/stock-algo-lume/research/data/history/stock_klines.db"
SNAPSHOT_DB = (
    ROOT / "invest-kit/apps/stock-analyzer/data/asset_snapshot.db"
)
DEFAULT_OUT = Path(__file__).resolve().parent.parent / "assets/data"


def main() -> int:
    ap = argparse.ArgumentParser(description="打包 PIT 近似宽池数据")
    ap.add_argument("--top", type=int, default=600, help="当前成交额前 N 只")
    ap.add_argument("--sessions", type=int, default=750, help="抽取交易日数（约 3 年）")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help="输出目录")
    ap.add_argument("--history-db", type=Path, default=HISTORY_DB, help="长历史库")
    ap.add_argument(
        "--snapshot-db", type=Path, default=SNAPSHOT_DB, help="当前快照库"
    )
    args = ap.parse_args()

    if not args.history_db.exists():
        print(f"✗ 找不到长历史库: {args.history_db}", file=sys.stderr)
        return 1
    if not args.snapshot_db.exists():
        print(f"✗ 找不到快照库: {args.snapshot_db}", file=sys.stderr)
        return 1

    t0 = time.time()
    hist = sqlite3.connect(str(args.history_db))
    snap = sqlite3.connect(str(args.snapshot_db))

    # 当前成交额 top600（含 name 供索引；PIT 选择用 amount 序列）。
    rows = snap.execute(
        "SELECT code,name FROM asset_snapshot ORDER BY amount DESC LIMIT ?",
        (args.top,),
    ).fetchall()
    top = {r[0]: r[1] for r in rows}

    # 长历史最近 --sessions 个交易日。
    days = [
        r[0]
        for r in hist.execute(
            "SELECT DISTINCT date FROM stock_klines ORDER BY date"
        )
    ]
    recent = days[-args.sessions :]
    if not recent:
        print("✗ 长历史库无日期", file=sys.stderr)
        return 1

    pit = {}
    for code in top:
        seq = hist.execute(
            "SELECT date,close,amount,turnover_rate FROM stock_klines "
            "WHERE code=? AND date>=? ORDER BY date",
            (code, recent[0]),
        ).fetchall()
        if len(seq) < args.sessions:
            continue  # 只留完整序列（保证每只同日对齐）
        pit[code] = {
            "dates": [r[0] for r in seq],
            "close": [r[1] for r in seq],
            "amount": [r[2] for r in seq],
            "turnover": [r[3] for r in seq],
        }

    args.out.mkdir(parents=True, exist_ok=True)
    path = args.out / "pit.json"
    with open(path, "w", encoding="utf-8") as f:
        json.dump(pit, f, ensure_ascii=False, separators=(",", ":"))

    hist.close()
    snap.close()
    size = path.stat().st_size // 1024 // 1024
    print(
        f"==> PIT 宽池: {len(pit)} 只 × {args.sessions} 日 "
        f"({recent[0]}~{recent[-1]}), {size} MiB -> {path}"
    )
    print(f"    耗时 {time.time() - t0:.1f}s（lume read_file 上限 16 MiB）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
