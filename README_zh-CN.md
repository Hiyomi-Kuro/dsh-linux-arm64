# dsh-linux-arm64

**非官方 DeepSeek Harness (`dsh`) Linux ARM64 移植与 Debian 打包项目。**

> **非官方声明**：本项目是社区非官方构建，与 DeepSeek 官方无隶属、合作或背书关系。
> 上游源码、应用内原有品牌素材及第三方组件的权利归各自权利人所有。项目名使用
> 上游品牌规范建议的缩写 “DSH”。详见 [`UPSTREAM.md`](UPSTREAM.md) 与
> [`docs/arm64/LICENSE_AUDIT.md`](docs/arm64/LICENSE_AUDIT.md)。

- English documentation: [README.md](README.md)
- 官方源码基线：`deepseek-ai/deepseek-harness` 提交
  `c66d0951286d8351e85186dc50d660ae2703ba4c`，标签 `dsh-v0.4.1-alpha.1`，
  版本 `0.4.1-alpha.1`
- 许可证：MIT（上游及本仓库修改）。保留上游 `LICENSE`、`THIRD_PARTY_NOTICES.md`
  以及各 vendored 依赖许可证。第三方/专有/MPL/LGPL 说明见许可证审计文档。

## 项目内容

- 完整迁移并保留官方 `deepseek-harness` 源码树（27,228 个受 Git 跟踪文件；不复制
  上游 `.git`、缓存、密钥和构建产物）。原始上游克隆仍完整保留于
  `.tmp/deepseek-harness/`，未被修改。
- 为官方 Electron 桌面应用、内置 DSH 运行时、Node.js、Python 和 Office 转换运行时
  增加原生 **Linux ARM64** 桌面打包目标。
- 可重复执行的 ARM64 `.deb` 构建流程：生成
  `dist/dsh_0.4.1-alpha.1_arm64.deb`，包含 `dsh`/`dsh-proot` 命令、桌面入口、图标、
  不依赖 systemd 的维护脚本及 SHA-256 校验文件。
- `native/system` Linux ARM64 原生模块源码交叉编译，以及 Linux ARM64 Electron 下
  `sharp` 的 GLib 符号隔离二进制补丁。
- GitHub Actions 原生 Linux ARM64 构建、安装/卸载/启动冒烟测试、产物上传、版本 Tag
  Release 以及定时上游更新检查工作流。
- 基于补丁的上游同步工具（`port/patches/`、清单、检查/同步脚本）；遇到冲突停止并
  输出详细报告，不静默覆盖本地修改。

## 支持的平台与兼容性矩阵

| 环境 | 状态 | 说明 |
| --- | --- | --- |
| Ubuntu 22.04 LTS ARM64（原生或 PRoot） | **目标平台** | glibc 2.35；DEB `Architecture: arm64`；已在 QEMU 模拟 Ubuntu 22.04 验证 CLI 与 sharp 运行时；提供原生 ARM64 CI 工作流。 |
| Ubuntu 24.04 ARM64 / Debian 12+ ARM64 | 预期兼容 | 依赖 glibc >= 2.35 及 Ubuntu 22.04+ 可用依赖；本次未单独测试。 |
| Ubuntu 22.04/24.04 x86_64 构建主机 | 支持交叉构建 | 生成并静态校验 ARM64 DEB；目标架构运行时冒烟延迟到 ARM64 主机/CI 执行。 |
| Android Termux 原生环境（无 proot） | 不支持 | Android Bionic 不是 glibc Linux；请使用 Termux + proot-distro Ubuntu ARM64。 |
| Termux + proot-distro Ubuntu 22.04 ARM64 | 提供启动脚本，真机未验证 | 使用 `dsh-proot`；见下文。仅该 PRoot 专用脚本关闭 Chromium 沙箱。 |
| 真实 ARM64 设备 / GPU / VNC 图形显示 | 未验证 | 需要真实硬件；详见测试表。 |

## 安装 DEB

标准 ARM64 Ubuntu 22.04+ 系统：

```bash
sha256sum -c dsh_0.4.1-alpha.1_arm64.deb.sha256
sudo apt install ./dsh_0.4.1-alpha.1_arm64.deb
```

已以 root 身份运行的 PRoot Ubuntu 22.04 环境：

```bash
sha256sum -c dsh_0.4.1-alpha.1_arm64.deb.sha256
apt install ./dsh_0.4.1-alpha.1_arm64.deb
```

包元数据：

- Package：`dsh`
- Version：`0.4.1-alpha.1`
- Architecture：`arm64`
- 安装目录：`/opt/deepseek-harness/`（解包约 1.2 GiB）
- 命令：`/usr/bin/dsh`、`/usr/bin/dsh-proot`、`/usr/bin/deepseek-harness`
- 桌面入口：`/usr/share/applications/deepseek-harness.desktop`
- 图标：`/usr/share/icons/hicolor/scalable/apps/deepseek-harness.svg`（另含 1024px PNG）
- 许可证与声明：`/usr/share/doc/dsh/{LICENSE,copyright,THIRD_PARTY_NOTICES.md}`

启动方式：

```bash
dsh                     # 启动桌面应用
dsh web --no-open       # 官方内置 CLI：启动 Web UI 配置
dsh plugin --help       # 官方内置 CLI：插件管理
dsh --version           # CLI 版本（0.4.1-alpha.1）
dsh-proot               # 仅 PRoot 使用的桌面启动脚本
deepseek-harness        # 直接启动 Electron 可执行文件（高级参数）
```

`dsh` 无参数时启动 GUI；带参数时转交官方 DSH CLI。标准启动方式保留 Chromium 沙箱，
包内带 root 所有的 setuid `chrome-sandbox` 助手（`postinst` 在安装/升级时设置 4755）。
不要在普通 Linux 桌面使用 `dsh-proot`。

卸载（有意保留用户数据）：

```bash
sudo apt remove dsh
# 或 sudo apt purge dsh（只删包文件，不删 ~/.dsh 和 Electron userData）
```

升级：使用相同 `apt install ./dsh_<new_version>_arm64.deb` 覆盖升级，同包名原地升级并
保留用户数据。

## Termux + Ubuntu 22.04 ARM64（PRoot）安装与启动

> Termux 原生 Android 环境与 Termux 内的 Ubuntu PRoot **不是同一环境**。以下步骤均在
> `proot-distro` Ubuntu 22.04 ARM64 内执行。

1. 安装 Termux（建议 F-Droid）、Termux:X11，以及 proot-distro Ubuntu：

   ```bash
   pkg update && pkg upgrade
   pkg install proot-distro termux-x11-nightly
   proot-distro install ubuntu-22.04
   # Ubuntu 内可选桌面环境：apt install -y xfce4 xfce4-terminal
   termux-setup-storage   # 可选：访问 ~/storage 与 /sdcard
   ```

2. 将 `dsh_0.4.1-alpha.1_arm64.deb` 与 `.sha256` 放到设备（例如
   `/sdcard/Download/`），登录 Ubuntu：

   ```bash
   proot-distro login ubuntu-22.04 --shared-tmp --bind /sdcard:/mnt/sdcard
   ```

3. 在 Ubuntu（root）内更新 APT 并安装：

   ```bash
   apt update
   apt install ./mnt/sdcard/Download/dsh_0.4.1-alpha.1_arm64.deb
   # 或先复制到 /root 再执行 apt install ./dsh_0.4.1-alpha.1_arm64.deb
   ```

   本包维护脚本不依赖 systemd。`apt` 仍可能因 Ubuntu 的 `libgtk-3-0` 依赖链安装
   GTK/dconf/systemd 等库包；PRoot 内不要执行 `systemctl`。

4. 在另一个 Termux 会话启动图形服务，然后打开 Termux:X11（或改用 VNC）：

   **Termux:X11**

   ```bash
   # Termux 会话 A
   termux-x11 :0 -ac
   # 打开 Termux:X11 应用，再进入 Ubuntu PRoot：
   export DISPLAY=:0
   export XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/dsh-xdg-runtime-$(id -u)"
   dsh-proot
   ```

   **VNC（备选）**

   ```bash
   # 在 Ubuntu PRoot 内：
   apt install -y tigervnc-standalone-server xfce4 dbus-x11
   mkdir -p ~/.vnc
   cat > ~/.vnc/xstartup <<'EOF'
   #!/bin/sh
   unset SESSION_MANAGER
   unset DBUS_SESSION_BUS_ADDRESS
   exec xfce4-session
   EOF
   chmod 0755 ~/.vnc/xstartup
   vncserver :1 -geometry 1280x800 -depth 24 -localhost no
   # 用 VNC 客户端连接 127.0.0.1:5901，然后：
   DISPLAY=:1 dsh-proot
   ```

   如果 TigerVNC 在 PRoot 中无法分配虚拟显示，可改用 `Xvfb :1 -screen 0
   1280x800x24 &` 与 `DISPLAY=:1 dbus-launch xfce4-session &`，再执行
   `DISPLAY=:1 dsh-proot`。默认关闭 GPU 加速；如需尝试可设置
   `DSH_PROOT_ALLOW_GPU=1`，附加 Chromium 参数用
   `DSH_PROOT_EXTRA_ARGS="--in-process-gpu"`。

5. PRoot 兼容与安全说明：

   - `dsh-proot` 默认添加 `--no-sandbox --disable-dev-shm-usage
     --disable-gpu-sandbox --disable-gpu --ozone-platform=x11`。其中
     `--no-sandbox` 仅对该 PRoot 启动的进程关闭 Chromium 沙箱，因为在非特权 PRoot
     中 user namespace 和 setuid 沙箱助手不可靠；普通 `dsh` 和桌面快捷方式仍保持沙箱
     开启。不要全局关闭沙箱。
   - `--disable-dev-shm-usage` 规避 PRoot/Android 上 `/dev/shm` 过小问题。
   - 建议在 Termux 中运行 `termux-wake-lock` 并关闭 Termux 的电池优化，避免 Android
     杀死后台 Host 进程。
   - 若 PRoot 内无法访问 `/sdcard`，先将 `.deb` 复制到 Ubuntu 文件系统再安装。
   - D-Bus/portal 警告在 PRoot 中通常无害；专用脚本会设置私有 `XDG_RUNTIME_DIR`。
   - 内置终端、文件、网络、Agent、工具调用运行在 Ubuntu PRoot 的 glibc 用户态中，
     不是 Termux 的 Android Bionic 二进制。

## 本地源码构建

构建主机要求：Linux x86_64 或 ARM64，具备 `bash`、`python3`、`tar`、`xz`、
`dpkg-deb`、`curl`、`make`、`gcc`/`g++`（主机 Node-API 插件）、`git`；Node.js
`24.22.3`（或根 `engines` 允许的 `^24.22.3 || >=26.13.1`）；pnpm `11.28.5`（由
`packageManager` 与 `pnpm-lock.yaml` 锁定）。

```bash
pnpm install --frozen-lockfile

# 完整构建 → DEB → SHA-256 → 静态验证：
port/scripts/build-deb.sh
# 输出：dist/dsh_0.4.1-alpha.1_arm64.deb
#       dist/dsh_0.4.1-alpha.1_arm64.deb.sha256
#       dist/SHA256SUMS
#       dist/verify-report.json、dist/verify-deb.txt、dist/deb-metadata.txt

# 复用已构建 unpacked 应用，仅重新打包/验证：
DSH_SKIP_DESKTOP_BUILD=1 port/scripts/build-deb.sh

# 从源码构建 native/system ARM64（x86_64 交叉构建使用固定版本 Zig 0.14.1）：
port/scripts/build-native-arm64.sh

# 无需 ARM64 主机的静态/启动脚本检查：
port/tests/test-port-scripts.sh
```

底层桌面构建命令：

```bash
pnpm --filter @deepseek-ai/dsh-desktop run package:linux:arm64:local -- --dir
```

该命令执行官方完整构建/类型检查，准备 ARM64 Electron 发行版与锁定的
Node.js/Python/pnpm 运行时，应用 ARM64 sharp/GLib 修复，校验运行时树，并生成：

```text
apps/desktop/.desktop-build/targets/linux-arm64/unsigned-artifacts/linux-arm64-unpacked/
```

在 x86_64 主机上会延迟 ARM64 目标执行检查（与上游 Windows 交叉构建策略一致），并对
DEB 做静态校验（ELF 架构、glibc 版本上限、依赖元数据、校验和）。在 ARM64 主机上会
原生执行官方运行时冒烟（Host 启动、插件安装/卸载、Office 转换、sharp、PTY、ripgrep、
koffi）。

构建时按需下载到项目内（已加入 `.gitignore`）的固定工具：Zig `0.14.1`（SHA-256
固定）与 patchelf `0.19.3`（SHA-256 固定）。

## GitHub Actions 自动化构建

工作流：[`.github/workflows/linux-arm64-deb.yml`](.github/workflows/linux-arm64-deb.yml)

- 触发：`workflow_dispatch`、`main`/`master` push、Pull Request、`v*` Tag push。
- Runner：默认 `ubuntu-22.04-arm`（原生 Linux ARM64、Ubuntu 22.04），可用仓库变量
  `DSH_ARM64_RUNNER` 覆盖。
- 权限：默认 `permissions: {}`；构建作业仅 `contents: read`。
- 步骤：Checkout、锁定版本 pnpm/Node、依赖缓存（pnpm store + Electron/运行时下载缓存）、
  native/system ARM64 构建与测试、完整 DEB 构建与校验、原生 ARM64 安装/GUI（Xvfb）/
  重装/卸载测试、上传 Artifacts。
- 产物：DEB、`SHA256SUMS`、`.deb.sha256`、验证报告/元数据、构建日志；失败时额外上传
  日志和打包诊断。
- 推送 `v*` Tag 时发布 GitHub Release；唯一 `contents: write` 权限仅授予发布作业，
  不硬编码 Token/密钥。
- 上游更新检查：[`.github/workflows/upstream-check.yml`](.github/workflows/upstream-check.yml)
  每周/手动运行，只创建或更新 issue，不自动合并、不自动发布。

## 上游源码同步

详见 [`UPSTREAM.md`](UPSTREAM.md)。

```bash
port/scripts/check-upstream.sh          # 与 GitHub 对比，不修改本地
python3 port/scripts/sync-upstream.py dsh-v0.4.1-alpha.1 --dry-run
python3 port/scripts/sync-upstream.py <new-ref>   # 先在隔离暂存区验证
python3 port/scripts/refresh-upstream-manifest.py # 修改适配补丁后刷新清单
```

- ARM64 适配修改独立保存于 `port/patches/*.patch`，同步时先导出目标上游提交的干净
  staging，再按序应用补丁。
- `port/upstream-manifest.sha256` 在同步前检测上游管理文件是否被本地修改；
  `port/upstream-files.txt` 记录上游文件列表。
- 补丁冲突时在触碰项目树前停止，并在 `.cache/upstream-sync/reports/` 输出详细报告。

## 已知问题与限制

1. **本 fork 的自动更新/GitHub Releases**：上游更新源与桌面上传管线 Linux 目标仅定义
   `linux-x64`（AppImage）。本项目生成未签名本地/目录构建与 `.deb`，不添加 ARM64
   自动更新 feed。`package:linux:arm64`（签名/发布模式）会被明确拒绝；请使用
   `package:linux:arm64:local`（`--unsigned`）。推送 `v*` Tag 会构建并发布 GitHub Release。
2. **Linux ARM64 下的 sharp/GLib**：上游 Linux x64 使用
   `@janhapke/sharp-electron` 解决 Electron 系统 GLib 与 libvips 内置 GLib 符号冲突；
   该包没有 ARM64 构建。本仓库通过
   `port/scripts/patch-sharp-arm64.sh` 与 `port/native/sharp-glib-shim.c` 做二进制级
   修复，已在 QEMU 模拟 Ubuntu 22.04 ARM64 上验证 PNG/JPEG 编解码/缩放并消除全部
   GLib critical 警告；仍建议真实设备验证完整 UI 图片链路。
3. **Electron focus 补丁**：上游固定版本 Electron focus 补丁仅支持 Linux x64（及
   macOS/Windows 目标），无 Linux ARM64 偏移；ARM64 构建会跳过该可选补丁（上游
   `isFocusPatchSupported` 返回 false），核心桌面/CLI 功能保留。Electron fuses 仍执行。
4. **PRoot 中的 Chromium 沙箱**：仅 `dsh-proot` 通过 `--no-sandbox` 关闭；标准启动方式
   保持沙箱与 setuid 助手。PRoot 下无法获得完整沙箱能力。
5. **PRoot 依赖/systemd**：本包维护脚本不调用 systemd；Ubuntu GTK 依赖链
   （`dconf-service` 等）可能安装 `systemd` 包，PRoot 内不要启动 systemd。若精简 PRoot
   镜像中第三方 postinst 失败，可先安装依赖或用 `apt -f install`/完整 proot-distro 镜像。
6. **本地 QEMU/PRoot 测试限制**：模拟环境无法完整伪造 `fchownat`，因此第三方依赖
   包（`dbus`、`fontconfig`、`systemd`）的 postinst 在合成 rootfs 中无法由 `apt`
   配置完成；DSH 包本身通过 `dpkg --configure --force-depends` 配置并验证 CLI/运行
   时。这是 PRoot/QEMU 测试环境限制，不是本包维护脚本依赖 systemd。原生 ARM64 CI
   （`ubuntu-22.04-arm`）会执行完整安装/卸载测试。
7. **真实设备/图形界面**：Termux:X11、VNC、GPU 回退、托盘、输入法及交互 UI 流程需
   真实 Android/Termux 硬件验证，目前标记为未验证。`dsh-proot` 中 X11/VNC 参数为
   文档化默认值，可用 `DSH_PROOT_EXTRA_ARGS` 调整。

## 安全注意事项

- 仓库与工作流中不保存 API key、token 或密码；CI 仅使用最小权限的 `github.token`。
- 推送 `v*` Tag 时由独立发布作业上传软件包；只有该作业获得 `contents: write` 权限。
- 仅 `dsh-proot` 关闭 Chromium 沙箱，作用范围限于 PRoot 使用场景；标准启动方式保持
  沙箱，`postinst` 为 root 所有的 `chrome-sandbox` 设置 4755。
- 不要提交上游本地密钥、`.env.*`、`auth.json`、`service.json` 或用户配置；`.gitignore`
  已覆盖 `/.tmp/`、`/.tools/`、`.build-logs`、`dist/`、缓存与凭据模式。
- `@anthropic-ai/claude-agent-sdk*` 为专有组件，受 Anthropic 条款约束；公开再分发
  `.deb` 前请阅读许可证审计并确认授权。

## 实际测试结果

详细记录：[`docs/arm64/TESTING.md`](docs/arm64/TESTING.md)。

- **本地通过（x86_64 Debian 13 构建主机）**：仓库完整 `build --profile local`
  （10/10 gate）；Electron `44.11.5` ARM64 桌面打包；DEB 生成并通过静态校验；
  133 个 ELF 全部 AArch64；最大 GLIBC 2.34（Ubuntu 22.04 提供 2.35）；最大
  GLIBCXX 3.4.22；最大 CXXABI 1.3.11；无外来平台可执行文件；SHA-256 校验通过。
- **本地通过（交叉编译 + QEMU 模拟）**：Zig 0.14.1 从源码构建 `native/system`
  ARM64（静态 landlock、glibc/musl Node-API 插件），架构校验通过；glibc 插件在
  QEMU 下 arm64 Node 24.22.3 中执行成功（`tryLock` 返回 errno 0）。模拟 Ubuntu
  22.04 ARM64：安装/升级包负载，`dsh --version` 输出 `0.4.1-alpha.1`，`dsh --help`
  退出码 0；`dsh web` 在 QEMU 模拟下 100 秒内未就绪（模拟过慢；由原生 CI 覆盖 Host
  冒烟）。
- **本地通过（QEMU 模拟 Ubuntu 22.04 ARM64）**：修复后的 sharp 运行时
  PNG/JPEG 编解码/缩放成功，`GLib-GObject-CRITICAL` 警告为 0（未修复基线同一测试
  产生 105 条 critical 断言）。
- **本次未执行/未验证**：GitHub Actions 远程运行；原生 Ubuntu 22.04 ARM64 完整
  安装/卸载/GUI 冒烟；真实 Termux/proot 设备；Termux:X11/VNC 显示；GPU 硬件加速；
  自动更新（不支持）；真实 Anthropic 账号/LLM 调用；定时上游检查工作流（本地脚本
  已实际运行验证）。

最终产物（由完整 `port/scripts/build-deb.sh` 流水线重新生成）：

- 路径：`dist/dsh_0.4.1-alpha.1_arm64.deb`
- 大小：267540992 字节（256M）
- SHA-256：`ee1915140ed21a4291d75cdd79373c3f02ce739d169003319615934285bea6d4`
