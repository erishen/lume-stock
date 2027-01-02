import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'bundle_verifier.dart';
import 'data_models.dart';

/// lume-core（C11 单二进制解释器，自研语言）的进程级集成层。
///
/// 职责分工：Dart 负责把打包数据/脚本落到应用可读写目录、编码输入、渲染；
/// lume-core 负责股票指标的全部计算口径（.lume 脚本可热改，无需重编译 App）。
///
/// 数据流（以 universe 为例）：
///   `assets/data/{index,ohlcv}.json`（打包）→ 复制到应用 support 目录的 `data/`
///   → 进程: `lume-core lume_scripts/universe.lume`  环境变量 DATA_DIR
///   → stdout 一行 JSON → 这里解析还原成 `List<StockSignal>`。
class LumeEngine {
  LumeEngine._();

  /// lume 脚本清单：从 asset manifest 动态发现，而不是硬编码数组。
  ///
  /// 硬编码版本曾在新增 `common.lume`（被九个脚本 import）时漏掉同步 —— 构建、
  /// analyze、单元测试全绿，只有真机才会因 `import "common.lume"` 找不到文件而
  /// 全盘失败。改为列 manifest 后，新增脚本不需要再改任何 Dart 代码。
  static Future<List<String>> _scriptNames() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest
        .listAssets()
        .where((a) => a.startsWith('lume_scripts/') && a.endsWith('.lume'))
        .map((a) => a.substring('lume_scripts/'.length))
        .toList()
      ..sort();
  }

  /// Android 上定位 `liblume.so` 的通道（MainActivity 提供 nativeLibraryDir）。
  static const _channel = MethodChannel('flutter_app/lume');

  /// 按平台定位 lume-core 二进制：
  /// - Android：以 `liblume.so` 形态打包在 `jniLibs/<abi>`，从 nativeLibraryDir
  ///   执行（targetSdk 29+ 唯一允许 exec 的位置），路径经 MainActivity 通道获取。
  /// - 桌面（macOS/Linux）：环境变量 `LUME_CORE_BIN` →
  ///   `~/.local/bin/lume-core`（install.sh 默认位）→ `/usr/local/bin`。
  static Future<String?> findBinary() async {
    if (Platform.isAndroid) {
      try {
        final dir = await _channel.invokeMethod<String>('nativeLibDir');
        if (dir == null) return null;
        final path = '$dir/liblume.so';
        return File(path).existsSync() ? path : null;
      } on MissingPluginException {
        return null;
      } on PlatformException {
        return null;
      }
    }
    final home = Platform.environment['HOME'];
    final candidates = <String>[
      if (Platform.environment['LUME_CORE_BIN'] != null)
        Platform.environment['LUME_CORE_BIN']!,
      if (home != null) '$home/.local/bin/lume-core',
      '/usr/local/bin/lume-core',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  /// 打包清单端侧验签（A 层：构建机签名，端侧带外公钥验签）。
  ///
  /// 在调用 lume-core 之前强制校验：清单签名必须由 pin 的公钥验证通过，且每个
  /// `lume_scripts/*.lume` / `assets/data/*.json` 的 sha256 与清单一致；任何缺失、
  /// 篡改或夹带未列文件都拒绝运行（fail closed）。失败抛 [LumeException]。
  /// 单飞：启动时多个页签并发调用共享同一次校验。
  static Future<void>? _bundleFuture;
  static Future<void> ensureBundleVerified() {
    final f = _bundleFuture ??= _verifyBundle();
    f.then(
      (_) {},
      onError: (_) {
        _bundleFuture = null; // 失败允许重试
      },
    );
    return f;
  }

  /// 读取清单 + 签名资产（base64 文本 → 64 字节签名）。失败抛 LumeException。
  static Future<({Uint8List manifestBytes, Uint8List sigBytes})>
  _loadManifestAssets() async {
    try {
      final m = await rootBundle.load(BundleVerifier.manifestAsset);
      final manifestBytes = m.buffer.asUint8List(
        m.offsetInBytes,
        m.lengthInBytes,
      );
      final s = await rootBundle.load(BundleVerifier.signatureAsset);
      final sRaw = s.buffer.asUint8List(s.offsetInBytes, s.lengthInBytes);
      final sigBytes = Uint8List.fromList(
        base64Decode(utf8.decode(sRaw).trim()),
      );
      return (manifestBytes: manifestBytes, sigBytes: sigBytes);
    } catch (e) {
      throw LumeException('打包清单/签名缺失，拒绝运行 lume-core', '$e');
    }
  }

  static Future<void> _verifyBundle() async {
    final a = await _loadManifestAssets();
    final manifest = jsonDecode(utf8.decode(a.manifestBytes)) as Map;
    final files = <String, List<int>>{};
    for (final raw in (manifest['files'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final path = raw['path'];
      if (path is! String) continue;
      try {
        final d = await rootBundle.load(path);
        files[path] = d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
      } catch (_) {
        // 缺失的文件交给验证器统一报 missing
      }
    }
    final r = await BundleVerifier.verify(
      manifestBytes: a.manifestBytes,
      signatureBytes: a.sigBytes,
      files: files,
    );
    if (!r.ok) {
      throw LumeException('打包清单验签失败，拒绝运行 lume-core', r.reason);
    }
    await _verifyApkCert();
  }

  /// APK 签名证书 pin（Android，仅 release 构建）：重打包 APK 会被替换签名证书
  /// → 拒绝运行。pin 未配置或非 release（debug/profile 用 debug 证书）时跳过。
  static Future<void> _verifyApkCert() async {
    if (!Platform.isAndroid) return;
    if (!kReleaseMode) return; // debug/profile 用 debug 证书，不比对发布证书 pin
    final pin = BundleVerifier.effectiveApkCertSha256.trim();
    if (pin.isEmpty) return;
    String? actual;
    try {
      actual = await _channel.invokeMethod<String>('signingCertSha256');
    } on MissingPluginException {
      actual = null;
    } on PlatformException {
      actual = null;
    }
    final r = BundleVerifier.verifyApkCert(actualSha256: actual);
    if (!r.ok) {
      throw LumeException('APK 签名证书校验失败，拒绝运行 lume-core', r.reason);
    }
  }

  /// 原生引擎 `liblume.so` 验签（Android）：从 nativeLibraryDir 执行前，
  /// 用同一份签名清单核对当前 ABI 的 liblume.so sha256/字节数。
  static final Map<String, Future<void>> _nativeChecks = {};
  static Future<void> ensureNativeVerified(String binPath) {
    final existing = _nativeChecks[binPath];
    if (existing != null) return existing;
    final f = _verifyNativeBinary(binPath);
    _nativeChecks[binPath] = f;
    f.then(
      (_) {},
      onError: (_) {
        _nativeChecks.remove(binPath); // 失败允许重试
      },
    );
    return f;
  }

  static Future<void> _verifyNativeBinary(String binPath) async {
    if (!Platform.isAndroid) return;
    final a = await _loadManifestAssets();
    final abi = Directory(binPath).parent.uri.pathSegments
        .where((s) => s.isNotEmpty)
        .last;
    final bytes = await File(binPath).readAsBytes();
    final r = await BundleVerifier.verifyNative(
      manifestBytes: a.manifestBytes,
      signatureBytes: a.sigBytes,
      abi: abi,
      bytes: bytes,
    );
    if (!r.ok) {
      throw LumeException('原生引擎 liblume.so 验签失败，拒绝执行', r.reason);
    }
  }

  /// 把 lume_scripts assets 复制到应用可读写路径（二进制无法读包内 asset 路径）。
  /// 复制每次执行都刷新，保证脚本与包内版本一致。
  /// 无插件环境（flutter test）回退到项目根的 lume_scripts/。
  ///
  /// 单飞（single-flight）：多个页签在启动时并发调用，共享同一次复制，
  /// 避免并发写同名临时文件导致的 rename 竞争。
  static Future<String?>? _scriptsFuture;
  static Future<String?> ensureScripts() {
    final f = _scriptsFuture ??= _ensureScripts();
    f.then(
      (v) {
        if (v == null) _scriptsFuture = null; // 失败允许重试
      },
      onError: (_) {
        _scriptsFuture = null; // 验签失败等异常同样允许重试
      },
    );
    return f;
  }

  static Future<String?> _ensureScripts() async {
    await ensureBundleVerified(); // 验签失败直接抛出，不进入本地回退
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/lume_scripts');
      await dir.create(recursive: true);
      for (final name in await _scriptNames()) {
        final raw = await rootBundle.loadString('lume_scripts/$name');
        await File('${dir.path}/$name').writeAsString(raw, flush: true);
      }
      return dir.path;
    } catch (_) {
      final local = Directory('lume_scripts');
      return local.existsSync() ? local.path : null;
    }
  }

  /// 把 `assets/data/{index,ohlcv}.json` 复制到应用可读写目录。
  /// 目标已存在且内容 hash 一致则跳过（避免重复拷贝）。
  /// 写入用「临时文件 + rename」原子替换：中断不留半截文件。
  /// 无插件环境（flutter test）回退到项目根 assets/data/。
  ///
  /// 单飞（single-flight）：并发调用共享同一次复制，避免 rename 竞争。
  static Future<String?>? _dataDirFuture;
  static Future<String?> ensureDataDir() {
    final f = _dataDirFuture ??= _ensureDataDir();
    f.then(
      (v) {
        if (v == null) _dataDirFuture = null; // 失败允许重试
      },
      onError: (_) {
        _dataDirFuture = null; // 验签失败等异常同样允许重试
      },
    );
    return f;
  }

  /// 数据布局版本：`make data` / `make data-pit` 的产物结构变化时手动 +1。
  static const _dataSchemaVersion = '1';
  static const _dataFiles = ['index.json', 'ohlcv.json', 'pit.json'];

  static Future<String?> _ensureDataDir() async {
    await ensureBundleVerified(); // 验签失败直接抛出，不进入本地回退
    try {
      final support = await getApplicationSupportDirectory();
      final dataDir = Directory('${support.path}/data');
      await dataDir.create(recursive: true);

      // 快路径：marker 与磁盘一致就完全不碰 assets。旧实现每次冷启动都要
      // rootBundle.load 三个文件共 18MB，再对 13MB 的 pit.json 做一次同步
      // readAsBytesSync + 逐字节哈希——纯白算，而且会阻塞 UI 线程。
      final marker = File('${dataDir.path}/.bundle.json');
      if (await _bundleMatches(marker, dataDir)) return dataDir.path;

      final sizes = <String, int>{};
      for (final f in _dataFiles) {
        final asset = await rootBundle.load('assets/data/$f');
        final bytes = asset.buffer.asUint8List(
          asset.offsetInBytes,
          asset.lengthInBytes,
        );
        sizes[f] = bytes.length;
        final tmp = File('${dataDir.path}/$f.tmp');
        await tmp.writeAsBytes(bytes, flush: false);
        await tmp.rename('${dataDir.path}/$f');
      }
      await marker.writeAsString(
        jsonEncode({'schema': _dataSchemaVersion, 'sizes': sizes}),
        flush: false,
      );
      return dataDir.path;
    } catch (_) {
      final local = Directory('assets/data');
      return local.existsSync() ? local.path : null;
    }
  }

  /// marker 存在、schema 一致、三个文件都在且字节数对得上，才允许跳过解包。
  /// 用大小而非内容哈希：数据由 `make data` 生成，内容变了字节数基本必然变；
  /// 万一没变，改 `_dataSchemaVersion` 强制刷新。
  static Future<bool> _bundleMatches(File marker, Directory dataDir) async {
    try {
      if (!marker.existsSync()) return false;
      final raw = jsonDecode(await marker.readAsString());
      if (raw is! Map || raw['schema'] != _dataSchemaVersion) return false;
      final sizes = raw['sizes'];
      if (sizes is! Map) return false;
      for (final f in _dataFiles) {
        final expect = sizes[f];
        final target = File('${dataDir.path}/$f');
        if (expect is! int || !target.existsSync()) return false;
        if (await target.length() != expect) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 运行 lume 脚本并解析最后一行 JSON。
  /// 找不到二进制/脚本时返回 null，由调用方决定降级策略。
  static Future<Map<String, dynamic>?> _run(
    String script, {
    Map<String, String>? extraEnv,
  }) async {
    final bin = await findBinary();
    if (bin == null) return null;
    await ensureNativeVerified(bin); // Android：liblume.so 必须与签名清单一致
    final scripts = await ensureScripts();
    if (scripts == null) return null;

    // 只给子进程它真正需要的：脚本入参 + 最小运行环境。
    // Process.run 默认 includeParentEnvironment=true，会把宿主全部环境变量
    // （代理配置、可能存在的 API key）灌进子进程；父环境的同名变量还会意外
    // 覆盖脚本入参（例如父进程恰好设了 DATA_DIR）。
    final host = Platform.environment;
    final env = <String, String>{
      ...?extraEnv,
      for (final k in const ['PATH', 'HOME', 'LANG', 'LC_ALL', 'TMPDIR'])
        k: ?host[k],
    };

    final result =
        await Process.run(
          bin,
          ['$scripts/$script'],
          environment: env,
          includeParentEnvironment: false,
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        ).timeout(
          const Duration(seconds: 60),
          onTimeout: () =>
              throw LumeException('lume-core 脚本 $script 执行超时（60s）', ''),
        );
    if (result.exitCode != 0) {
      throw LumeException(
        'lume-core 脚本 $script 退出码 ${result.exitCode}',
        result.stderr.trim(),
      );
    }
    return _decodeLastJsonLine(result.stdout, result.stderr);
  }

  /// 全市场信号扫描（universe.lume）：指标全部由 lume-core 现算。
  static Future<List<StockSignal>?> loadUniverse() async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run('universe.lume', extraEnv: {'DATA_DIR': dataDir});
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return UniverseData.fromMap(m).stocks;
  }

  /// 单只股票详情（stock.lume）：K 线 + 全套指标序列 + 绩效。
  static Future<StockDetail?> loadStock(String code) async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run(
      'stock.lume',
      extraEnv: {'DATA_DIR': dataDir, 'CODE': code},
    );
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return StockDetail.fromMap(m);
  }

  /// 板块轮动（sector.lume）：按名称粗板块聚合。
  static Future<SectorData?> loadSector() async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run('sector.lume', extraEnv: {'DATA_DIR': dataDir});
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return SectorData.fromMap(m);
  }

  /// 多股归一化对比（compare.lume）：最多 4 只。
  static Future<CompareData?> loadCompare(List<String> codes) async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run(
      'compare.lume',
      extraEnv: {'DATA_DIR': dataDir, 'CODES': codes.join(',')},
    );
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return CompareData.fromMap(m);
  }

  /// 信号历史追踪（track.lume）：各信号胜率/前瞻 5 日收益。
  static Future<TrackData?> loadTrack() async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run('track.lume', extraEnv: {'DATA_DIR': dataDir});
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return TrackData.fromMap(m);
  }

  /// 单信号事件研究回测（backtest.lume）：CAR 路径 + 持有期统计。
  static Future<BacktestData?> loadBacktest(String signal, int hold) async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run(
      'backtest.lume',
      extraEnv: {'DATA_DIR': dataDir, 'SIGNAL': signal, 'HOLD': '$hold'},
    );
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return BacktestData.fromMap(m);
  }

  /// 机器学习信号回测（strategy.lume）：GBDT 信号 + 时间分割样本外。
  static Future<StrategyData?> loadStrategy() async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final m = await _run('strategy.lume', extraEnv: {'DATA_DIR': dataDir});
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return StrategyData.fromMap(m);
  }

  /// 机器学习信号 walk_forward（walkforward.lume）：滚动窗口 + 定期重训。
  /// [params] 可选覆盖：top_n / window / rebal / retrain（重跑 lume 看敏感性）。
  /// [crossZs] 横截面中性化（z-score 特征 + 相对收益标签），300 只时 IC 显著。
  static Future<StrategyData?> loadWalkforward({
    int? topN,
    int? window,
    int? rebal,
    int? retrainEvery,
    bool crossZs = true,
  }) async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final env = <String, String>{'DATA_DIR': dataDir};
    if (topN != null) env['TOP_N'] = '$topN';
    if (window != null) env['WALK_WINDOW'] = '$window';
    if (rebal != null) env['WALK_REBAL'] = '$rebal';
    if (retrainEvery != null) env['WALK_RETRAIN'] = '$retrainEvery';
    env['CROSS_ZS'] = crossZs ? '1' : '0';
    final m = await _run('walkforward.lume', extraEnv: env);
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return StrategyData.fromMap(m);
  }

  /// PIT 低换手回测（lowturn_pit.lume）：每期当时成交额 top300 里选 20 日均
  /// 换手最低 topN。PIT universe 消除「当前 top300 固定池」幸存者偏差。
  /// 结果诚实显示低换手 vs PIT 基准（近 3 年低换手已衰减，通常跑输）。
  static Future<PitLowturnData?> loadPitLowturn({
    int topN = 5,
    int rebal = 10,
    int costBps = 10,
  }) async {
    final dataDir = await ensureDataDir();
    if (dataDir == null) return null;
    final env = <String, String>{
      'DATA_DIR': dataDir,
      'TOP_N': '$topN',
      'REBAL': '$rebal',
      'COST_BPS': '$costBps',
    };
    final m = await _run('lowturn_pit.lume', extraEnv: env);
    if (m == null) return null;
    if (m['ok'] != true) throw LumeException(_err(m));
    return PitLowturnData.fromMap(m);
  }

  static String _err(Map<String, dynamic> m) =>
      m['error']?.toString() ?? '未知 lume 错误';

  /// stdout 里混着 lume 的完成提示行（"lume: note: ..."），只取最后一行 JSON。
  static Map<String, dynamic> _decodeLastJsonLine(
    dynamic stdout,
    String stderr,
  ) {
    final out = stdout as String;
    final jsonLine = out
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.startsWith('{'))
        .toList();
    if (jsonLine.isEmpty) {
      throw LumeException('lume 输出无 JSON 行', stderr.trim());
    }
    return jsonDecode(jsonLine.last) as Map<String, dynamic>;
  }
}

class LumeException implements Exception {
  LumeException(this.message, [this.stderr = '']);
  final String message;
  final String stderr;
  @override
  String toString() =>
      'LumeException: $message${stderr.isEmpty ? '' : '\n$stderr'}';
}
