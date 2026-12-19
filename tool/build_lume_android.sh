#!/usr/bin/env bash
# 交叉编译 lume-core 到 Android 三个 ABI，打包进本项目的 jniLibs，
# 最后重新构建 APK 并校验包内产物。
#
# 用法：
#   ./tool/build_lume_android.sh            # 编三 ABI + 重建 debug APK
#   ./tool/build_lume_android.sh --no-apk   # 只编 + 放 jniLibs，不重建 APK
#
# 可用环境变量：
#   LUME_CORE_DIR      lume-core 源码根目录（默认按仓库相对路径推断）
#   ANDROID_NDK_HOME   NDK 根目录（默认 ~/Library/Android/sdk/ndk/<唯一版本>）
set -euo pipefail

FLUTTER_APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="$(cd "$FLUTTER_APP_DIR/../.." && pwd)"
LUME_CORE_DIR="${LUME_CORE_DIR:-$(cd "$WORK_DIR/lume/lume-core" && pwd)}"

# ---- 定位 NDK ----
NDK_ROOT="${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/$(ls "$HOME/Library/Android/sdk/ndk" 2>/dev/null | sort -V | tail -1)}"
TOOLCHAIN="$NDK_ROOT/toolchains/llvm/prebuilt/darwin-x86_64/bin"
if [ ! -x "$TOOLCHAIN/aarch64-linux-android28-clang" ]; then
  echo "ERROR: 找不到 NDK 工具链: $TOOLCHAIN" >&2
  exit 1
fi

# ---- ABI -> clang 前缀 映射（android28+: getrandom 需要 API 28 声明）----
declare -A CC_OF=(
  ["arm64-v8a"]="aarch64-linux-android28-clang"
  ["armeabi-v7a"]="armv7a-linux-androideabi28-clang"
  ["x86_64"]="x86_64-linux-android28-clang"
)

JNI_LIBS="$FLUTTER_APP_DIR/android/app/src/main/jniLibs"

# RT_DEFS 必须覆盖成中性相对路径字面量：
# Makefile 默认用 $(CURDIR) 会把构建机的绝对路径烤进代码段，strip 抹不掉。
# 注意 \" 是给 make 用的转义引号（make 展开后由 sh 还原成 " 包住宏值），
# 与 Makefile 自身 RT_DEFS := -DLUME_RT_SRC=\"...\" 的写法保持一致。
NEUTRAL_RT_DEFS='-DLUME_RT_SRC=\"src/rt.c\" -DLUME_NATIVE_SRC=\"src/bridge_native.c\"'

echo "==> lume-core: $LUME_CORE_DIR"
echo "==> NDK:       $NDK_ROOT"

for abi in arm64-v8a armeabi-v7a x86_64; do
  cc="$TOOLCHAIN/${CC_OF[$abi]}"
  echo ""
  echo "==> [$abi] 编译 ($cc) ..."
  (cd "$LUME_CORE_DIR" && make -B CC="$cc" \
      HAVE_LLVM=0 HAVE_OPENSSL=0 OPENSSL_PREFIX= \
      RT_DEFS="$NEUTRAL_RT_DEFS" -j8 >/dev/null)

  built="$LUME_CORE_DIR/bin/lume-core"
  stripped="$LUME_CORE_DIR/bin/android/$abi/lume-core"
  mkdir -p "$LUME_CORE_DIR/bin/android/$abi"
  cp "$built" "$stripped"
  "$TOOLCHAIN/llvm-strip" "$stripped"   # 去掉 DWARF（内含本机绝对路径）

  # 私有路径泄露扫描：命中即失败
  if strings "$stripped" | grep -Eq 'erishen|individular|/Users/'; then
    echo "ERROR: [$abi] 产物含本机路径泄露，终止" >&2
    exit 1
  fi

  echo "==> [$abi] $(file -b "$stripped" | cut -c1-80)"
  echo "==> [$abi] 大小: $(du -h "$stripped" | cut -f1)"

  # 以 liblume.so 名义放进 jniLibs，gradle 会原样打进 APK
  mkdir -p "$JNI_LIBS/$abi"
  cp "$stripped" "$JNI_LIBS/$abi/liblume.so"
  echo "==> [$abi] 已放置 $JNI_LIBS/$abi/liblume.so"
done

# 恢复 bin/lume-core 为 arm64 版（真机用），保持原先状态
cp "$LUME_CORE_DIR/bin/android/arm64-v8a/lume-core" "$LUME_CORE_DIR/bin/lume-core"

if [ "${1:-}" = "--no-apk" ]; then
  echo ""
  echo "==> 完成（未重建 APK）。下次 flutter build apk 会自动带上三个 ABI。"
  exit 0
fi

echo ""
echo "==> 重建 debug APK ..."
(cd "$FLUTTER_APP_DIR" && flutter build apk --debug)

apk="$FLUTTER_APP_DIR/build/app/outputs/flutter-apk/app-debug.apk"
echo ""
echo "==> 校验 APK 内 liblume.so："
unzip -l "$apk" | grep liblume || { echo "ERROR: APK 内缺少 liblume.so" >&2; exit 1; }
echo ""
echo "==> 全部完成: $apk"
