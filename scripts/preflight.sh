#!/usr/bin/env bash
# 构建前环境体检：磁盘 / 内存 / 核数 / 架构
set -euo pipefail

FAIL=0
warn() { printf '  \033[33m[WARN]\033[0m %s\n' "$*"; }
fail() { printf '  \033[31m[FAIL]\033[0m %s\n' "$*"; FAIL=1; }
ok()   { printf '  \033[32m[ OK ]\033[0m %s\n' "$*"; }

echo "== 环境检查 =="
ARCH=$(uname -m)
OS=$(uname -s)
echo "  host: $OS $ARCH   kernel $(uname -r)"

[ "$OS" = "Linux" ] || fail "只能在 Linux 上构建"
case "$ARCH" in
  x86_64|amd64) ok "x86_64 宿主 (可以交叉编译出 i386 目标)" ;;
  i686|i386)    ok "32 位宿主（也可以，但会慢）" ;;
  *)            fail "宿主架构 $ARCH 不支持，需要 x86_64" ;;
esac

# 磁盘：工作目录所在分区
WORK=${BUILD_ROOT:-$HOME}
mkdir -p "$WORK"
FREE_GB=$(df -BG --output=avail "$WORK" | tail -1 | tr -dc '0-9')
echo "  可用磁盘 ($WORK): ${FREE_GB} GiB"
if   [ "${FREE_GB:-0}" -lt 60 ]; then fail "磁盘不足：至少 60 GiB，建议 100 GiB 以上"
elif [ "${FREE_GB:-0}" -lt 100 ]; then warn "磁盘偏紧（建议 100 GiB 以上）"
else ok "磁盘充足"; fi

# 内存
MEM_GB=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
SWAP_GB=$(awk '/SwapTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
echo "  内存: ${MEM_GB} GiB (swap ${SWAP_GB} GiB)"
if   [ "${MEM_GB:-0}" -lt 8 ]; then fail "内存不足：链接阶段至少需要 8 GiB，建议 16 GiB 以上"
elif [ "${MEM_GB:-0}" -lt 16 ]; then warn "内存偏小（建议 16 GiB 以上）"
else ok "内存充足"; fi

# CPU
CORES=$(nproc)
echo "  CPU 核数: $CORES"
if   [ "$CORES" -lt 4 ]; then fail "核数太少：构建需要 4 核以上，建议 8 核以上"
elif [ "$CORES" -lt 8 ]; then warn "核数偏少（8 核以上能显著缩短时间）"
else ok "核数充足"; fi

echo
if [ "$FAIL" -ne 0 ]; then
  cat <<'EOF'
== 检查未通过 ==

GitHub 托管的 ubuntu-latest runner 只有 4 核 / 16 GiB 内存 / 14 GiB 可用磁盘 / 单 job 6 小时上限，
而 Chromium 构建需要约 60-100 GiB 磁盘、10+ GiB 内存（链接峰值）和数小时 CPU 时间，
因此本工作流只能跑在 **self-hosted runner**（你自己的机器）或 GitHub 的 larger runner 上。

注册 self-hosted runner（带标签 chromium-112-i386）后重新触发即可。
EOF
  exit 1
fi
echo "== 检查通过 =="
