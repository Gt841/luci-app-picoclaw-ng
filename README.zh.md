# luci-app-picoclaw-ng

OpenWrt / iStoreOS 上的 PicoClaw 管理插件（改版）。

在浏览器里安装、启动和配置 [PicoClaw](https://github.com/sipeed/picoclaw)，不需要先 SSH 手动下载二进制、也不需要手写 JSON。

> 本仓库基于 [GennKann/luci-app-picoclaw](https://github.com/GennKann/luci-app-picoclaw) 修改。3.0.0 起生命周期页面按 OpenClash 风格重建，操作逻辑参考 [UFI-TOOLS](https://github.com/kanoqwq/UFI-TOOLS) 中的 PicoClaw 插件；模型、通道等高级配置仍由上游 Launcher 页面完成。上游插件作者与 PicoClaw 作者见文末鸣谢。

## 与上游插件的区别

| | 上游插件 | 本改版 |
|---|---|---|
| 页面形态 | 配置中心式多标签 | **状态总览 + 操作台**（OpenClash 风格） |
| 安装 PicoClaw | 需手动下载并上传 | 页面按 CPU 架构选择正确的官方资产，一键后台安装 |
| 架构适配 | — | 自动识别 `arm64/armv7/armv6/x86_64/mipsle/riscv64/loong64/s390x`，可手动覆盖 |
| 安装内容 | 只有 `picoclaw` | `picoclaw` + `picoclaw-launcher` 同时安装 |
| 版本策略 | 跟随上游 latest | 内置官方 / 社区维护版上游预设，固定版本与 SHA256，页面可切换 |
| 运行模式 | 只有 Gateway | **Gateway（默认）+ 按需临时网页面板** |
| Launcher 监听 | — | 临时打开面板时默认 `public`，端口可配；备用面板走另一个端口 |
| 数据管理 | — | 一键导出配置 / 技能 / 记忆数据，一键安装 OpenWrt 技能包 |

## 功能

- **状态总览**：运行状态灯、PID、运行模式、监听端口、内存占用、开机自启、当前版本 / 上游最新版、核心与 Launcher 路径、配置目录，一次看全。
- **生命周期操作**：安装 / 更新、启动、停止、重启、打开网页面板、备用端口面板、关闭面板、开关自启、清空运行日志。
- **架构自动选择**：优先用 `uname -m`，其次 `/etc/openwrt_release` 的 `DISTRIB_ARCH`，再退回 `/proc/cpuinfo`；映射到官方 `Linux_*` 资产。识别不出或需要覆盖时，在安装卡片的下拉框中手动选择。
- **后台安装**：procd oneshot 执行下载、校验、解压、替换，页面轮询步骤和进度，不会卡在「安装中」。安装失败会展示最近日志。
- **内核下载线路**：可选自动（依次尝试 gh-proxy.com → ghproxy.net → ghfast.top，失败回退直连）、直连 GitHub 或指定加速站；页面提供「测试线路」查看各线路可用性与延迟，安装器逐条线路重试。
- **完整性校验**：下载后校验 SHA256，解压后在目录树中查找 `picoclaw` / `picoclaw-launcher`，执行版本自检，失败自动回滚旧二进制。
- **上游预设与切换**：内置官方版 `sipeed/picoclaw`（`0.3.1`）和社区维护版 `afjcjsbx/picoclaw`（`0.5.11`），每个上游固定版本和各架构 SHA256。安装卡片可选择上游，重新安装核心后替换二进制；配置可被新上游加载时自动完成切换，无法加载时自动回滚原核心与配置。
- **数据导出**：一键导出配置、技能、记忆数据（可打包全部），下载到本机。
- **OpenWrt 技能包**：把内置的诊断 / 备份 / 应用安装技能装进 PicoClaw 工作区。
- **操作日志（溯源）**：开关默认关闭；开启后记录页面操作、安装/更新每一步以及服务启停，写入 `/etc/picoclaw-luci.log`，256 KB 自动轮转。

## 环境要求

- OpenWrt 21.02+ 或 iStoreOS，带 LuCI
- 可访问 GitHub（安装/更新时需要；国内网络不易直连时，一键安装脚本可加 `--cn` 走加速站）
- 磁盘空间：PicoClaw 核心 + Launcher 解压后约 63 MB（下载包约 23 MB），请预留 100 MB 以上
- 内存：本改版不针对小内存设备做裁剪，建议 256 MB 以上

## 安装插件

### 一键安装（换设备 / 新装最省事）

在路由器上以 root 执行一条命令，脚本会自动识别 opkg（≤24.10）或 apk（25.x），下载最新 Release 的 IPK / APK 并安装：

```sh
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
```

没有 wget 时可用 curl：

```sh
curl -fsSL https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh
```

可选参数（加在 `sh -s --` 后面）：

```sh
# 固定版本
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --tag v3.0.2

# 国内网络：优先走加速站（gh-proxy.com → ghproxy.net → ghfast.top，逐个尝试）
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --cn

# 指定加速站前缀（该站优先，失败再直连）
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --mirror https://gh-proxy.com

# 只解析并打印下载地址，不做任何修改
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --dry-run
```

默认是直连 GitHub，直连失败会自动改用内置加速站（`--no-mirror` 可关掉）。如果连 `raw.githubusercontent.com` 上的脚本本身都取不到，可以先经加速站取脚本，再让它用 `--cn` 装包：

```sh
wget -qO- https://ghproxy.net/https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --cn
```

也可以用 jsDelivr（注意分支缓存约 12 小时）：`https://cdn.jsdelivr.net/gh/Gt841/luci-app-picoclaw-ng@main/install.sh`。

### Gitee 镜像（国内直连，不依赖 GitHub）

每次发版，CI 会把 IPK / APK / 公钥放到仓库的 `packages/<版本>/`，并用 `packages/latest` 记录最新版本。在 Gitee 上建好仓库（可直接「从 GitHub 导入」）后，脚本可以直接从 Gitee 取包：

```sh
# 脚本走 GitHub，安装包走 Gitee
wget -qO- https://raw.githubusercontent.com/Gt841/luci-app-picoclaw-ng/main/install.sh | sh -s -- --gitee

# 脚本本身也取不到时，脚本也从 Gitee 镜像取
wget -qO- https://gitee.com/youzhisheng/luci-app-picoclaw-ng/raw/main/install.sh | sh -s -- --gitee

# 不是 Gt841 账号，或自建 Gitea / 其他静态目录
wget -qO- .../install.sh | sh -s -- --gitee <owner>/<repo>
wget -qO- .../install.sh | sh -s -- --base https://your.host/raw/main
```

`--gitee` 默认用 `youzhisheng/luci-app-picoclaw-ng`，可用 `--gitee owner/repo` 或环境变量 `GITEE_REPO` 覆盖；Gitee 默认分支不是 `main` 时会自动尝试 `master`。

> 维护者：在 Gitee 建好仓库后，生成一个带 `projects` 权限的私人令牌，填到 GitHub 仓库 Settings → Secrets and variables → Actions 的 `GITEE_TOKEN_PICOCLAW_NG`（旧名 `GITEE_TOKEN` 也兼容；仓库路径不同时再加变量 `GITEE_REPO`）。然后在 Actions → Sync to Gitee → Run workflow 手动同步一次；之后每次打 tag，Build packages 会自动发布 `packages/` 并推送到 Gitee。本地也可 `PUSH=1 scripts/publish-dist.sh vX.Y.Z` 手动发布。

APK 未签名时脚本会提示并自动改用 `--allow-untrusted`。装完后打开 LuCI → 服务 → PicoClaw 网关，在页面里安装 PicoClaw 本体（仍按 CPU 架构从官方 Release 下载）。

> 加速站是第三方中转，只在你能接受其风险时使用；脚本本身只从 GitHub 官方 API 解析地址，下载的 APK 仍由 apk 做签名校验。

### 手动构建安装

```bash
# 在仓库根目录构建 IPK
python3 scripts/build-ipk.py

# 复制到路由器后安装
opkg install luci-app-picoclaw-ng_3.0.2-1_all.ipk
rm -rf /tmp/luci-*
```

OpenWrt 25.x（apk 系统）可在路由器上执行 `sh scripts/build-apk-v3.sh` 构建 APK。Release 包使用项目密钥签名，先把仓库内的公钥导入路由器一次，之后安装无需 `--allow-untrusted`：

```bash
scp keys/luci-app-picoclaw-ng.rsa.pub root@<路由器IP>:/etc/apk/keys/
scp luci-app-picoclaw-ng-3.0.2-r1.apk root@<路由器IP>:/tmp/
ssh root@<路由器IP> 'apk add /tmp/luci-app-picoclaw-ng-3.0.2-r1.apk'
```

自行构建且未提供签名私钥的包仍未签名，需要 `--allow-untrusted`，见下方签名说明。

没有 25.x 路由器时，可在装有 Docker 的机器上用 Alpine 容器构建（APK v3 必须由 apk-tools 3 的 `apk mkpkg` 生成）：

```bash
docker run --rm -v "$PWD:/work" -w /work alpine:edge sh scripts/build-apk-v3.sh
```

仓库内的 `.github/workflows/build-packages.yml` 会在 CI 中同时构建 IPK 与 APK，并分别作为 artifact 上传。CI 产物未签名；正式 Release 使用项目密钥在本地签名。

### APK 签名（可选）

Release 包使用项目密钥签名，公钥位于 `keys/luci-app-picoclaw-ng.rsa.pub`。需要自行构建签名包时：

```bash
# 1. 生成 RSA 密钥对（私钥保存在仓库外）
sh scripts/gen-apk-key.sh

# 2. 用私钥构建；同目录必须有对应的 *.rsa.pub 公钥
PC_SIGN_KEY="$HOME/.config/luci-app-picoclaw-ng/apk-keys/luci-app-picoclaw-ng.rsa" \
  sh scripts/build-apk-v3.sh

# 3. 在路由器上信任公钥（只需一次）
scp "$HOME/.config/luci-app-picoclaw-ng/apk-keys/luci-app-picoclaw-ng.rsa.pub" \
  root@<路由器IP>:/etc/apk/keys/
ssh root@<路由器IP> 'apk add /tmp/luci-app-picoclaw-ng-3.0.2-r1.apk'
```

在 Alpine 容器中构建时，把密钥目录只读挂载进去：

```bash
docker run --rm -v "$PWD:/work" \
  -v "$HOME/.config/luci-app-picoclaw-ng/apk-keys:/keys:ro" \
  -w /work -e PC_SIGN_KEY=/keys/luci-app-picoclaw-ng.rsa \
  alpine:edge sh scripts/build-apk-v3.sh
```

签名成功时构建日志会输出 `apk verify ... OK`。签名必须在 `apk mkpkg` 阶段完成：apk-tools 3.0.x 的 `apk adbsign` 处理已有 v3 包时可能把文件截断，不要用它补签名。私钥不要提交到仓库（已在 `.gitignore` 排除）；更换密钥后需要给每台路由器重新导入新公钥。

安装完成后打开：

```
http://<路由器IP>/cgi-bin/luci/admin/services/picoclaw
```

首次进入会看到「PicoClaw 未安装」提示，点击「安装核心」即可。安装器会自动执行 `picoclaw onboard` 生成默认配置和工作区；安装完成后服务按当前模式自动启动（默认 Gateway，未配置模型时以受限模式保活）。

## 源码结构与软件中心收录

包源码按 OpenWrt / iStoreOS 约定放在 `apps/picoclaw/`：

- `apps/picoclaw/luci-app-picoclaw-ng/` — 插件本体，`luasrc/` 对应 `/usr/lib/lua/luci`，`root/` 对应 `/`，可用 SDK 直接编译
- `apps/picoclaw/app-meta-picoclaw/` — iStore 软件中心元数据（图标 + 依赖），不含程序文件

`scripts/build-ipk.py` 和 `scripts/build-apk-v3.sh` 都从上述目录取文件，产物内容与目录保持一致。收录到 iStore 的提交流程与 `syncapps.yaml` 片段见 [`apps/picoclaw/README.md`](apps/picoclaw/README.md)。

## 运行模式

### Gateway（默认）

- 启动 `picoclaw gateway`
- 不开放 Web 控制台，只为消息通道（飞书、Telegram、QQ 等）提供后台服务
- 日常运行推荐保持这个模式，占用更低、攻击面更小
- 未配置默认模型时以 `--allow-empty` 受限模式运行，先开面板配置模型即可正常对话
- 配置可直接编辑 `/root/.picoclaw/config.json`，或临时开面板改完再关

### Launcher 网页面板（按需临时启动）

- 首页点击「打开网页面板」，临时启动 `picoclaw-launcher -no-browser [-public] -port <端口>`
- 面板只用于可视化配置模型、通道和技能；点击「关闭面板」或重启路由器后自动恢复 Gateway
- 默认端口 `18800`，可在状态卡片下方的「面板端口」里修改
- 打开面板时默认 `public`，局域网内可直接访问 `http://<路由器IP>:18800`；取消 public 后只监听 `127.0.0.1`
- Launcher 0.3.1 使用自身的面板密码认证（旧的 token 登录已移除）；首次进入请立即设置强密码，未设置密码时 public 面板允许同网段完成首次设置
- 「备用端口面板」用主端口 + 1000 再起一个面板，方便主端口被占用或浏览器缓存异常时进入；登录仍使用 Launcher 面板密码
- 也可以把默认模式持久设为 Launcher，但不建议长期开启

默认模式与端口写入 UCI（`/etc/config/picoclaw`）；临时面板通过 `/tmp/picoclaw-panel` 标记，重启后自动失效。运行日志在 `/var/log/picoclaw.log`，超过 2 MB 启动时轮转。

## 版本策略与上游切换

- 插件内置两个上游预设，均固定版本、仓库和各架构 SHA256，不跟随 latest 自动跨版本：
  - `official`：`sipeed/picoclaw`，当前 `0.3.1`（上游 main 分支自 2026-08 起停更）
  - `community`：`afjcjsbx/picoclaw`，当前 `0.5.11`（社区续维护版，每周发版，功能更全）
- 在页面「安装进度」卡片选择上游后点击「安装核心 / 重新安装核心」才会真正替换二进制。
- 每次下载都校验对应预设的 SHA256，并执行版本自检与配置兼容性自检。
- 配置兼容性：
  - **只支持单向迁移：一旦切换到社区版，配置会被改写为社区版格式，无法再切回官方版使用。切换前请先导出配置备份。**
  - 官方 `0.3.1` 配置可被社区 `0.5.11` 正常加载（旧字段 `summarize_message_threshold` 仅提示已弃用）；反之社区 `0.5.11` 写出的配置包含官方 `0.3.1` 不认识的字段，降回官方版会加载失败。
  - 插件会在安装时备份 `config.json` 与 `.security.yml`，若新版本无法加载现有配置会自动回滚原核心和配置并重启原服务，避免把设备留在不可用状态。
- 上游出现新版本时，页面只做提示，不提供一键升级，等插件适配并更新预设后再更新。

## 操作日志（溯源）

在运行日志卡片的标题栏有「诊断日志」开关，默认关闭。关闭时不会创建或写入任何日志文件。

开启后以下内容会带时间戳写入 `/etc/picoclaw-luci.log`：

- 页面上的每一次操作（启动/停止/重启、模式与端口、配置保存、自动启动、技能、定时任务、MCP、模型等），包含操作参数和结果；
- 一键安装、更新的每一步（架构选择、下载大小、SHA256、解压、备份、版本自检、回滚、重启）；
- init 脚本收到的启停请求、实际执行的后端命令和发送的信号。

日志中的 API Key、请求头、环境变量、配置全文和任务消息不会落盘；URL 里的 `user:password@` 会自动打码。文件超过 256 KB 时轮转为 `.1`（只保留一份），可在页面上直接查看和清空。

## 权限说明

本改版不改变原有的权限模型：服务和 PicoClaw 配置仍以 `root` 运行，配置目录仍是 `/root/.picoclaw`。

## 鸣谢

- [PicoClaw](https://github.com/sipeed/picoclaw) — Sipeed 及所有贡献者，本项目安装的二进制与 Launcher 均来自其官方 Release。
- [luci-app-picoclaw](https://github.com/GennKann/luci-app-picoclaw) — GennKann，本改版的管理页面与大部分实现来自该仓库。
- [UFI-TOOLS](https://github.com/kanoqwq/UFI-TOOLS) — kano，本改版的生命周期操作流程与交互参考了 UFI-TOOLS 中的 PicoClaw 插件。

## 许可证

[MIT](LICENSE)。本改版保留原项目版权声明，并新增改版部分版权声明。PicoClaw 本身同样以 MIT 发布，版权归其作者所有。
