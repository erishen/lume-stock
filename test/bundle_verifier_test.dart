import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lume_stock/services/bundle_verifier.dart';

/// 构造一个已签名的 bundle（内存态）：返回 manifest 字节 / 签名 / 文件表 / 公钥。
Future<
  ({
    List<int> manifestBytes,
    List<int> signatureBytes,
    Map<String, List<int>> files,
    String publicKeyB64,
  })
>
_signedBundle(Map<String, String> fileContents, {String keyId = 'k1'}) async {
  final ed25519 = Ed25519();
  final keyPair = await ed25519.newKeyPair();
  final pub = await keyPair.extractPublicKey();
  final entries = <Map<String, Object?>>[];
  final files = <String, List<int>>{};
  final paths = fileContents.keys.toList()..sort();
  for (final p in paths) {
    final bytes = utf8.encode(fileContents[p]!);
    files[p] = bytes;
    entries.add({'path': p, 'sha256': sha256Hex(bytes), 'bytes': bytes.length});
  }
  final manifest = {
    'schema': BundleVerifier.schema,
    'generated_at': '2027-01-01T00:00:00.000Z',
    'key_id': keyId,
    'files': entries,
  };
  final manifestBytes = utf8.encode(jsonEncode(manifest));
  final sig = await ed25519.sign(manifestBytes, keyPair: keyPair);
  return (
    manifestBytes: manifestBytes,
    signatureBytes: sig.bytes,
    files: files,
    publicKeyB64: base64Encode(pub.bytes),
  );
}

/// 构造带 native[] 的已签名清单（abi → liblume.so 字节）。
Future<
  ({List<int> manifestBytes, List<int> signatureBytes, String publicKeyB64})
>
_signedNativeBundle(Map<String, List<int>> native) async {
  final ed25519 = Ed25519();
  final keyPair = await ed25519.newKeyPair();
  final pub = await keyPair.extractPublicKey();
  final nativeEntries = <Map<String, Object?>>[];
  for (final e in native.entries) {
    nativeEntries.add({
      'abi': e.key,
      'path': 'android/app/src/main/jniLibs/${e.key}/liblume.so',
      'sha256': sha256Hex(e.value),
      'bytes': e.value.length,
    });
  }
  final manifest = {
    'schema': BundleVerifier.schema,
    'generated_at': '2027-01-01T00:00:00.000Z',
    'key_id': 'k1',
    'files': [
      {
        'path': 'lume_scripts/common.lume',
        'sha256': sha256Hex(utf8.encode('print("common");')),
        'bytes': utf8.encode('print("common");').length,
      },
    ],
    'native': nativeEntries,
  };
  final manifestBytes = utf8.encode(jsonEncode(manifest));
  final sig = await ed25519.sign(manifestBytes, keyPair: keyPair);
  return (
    manifestBytes: manifestBytes,
    signatureBytes: sig.bytes,
    publicKeyB64: base64Encode(pub.bytes),
  );
}

void main() {
  final goodFiles = {
    'lume_scripts/common.lume': 'print("common");',
    'lume_scripts/universe.lume': 'print("universe");',
    'assets/data/index.json': '{"stocks":[]}',
  };

  test('合法签名 + 文件摘要一致 → verified', () async {
    final b = await _signedBundle(goodFiles);
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      files: b.files,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isTrue, reason: r.reason);
    expect(r.keyId, 'k1');
    expect(r.filesChecked, 3);
  });

  test('篡改脚本内容 → sha256 mismatch', () async {
    final b = await _signedBundle(goodFiles);
    final tampered = Map<String, List<int>>.from(b.files);
    tampered['lume_scripts/universe.lume'] = utf8.encode('print("evillume");');
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      files: tampered,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('sha256'));
  });

  test('篡改 manifest 内容（签名不再匹配）→ signature INVALID', () async {
    final b = await _signedBundle(goodFiles);
    final manifest = jsonDecode(utf8.decode(b.manifestBytes)) as Map;
    (manifest['files'] as List)[0]['sha256'] = '0' * 64;
    final r = await BundleVerifier.verify(
      manifestBytes: utf8.encode(jsonEncode(manifest)),
      signatureBytes: b.signatureBytes,
      files: b.files,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('signature'));
  });

  test('错误公钥（攻击者密钥）→ signature INVALID', () async {
    final b = await _signedBundle(goodFiles);
    final attacker = await _signedBundle(goodFiles, keyId: 'k2');
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      files: b.files,
      publicKeyB64: attacker.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('signature'));
  });

  test('缺文件 → missing', () async {
    final b = await _signedBundle(goodFiles);
    final missing = Map<String, List<int>>.from(b.files)
      ..remove('lume_scripts/common.lume');
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      files: missing,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('missing'));
  });

  test('manifest 未列出的额外脚本 → unlisted', () async {
    final b = await _signedBundle(goodFiles);
    final extra = Map<String, List<int>>.from(b.files)
      ..['lume_scripts/backdoor.lume'] = utf8.encode('print("x");');
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      files: extra,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('unlisted'));
  });

  test('签名格式损坏 → rejected（不崩溃）', () async {
    final b = await _signedBundle(goodFiles);
    final r = await BundleVerifier.verify(
      manifestBytes: b.manifestBytes,
      signatureBytes: [1, 2, 3],
      files: b.files,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, isNotEmpty);
  });

  test('manifest 字节长度字段不一致 → mismatch', () async {
    final b = await _signedBundle(goodFiles);
    final manifest = jsonDecode(utf8.decode(b.manifestBytes)) as Map;
    final entries = manifest['files'] as List;
    entries[0]['bytes'] = (entries[0]['bytes'] as int) + 1;
    final r = await BundleVerifier.verify(
      manifestBytes: utf8.encode(jsonEncode(manifest)),
      signatureBytes: b.signatureBytes,
      files: b.files,
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    // 签名先失败即可（顺序无关，只要拒绝）
    expect(r.reason, isNotEmpty);
  });

  // ── 原生引擎（liblume.so）验签 ──

  test('原生引擎：manifest native[] 匹配 → verified', () async {
    final b = await _signedNativeBundle({
      'arm64-v8a': [1, 2, 3, 4, 5],
    });
    final r = await BundleVerifier.verifyNative(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      abi: 'arm64-v8a',
      bytes: [1, 2, 3, 4, 5],
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isTrue, reason: r.reason);
    expect(r.filesChecked, 1);
  });

  test('原生引擎：篡改 liblume.so → sha256 mismatch', () async {
    final b = await _signedNativeBundle({
      'arm64-v8a': [1, 2, 3, 4, 5],
    });
    final r = await BundleVerifier.verifyNative(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      abi: 'arm64-v8a',
      bytes: [1, 2, 3, 4, 6],
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('sha256'));
  });

  test('原生引擎：ABI 不在签名清单 → 拒绝', () async {
    final b = await _signedNativeBundle({
      'arm64-v8a': [1, 2, 3, 4, 5],
    });
    final r = await BundleVerifier.verifyNative(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      abi: 'x86_64',
      bytes: [1, 2, 3, 4, 5],
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('not in the signed manifest'));
  });

  test('原生引擎：清单没有 native[] → 拒绝（不允许无签名引擎）', () async {
    final b = await _signedBundle(goodFiles);
    final r = await BundleVerifier.verifyNative(
      manifestBytes: b.manifestBytes,
      signatureBytes: b.signatureBytes,
      abi: 'arm64-v8a',
      bytes: [1, 2, 3],
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('no native engine entry'));
  });

  test('原生引擎：篡改 manifest 签名 → 拒绝', () async {
    final b = await _signedNativeBundle({
      'arm64-v8a': [1, 2, 3],
    });
    final r = await BundleVerifier.verifyNative(
      manifestBytes: b.manifestBytes,
      signatureBytes: List<int>.filled(64, 0),
      abi: 'arm64-v8a',
      bytes: [1, 2, 3],
      publicKeyB64: b.publicKeyB64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('signature'));
  });

  // ── APK 签名证书 pin ──

  test('APK 证书 pin：一致 → ok + enforced', () {
    final r = BundleVerifier.verifyApkCert(
      actualSha256: 'AA' * 32,
      pinnedSha256: 'aa' * 32,
    );
    expect(r.ok, isTrue);
    expect(r.enforced, isTrue);
  });

  test('APK 证书 pin：不一致 → 拒绝（重打包）', () {
    final r = BundleVerifier.verifyApkCert(
      actualSha256: 'bb' * 32,
      pinnedSha256: 'aa' * 32,
    );
    expect(r.ok, isFalse);
    expect(r.enforced, isTrue);
    expect(r.reason, contains('mismatch'));
  });

  test('APK 证书 pin：未配置 pin → ok 但 enforced=false（未启用）', () {
    final r = BundleVerifier.verifyApkCert(
      actualSha256: 'aa' * 32,
      pinnedSha256: '',
    );
    expect(r.ok, isTrue);
    expect(r.enforced, isFalse);
  });

  test('APK 证书 pin：pin 非空但实际证书取不到 → 拒绝', () {
    final r = BundleVerifier.verifyApkCert(
      actualSha256: null,
      pinnedSha256: 'aa' * 32,
    );
    expect(r.ok, isFalse);
    expect(r.enforced, isTrue);
  });

  test('发布 APK 证书 pin 已配置（64 位小写 hex）', () {
    final pin = BundleVerifier.pinnedApkCertSha256;
    expect(pin, isNotEmpty);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(pin), isTrue);
    // 配置了 pin → verifyApkCert 处于 enforced 状态
    final r = BundleVerifier.verifyApkCert(actualSha256: pin);
    expect(r.ok, isTrue);
    expect(r.enforced, isTrue);
  });

  test('sha256Hex 与 known vector 一致', () {
    expect(
      sha256Hex(utf8.encode('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(sha256Hex(Uint8List(0)), isNotEmpty);
  });
}
