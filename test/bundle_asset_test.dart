import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lume_stock/services/bundle_verifier.dart';
import 'package:lume_stock/services/lume_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('真实打包资产（lume_scripts + assets/data）通过 pin 公钥验签', () async {
    // 清单/签名由构建机（tool/sign_bundle.dart sign）生成，公钥 pin 在
    // BundleVerifier.pinnedPublicKeyB64；此测试确保仓库内资产与清单一致。
    await LumeEngine.ensureBundleVerified();
    expect(BundleVerifier.pinnedPublicKeyB64, isNot(contains('REPLACE')));
  });

  test('清单资产存在且 schema 正确', () async {
    final sigRaw = await _assetBytes(BundleVerifier.signatureAsset);
    final r = await BundleVerifier.verify(
      manifestBytes: await _assetBytes(BundleVerifier.manifestAsset),
      signatureBytes: base64Decode(utf8.decode(sigRaw).trim()),
      files: await _bundleFiles(),
    );
    expect(r.ok, isTrue, reason: r.reason);
    expect(r.keyId, isNotNull);
    expect(r.filesChecked, greaterThanOrEqualTo(10));
  });

  test('真实原生引擎 liblume.so（本地存在时）与签名清单一致', () async {
    final so = File('android/app/src/main/jniLibs/arm64-v8a/liblume.so');
    if (!so.existsSync()) return; // jniLibs 不入库，CI 跳过
    final sigRaw = await _assetBytes(BundleVerifier.signatureAsset);
    final manifestBytes = await _assetBytes(BundleVerifier.manifestAsset);
    final r = await BundleVerifier.verifyNative(
      manifestBytes: manifestBytes,
      signatureBytes: base64Decode(utf8.decode(sigRaw).trim()),
      abi: 'arm64-v8a',
      bytes: so.readAsBytesSync(),
    );
    expect(r.ok, isTrue, reason: r.reason);
  });

  test('真实打包资产篡改任一脚本 → 端侧验签拒绝（pin 公钥）', () async {
    final sigRaw = await _assetBytes(BundleVerifier.signatureAsset);
    final manifestBytes = await _assetBytes(BundleVerifier.manifestAsset);
    final files = await _bundleFiles();
    // 与原始脚本等长篡改（绕过尺寸检查，必须被 sha256 抓住）
    final original = files['lume_scripts/universe.lume']!;
    final tampered = List<int>.from(original);
    final i = tampered.indexOf('a'.codeUnitAt(0));
    tampered[i < 0 ? 0 : i] = 'b'.codeUnitAt(0);
    files['lume_scripts/universe.lume'] = tampered;
    final r = await BundleVerifier.verify(
      manifestBytes: manifestBytes,
      signatureBytes: base64Decode(utf8.decode(sigRaw).trim()),
      files: files,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('sha256'));
  });
}

Future<List<int>> _assetBytes(String path) async {
  final d = await rootBundle.load(path);
  return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
}

Future<Map<String, List<int>>> _bundleFiles() async {
  // 与 tool/sign_bundle.dart 的枚举规则一致
  final paths = <String>[];
  for (final p in [
    'backtest',
    'common',
    'compare',
    'lowturn_pit',
    'sector',
    'stock',
    'strategy',
    'track',
    'universe',
    'walkforward',
  ]) {
    paths.add('lume_scripts/$p.lume');
  }
  paths.addAll(['index.json', 'ohlcv.json', 'pit.json']);
  final files = <String, List<int>>{};
  for (final p in paths) {
    final full = p.endsWith('.json') ? 'assets/data/$p' : p;
    try {
      files[full] = await _assetBytes(full);
    } catch (_) {}
  }
  return files;
}
