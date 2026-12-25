# Chromium 112 for Linux x86 (i386 / 32-bit)

用 GN 的 `target_cpu = "x86"` 从源码交叉编译 **Chromium 112 的 32 位 Linux 版本**，产出可解压即用的 `chromium-<tag>-linux-i386.zip`。

- 默认版本：`112.0.5615.214`（112 分支最后一个 tag）
- 宿主：x86_64 Linux（用 Chromium 自带的 `debian_bullseye_i386` sysroot 生成 32 位代码，宿主不需要装 multilib）
- 产物：`chrome`（ELF 32-bit LSB, Intel 80386）+ ANGLE/SwiftShader + locales/pak，附带 `chromium` 启动脚本

---

## ⚠️ 重要：为什么 GitHub 托管 runner 跑不了

| | GitHub 托管 `ubuntu-latest` | 编译 Chromium 实际需要 |
|---|---|---|
| CPU | 4 核 | 8 核以上（4 核要 10+ 小时） |
| 内存 | 16 GiB | 链接峰值 6–10 GiB，16 GiB 比较稳 |
| 可用磁盘 | **14 GiB** | **60–100 GiB**（源码 + 工具链 + sysroot + out 目录） |
| 单 job 上限 | **6 小时** | 8 核约 3–6 小时，4 核可能超时 |

所以 `.github/workflows/build.yml` 里 `runs-on: [self-hosted, linux, chromium-112-i386]`，
**必须挂一台自己的机器当 self-hosted runner**（或 GitHub larger runner）。

如果你没有机器，见下面「其它跑法」。

---

## 分段编译（分几次跑完）

已内建支持：`NINJA_BUDGET=<秒>` 到点就让 ninja 存盘退出（退出码 78），
下次再跑同一个 `BUILD_ROOT` 会自动续编（ninja 增量，不用重下源码、不用重跑 gn）。

```bash
# 例：每次只编 90 分钟，跑 4 次即完成
NINJA_BUDGET=5400 bash scripts/build.sh     # 退出码 78 = 未完成，继续下一次
```

Actions 里对应输入 `ninja_budget_minutes`（0=不限）：这一轮没收尾时不会打包/发 Release，
只写一条 summary，重新触发即续。

**但分段解决的是「6 小时超时」，不是「磁盘不足」**，两件事要分开看：

| 瓶颈 | 分段有没有用 |
|---|---|
| 单 job 6 小时超时 | ✅ 有用，`NINJA_BUDGET` 可把一次构建切成任意多段 |
| 单 job 磁盘 ~14 GiB（清掉预装 SDK 后上限约 40–60 GiB） | ❌ 无用：分段后**峰值磁盘不变**，仍要同时放 `src`(≈12 GiB) + clang 工具链(≈3 GiB) + i386 sysroot(≈1 GiB) + `out/x86-release`(symbol_level=0 约 12–20 GiB)，合计 ≈30–50 GiB |
| 跨 job 交接 `out/` | ❌ 麻烦：`actions/cache` 单仓库上限 10 GiB，装不下；走 artifact/Release 每段要上传下载 20 GiB 级数据，还要每段重跑 `fetch/gclient sync`，比直接编译更慢更容易挂 |
| 4 核的算力 | ➖ 只是把总时长（≈6–10 h）摊到多段 |

所以：

- **自己的机器 / larger runner 上**：`NINJA_BUDGET` 很值得用（避免长时间占机器、被中断也能续）。
- **纯托管 runner 上**：分段 + artifact 交接理论上能拼，实测大概率卡在磁盘与搬运上，不推荐。
  真要在托管 runner 上编，唯一现实的做法是换 larger runner（更大磁盘）或挂 self-hosted。

## 用法

### 1. 注册 self-hosted runner（一次性，约 5 分钟）

在仓库 **Settings → Actions → Runners → New self-hosted runner** 页面照抄命令（Linux x64），
关键是在 `./config.sh` 时加上自定义标签：

```bash
./config.sh --url https://github.com/<owner>/chromium-112-i386 \
            --token <runner-token> \
            --labels self-hosted,linux,chromium-112-i386 \
            --name my-build-box --work _work
sudo ./svc.sh install && sudo ./svc.sh start     # 常驻后台
```

机器要求：x86_64 Linux（Ubuntu 20.04+ / Debian 11+）、≥8 核、≥16 GiB 内存、≥100 GiB 空闲磁盘、
能访问 `chromium.googlesource.com` 和 `storage.googleapis.com`（国内机器注意代理/镜像）。

### 2. 触发构建

仓库 **Actions → build-chromium-112-i386 → Run workflow**：

| 输入 | 默认 | 说明 |
|---|---|---|
| `chromium_tag` | `112.0.5615.214` | 必须是 112 分支的 tag |
| `symbol_level` | `1` | `0` 最快最小（无符号表，约省 1/3 时间和磁盘）；`2` 完整调试信息（磁盘要 150 GiB+） |
| `runner_label` | `chromium-112-i386` | self-hosted runner 的自定义标签 |
| `ninja_budget_minutes` | `0` | 分段编译：单段最多编译多少分钟，`0` 不限；到点自动存盘，重触发即续 |
| `publish_release` | `true` | 成功后建 Release 并上传 zip |

构建完成后 zip 既在 **Actions 的 artifact** 里，也会挂到 **Releases**（tag 形如 `i386-112.0.5615.214`）。

### 3. 不给 GitHub、直接在本机跑

```bash
CHROMIUM_TAG=112.0.5615.214 SYMBOL_LEVEL=1 BUILD_ROOT=$HOME/cr-build \
  bash scripts/build.sh
bash scripts/package.sh "$HOME/cr-build/chromium/src/out/x86-release" 112.0.5615.214
```

脚本可重复执行：源码、`depot_tools`、`out` 目录都会复用，中断后重跑即增量编译。

---

## 仓库结构

```
scripts/preflight.sh   环境体检（磁盘/内存/核数），不达标给出明确报错
scripts/build.sh       depot_tools → fetch → gclient sync → gn gen → autoninja chrome
scripts/package.sh     挑运行时文件 → strip → zip + SHA256SUMS（内含 README.txt 与 chromium 启动脚本）
.github/workflows/build.yml   workflow_dispatch，跑在 self-hosted runner 上，上传 artifact / Release
```

## 关键 GN 参数（build.sh 里生成的 `args.gn`）

```gn
is_debug = false
is_official_build = false     # 官方构建会开 ThinLTO/PGO，32 位下内存与时间都吃不消
target_os  = "linux"
target_cpu = "x86"            # ← 决定 32 位：build/config 里会给 current_cpu=="x86" 加 -m32
is_clang = true
use_lld = true
use_sysroot = true            # 用 build/linux/debian_bullseye_i386-sysroot
use_thin_lto = false          # 32 位 + ThinLTO 风险高、收益低
chrome_pgo_phase = 0          # 没有 32 位的 PGO profile 可用
symbol_level = 1
blink_symbol_level = 0
v8_symbol_level = 0
is_component_build = false
dcheck_always_on = false
enable_nacl = false
treat_warnings_as_errors = false
```

## 关于 112 + i386 的现实情况

- **上游不发布 32 位 Linux 构建**：Chrome for Linux 早就不出 i386；Chromium 官方 waterfall 也没有 Linux x86 builder。
  但 112 的代码里仍然有 `current_cpu == "x86"` 的 `-m32` 分支，`build/linux/sysroot_scripts/sysroots.json`
  里也还带着 `bullseye_i386` sysroot，所以这条路是能走通的（属于「非官方支持」）。
- 可能遇到的零星问题（都属于可修的小问题）：
  - 依赖 i386 预编译库的 target（如 `use_sysroot=false` 时）会链接失败 → 保持 `use_sysroot = true`。
  - 部分只在 32 位上报的编译错误（`-Werror`、`intptr_t` 截断等）→ `treat_warnings_as_errors = false` 已关掉一类；
    真遇到 `error:` 就按报错文件改一行或关掉对应 target。
  - 链接内存：32 位 lld 链接 6–10 GiB 峰值；内存吃紧可 `JOBS=4` 降低并发。
  - `depot_tools` 太新时和 2023 年的源码偶发不兼容 → 可 `DEPOT_TOOLS_PIN=<2023 年的 commit>` 固定。
- 112 已 EOL，没有安全更新；产物是社区自编译版，别用来做敏感上网。

## 其它跑法

1. **GitHub larger runner**（Team/Enterprise 计划）：自定义 runner 型号（如 16 核 / 64 GiB / 更大磁盘），
   把 `runs-on` 改成 `ubuntu-latest-16-core` 之类的标签。
2. **云主机**：任意 16 核 32 GiB 的 Linux 云主机上跑 `scripts/build.sh`，把 `dist/*.zip` 传回 Release：
   ```bash
   gh release upload i386-112.0.5615.214 dist/chromium-112.0.5615.214-linux-i386.zip
   ```
3. 先把 `CHROMIUM_TAG` 固定、跑一次 0 号批（`SYMBOL_LEVEL=0`, `JOBS=$(nproc)`）验证整条链路，再出 `SYMBOL_LEVEL=1` 的正式包。

## 产物怎么用（在 32 位系统上）

```bash
unzip chromium-112.0.5615.214-linux-i386.zip
cd chromium-112.0.5615.214-linux-i386
./chromium --version
./chromium                                   # 正常启动
CHROMIUM_NO_SANDBOX=1 ./chromium             # 旧内核 / 无 user namespace 时
```

缺少 i386 运行库时（Debian/Ubuntu 多架构）：

```bash
sudo dpkg --add-architecture i386 && sudo apt update
sudo apt install libnss3:i386 libnspr4:i386 libatk1.0-0:i386 libatk-bridge2.0-0:i386 \
  libcups2:i386 libdrm2:i386 libxkbcommon0:i386 libxcomposite1:i386 libxdamage1:i386 \
  libxfixes3:i386 libxrandr2:i386 libgbm1:i386 libasound2:i386 libpango-1.0-0:i386 \
  libcairo2:i386 libxshmfence1:i386
```
