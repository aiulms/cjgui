# Windows 物理机验证节点：远程 agent 接入方案（2026-11-11）

**状态：提案，未下发、未开工。** 本页只给方案与判据，不启动阶段、不改 `ACTIVE_DIRECTION.md`、不动仓库源码。用户已确认：笔记本为 x86_64；允许配置自动登录与禁用锁屏/睡眠（专用于验证）。**组网方式待定**，见 §3。

## 1. 背景与目标

现状 W 线在 Parallels 的 Windows 11 ARM64 来宾上跑：Cangjie x64 工具链与 Pharos x64 EXE 都走 Windows 的 x64 模拟，`cjpm` 构建、D3D 呈现、系统 IME、`SendInput` 时序都受模拟层影响。W 线的判据（present 耗时、IME 外部改版、连续输入不丢笔）本就需要原生环境才可信。

**目标：** 让 Mac 上的 DSH 无人值守地在物理 x64 笔记本上闭环完成

```
同步源码 → 原生构建 → 起 GUI 进程 → 真实键鼠注入 → 取真屏截图 / UIA 树 → 拉回证据
```

**非目标：** 不把笔记本变成第二个源码权威（主树仍在 Mac）；不替代 E/H 线；不默认引入视觉大模型点屏幕（只作兜底）。

## 2. 收益与边界（可证伪）

| 项 | 判断 |
|---|---|
| 原生 x64 `cjpm build` | 有收益，构建耗时和 AV/模拟抖动应显著下降（P3 实测记录） |
| D3D11/DXGI 呈现与 present 时序 | 有收益，物理 GPU，这是 W 线核心判据的来源 |
| 系统 IME / `SendInput` 真实链路 | 有收益，模拟器下的输入时序不可作数 |
| 历史 W 证据复用 | **不能**：Windows 版本、驱动、GPU 全不同，必须重跑基线 |
| Mac Metal / OHOS 真机 / Linux 线 | 无影响（Linux 已封存） |

## 3. 网络方案：换位置后还能不能用

| 场景 | 只用同一 Wi-Fi（局域网 IP/mDNS） | Tailscale | FRP/公网中转 |
|---|---|---|---|
| 现在：同一 Wi-Fi | ✅ | ✅ | ✅ |
| 换到别处，但能上网（家里/公司/酒店） | ❌ 名字和网段都变 | ✅ 自动重连，MagicDNS 名字不变 | ✅ 需公网服务器常开 |
| 完全无网 / 关机 / 拔电 | ❌ | ❌ | ❌ |

**结论：这正是选 Tailscale 的理由。** 它解决的不是"现在能不能连"，而是"换位置后名字不变、不用记 IP、不用配端口转发"。笔记本和 Mac 各自向 tailnet 拨出，NAT 后面也能直连；打洞失败自动回落 DERP（443），一般公司网络也能出。

补充边界：

- 换位置**必须保持通电且不睡眠**（`powercfg` 常开 + 合盖不睡眠）；否则机器不可达。
- 若换位置是**拔电带走再插上**，需要 BIOS「来电自启」+ 自动登录，才能免人工恢复；这两项随 P5 一起验。
- 若目标网络拦截 443/UDP 且禁代理，Tailscale 会退化；降级顺序：Cloudflare Tunnel → 自建 frp（需一台公网小机器）。
- 同一 Wi-Fi 下也可临时用局域网直连做对照，但**日常入口统一走 Tailscale 名字**，避免两套地址。

## 4. 架构

```
[Mac · DSH agent]
   │ Tailscale（WireGuard，NAT 穿透，MagicDNS: winbox.tailxxxx.ts.net）
   ▼
[Windows x64 笔记本 · 专用账户 cjgui · 自动登录 · 不锁屏]
   ├─ 控制面  OpenSSH Server :22（密钥，默认 shell = pwsh 7）
   │    · 文件 rsync / 进程 / cjpm build / wsl.exe
   ├─ 交互面  cjgui-agent（Python，计划任务「登录时运行·仅用户登录时」→ session 1）
   │    · HTTP JSON-RPC，绑 127.0.0.1 + tailnet IP，token
   │    · spawn(会话内起 GUI) / key / mouse / shot(DXGI) / uia / window / clipboard / ime / waitFor / batch
   └─ WSL2 Ubuntu（可选）· 走 wsl.exe 调用，默认不对外暴露
```

**为什么必须两平面：** Windows 的 SSH 会话与 console 桌面隔离——从 SSH 起的 GUI 窗口落不到你看得见的桌面，`SendInput` 和 UIA 也打不到可见窗口。控制面可以随便走 SSH；一切与"看得见的桌面"有关的动作必须由 session 1 里的常驻进程执行。

**session 1 拉起方式（不依赖第三方工具）：**

```powershell
schtasks /create /tn CjguiAgent /tr "C:\cjgui-win\agent\run.cmd" /sc onlogon /rl highest /ru cjgui /it
schtasks /run  /tn CjguiAgent       # 从 SSH 会话调用也会落到交互会话
```

## 5. 接口契约

Mac 侧只暴露一个 `winbox` 命令，输出 JSON 到 stdout，证据写盘：

| 子命令 | 做什么 | 证据 |
|---|---|---|
| `winbox sync` | rsync 源码 → `C:\cjgui-win\src`（排除 target/zip/artifacts） | 文件清单 + 计数 |
| `winbox build [dir]` | SSH 跑 `cjpm build`，回传末 N 行 + 退出码 | `build.log` |
| `winbox run <exe> [args]` | 交互面 `spawn`，返回 pid/hwnd | `run.json` |
| `winbox key / mouse / text` | 真实注入；每个事件带 vk/scan/flags/时间戳 | `input.jsonl` |
| `winbox shot [--dxgi]` | 真屏截图（DXGI Desktop Duplication） | `NNNN.png` + DPI/窗口矩形 |
| `winbox uia tree\|find\|invoke` | UIA 树 / 查找 / 调用 | `uia-NNNN.json` |
| `winbox window list\|focus\|resize\|close` | 窗口管理 | `windows.json` |
| `winbox wsl <cmd>` | WSL 内执行 | `wsl.log` |
| `winbox waitFor <cond>` | 等窗口出现 / 像素变化 / UIA 文本 | 命中时刻 |
| `winbox pull` | 拉日志/截图/转储到 `artifacts/windows-live-<date>/<run-id>/` | — |
| `winbox stop` / `lock` | 急停：杀本代理起的进程 / 锁屏 | — |

证据统一格式：每次运行一个目录，含 `events.jsonl`（`ts_mac`、`ts_win`、动作、参数、结果）、截图、UIA 快照；时钟互校记录在两处（Mac/Windows NTP 偏移），否则 present 类判据没法辩护。

## 6. 分阶段与验收判据

| 阶段 | 主要动作 | 完成判据（可执行/可观察） | 预计 |
|---|---|---|---|
| P0 盘点 | 架构、Windows 版本、管理员、BitLocker、账户 | `wmic cpu get architecture` 返回 x64；版本/补丁号记录；确认可建本地管理员账户 | 15 min |
| P1 网络与 shell | Tailscale、OpenSSH、密钥、默认 pwsh | `ssh winbox 'hostname; whoami'` 返回预期；`tailscale status` 两端在线；断开 Wi-Fi 重连后仍可 | 30 min |
| P2 交互代理 | 自动登录、禁锁屏、电源常开、代理+计划任务 | 从 Mac `winbox run notepad` → 物理屏出现窗口；`winbox shot` 非黑图且前台 hwnd 匹配；`winbox key` 输入后 UIA 读到文本 | 1–2 h |
| P3 构建环境 | SDK/工具链、同步源码、首次构建 | SDK 与 Mac 侧版本一致；`cjpm build` 退出 0；构建耗时记录；同源 SHA | 1–2 h |
| P4 验证回路 | `winbox` CLI、迁移 W 脚本入口 | `jobs3/01_build_and_run.ps1`、`jobsC/01_final.ps1` 在新节点跑通；Pharos 打开-编辑-预览-保存-重开链一次通过（原始日志+截图留存） | 2–4 h |
| P5 常驻化 | 自愈、审计、急停、回滚、来电自启 | 重启后 ≤3 min 无人干预恢复；杀代理后 ≤30 s 自愈；`winbox stop/lock` 生效；审计日志连续 | 2 h |
| P6 可选 | WSL2 镜像网络、helper 包成 MCP | `wsl.exe -e uname -a`；MCP 工具在 DSH 可见 | 1 h |

每阶段产物落 `artifacts/windows-live-<yyyymmdd>/`，容量按 [产物容量与收尾规则](../../AGENTS.md#artifact-space-budget)：新增 ≤10 GiB，sync 排除构建产物，证据压缩，收尾回收 work 目录。

## 7. 已知坑与对策

| # | 坑 | 对策 |
|---|---|---|
| 1 | SSH 会话 ≠ 交互桌面，GUI 不可见 | 一切 GUI 走 session 1 代理；SSH 不直接 `Start-Process` 起被测应用 |
| 2 | 锁屏/睡眠/合盖 | 自动登录 + `NoLockScreen` + `powercfg` 常开 + 合盖不睡眠 + 关「更新后自动重启」 |
| 3 | `CopyFromScreen`/BitBlt 抓 D3D 内容是黑图 | 一律 DXGI Desktop Duplication（`dxcam`）；截图失败即判证据无效 |
| 4 | UIA 逻辑坐标 vs SendInput 物理坐标 | 固定 100% 缩放，或统一换算；DPI 写进证据 |
| 5 | IME 测不到真链路 | 预装中/日输入法；`winbox ime set` 切；禁止用 SendInput 直塞 Unicode 冒充 IME |
| 6 | PowerShell 5.1 + 中文路径乱码 | 统一 pwsh 7、`-NoProfile`、UTF-8；共享目录 `.ps1` 带 BOM（历史已踩） |
| 7 | sshd 的 `authorized_keys` ACL 不对被静默忽略 | 用 `icacls` 收紧到当前用户 + SYSTEM |
| 8 | 模拟器时代的计时不能迁移 | 新节点重建基线，旧 W 数字不冒充 |

## 8. 安全与权限边界

- 专用本地管理员账户 `cjgui` + 专用目录 `C:\cjgui-win`；不读 `Desktop/Documents/Downloads` 等个人目录。
- 代理只绑 `127.0.0.1` 与 tailnet 地址，token 鉴权；防火墙规则限定 Tailscale 接口。
- Tailscale ACL 只放行 Mac → 笔记本的目标端口；不开放公网端口，不做端口转发。
- 全量审计：每条命令带时间、调用方、结果，保留 30 天。
- 不做：不改系统大版本、不装与验证无关的软件、不清理用户文件、不 stage/commit/push。
- 急停：`winbox stop`（只杀本代理拉起的进程）、`winbox lock`；卸载脚本 `uninstall.ps1` 还原计划任务/电源/登录设置并关闭 OpenSSH。

## 9. 与仓库的接法

- 新目录 `tools/winbox/`：`mac/winbox`（CLI）、`win/agent/`（代理源码）、`win/install.ps1`、`win/uninstall.ps1`、`README.md`。
- 现有 `artifacts/windows-w1/*.ps1`（110 个）**只换入口行**：`prlctl exec "Windows 11" ...` → `ssh winbox ...` / `winbox exec`；脚本本体重写另行授权，先跑两个代表脚本验证复用度。
- 证据目录 `artifacts/windows-live-<yyyymmdd>/<run-id>/`；与 `artifacts/windows-pharos-20261005/` 分开，不混身份。
- 不写 Git、不 commit；源码权威仍在 Mac 主树，笔记本是消费副本。

## 10. 决策记录与待办

已确认：笔记本 x86_64；允许自动登录 + 禁锁屏/睡眠（专用验证机）。

待确认：

1. 组网：建议 Tailscale（§3）；若只在同一 Wi-Fi 用，也可先局域网直连，但换位置需重配。
2. 是否开工 P0–P2（先证明"能远程起窗口、打字、截真图"，再谈构建环境）。
3. 笔记本 Windows 版本（Home/Pro）与是否 BitLocker 预启动 PIN——两者都影响免人工自动登录。

撤销/回退：删除计划任务、关闭 OpenSSH 功能、卸载 Tailscale、恢复电源与登录设置；仓库侧删除 `tools/winbox/` 与本次证据目录即可，无源码污染。

## 11. 实施记录（2026-11-11，已落地并通过重启验证）

实际实现与本文提案有两处偏离，均为验证后的选择：

- **交互面没有用 Python**，改成纯 PowerShell 7 + P/Invoke：目标机没有任何 pip 依赖需求，GitHub 不稳定时也不必先拉 pywin32/pillow。
- **传输不用 HTTP**，改成 `TcpListener` + 行分隔 JSON：绕开 HTTP.sys 的 URL ACL，且 SSH 隧道可直接转发。

### 机器事实

| 项 | 值 |
|---|---|
| 主机 | `aiulms`，Win11 企业版 26200，i5-1130G7，16 GB，3000×2000 |
| Tailscale | `100.103.78.82`（Mac `100.80.17.17`） |
| 磁盘 | C: 剩 20.7 GB；D: 剩 643 GB → 工作区放 `D:\work` |
| 账户 | 本地管理员 `izeiw`，密码已验证，自动登录已配置 |

### 部署物

| 位置 | 内容 |
|---|---|
| `C:\Users\izeiw\Documents\agent-hub\bin\agentd.ps1` | 常驻桥，session 1，TCP 127.0.0.1:9400，行分隔 JSON |
| `...\bin\agentctl.ps1` | 本机 CLI |
| `...\{logs,shots,state}` | 日志 / 截图 / 状态 |
| 计划任务 `AgentHub` | AtLogOn + Interactive + Highest + 失败重启 |
| `~/.local/bin/winbox`（Mac） | 远端 CLI，ControlMaster 隧道（`/tmp/winbox-ctl.sock`） |
| `~/.ssh/config` | `winbox` → tailnet IP；`winbox-lan` → 局域网 IP 备份 |

支持 op：`ping/info/spawn/kill/win/key/text/mouse/shot/uia/clip/ime/file/exec/waitfor`。

### 网络与代理

- Tailscale 直连打洞成功；SSH 与 `winbox` 均走 tailnet。
- Clash Verge Rev 2.5.2，`127.0.0.1:7897`，系统代理 + 机器级 `HTTP(S)_PROXY`，`NO_PROXY` 放行 `100.64.0.0/10`、`.ts.net`、内网段。
- **TUN 关闭**：避免与 Tailscale 抢路由/虚拟网卡。
- 自动更新关闭：静默更新会在运行中升级并卡住进程，实测打断过一次。

### 重启验证（2026-11-11 11:57）

冷重启后 **155 秒**恢复 SSH，全绿：

| 项 | 结果 |
|---|---|
| 自动登录 | explorer 在 session 1，用户 `izeiw` |
| 桌面桥 | `agentd` 监听 9400，`session=1` |
| 代理 | 7897 监听，WinINET 指向 7897 |
| Tailscale | `100.103.78.82` 在线 |
| 端到端 | `spawn cmd` → 注入 `echo reboot-ok> D:\work\reboot.txt` → 文件内容正确 → 窗口截图 2622×1401 |

### 实测踩到的坑（已写进实现）

1. SSH 会话是 **session 0**，`Start-Process` 起的 GUI 立刻死；一切 GUI 必须经 session 1 的计划任务。
2. **IME 会吃掉 ASCII**：`SendKeys "line2"` 落成「里呢」；`text` op 必须走 `KEYEVENTF_UNICODE` 直接注入。
3. **DPI 虚拟化**：未声明 DPI 感知时截图是 1333×889，声明后是 3000×2000；坐标会差 2.25 倍。
4. 管理员账户的 sshd 只读 `C:\ProgramData\ssh\administrators_authorized_keys`，且 ACL 必须是 Administrators+SYSTEM，否则静默忽略。
5. `Add-WindowsCapability` 在 Enterprise 上返回 `0x800f0950`（无 FoD 源），改用 Win32-OpenSSH 便携包。
6. `$PID` 是 PowerShell 只读自动变量，不能当函数参数名。

### 未做

- Cangjie 工具链尚未安装（按需）。
- WSL 只有 `podman-machine-default`，无 Ubuntu。
- `shot` 仍用 GDI/PrintWindow，D3D 独占内容可能黑图，后续换 DXGI Desktop Duplication。
