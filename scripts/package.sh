#!/usr/bin/env bash
# 把 out 目录里的运行时文件打包成可解压即用的 zip
# 用法: package.sh <out_dir> <tag>
set -euo pipefail

OUT_DIR=${1:?用法: package.sh <out_dir> <tag>}
TAG=${2:-112.0.5615.214}
DIST=${DIST:-dist}
STRIP=${STRIP:-1}
ZIP="$DIST/chromium-${TAG}-linux-i386.zip"

[ -x "$OUT_DIR/chrome" ] || { echo "找不到 $OUT_DIR/chrome，先跑 build.sh" >&2; exit 1; }

STAGE="$DIST/stage/chromium-${TAG}-linux-i386"
rm -rf "$DIST/stage"
mkdir -p "$STAGE"

# 运行所需文件（存在才拷贝）
FILES=(
  chrome chrome_sandbox chrome_crashpad_handler chrome-wrapper
  xdg-mime xdg-settings
  chrome_100_percent.pak chrome_200_percent.pak resources.pak
  icudtl.dat v8_context_snapshot.bin snapshot_blob.bin natives_blob.bin
  libEGL.so libGLESv2.so libvk_swiftshader.so libvulkan.so.1
  vk_swiftshader_icd.json
)
DIRS=(locales resources MEIPreload)

for f in "${FILES[@]}"; do
  [ -e "$OUT_DIR/$f" ] && cp -a "$OUT_DIR/$f" "$STAGE/" || true
done
for d in "${DIRS[@]}"; do
  [ -d "$OUT_DIR/$d" ] && cp -a "$OUT_DIR/$d" "$STAGE/" || true
done

# 去掉调试信息（symbol_level>=1 时二进制里还有符号表，体积很大）
if [ "$STRIP" = "1" ]; then
  STRIP_BIN="$OUT_DIR/../../third_party/llvm-build/Release+Asserts/bin/llvm-strip"
  [ -x "$STRIP_BIN" ] || STRIP_BIN=$(command -v llvm-strip || command -v strip || true)
  if [ -n "${STRIP_BIN:-}" ]; then
    find "$STAGE" -maxdepth 1 -type f \( -name 'chrome*' -o -name '*.so*' \) \
      | while read -r f; do "$STRIP_BIN" --strip-debug "$f" 2>/dev/null || true; done
  else
    echo "未找到 strip，跳过"
  fi
fi

# 启动脚本：用相对路径找自身，避免依赖当前目录
cat > "$STAGE/chromium" <<'EOF'
#!/bin/sh
# Chromium 112 (32-bit Linux) 启动脚本
HERE=$(dirname "$(readlink -f "$0")")
EXTRA=""
# 旧 32 位系统上 user namespace 常常不可用，设置 CHROMIUM_NO_SANDBOX=1 可跳过沙箱
[ "${CHROMIUM_NO_SANDBOX:-0}" = "1" ] && EXTRA="--no-sandbox"
exec "$HERE/chrome" $EXTRA "$@"
EOF
chmod +x "$STAGE/chromium"

cat > "$STAGE/README.txt" <<EOF
Chromium ${TAG} — Linux x86 (i386 / 32 位)
====================================================

运行环境要求：32 位 x86 Linux（或带 ia32 支持的 x86_64 发行版）。

解压后运行：
    ./chromium                # 或者：./chrome
    ./chromium --version

如果报 "Failed to move to new namespace" / 沙箱相关错误：
    CHROMIUM_NO_SANDBOX=1 ./chromium
或者把 chrome_sandbox 设为 setuid root：
    sudo chown root:root chrome_sandbox && sudo chmod 4755 chrome_sandbox

依赖库（旧系统请自行安装 i386 版本）：
    libnss3 libnspr4 libatk1.0-0 libatk-bridge2.0-0 libcups2 libdrm2
    libxkbcommon0 libxcomposite1 libxdamage1 libxfixes3 libxrandr2
    libgbm1 libasound2 libpango-1.0-0 libcairo2 libxshmfence1

注意：
  * 这是社区自行编译的构建，不是 Google 官方发布版，Chromium 112 已停止安全更新。
  * 输入法（fcitx/ibus）需系统自带 i386 的 GTK/IM 模块支持。
EOF

mkdir -p "$DIST"
cd "$DIST/stage"
rm -f "../$(basename "$ZIP")"
zip -r -9 -y "../$(basename "$ZIP")" "chromium-${TAG}-linux-i386" >/dev/null
cd "$DIST/.."
rm -rf "$DIST/stage"

( cd "$DIST" && sha256sum "$(basename "$ZIP")" > SHA256SUMS )
echo "打包完成：$DIST/$(basename "$ZIP")  $(du -h "$ZIP" | cut -f1)"
cat "$DIST/SHA256SUMS"
