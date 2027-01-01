import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// 打包清单（`assets/bundle-manifest.json` + `.sig`）的端侧验签器。
///
/// 模型：**构建机（CI / 签名机）持 Ed25519 私钥**签「lume_scripts/*.lume +
/// assets/data/*.json」清单；**App 只内置公钥**（带外 pin）。运行时 lume-core 执行前，
/// 重算每个 asset 的 sha256 并与签名清单比对，签名必须由 pin 的公钥验证通过。
///
/// 边界：公钥与验签代码随包分发，重打包 APK 可替换公钥——这是**同设备供应链
/// tamper-evident**（检测构建后篡改），不是 tamper-proof，也不构成跨物理机器
/// 信任根分离；更强需 Android Play Integrity / 硬件密钥认证。
class BundleVerifier {
  BundleVerifier._();

  static const String schema = 'lume-bundle-manifest/1';

  /// 发布签名公钥（Ed25519 raw 32 字节，base64）。由 `tool/sign_bundle.dart keygen`
  /// 生成、`make bundle-sign` 写入；私钥不入库（chmod 600，只在签名机）。
  /// 轮换公钥需要随 App 发版更新（见 docs）。
  static const String pinnedPublicKeyB64 =
      's/+RQ6FYXODT49aMCFvjmIOWou/qbTcNlB/S4erHMAU=';

  static const String manifestAsset = 'assets/bundle-manifest.json';
  static const String signatureAsset = 'assets/bundle-manifest.sig';

  /// 本地开发用公钥覆盖（`flutter run --dart-define=LUME_BUNDLE_PUBKEY=<b64>`）：
  /// 数据重新生成后需重新签名；没有发布私钥的开发者可用 `make bundle-sign-dev`
  /// 生成本地开发密钥，并通过该 dart-define 指定开发公钥——不修改发布的 pin。
  static const String _devPub = String.fromEnvironment('LUME_BUNDLE_PUBKEY');

  /// 实际生效的验签公钥：有 dart-define 覆盖用覆盖值，否则用发布 pin。
  static String get effectivePublicKeyB64 =>
      _devPub.isNotEmpty ? _devPub : pinnedPublicKeyB64;

  /// APK 签名证书 SHA-256 pin（64 位小写 hex；`make cert-pin-release` 生成）。
  /// 由 release keystore（仓库外 `~/.lume-stock/release.keystore`）决定；
  /// 仅 **release 构建**（`kReleaseMode`）在 Android 上比对 APK 实际签名证书，
  /// 不一致即拒绝运行（检测重打包）；debug/profile 构建跳过（使用 debug 证书）。
  /// 留空表示未启用。
  static const String pinnedApkCertSha256 =
      '71b672242df8902b0117b365159d7b7764d91b13e369406fa95de5d0a7667560';

  /// 本地开发/CI 可用 `--dart-define=LUME_APK_CERT_SHA256=<hex>` 覆盖证书 pin。
  static const String _devCert = String.fromEnvironment('LUME_APK_CERT_SHA256');

  static String get effectiveApkCertSha256 =>
      _devCert.isNotEmpty ? _devCert : pinnedApkCertSha256;

  /// 比较 APK 实际签名证书 SHA-256 与 pin。
  /// [pinned] 为空 → `ok=true, enforced=false`（未启用，不是通过）。
  /// [actual] 为空而 pin 非空 → 拒绝（无法确认签名证书）。
  static ApkCertResult verifyApkCert({
    required String? actualSha256,
    String? pinnedSha256,
  }) {
    final pin = (pinnedSha256 ?? effectiveApkCertSha256).trim().toLowerCase();
    if (pin.isEmpty) {
      return ApkCertResult._(ok: true, enforced: false, reason: 'not pinned');
    }
    final actual = (actualSha256 ?? '').trim().toLowerCase();
    if (actual.isEmpty) {
      return ApkCertResult._(
        ok: false,
        enforced: true,
        reason: 'APK signing certificate unavailable',
      );
    }
    if (actual != pin) {
      return ApkCertResult._(
        ok: false,
        enforced: true,
        reason: 'APK signing cert mismatch (pinned $pin, actual $actual)',
      );
    }
    return ApkCertResult._(ok: true, enforced: true, reason: '');
  }

  /// 校验 `manifestBytes` 的签名，并逐文件核对 `files` 的 sha256 与字节数。
  ///
  /// [files] 的键是 bundle 内路径（`lume_scripts/xxx.lume`、`assets/data/xxx.json`）。
  /// 失败返回 `ok=false` + 可读 [reason]，绝不抛异常。
  static Future<BundleVerificationResult> verify({
    required List<int> manifestBytes,
    required List<int> signatureBytes,
    required Map<String, List<int>> files,
    String? publicKeyB64,
  }) async {
    try {
      publicKeyB64 ??= effectivePublicKeyB64;
      final manifest = jsonDecode(utf8.decode(manifestBytes));
      if (manifest is! Map) {
        return BundleVerificationResult.fail('manifest is not a JSON object');
      }
      if (manifest['schema'] != schema) {
        return BundleVerificationResult.fail(
          'unsupported manifest schema: ${manifest['schema']}',
        );
      }
      final keyId = manifest['key_id'];
      if (keyId is! String || keyId.isEmpty) {
        return BundleVerificationResult.fail('manifest missing key_id');
      }
      final entries = manifest['files'];
      if (entries is! List || entries.isEmpty) {
        return BundleVerificationResult.fail('manifest has no files');
      }

      // 1) 先验签（签名覆盖 manifest 原始字节，篡改清单即失效）
      final pub = _parsePublicKey(publicKeyB64);
      if (pub == null) {
        return BundleVerificationResult.fail('pinned public key malformed');
      }
      final ed25519 = Ed25519();
      final signature = Signature(
        List<int>.from(signatureBytes),
        publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
      );
      final sigOk = await ed25519.verify(manifestBytes, signature: signature);
      if (!sigOk) {
        return BundleVerificationResult.fail(
          'manifest signature INVALID for pinned key',
        );
      }

      // 2) 逐文件核对 sha256 + 字节数
      final listed = <String>{};
      for (final raw in entries) {
        if (raw is! Map) {
          return BundleVerificationResult.fail('malformed manifest entry');
        }
        final path = raw['path'];
        final sha = raw['sha256'];
        final size = raw['bytes'];
        if (path is! String || sha is! String || size is! int) {
          return BundleVerificationResult.fail('malformed manifest entry');
        }
        listed.add(path);
        final bytes = files[path];
        if (bytes == null) {
          return BundleVerificationResult.fail('missing bundle file: $path');
        }
        if (bytes.length != size) {
          return BundleVerificationResult.fail(
            'size mismatch for $path (expected $size, got ${bytes.length})',
          );
        }
        final actual = sha256Hex(bytes);
        if (actual != sha) {
          return BundleVerificationResult.fail(
            'sha256 mismatch for $path (expected $sha, got $actual)',
          );
        }
      }

      // 3) manifest 之外的额外文件一律拒绝（防止夹带未签脚本）
      for (final path in files.keys) {
        if (!listed.contains(path)) {
          return BundleVerificationResult.fail('unlisted bundle file: $path');
        }
      }

      return BundleVerificationResult.ok(
        keyId: keyId,
        filesChecked: listed.length,
      );
    } catch (e) {
      return BundleVerificationResult.fail('verification error: $e');
    }
  }

  static List<int>? _parsePublicKey(String b64) {
    try {
      final raw = base64Decode(b64.trim());
      return raw.length == 32 ? raw : null;
    } catch (_) {
      return null;
    }
  }

  /// 校验 manifest 的 Ed25519 签名（覆盖 manifest 原始字节）。
  static Future<bool> verifyManifestSignature({
    required List<int> manifestBytes,
    required List<int> signatureBytes,
    String? publicKeyB64,
  }) async {
    final pub = _parsePublicKey(publicKeyB64 ?? effectivePublicKeyB64);
    if (pub == null) return false;
    return Ed25519().verify(
      manifestBytes,
      signature: Signature(
        List<int>.from(signatureBytes),
        publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
      ),
    );
  }

  /// 校验**原生引擎** `liblume.so`：manifest 的 `native[]` 中必须有一条 abi 匹配
  /// 且 sha256/字节数一致。用于 Android：`liblume.so` 从 nativeLibraryDir 执行前
  /// 必须通过校验（它与 lume_scripts / 数据同样受构建机签名保护）。
  ///
  /// 失败返回 `ok=false` + 可读 [reason]，不抛异常。
  static Future<BundleVerificationResult> verifyNative({
    required List<int> manifestBytes,
    required List<int> signatureBytes,
    required String abi,
    required List<int> bytes,
    String? publicKeyB64,
  }) async {
    try {
      final manifest = jsonDecode(utf8.decode(manifestBytes));
      if (manifest is! Map) {
        return BundleVerificationResult.fail('manifest is not a JSON object');
      }
      if (manifest['schema'] != schema) {
        return BundleVerificationResult.fail(
          'unsupported manifest schema: ${manifest['schema']}',
        );
      }
      final keyId = manifest['key_id'];
      if (keyId is! String || keyId.isEmpty) {
        return BundleVerificationResult.fail('manifest missing key_id');
      }
      final sigOk = await verifyManifestSignature(
        manifestBytes: manifestBytes,
        signatureBytes: signatureBytes,
        publicKeyB64: publicKeyB64,
      );
      if (!sigOk) {
        return BundleVerificationResult.fail(
          'manifest signature INVALID for pinned key',
        );
      }
      final native = manifest['native'];
      if (native is! List || native.isEmpty) {
        return BundleVerificationResult.fail(
          'manifest has no native engine entry',
        );
      }
      Map? entry;
      for (final raw in native) {
        if (raw is Map && raw['abi'] == abi) {
          entry = raw;
          break;
        }
      }
      if (entry == null) {
        return BundleVerificationResult.fail(
          'native engine for ABI "$abi" is not in the signed manifest',
        );
      }
      final sha = entry['sha256'];
      final size = entry['bytes'];
      if (sha is! String || size is! int) {
        return BundleVerificationResult.fail('malformed native manifest entry');
      }
      if (bytes.length != size) {
        return BundleVerificationResult.fail(
          'size mismatch for native/$abi/liblume.so '
          '(expected $size, got ${bytes.length})',
        );
      }
      final actual = sha256Hex(bytes);
      if (actual != sha) {
        return BundleVerificationResult.fail(
          'sha256 mismatch for native/$abi/liblume.so '
          '(expected $sha, got $actual)',
        );
      }
      return BundleVerificationResult.ok(keyId: keyId, filesChecked: 1);
    } catch (e) {
      return BundleVerificationResult.fail('native verification error: $e');
    }
  }
}

/// APK 签名证书 pin 比对结果。
class ApkCertResult {
  ApkCertResult._({
    required this.ok,
    required this.enforced,
    required this.reason,
  });
  final bool ok;

  /// pin 是否启用（未配置 pin 时 `ok=true` 但 `enforced=false`）。
  final bool enforced;
  final String reason;
}

class BundleVerificationResult {
  BundleVerificationResult._({
    required this.ok,
    required this.reason,
    required this.keyId,
    required this.filesChecked,
  });

  factory BundleVerificationResult.ok({
    required String keyId,
    required int filesChecked,
  }) => BundleVerificationResult._(
    ok: true,
    reason: '',
    keyId: keyId,
    filesChecked: filesChecked,
  );

  factory BundleVerificationResult.fail(String reason) =>
      BundleVerificationResult._(
        ok: false,
        reason: reason,
        keyId: null,
        filesChecked: 0,
      );

  final bool ok;
  final String reason;
  final String? keyId;
  final int filesChecked;
}

/// SHA-256 hex（小写）——与构建机 `tool/sign_bundle.dart` 及 `sha256sum` 一致。
String sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

/// 供 `tool/sign_bundle.dart` 复用：对任意字节做 Ed25519 签名。
Future<List<int>> ed25519Sign(List<int> message, List<int> seed) async {
  final ed25519 = Ed25519();
  final keyPair = await ed25519.newKeyPairFromSeed(seed);
  final sig = await ed25519.sign(message, keyPair: keyPair);
  return sig.bytes;
}

/// 从种子推导 Ed25519 公钥（raw 32 字节）。
Future<List<int>> ed25519PublicKey(List<int> seed) async {
  final ed25519 = Ed25519();
  final keyPair = await ed25519.newKeyPairFromSeed(seed);
  final pub = await keyPair.extractPublicKey();
  return pub.bytes;
}

/// 生成新的 Ed25519 种子（32 字节）。
Future<Uint8List> ed25519NewSeed() async {
  final keyPair = await Ed25519().newKeyPair();
  final seed = await keyPair.extractPrivateKeyBytes();
  return Uint8List.fromList(seed);
}
