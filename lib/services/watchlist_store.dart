import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 自选股本地持久化（support/watchlist.json，无第三方依赖）。
///
/// 扫描页持有实例并负责刷新 UI；本类只保证「读一次、写原子」。
class WatchlistStore {
  WatchlistStore._();

  static WatchlistStore? _inst;
  static WatchlistStore get instance => _inst ??= WatchlistStore._();

  Set<String>? _codes;
  bool _loaded = false;

  Future<File> _file() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/watchlist.json');
  }

  /// 加载自选代码集（首次读盘，之后内存缓存）。
  Future<Set<String>> load() async {
    if (_loaded && _codes != null) return _codes!;
    try {
      final f = await _file();
      if (f.existsSync()) {
        final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        _codes = ((data['codes'] as List?) ?? const [])
            .map((e) => e.toString())
            .toSet();
      } else {
        _codes = {};
      }
    } catch (_) {
      _codes = {};
    }
    _loaded = true;
    return _codes!;
  }

  Future<void> _persist() async {
    try {
      final f = await _file();
      // 临时文件 + rename 原子写。
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'codes': (_codes ?? <String>{}).toList()}),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // 持久化失败不致命：下次仍可读内存态。
    }
  }

  /// 是否已自选。
  Future<bool> contains(String code) async {
    final s = await load();
    return s.contains(code);
  }

  /// 切换自选状态，返回新状态（true=已加入）。
  Future<bool> toggle(String code) async {
    final s = await load();
    if (s.contains(code)) {
      s.remove(code);
      await _persist();
      return false;
    }
    s.add(code);
    await _persist();
    return true;
  }
}
