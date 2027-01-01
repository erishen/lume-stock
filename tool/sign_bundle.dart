#!/usr/bin/env dart

// sign_bundle.dart — 构建期签名 / 校验打包清单（A 层：构建机签名，端侧验签）。
//
// 构建机（CI / 发布机）持 Ed25519 私钥（**不入库**，chmod 600），对
// `lume_scripts/*.lume` + `assets/data/*.json` 的 sha256 清单签名；
// App 只内置公钥（`lib/services/bundle_verifier.dart` 的 `pinnedPublicKeyB64`），
// 运行时在调用 lume-core 前重算 sha256 并验签。
//
// 用法（项目根执行）:
//   dart run tool/sign_bundle.dart keygen [--key ~/.lume-stock/bundle-signing.key] [--key-id bundle-key-1]
//   dart run tool/sign_bundle.dart sign   [--key <path>] [--root .]
//   dart run tool/sign_bundle.dart verify [--root .] [--pub <b64>]
//
// 私钥路径优先级：`--key` → 环境变量 `LUME_BUNDLE_KEY` → `~/.lume-stock/bundle-signing.key`。
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:lume_stock/services/bundle_verifier.dart';

const _manifestRel = 'assets/bundle-manifest.json';
const _sigRel = 'assets/bundle-manifest.sig';

String _arg(List<String> argv, String name, String fallback) {
  final i = argv.indexOf(name);
  return i >= 0 && i + 1 < argv.length ? argv[i + 1] : fallback;
}

String _defaultKeyPath() {
  final env = Platform.environment['LUME_BUNDLE_KEY'];
  if (env != null && env.isNotEmpty) return env;
  final home = Platform.environment['HOME'] ?? '.';
  return '$home/.lume-stock/bundle-signing.key';
}

/// 需要签名的 bundle 文件：lume_scripts/*.lume + assets/data/*.json。
List<String> _bundleFiles(String root) {
  final paths = <String>[];
  final scripts = Directory('$root/lume_scripts');
  if (scripts.existsSync()) {
    for (final f in scripts.listSync()) {
      if (f is File && f.path.endsWith('.lume')) {
        paths.add('lume_scripts/${f.uri.pathSegments.last}');
      }
    }
  }
  final data = Directory('$root/assets/data');
  if (data.existsSync()) {
    for (final f in data.listSync()) {
      if (f is File && f.path.endsWith('.json')) {
        paths.add('assets/data/${f.uri.pathSegments.last}');
      }
    }
  }
  paths.sort();
  return paths;
}

Future<int> _keygen(List<String> argv) async {
  final keyPath = _arg(argv, '--key', _defaultKeyPath());
  final keyId = _arg(argv, '--key-id', 'bundle-key-1');
  final seed = await ed25519NewSeed();
  final pub = await ed25519PublicKey(seed);
  final pubB64 = base64Encode(pub);
  final file = File(keyPath);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert({
      'schema': 'lume-bundle-signing-key/1',
      'key_id': keyId,
      'seed_b64': base64Encode(seed),
      'public_key_b64': pubB64,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }),
  );
  // 私钥文件仅所有者可读；不入库（.gitignore 已忽略 *.key）
  if (!Platform.isWindows) {
    Process.runSync('chmod', ['600', keyPath]);
  }
  stdout.writeln('key_id   : $keyId');
  stdout.writeln('key file : $keyPath (chmod 600, NOT committed)');
  stdout.writeln('public key (raw 32 bytes, base64):');
  stdout.writeln('  $pubB64');
  stdout.writeln('');
  stdout.writeln('Pin it in lib/services/bundle_verifier.dart:');
  stdout.writeln("  static const String pinnedPublicKeyB64 = '$pubB64';");
  return 0;
}

Future<int> _sign(List<String> argv) async {
  final root = _arg(argv, '--root', '.');
  final keyPath = _arg(argv, '--key', _defaultKeyPath());
  final keyFile = File(keyPath);
  if (!keyFile.existsSync()) {
    stderr.writeln('signing key not found: $keyPath (run keygen first)');
    return 1;
  }
  final key = jsonDecode(keyFile.readAsStringSync()) as Map;
  final seed = base64Decode(key['seed_b64'] as String);
  final keyId = (key['key_id'] as String?) ?? 'bundle-key-1';
  final pubB64 = (key['public_key_b64'] as String?) ?? '';

  final paths = _bundleFiles(root);
  if (paths.isEmpty) {
    stderr.writeln('no bundle files found under $root');
    return 1;
  }
  final entries = <Map<String, Object?>>[];
  for (final p in paths) {
    final bytes = File('$root/$p').readAsBytesSync();
    entries.add({'path': p, 'sha256': sha256Hex(bytes), 'bytes': bytes.length});
  }
  final manifest = {
    'schema': BundleVerifier.schema,
    'generated_at': DateTime.now().toUtc().toIso8601String(),
    'key_id': keyId,
    'files': entries,
  };
  final manifestBytes = utf8.encode(jsonEncode(manifest));
  final sig = await ed25519Sign(manifestBytes, seed);
  File('$root/$_manifestRel').writeAsBytesSync(manifestBytes);
  File('$root/$_sigRel').writeAsStringSync(base64Encode(sig));
  stdout.writeln('signed ${entries.length} bundle files with $keyId');
  stdout.writeln('  $_manifestRel (${manifestBytes.length} bytes)');
  stdout.writeln('  $_sigRel (ed25519, 64 bytes base64)');
  stdout.writeln('  public key: $pubB64');
  return 0;
}

Future<int> _verify(List<String> argv) async {
  final root = _arg(argv, '--root', '.');
  final pub = _arg(argv, '--pub', BundleVerifier.pinnedPublicKeyB64);
  final manifestFile = File('$root/$_manifestRel');
  final sigFile = File('$root/$_sigRel');
  if (!manifestFile.existsSync() || !sigFile.existsSync()) {
    stderr.writeln('bundle manifest/signature missing (run sign first)');
    return 1;
  }
  final manifestBytes = manifestFile.readAsBytesSync();
  final sigBytes = base64Decode(sigFile.readAsStringSync().trim());
  // CI 没有行情数据（assets/data/*.json 不入库）时只能校验清单签名本身
  if (argv.contains('--signature-only')) {
    final rawPub = base64Decode(pub.trim());
    final ok = await Ed25519().verify(
      manifestBytes,
      signature: Signature(
        sigBytes,
        publicKey: SimplePublicKey(rawPub, type: KeyPairType.ed25519),
      ),
    );
    if (!ok) {
      stderr.writeln('BUNDLE MANIFEST SIGNATURE INVALID');
      return 1;
    }
    final manifest = jsonDecode(utf8.decode(manifestBytes)) as Map;
    stdout.writeln(
      'BUNDLE MANIFEST SIGNATURE OK — key_id=${manifest['key_id']} '
      '(${(manifest['files'] as List).length} listed files, ed25519 against pinned public key)',
    );
    return 0;
  }
  final files = <String, List<int>>{};
  final manifest = jsonDecode(utf8.decode(manifestBytes)) as Map;
  for (final entry in manifest['files'] as List) {
    final p = (entry as Map)['path'] as String;
    final f = File('$root/$p');
    if (f.existsSync()) files[p] = f.readAsBytesSync();
  }
  final r = await BundleVerifier.verify(
    manifestBytes: manifestBytes,
    signatureBytes: sigBytes,
    files: files,
    publicKeyB64: pub,
  );
  if (r.ok) {
    stdout.writeln(
      'BUNDLE VERIFIED — ${r.filesChecked} files, key_id=${r.keyId} (ed25519 against pinned public key)',
    );
    return 0;
  }
  stderr.writeln('BUNDLE VERIFICATION FAILED — ${r.reason}');
  return 1;
}

Future<void> main(List<String> argv) async {
  final cmd = argv.isEmpty ? '' : argv.first;
  final rest = argv.skip(1).toList();
  switch (cmd) {
    case 'keygen':
      exitCode = await _keygen(rest);
    case 'sign':
      exitCode = await _sign(rest);
    case 'verify':
      exitCode = await _verify(rest);
    default:
      stderr.writeln(
        'usage: dart run tool/sign_bundle.dart keygen|sign|verify [--key <path>] [--root <dir>] [--pub <b64>]',
      );
      exitCode = 2;
  }
}
