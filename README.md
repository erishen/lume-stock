# lume_stock

A 股行情 App：**lume-core**（自研 C11 语言解释器）内嵌计算引擎现算全部技术指标，**Flutter/Dart**
只负责编码输入与渲染。目标平台 **Android**；macOS 作为本地开发验证（子进程直跑 `~/.local/bin/lume-core`）。

## 架构

```
invest-kit/apps/stock-analyzer/data/{stock_analysis,asset_snapshot}.db (5GB 全市场)
    │
    ▼  tool/bundle_stock_data.py (按最新成交额选 300 只 × 250 交易日)
assets/data/index.json + ohlcv.json (裸 OHLCV, ~5MB)
    │
    ▼  运行时复制到应用 support 目录 (LumeEngine.ensureDataDir)
lume_scripts/*.lume (lume-core 处理脚本, 随包分发: universe/stock/sector/compare/track)
    │
    ├─ Android：lume-core 以 liblume.so 形态随包 → nativeLibraryDir 执行
    └─ macOS：子进程 Process.run(~/.local/bin/lume-core, script)
    ▼
stdout 一行 JSON (全部指标现算, NaN→null)
    │
    ▼  Dart data_models.dart 解析还原
Flutter UI (底部导航 6 页: 信号扫描 / 板块轮动 / 对比 / 信号追踪 / 策略回测 / 关于)
```

指标全部由 lume-core 的量化内建（`builtins_math_quant.inc`：`rsi` / `macd` / `bollinger` /
`kdj` / `williams_r` / `atr` / `obv`）从**裸 OHLCV** 现算——App 不携带 ETL 的 51 列指标列，
口径与 `lume-scanner` 一致（rsi 超卖<30 超买>70；macd 金叉=hist 上穿 0；kdj 金叉=K 上穿 D；
威廉超卖<-80；OBV 放量=OBV>MA10；boll 破上/下轨）。

## 快速开始

```bash
cd work/flutter/lume_stock

# 1) 抽取数据（stock-analyzer 库 → assets/data）
#    仓库不携带行情数据（版权与体积原因），克隆后必须先跑这一步
make data            # 或指定库: STOCK_DB=... ASSET_DB=... python3 tool/bundle_stock_data.py
make data-pit        # PIT 宽池 → assets/data/pit.json（需要 stock_klines.db）

# 2) 检查（格式 + 分析 + 全量测试）
make check

# 3) macOS：本地开发验证（直跑 ~/.local/bin/lume-core）
make build && make run

# 4) Android：交叉编译 lume-core 三 ABI → jniLibs → 构建 debug APK
make lume-android    # 或分步: make lume-no-apk && make build-apk
```

> lume-core 二进制必须存在（macOS `~/.local/bin/lume-core` **v0.16.10**，与 CI 固定版本一致），
> 否则 App 显示「lume-core 不可用」。**不要用 0.15.0**：它的 Linux 构建缺 `error()`
> 内置函数，`backtest` / `compare` / `stock` 三个脚本在 CI 上会检查失败（macOS 构建反而正常）。
> 数据更新：`make data` 重新打包 + 重建产物。

## lume 脚本

| 脚本 | 输入 | 输出 | 视图 |
|---|---|---|---|
| `universe.lume` | `DATA_DIR` | 全市场逐股信号摘要（RSI/MACD/KDJ/威廉/OBV/BOLL 现算 + 信号判定） | 信号扫描 |
| `stock.lume` | `DATA_DIR, CODE` | 单股 K 线（真实 open/high/low/volume）+ 全套指标序列 + 绩效 + 当日信号 + 历史信号触发点 `marks` | 个股详情 |
| `sector.lume` | `DATA_DIR` | 按名称粗板块聚合：平均涨跌 / 近 5·20 日收益 / 领涨股 top3 | 板块轮动 |
| `compare.lume` | `DATA_DIR, CODES` | 多股归一化累计收益（首日=100）+ 近 20 日收益 + 20 日波动率 | 多股对比 |
| `track.lume` | `DATA_DIR` | 各信号历史统计：触发次数 / 胜率 / 前瞻 5 日收益（均值·最好·最差） | 信号追踪 |
| `backtest.lume` | `DATA_DIR, SIGNAL, HOLD` | 单信号事件研究回测：CAR 平均累计收益路径 + 胜率/均值/最大回撤 + 持有期敏感性(5/10/20) | 信号追踪 |
| `strategy.lume` | `DATA_DIR` | **GBDT 机器学习信号回测**：技术面 7 维特征 → `gbdt_fit` 训练 → 时间分割样本外 → 等权 top5 组合 → 净值/IC/回撤/胜率（大样本自适应抽稀控 GBDT 成本） | 策略回测 |
| `walkforward.lume` | `DATA_DIR` | **GBDT walk_forward 样本外**：滚动 120 日窗口 / 每 15 日重训 → 每 5 日调仓 → **诚实执行（T+1 开盘成交 + 涨跌停可买过滤）** → 逐日 IC / 净值 / 回撤 / **组合约束(行业≤40%/单票≤25%)** / **三档成本敏感性(0/10/50bps)** / **bootstrap IC 显著性(95%CI + p值)** / **特征归因(单特征横截面 IC)**（规避时序漂移；大样本自适应抽稀控 GBDT 成本） | 策略回测 |

数值经 `round(v*100)/100` 输出两位小数；指标 warmup 前导空值以 `clean()` 把 NaN 转 `null`
（stdout 是严格合法 JSON）。排序/`top3` 选择在 lume 内完成（lume 无元素赋值，用「标记已选」法），
`universe.lume` 的列表排序交给 Dart（表现层，不算计算口径）。

## APP 内交互

- **信号扫描**：信号类型筛选 chips（11 类）+ 排序切换（信号数/涨幅/成交额）+
  自选星标（本地持久化 `watchlist.json`）+ 只看自选开关。
- **个股详情**：K 线下方叠**成交量柱**（与蜡烛同色），K 线上以**绿三角=买点、
  红三角=卖点**标注历史信号触发（lume 全量算 `marks`，Dart 按「买点优先、每日一次」聚合）。
  绩效卡含**最大回撤 / 夏普 / 年化收益**（专业风险口径）。
- **板块轮动**：领涨股 chip 可**钻取**进个股详情。
- **信号追踪**：上半部信号历史统计；下半部**单信号事件研究回测**——选信号 + 持有
  5/10/20 日，渲染触发后 CAR 路径、胜率、最大回撤、持有期敏感性。
- **策略回测**：**GBDT 机器学习信号**（技术面 7 维特征 → `gbdt_fit`/`gbdt_predict`）
  样本外回测——净值曲线（策略 vs 等权基准）、IC、总收益、胜率、最大回撤、
  **组合约束**（行业≤40% / 单票≤25%，对齐 stock-algo-lume）、**三档成本敏感性**
  （0/10/50 bps 单边）、**bootstrap IC 显著性**（95% CI + p 值）。
  顶部可切换**时间分割**（前 60% 训练 / 后 40% 样本外）或 **walk_forward**
  （滚动 120 日窗口 / 每 15 日重训 / 每 5 日调仓 / **诚实执行：T+1 开盘成交 +
  涨跌停可买过滤**，定期重训适应市场、规避时序漂移）。
  **横截面中性化开关**（z-score 特征 + 相对收益标签，消除市场系统性成分）——
  实验开关（默认关）。诚实结论：**IC 对样本高度敏感**——12-08 抽样 300 只下
  IC +0.048、p=0.004 显著（top8/rebal10 亦显著），但 12-09 抽样（成交额排名
  更新）下 IC -0.010、p=0.72 **不显著**（4 个参数组合全不显著）。**非稳健
  alpha**，是 12-08 特定样本产物——技术面 GBDT 本身无稳定横截面预测力，
  中性化未创造稳健 alpha，仅作工程探索。
  **特征归因**（单特征横截面 IC）：低波动率(vol) 负 IC 相对最强、板块(sector)
  正 IC 次之——**描述性**归因（当前样本整体不显著，仅供参考）。
  **基本面因子探索**（`quant/stock-algo-lume/.data/stock_public.db`，138 只真实
  A 股 × 235 日 × PIT 财务）：**E/P（盈利收益率）整体 IC +0.034、p=0.013 显著**、
  持有期 3/5/10/20 日全显著、winsorize 稳健——但**时段强敏感**（前 50% 时段
  IC -0.03 反向、后 50% +0.098 强正）且 selected 子集边缘（p=0.079）。
  **非稳健 alpha，是后段价值风格占优的时变现象**。B/P 方向对但不显著；
  ROE/营收增速**数据全 0 不可用**；**资金流无数据源**。与中性化结论一致：
  当前样本无稳健截面 alpha。App 300 只（成交额 top）与财务 138 只交集仅 55，
  历史 PIT 基本面暂不接入 App（universe 不匹配 + 因子不稳健）。
  **长历史因子验证**（`stock-algo-lume/research/data/history/stock_klines.db`，
  全市场 5485 只 × 13 年（2014-2026）3137 交易日，**PIT 无幸存者偏差**）：
  ① **动量/反转是幸存者偏差伪影**——用当前成交额 top300 回溯 250 日得
  mom10 IC +0.055、策略 +220%，但**PIT top300（每期当时成交额 top）动量/反转
  策略 13 年巨亏（-97%~-100%）**，证实「显著动量」来自用最终赢家回溯的前视偏差；
  ② **低换手（20 日均换手率最低 top5，持有 10-20 日）是唯一通过
  PIT+成本检验的因子**——13 年 0 成本 +248%、10bps +87%、换手仅 32-40%/期，
  但**分年度 9/13 年正**（2015/2018/2021/2022 熊市年负），且 **App 250 日样本
  turn20 IC 不显著（p=0.66）**——长历史有效但非每年稳定、App 样本信噪比不足。
  **诚实结论**：A 股短周期截面因子需**长历史 + PIT 无幸存者偏差 + 成本**三重检验
  才可信；App 的 300 只 × 250 日样本信噪比不足，暂无可稳健接入的信号。
  **App 接入尝试（低换手，扩数据到 750 日）**：当前成交额 top300 × 750 日
  （2023-10~2026-11），低换手策略 **+65%~+134% 全部跑输等权基准 +175%**——
  **App 的「当前 top300」固定池本身是幸存者偏差**（用最终赢家回溯），低换手
  （相对不活跃股）在池内跑输；而 PIT top300 低换手 +248% 跑赢。**App 固定池
  架构无法正确显现任何截面因子**（幸存者偏差 + 750 日 GBDT 性能超 60s 预算）。
  **结论**：低换手要接入 App 需 **PIT universe 架构**（每期当时成交额 top，数据量
  大），当前固定 top300 不适用；App 维持 250 日 + 原技术面特征（演示定位）。
  **PIT 架构验证（近 3 年）**：真 PIT 全市场（5329 只 × 750 日，每期当时成交额
  top300）低换手 **0 成本 +33.4% ≈ 等权基准 +31.4%（仅微跑赢）、扣 10bps 成本
  +27.7% 跑输**；而 13 年（2014-2022 为主）低换手 +248% 大幅跑赢。**低换手效应
  近年显著衰减**（分年度 2023 +14.9% → 2024 +25.1% → 2025 +7.8% → 2026 +3.2%，
  逐年递减）。**低换手 alpha 是历史现象（2014-2022 强），2023-2026 已失效**——
  即使 PIT 架构也仅微跑赢、扣成本跑输，**PIT 大工程不值得投入**。
  **PIT 架构已接入 App（正确性演示，非 alpha）**：`tool/bundle_pit_data.py`
  从 stock_klines 抽「当前成交额 top600 × 近 750 日（≈3 年）」打包
  `assets/data/pit.json`（12 MiB < lume read_file 16 MiB 上限）；`lowturn_pit.lume`
  每调仓日从「**当时**成交额 top300」选 20 日均换手最低 topN（PIT universe，
  消除固定池幸存者偏差），纯排序无 GBDT，20s < 60s 预算；App 新增「PIT 低换手」
  页签（`PitTab`）。**诚实结论**：PIT 回测正确、可审计，但近 3 年低换手
  **0 成本 +54% < PIT 基准 +72%（跑输）**，扣成本进一步跑输——PIT 消除的是
  **回测偏差**（用当前 top300 回溯历史），不是制造 alpha；低换手 alpha
  （2014-2022 强）近年已衰减。
  **精确 PIT 修正（2026-12-10，重要）**：上述「低换手已衰减」结论**基准选错**。
  正确基准是**策略所在 top300 宇宙等权**（非全市场等权）。精确 PIT（全市场 5329
  只 × 750 日，每期当时 top300）：**当期 top300 等权 3 年 -46.2%**（最活跃股大跌），
  低换手 **0 成本 +41.9% / 10bps +36.3% → 跑赢其 top300 基准 +80pp**——低换手
  效应近年**并非衰减**，而是 top300 宇宙整体大跌、低换手避开最差（Python 复核
  +33.4% vs -46.2%，+79.6pp 一致）。**App 的 top600 近似 PIT 是幸存者偏差代理**——
  池只含当前活跃股（剔除历史活跃现已边缘者），基准偏乐观，给出**与精确 PIT 相反**
  的结论（近似跑输 vs 精确跑赢）。**精确 PIT App 不可行**：数据 2019 只/52MB（>
  lume read_file 16MB 上限）+ lume 计算 977s（>>60s 预算，数据对象图内存压力）——
  App 无法精确显现，只能保留近似 PIT 页并诚实标注。
  （`quant/stock-algo-lume` 回测链路的精简移植：无 PIT 财务，样本演示。大样本
  （>60 只）自动抽稀训练样本/降 GBDT 轮数，控 App 内 60s 执行预算——36 只基准
  结果不受影响。）

## Android 集成

lume-core 在 Android 上以**可执行 ELF**（`liblume.so` 名义）随 APK 分发：

- `tool/build_lume_android.sh` 用 NDK 交叉编译 `work/lume/lume-core` 到
  `arm64-v8a / armeabi-v7a / x86_64`，放进 `android/app/src/main/jniLibs/<abi>/liblume.so`；
  产物经 `llvm-strip` + 私有路径泄露扫描（命中 `erishen|individular|/Users/` 即失败）。
- `android/app/build.gradle.kts` 开启 `useLegacyPackaging = true`：使 `.so` 解包落盘到
  `nativeLibraryDir`（targetSdk 29+ 唯一允许 exec 的位置）。
- `MainActivity.kt` 暴露 `flutter_app/lume` 通道返回 `nativeLibraryDir`，
  Dart `LumeEngine.findBinary()` 据此定位并执行 `liblume.so`。
- 数据与脚本经 Flutter assets 打包（`assets/data/` + `lume_scripts/`），运行期复制到
  应用 support 目录供 lume-core 读取。

### 版本号

`pubspec.yaml` 的 `version: 1.0.0+1` 里，`1.0.0` 是 versionName、`+1` 是 versionCode。
**versionCode 必须递增**，否则 Android 会判定「不是更新」并拒绝覆盖安装。
`make build-apk-release` 已用 git 提交数作 versionCode：

```bash
make build-apk-release            # versionCode = git rev-list --count HEAD
make build-apk-release BUILD=42   # 显式指定
```

debug 包仍是 `+1`，本地反复 `adb install -r` 不受影响。

### 产物与体积

release 默认按 ABI 拆分（`--split-per-abi`）：

| 产物 | 体积 |
|---|---|
| `app-arm64-v8a-release.apk` | 13.6MB |
| `app-armeabi-v7a-release.apk` | 13.1MB |
| `app-x86_64-release.apk` | 13.8MB |

对比：合并成单包是 27MB —— 三个 ABI 各带一份 Flutter 引擎，单包会把另外两份
白白塞进去。行情数据（`pit.json` 12.8MB + `ohlcv.json` 5.1MB，APK 内压缩后约
10MB）由样本规模决定，不随 ABI 变化。

## 数据来源与使用限制

行情与 PIT 数据来自公开抓取源（akshare / 东方财富 / 腾讯），**版权归交易所与原数据源
所有**，本项目只做研究用途的抽取与计算。因此：

- 仓库**不携带**这些数据（`.gitignore` 排除 `assets/data/*.json`，仅保留 `.gitkeep`）。
  克隆后按「快速开始」第 1 步自行生成，生成结果仅供本地研究与学习，请勿再分发。
- 本项目的 MIT 许可只覆盖**代码**，不涉及数据；数据的任何再分发都需自行取得授权。
- App 内的信号、指标与回测统计均为工程演示，不构成投资建议。

抽取路径：`invest-kit/apps/stock-analyzer` 的全市场库（`stock_analysis.db` + `asset_snapshot.db`）。
`tool/bundle_stock_data.py` 按最新快照成交额降序选前 N 只（默认 300）、每只抽近 250 交易日
裸 OHLCV + 换手，写入 JSON。名称取自 `asset_snapshot`，粗板块由名称关键词映射（非真实申万行业）。
注意：快照 `close/change_pct` 可能与 K 线末两日对不上（不同时点），故**不落 index**，
涨跌一律由 lume 从裸 OHLCV 现算。

## 健壮性

- `_num`/`_series` 过滤 `NaN/Infinity`（lume 已把 warmup 转 null，Dart 侧兜底），
  返回 `null` 显示「—」。
- 原生执行加 60s 超时，lume-core 挂起不再永久 spinner。
- 数据复制用「内容 hash 判新 + 临时文件 rename 原子写」（中断不留半截文件）。
- 无插件环境（flutter test）回退到项目根 `assets/data/` 与 `lume_scripts/`。

## 打包清单签名（A 层：构建机签名，端侧验签）

`lume_scripts/*.lume` 与 `assets/data/*.json` 一起随包分发，若被替换，App 会在用户设备上
执行未签脚本。A 层把「**构建机私钥签名 → 设备端带外公钥验签**」接进启动路径：

```
[构建/签名机]  ~/.lume-stock/bundle-signing.key（Ed25519 私钥，chmod 600，不入库）
  dart run tool/sign_bundle.dart sign
    → assets/bundle-manifest.json   { schema, generated_at, key_id, files:[{path,sha256,bytes}] }
    → assets/bundle-manifest.sig    Ed25519 签名（覆盖 manifest 原始字节，base64）
                    │ 随 APK/产物分发
                    ▼
[设备端]  lib/services/bundle_verifier.dart
  pinnedPublicKeyB64（公钥 pin 在源码里）
  LumeEngine.ensureBundleVerified()   ← 调用 lume-core 之前强制校验（fail closed）
    · 验签：manifest 原始字节 + sig 必须由 pin 公钥验证通过
    · 逐文件：lume_scripts/*.lume、assets/data/*.json 的 sha256 + 字节数与清单一致
    · 额外文件（未列入清单）一律拒绝；缺文件/尺寸不符/摘要不符均拒绝
```

常用命令（项目根）：

```bash
make bundle-keygen          # 生成签名私钥（写 ~/.lume-stock/，打印需 pin 的公钥）
make bundle-sign            # 签 lume_scripts + assets/data → assets/bundle-manifest.{json,sig}
make bundle-verify          # 本地完整验签（需先 make data）
dart run tool/sign_bundle.dart verify --signature-only   # CI 用：只验 manifest 签名
```

集成点：`LumeEngine._ensureScripts()` / `_ensureDataDir()` 在拷贝资产前先调用
`ensureBundleVerified()`，失败抛 `LumeException`（UI 走 ErrorBox），**不会回退到本地目录**。
CI 的 `bundle manifest signature check` 步骤在无行情数据的环境下校验 manifest 签名本身。

**数据重新生成后要重签**：`assets/data/*.json` 不入库，克隆后 `make data` / `make data-pit`
产出的字节与已提交清单不一致 → 端侧会 fail-closed 拒绝运行。两种处理：

```bash
make bundle-sign            # 有发布私钥（~/.lume-stock/bundle-signing.key）时：重签并提交清单/签名
make bundle-sign-dev        # 无发布私钥时：生成 build/dev-bundle.key 本地开发密钥并重签，
                            # 按提示用 flutter run --dart-define=LUME_BUNDLE_PUBKEY=<开发公钥>
                            # 覆盖验签公钥（不改发布的 pin，也不提交开发密钥）
```

### A2：原生引擎 `liblume.so` 与 APK 签名证书

签名清单同时覆盖**原生引擎**与**APK 签名证书**：

- **原生引擎**：`tool/sign_bundle.dart sign` 把 `android/app/src/main/jniLibs/<abi>/liblume.so`
  的 sha256/字节数写入清单 `native[]`（按 ABI 一条）；Android 上 `LumeEngine.ensureNativeVerified(bin)`
  在 `Process.run` 之前用同一份签名清单核对当前 ABI 的 `liblume.so`——与脚本/数据同样受构建机签名保护，
  不一致/缺失/ABI 不在清单 → 拒绝执行（fail closed）。`jniLibs` 不入库，CI 仍只验清单签名。
- **APK 签名证书 pin**：`MainActivity` 新增 `signingCertSha256`（PackageManager 取 APK 签名证书
  SHA-256，API 28+ 用 `signingInfo`，更低版本用 `signatures`）；`LumeEngine.ensureBundleVerified()`
  在 **release 构建**（`kReleaseMode`）的 Android 上比对 `BundleVerifier.pinnedApkCertSha256`
  （或 `--dart-define=LUME_APK_CERT_SHA256`），不一致即拒绝（检测重打包）；debug/profile
  构建用 debug 证书，跳过该比对。
- **Release 签名**：`android/app/build.gradle.kts` 读取仓库外
  `~/.lume-stock/release.keystore.properties`（`chmod 600`，含 keystore 路径/口令，**不入库**；
  `LUME_KEYSTORE_PROPS` 可覆盖路径），存在即用于 `release` 构建，否则回退 debug 签名。
  `make cert-pin-release` 打印 release 证书 SHA-256（= `pinnedApkCertSha256`，已填入）。
- **APK 制品校验**：`make verify-apk`（`tool/verify_apk.py`）拆开 `app-release.apk`，核对签名证书
  与 pin 一致、包内 `lume_scripts/*.lume` / `assets/data/*.json` / `lib/<abi>/liblume.so`
  与签名清单逐项 sha256 一致——构建期同款检查。

**诚实口径（边界）**：

- 这是**同设备供应链 tamper-evident**：能检测「构建后资产被替换 / 夹带未签脚本 / 清单被改写 /
  `liblume.so` 被替换 / APK 被重打包（配置证书 pin 后）」，因为签名必须由 pin 公钥验证通过；
  但**公钥与验签代码随 APK 分发**，重打包 APK 可替换公钥与验签逻辑 → **不是 tamper-proof**；
  APK 证书 pin 在**未配置时跳过**（不视为通过），更强需 Play Integrity / 硬件密钥认证。
- **不构成跨物理机器信任根分离**：执行（lume-core）、验签、公钥都在同一台设备、同一信任域；
  真正的跨物理机器信任根分离需要把私钥与验证侧放到另一台物理机（见
  `lume-verified-agent` 的 `make demo-cross-machine`）。
- 公钥轮换需随 App 发版更新 `pinnedPublicKeyB64`；签名私钥丢失/轮换的流程与密钥保管不在本仓库内。

## 已知限制

- **iOS 未接入**：iOS 禁止执行随包外部二进制（无 `exec`、需签名），lume-core 不能以
  `liblume.so` 子进程方式运行。
- 样本为 300 只 × 250 交易日（按最新成交额降序前 300，非全市场）；全市场 5605 只
  超出 App 内 lume 计算预算（walk_forward 需分钟级），建议用
  `quant/stock-algo-lume` 桌面链路做全市场回测。数据不随真实行情更新，需 `make data` 重抽。
- 板块按名称关键词粗分类（半导体/通信/软件/消费/周期/金融/制造），非真实申万行业；
  `track.lume` 的信号历史统计是小样本（每信号几十~几百次触发），不具备统计功效。
- 信号口径是工程演示（同 lume-scanner），**不构成投资建议**。

## 目录结构

```
lume_stock/
├── Makefile                     # 构建入口
├── pubspec.yaml                 # 依赖 + assets(lume_scripts/, assets/data/)
├── assets/data/                 # 打包数据（bundle_stock_data.py 产物）
├── lume_scripts/                # lume-core 处理脚本
│   ├── universe.lume            # 全市场信号扫描
│   ├── stock.lume               # 单股 K 线(真实 OHLCV) + 指标 + 绩效
│   ├── sector.lume              # 板块轮动聚合
│   ├── compare.lume             # 多股归一化对比
│   ├── track.lume               # 信号历史胜率/前瞻收益
│   ├── backtest.lume            # 单信号事件研究回测（CAR）
│   ├── strategy.lume            # GBDT 时间分割样本外回测
│   └── walkforward.lume         # GBDT walk_forward + 组合约束/成本/中性化
├── assets/bundle-manifest.json  # 打包清单（签名机生成，files:[{path,sha256,bytes}]）
├── assets/bundle-manifest.sig   # 清单 Ed25519 签名（端侧带外公钥验签）
├── tool/
│   ├── sign_bundle.dart         # 构建期签名 / 校验打包清单（keygen|sign|verify）
│   ├── bundle_stock_data.py     # stock-analyzer 库 → assets/data 抽取
│   └── build_lume_android.sh    # 交叉编译 lume-core → jniLibs（3 ABI）
├── lib/
│   ├── main.dart                # UI（底部导航 6 页 + 个股详情 + 扫描筛选/自选）
│   ├── services/
│   │   ├── lume_engine.dart     # lume-core 集成（子进程 + 落盘 + 8 脚本分发）
│   │   ├── data_models.dart     # 模型（安全解析 NaN/Infinity + 买卖点聚合）
│   │   └── watchlist_store.dart # 自选股本地持久化（support/watchlist.json）
│   └── widgets/charts.dart      # 自绘图表（K 线+量能+买卖点、折线、多序列）
├── test/
│   ├── data_models_test.dart    # 模型解析（含 sector/compare/track）
│   └── widget_test.dart         # UI 冒烟（注入桩取数）
└── android/                     # Android 平台（jniLibs + MainActivity 通道）
```
