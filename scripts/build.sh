#!/usr/bin/env bash
# 交叉编译 Chromium 112 的 32 位 Linux (i386 / x86) 版本
# 依赖：git, python3, curl, xz, zip, sudo(可选)
set -euo pipefail

TAG=${CHROMIUM_TAG:-112.0.5615.214}
BUILD_ROOT=${BUILD_ROOT:-$HOME/chromium-112-i386}
SYMBOL_LEVEL=${SYMBOL_LEVEL:-1}
JOBS=${JOBS:-$(nproc)}
# 分段编译：NINJA_BUDGET 单位秒。到点就存盘退出（退出码 78），重新跑本脚本会接着编（ninja 增量）
NINJA_BUDGET=${NINJA_BUDGET:-0}
SKIP_DEPS=${SKIP_DEPS:-0}
DEPOT_TOOLS_PIN=${DEPOT_TOOLS_PIN:-}
# 32 位构建输出目录名
OUT_NAME=${OUT_NAME:-out/x86-release}

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------- 依赖
if [ "$SKIP_DEPS" != "1" ]; then
  log "安装宿主依赖"
  SUDO=""
  if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi
  $SUDO apt-get update -qq
  $SUDO apt-get install -y --no-install-recommends \
    git curl python3 ca-certificates xz-utils zip unzip lsb-release \
    file pkg-config bzip2
fi

# ---------------------------------------------------------------- depot_tools
mkdir -p "$BUILD_ROOT"
log "准备 depot_tools"
if [ ! -d "$BUILD_ROOT/depot_tools/.git" ]; then
  git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git \
    "$BUILD_ROOT/depot_tools"
fi
if [ -n "$DEPOT_TOOLS_PIN" ]; then
  git -C "$BUILD_ROOT/depot_tools" checkout -q "$DEPOT_TOOLS_PIN"
fi
export PATH="$BUILD_ROOT/depot_tools:$PATH"
export DEPOT_TOOLS_UPDATE=${DEPOT_TOOLS_UPDATE:-1}
export DEPOT_TOOLS_WIN_TOOLCHAIN=0

git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "chromium-build"
git config --global user.email >/dev/null 2>&1 || git config --global user.email "chromium-build@localhost"

# ---------------------------------------------------------------- 取源码
log "获取 Chromium 源码 (浅克隆，省磁盘)"
if [ ! -d "$BUILD_ROOT/chromium/src" ]; then
  cd "$BUILD_ROOT"
  fetch --nohooks --no-history chromium
fi

cd "$BUILD_ROOT/chromium"
log "检出 $TAG"
if ! git -C src rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  git -C src fetch --depth 1 origin "refs/tags/$TAG:refs/tags/$TAG"
fi
git -C src checkout --detach "$TAG"

log "gclient sync (拉取工具链 / i386 sysroot / 第三方依赖)"
gclient sync -D --with_branch_heads --with_tags

SRC="$BUILD_ROOT/chromium/src"
OUT="$SRC/$OUT_NAME"
SYSROOT="$SRC/build/linux/debian_bullseye_i386-sysroot"
if [ ! -d "$SYSROOT" ]; then
  echo "警告：未找到 i386 sysroot ($SYSROOT)，32 位目标可能无法链接" >&2
fi

# ---------------------------------------------------------------- gn gen
log "生成构建参数 -> $OUT/args.gn"
mkdir -p "$OUT"
cat > "$OUT/args.gn" <<EOF
# ---- 目标：Linux x86 (i386)，非官方构建 ----
is_debug = false
is_official_build = false
target_os = "linux"
target_cpu = "x86"

# ---- 工具链 ----
is_clang = true
use_lld = true
use_sysroot = true
use_thin_lto = false
chrome_pgo_phase = 0
treat_warnings_as_errors = false

# ---- 产物形态 ----
is_component_build = false
symbol_level = $SYMBOL_LEVEL
blink_symbol_level = 0
v8_symbol_level = 0
dcheck_always_on = false
enable_nacl = false
EOF

cd "$SRC"
log "gn gen"
/usr/bin/env python3 buildtools/linux64/gn gen "$OUT"

# ---------------------------------------------------------------- 编译
log "编译 chrome (j=$JOBS)，预计数小时"
if [ "$NINJA_BUDGET" -gt 0 ]; then
  log "分段模式：本段预算 ${NINJA_BUDGET}s，到点存盘退出，重跑即续"
  set +e
  timeout --signal=INT "$NINJA_BUDGET" autoninja -C "$OUT" -j "$JOBS" chrome
  rc=$?
  set -e
  case "$rc" in
    0) : ;;
    124|130|137)
      echo
      echo "== 本段预算用尽，进度已保存（$OUT 目前 $(du -sh "$OUT" 2>/dev/null | cut -f1)）=="
      echo "   再次运行 build.sh 会自动接着编，不要删 out 目录。"
      exit 78 ;;
    *) exit "$rc" ;;
  esac
else
  autoninja -C "$OUT" -j "$JOBS" chrome
fi

log "构建完成: $(ls -lh "$OUT/chrome" 2>/dev/null | awk '{print $5, $9}')"
echo "OUT_DIR=$OUT" > "$BUILD_ROOT/last-build.env"
echo "TAG=$TAG"       >> "$BUILD_ROOT/last-build.env"
