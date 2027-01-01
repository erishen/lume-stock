#!/usr/bin/env python3
"""verify_apk.py — 校验 release APK 制品：签名证书 + 包内脚本/数据/原生引擎 vs 签名清单。

这是端侧 `BundleVerifier` 的「构建期同款」检查：把 APK 拆开，逐项与
`assets/bundle-manifest.json` 的 sha256 比对，并核对 APK 签名证书 SHA-256
与发布 pin 一致（重打包/替换任一文件都会失败）。

用法:
  python3 tool/verify_apk.py build/app/outputs/flutter-apk/app-release.apk \
      [--manifest assets/bundle-manifest.json] [--cert-sha256 <hex>]
  （`--cert-sha256` 缺省时从 lib/services/bundle_verifier.dart 的
   pinnedApkCertSha256 读取；apksigner 不可用时跳过证书检查并提示。）
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile


def _apk_path(bundle_path: str) -> str:
    if bundle_path.startswith("lume_scripts/") or bundle_path.startswith("assets/data/"):
        return "assets/flutter_assets/" + bundle_path
    raise ValueError("unexpected bundle path: " + bundle_path)


def _cert_digest(apk: str) -> str | None:
    apksigner = shutil.which("apksigner")
    if not apksigner:
        sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
        if sdk:
            bt = os.path.join(sdk, "build-tools")
            if os.path.isdir(bt):
                vers = sorted(os.listdir(bt))
                for v in reversed(vers):
                    cand = os.path.join(bt, v, "apksigner")
                    if os.path.isfile(cand):
                        apksigner = cand
                        break
    if not apksigner:
        return None
    r = subprocess.run(
        [apksigner, "verify", "--print-certs", apk],
        capture_output=True, text=True, check=False,
    )
    m = re.search(r"SHA-256 digest:\s*([0-9a-fA-F]{64})", r.stdout + r.stderr)
    return m.group(1).lower() if m else None


def _pinned_cert() -> str:
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    src = os.path.join(here, "lib", "services", "bundle_verifier.dart")
    if not os.path.isfile(src):
        return ""
    text = open(src, encoding="utf-8").read()
    m = re.search(r"pinnedApkCertSha256\s*=\s*\n?\s*'([0-9a-fA-F]{64})'", text)
    return m.group(1).lower() if m else ""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("apk")
    ap.add_argument("--manifest", default="assets/bundle-manifest.json")
    ap.add_argument("--cert-sha256", default="")
    args = ap.parse_args()

    problems = []
    if not os.path.isfile(args.apk):
        print(f"APK not found: {args.apk}")
        return 1
    if not os.path.isfile(args.manifest):
        print(f"manifest not found: {args.manifest}")
        return 1
    manifest = json.load(open(args.manifest, encoding="utf-8"))

    with zipfile.ZipFile(args.apk) as z:
        names = set(z.namelist())
        checked = 0
        for e in manifest.get("files", []):
            inner = _apk_path(e["path"])
            if inner not in names:
                problems.append(f"missing in APK: {e['path']} ({inner})")
                continue
            data = z.read(inner)
            if len(data) != e["bytes"] or hashlib.sha256(data).hexdigest() != e["sha256"]:
                problems.append(f"sha256/bytes mismatch in APK: {e['path']}")
            checked += 1
        for e in manifest.get("native", []):
            inner = f"lib/{e['abi']}/liblume.so"
            if inner not in names:
                problems.append(f"missing in APK: native {e['abi']} ({inner})")
                continue
            data = z.read(inner)
            if len(data) != e["bytes"] or hashlib.sha256(data).hexdigest() != e["sha256"]:
                problems.append(f"sha256/bytes mismatch in APK: native {e['abi']}/liblume.so")
            checked += 1

    pin = (args.cert_sha256 or _pinned_cert()).strip().lower()
    actual = _cert_digest(args.apk)
    cert_status = "skipped (apksigner unavailable)"
    if actual and pin:
        if actual != pin:
            problems.append(f"APK signing cert mismatch: pinned {pin}, actual {actual}")
        cert_status = f"{'OK' if actual == pin else 'MISMATCH'} ({actual})"
    elif actual and not pin:
        cert_status = f"no pin configured (actual {actual})"

    if problems:
        print("APK VERIFICATION FAILED:")
        for p in problems:
            print("  -", p)
        return 1
    print(f"APK VERIFIED — {checked} signed bundle entries match; signing cert {cert_status}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
