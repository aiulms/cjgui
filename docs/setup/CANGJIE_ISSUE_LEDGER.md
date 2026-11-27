# 仓颉问题判定、上游倒推与贡献账本

最后更新：2026-11-18

性质：toolchain issue ledger / upstream feedback loop / contribution evidence / recheck list
状态：生效中  
范围：记录仓颉语言、SDK、编译器、标准库、FFI、包管理与本机工具链相关问题。

## 1. 这个文档解决什么问题

仓颉是一门较新的语言。

后续开发中，我们一定会遇到三类问题：

- 我们自己没有按文档使用。
- 本机环境或构建链配置有问题。
- 仓颉编译器、SDK、标准库、FFI 或工具链本身存在 bug / 兼容问题。

本文件用于把这些问题分开记录。

原则：

> 先记录证据，再判断归因；没有最小复现前，不轻易把问题定性为仓颉 bug。

CJGUI 也是仓颉语言、工具链和 FFI 能力的长期压力测试场。
如果 GUI runtime 开发过程中发现仓颉上游缺口，本项目不只是在本地绕开问题，还要尽量把可复现证据倒推给上游，形成 issue、文档修正、最小复现或能力建议。

## 2. 使用规则

遇到疑似仓颉问题时，先不要直接在实现代码里绕。

应该先记录：

- 现象是什么。
- 影响哪个版本。
- 命令怎么复现。
- 最小复现代码是什么。
- 官方文档是否支持我们的用法。
- 是否有 workaround。
- 当前判断是我们误用、环境问题，还是疑似上游 bug。

如果只是工程临时问题，不需要长期追踪，可以写在 execution card 或 closure review 里。

如果问题满足以下任一条件，应该进入本账本：

- 影响 SDK 安装、编译、链接、运行。
- 影响 C FFI / C ABI / cjpm。
- 影响标准库或语言语义理解。
- 有稳定最小复现。
- 暂时只能靠 workaround 推进。
- 未来适合提交给仓颉社区或官方 issue。

每轮 closure / bundled closure 必须做一次轻量判断：

- 本轮是否遇到新的仓颉语法、编译器、SDK、FFI、cjpm、标准库或工具链问题。
- 如果遇到，是否已经在本账本新增或更新条目。
- 如果暂不入账，closure 需要说明原因，例如“确认是本项目误用”“只是一次性环境问题”“无稳定复现”。

这条规则的目标不是阻塞 runtime 主线，而是防止我们把上游问题埋在 workaround 里，过几周换会话后又重新踩一遍。

## 3. 上游倒推 / 贡献闭环

遇到疑似仓颉上游问题时，按下面闭环处理。

### 3.1 Detect：发现信号

以下信号应触发上游问题判断：

- `cjc` / `cjpm` / SDK / 标准库行为与官方文档或合理语义不一致。
- C FFI、C ABI、linker、platform SDK、debug / profile / coverage 工具出现稳定异常。
- 为了继续推进 CJGUI，不得不引入仓颉 toolchain workaround。
- 同一类仓颉限制反复影响 runtime、platform bridge、build 或 smoke。
- 仓颉文档缺少关键说明，导致实现 AI 或人类反复误判。

### 3.2 Minimize：最小化证据

在提交上游前，优先准备：

- 最小复现代码，优先放在 `/tmp/<topic>-repro-YYYYMMDD`，或可长期保留的 `labs/*_smoke`。
- 精确版本：`cjc --version`、`cjpm --version`、SDK 版本、平台和架构。
- 完整命令：包含 `envsetup.sh`、`SDKROOT`、`cjpm build`、`cjc` 参数。
- 实际错误输出和预期行为。
- 如果有 workaround，记录 workaround 命令和移除条件。

### 3.3 Classify：先归因，再上游

先把问题分成：

- 本项目误用。
- 本机环境问题。
- 官方文档缺口。
- 疑似编译器 / SDK / 标准库 / FFI / cjpm bug。
- 语言能力缺口或工具链能力缺口。

只有在有最小复现或稳定证据后，才升级到 `UPSTREAM_SUSPECTED` / `UPSTREAM_REPORTED`。

### 3.4 Workaround：继续推进但留下移除条件

如果本项目可以安全 workaround，允许继续推进 runtime 主线。

但 workaround 必须记录：

- 影响范围。
- 当前为什么可接受。
- 未来什么版本、issue 状态或验证命令通过后可以移除。
- 这是否影响 public API / C ABI / platform bridge 设计。

### 3.5 Report / Contribute：倒推上游

可贡献形式不只限于 bug issue：

- 上游 issue：稳定 bug、兼容性问题、工具链异常。
- 文档 PR / 文档建议：语义、FFI、工具链参数、平台限制说明不清。
- 最小复现仓库或 smoke：帮助上游快速定位。
- 能力建议：语言、调试、profiling、FFI、包管理、跨平台编译能力缺口。
- 设计反馈：来自 GUI runtime 场景的具体约束和用例。

提交上游时，优先带上：

- 最小复现。
- 预期 / 实际行为。
- CJGUI 中的实际影响。
- 当前 workaround。
- 是否阻塞当前路线。

### 3.6 Recheck：随上游演进复查

每次升级仓颉 SDK / toolchain / 文档后，应复查仍处于 `UPSTREAM_SUSPECTED` / `UPSTREAM_REPORTED` 且有 workaround 的条目。

复查不是只看“是否能跑”，还要判断：

- workaround 是否可以删除。
- 项目文档是否要更新。
- 本地 smoke 是否要简化。
- 曾经的运行时设计保守假设是否可以收窄。

## 4. 判定等级

### 4.1 `UNCLASSIFIED`

默认状态。

含义：

- 现象已经出现。
- 还不能判断是我们误用、环境问题还是上游 bug。

要求：

- 必须补最小复现。
- 必须补当前仓颉版本。
- 必须补当前命令和错误输出。

### 4.2 `MISUSE_CONFIRMED`

确认是我们没有按文档使用。

处理：

- 在相关 setup / build 文档补正确用法。
- 不提交上游。
- 保留记录，防止未来重复踩坑。

### 4.3 `ENVIRONMENT_ISSUE`

确认是本机、SDK 路径、shell、Homebrew、Xcode、macOS SDK 等环境问题。

处理：

- 更新 [LOCAL_TOOLCHAIN_SETUP.md](/Users/jiangxuanyang/Desktop/cangjie/docs/setup/LOCAL_TOOLCHAIN_SETUP.md) 或 [BUILD_FROM_ZERO.md](/Users/jiangxuanyang/Desktop/cangjie/docs/setup/BUILD_FROM_ZERO.md)。
- 不直接归因给仓颉。

### 4.4 `UPSTREAM_SUSPECTED`

疑似仓颉上游问题，但证据还不足。

进入这个状态必须有：

- 最小复现。
- 当前版本。
- 预期行为。
- 实际行为。
- 官方文档依据或合理语言语义依据。

### 4.5 `UPSTREAM_REPORTED`

已经提交给仓颉社区 / 官方 / 仓库。

要求：

- 记录 issue 链接。
- 记录提交日期。
- 记录 workaround。
- 记录下一次复查日期。

### 4.6 `RESOLVED`

问题已解决。

要求：

- 记录解决版本。
- 记录验证命令。
- 记录是否移除 workaround。

## 5. 每条问题的记录模板

```md
### CJ-YYYYMMDD-NNN：一句话标题

- 状态：`UNCLASSIFIED | MISUSE_CONFIRMED | ENVIRONMENT_ISSUE | UPSTREAM_SUSPECTED | UPSTREAM_REPORTED | RESOLVED`
- 优先级：`P0 | P1 | P2 | P3`
- 影响范围：编译 / 链接 / 运行 / FFI / 标准库 / cjpm / 文档 / 其他
- 首次发现日期：YYYY-MM-DD
- 影响版本：Cangjie Compiler x.y.z，SDK / stdx / runtime 版本
- 平台：macOS / Linux / Windows，架构
- 现象：
- 预期：
- 实际：
- 最小复现路径：
- 复现命令：
- 关键错误输出：
- 当前判断：
- workaround：
- workaround 移除条件：
- 是否适合提交上游：是 / 否 / 待定
- 上游目标仓库：`Cangjie/cangjie_compiler | Cangjie/CangjieCommunity | docs | other | 待定`
- 上游贡献类型：bug / docs / repro / proposal / tooling / FFI / 待定
- CJGUI 临时决策：继续 workaround / fail closed / 阻塞当前线 / 待定
- 上游提交材料路径：
- 上游链接：
- 下次复查日期：
- 复查命令：
- 结论更新记录：
```

## 6. 复查节奏

默认复查节奏：

- 每次升级仓颉 SDK 后，复查所有 `UPSTREAM_SUSPECTED` / `UPSTREAM_REPORTED`。
- 每次修改 [BUILD_FROM_ZERO.md](/Users/jiangxuanyang/Desktop/cangjie/docs/setup/BUILD_FROM_ZERO.md) 后，复查构建链相关问题。
- 每月至少看一次仍有 workaround 的问题。
- 如果官方 release notes 提到相关模块，立即复查。

复查时不要只看“现在能不能跑”。

还要确认：

- workaround 是否仍然必要。
- 官方行为是否已经变化。
- 我们的文档是否需要更新。
- 旧判断是否需要改成误用、环境问题或已解决。

## 7. 当前问题账本

### CJ-20260425-001：默认 `MacOSX26.4.sdk` 导致仓颉 1.1.0 macOS arm64 最小程序链接失败

- 状态：`LOCAL_1_1_3_VERIFIED_UPSTREAM_ISSUE_OPEN`
- 最新核对（2026-09-13）：上游 #859 中仓颉 Committer liujiajie 称 1.1.3 已修复，并指向[官方 1.1.3 下载](https://cangjie-lang.cn/download/1.1.3)；页面仍为“已开启”，未显示关联 PR。已下载官方 mac-aarch64 包并核对 SHA-256 `7eff8d3b9119535cf3d05cb81526c5df391137dce908d744449f4edb99da3199`，安装到独立的 `/Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3`，未替换旧 1.1.0 路径。清除 `SDKROOT`/`CJ_GUI_SDKROOT` 后，`cjc --version` 为 1.1.3，`xcrun` 默认 SDK 为 `MacOSX.sdk`（26.5）。本机已通过默认 SDK hello、C FFI（结果 42）、实际 AppKit/Metal bridge、CJGUI core build，以及新编译签名的 Adaptive normal bundle 的启动、公开 GET/SET/readback、过期 CAS 拒绝和正常关闭/descriptor 清理。上游状态仍未闭合，不能据本机验证替上游关闭 issue。
- 优先级：`P1`
- 影响范围：链接 / SDK 兼容 / 本机工具链
- 首次发现日期：2026-04-25
- 影响版本：Cangjie Compiler 1.1.0，macOS arm64 SDK 包；1.1.3 已在本机默认 SDK 验证通过
- 平台：macOS 26.4.1 / Darwin 25.4.0 / arm64 / Command Line Tools
- 现象：使用默认 macOS SDK 链接最小仓颉程序失败。
- 预期：最小 `hello.cj` 可以在默认 Command Line Tools SDK 配置下编译和链接。
- 实际：默认 `MacOSX26.4.sdk` 链接失败；显式指定 `MacOSX15.4.sdk` 后可编译和运行。
- 最小复现路径：`/tmp/cangjie-sdk-issue-repro-20260425/hello.cj` 或 [BUILD_FROM_ZERO.md](/Users/jiangxuanyang/Desktop/cangjie/docs/setup/BUILD_FROM_ZERO.md) 中的 hello 验证步骤。
- 复现命令：

```bash
source /Users/jiangxuanyang/cangjie-toolchains/cangjie/envsetup.sh
cd /tmp/cangjie-sdk-issue-repro-20260425
cjc hello.cj -o hello
```

- 关键错误输出：

```text
info: selected Darwin SDK path: /Library/Developer/CommandLineTools/SDKs/MacOSX26.4.sdk (SDK Version: 26.4)
ld64.lld: error: /Library/Developer/CommandLineTools/SDKs/MacOSX26.4.sdk/usr/lib/libSystem.tbd(/usr/lib/libSystem.B.dylib) is incompatible with arm64 (macOS)
ld64.lld: error: undefined symbol: ___stack_chk_fail
ld64.lld: error: undefined symbol: ___stack_chk_guard
ld64.lld: error: undefined symbol: __dyld_get_image_header
ld64.lld: error: too many errors emitted, stopping now (use --error-limit=0 to see all errors)
error: '/Users/jiangxuanyang/cangjie-toolchains/cangjie/third_party/llvm/bin/ld64.lld' ... command failed (use -V to see invocation)
```

- 环境证据：

```text
Cangjie Compiler: 1.1.0 (cjnative)
Target: aarch64-apple-darwin
SDKROOT after envsetup: /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
MacOSX.sdk -> MacOSX26.4.sdk
xcrun --sdk macosx --show-sdk-version: 26.4.1
bundled linker: /Users/jiangxuanyang/cangjie-toolchains/cangjie/third_party/llvm/bin/ld64.lld
bundled linker version: LLD 15.0.4
system linker: /Library/Developer/CommandLineTools/usr/bin/ld
system linker version: ld-1266.8, Apple TAPI 21.0.0
```

- `.tbd` 对比证据：

```text
MacOSX26.4.sdk/usr/lib/libSystem.tbd targets:
[ x86_64-macos, x86_64-maccatalyst, arm64e-macos, arm64e-maccatalyst ]

MacOSX15.4.sdk/usr/lib/libSystem.tbd targets:
[ x86_64-macos, x86_64-maccatalyst, arm64-macos, arm64-maccatalyst, arm64e-macos, arm64e-maccatalyst ]
```

- 对照实验：

```bash
cd /tmp/cangjie-sdk-issue-repro-20260425
xcrun clang -arch arm64 hello.c -o hello-clang-default
./hello-clang-default
```

结果：

```text
Hello, clang
```

说明：

- 系统 `clang` + 系统 `ld` 能在默认 `MacOSX26.4.sdk` 下编译 `arm64` C 程序。
- 仓颉 1.1.0 使用 bundled `ld64.lld 15.0.4`，在同一 SDK 下失败。
- `--target arm64e-apple-darwin` / `--target aarch64e-apple-darwin` 不可用，仓颉报架构不支持。
- `-B /Library/Developer/CommandLineTools/usr/bin` 没有让 `cjc` 改用系统 `ld`。
- 通过 `--link-options "-syslibroot ...MacOSX15.4.sdk"` 追加 syslibroot 不能覆盖 `cjc` 已选择的 `MacOSX26.4.sdk`，仍失败。

- 历史 workaround / 可显式回退：

```bash
export CJ_GUI_SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk
export SDKROOT="$CJ_GUI_SDKROOT"
cjc hello.cj -o hello
./hello
```

- 当前判断：这是 1.1.0 与当时默认 26.4 SDK 的历史兼容故障；不能从 1.1.0 推断 1.1.3 失败。本机 1.1.3 在当前 26.5 默认 SDK 已满足 hello、FFI、bridge 与 normal GUI 的分层验证，但 issue 的上游关闭、其他 macOS/SDK 组合和发布验收仍未知。
- workaround 移除条件：**本机项目默认**已满足：1.1.3 在默认 `SDKROOT` 下最小 `hello.cj` 可直接 `cjc hello.cj -o hello` 并运行，且 FFI/normal GUI 已通过。15.4 仍保留为显式覆盖回退，而非默认；上游 issue 是否关闭仍由维护者决定。
- 是否适合提交上游：是。
- 上游目标仓库：`Cangjie/cangjie_compiler`
- 上游贡献类型：bug / repro / tooling
- CJGUI 当前决策：项目入口使用 1.1.3，normal runner 默认采用 `xcrun --sdk macosx --show-sdk-path`；`CJ_GUI_SDKROOT` 或有效 `SDKROOT` 仍可显式选择 15.4。旧全局工具链不被覆盖。
- 上游提交材料路径：本条目内 “上游 issue 草稿”。
- 上游链接：[Cangjie/cangjie_compiler#859](https://gitcode.com/Cangjie/cangjie_compiler/issues/859)
- 下次复查日期：下次升级仓颉 SDK 或 Xcode Command Line Tools 后。
- 复查命令：

```bash
unset SDKROOT CJ_GUI_SDKROOT
source /Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3/envsetup.sh
cd /tmp/cangjie-sdk-issue-repro-20260425
cjc hello.cj -o hello
./hello
```

- 结论更新记录：
- 2026-09-13：确认维护者的1.1.3修复声明及官方mac-aarch64包入口；安排[工具链与技能配套升级](../plans/2026-09-13-cangjie-113-skills-upgrade.md)，未替换当前编译器或删除SDK workaround。
- 2026-09-13：按官方 SHA-256 安装并显式验证 1.1.3。默认 26.5 SDK 的 hello、C FFI、AppKit/Metal bridge、CJGUI core 和 Adaptive normal bundle 均通过；项目默认改为 1.1.3/默认 SDK，旧 1.1.0 与 15.4 显式回退保留，上游 issue 未关闭。
  - 2026-04-25：记录为疑似上游 / SDK 兼容问题，当前采用 `MacOSX15.4.sdk` workaround。
  - 2026-04-25：补充系统性排查。默认 SDK 失败、指定 `SDKROOT=MacOSX15.4.sdk` 成功；系统 clang + Apple ld 使用默认 SDK 成功；`MacOSX26.4.sdk` 的 `libSystem.tbd` 不再列出 `arm64-macos`，仓颉 bundled `ld64.lld 15.0.4` 无法接受该组合。
  - 2026-04-25：已提交到 GitCode，上游 issue 为 [#859](https://gitcode.com/Cangjie/cangjie_compiler/issues/859)。

#### 上游 issue 草稿

标题：

```text
macOS arm64: Cangjie 1.1.0 fails to link hello world with MacOSX26.4.sdk, bundled ld64.lld reports libSystem.tbd incompatible with arm64
```

正文：

````md
## Environment

- macOS: 26.4.1
- Darwin: 25.4.0 arm64
- Developer directory: `/Library/Developer/CommandLineTools`
- Default SDK: `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`
- Default SDK symlink: `MacOSX.sdk -> MacOSX26.4.sdk`
- Cangjie Compiler: `1.1.0 (cjnative)`
- Cangjie target: `aarch64-apple-darwin`
- Bundled linker: `third_party/llvm/bin/ld64.lld`
- Bundled linker version: `LLD 15.0.4`
- System linker: Apple `ld-1266.8`, Apple TAPI `21.0.0`

## Minimal reproduction

`hello.cj`:

```cangjie
main(): Int64 {
    println("Hello, Cangjie")
    return 0
}
```

Command:

```bash
source /path/to/cangjie/envsetup.sh
cjc hello.cj -o hello
```

## Actual result

`cjc -V hello.cj -o hello` shows:

```text
info: selected Darwin SDK path: /Library/Developer/CommandLineTools/SDKs/MacOSX26.4.sdk (SDK Version: 26.4)
```

Then linking fails:

```text
ld64.lld: error: /Library/Developer/CommandLineTools/SDKs/MacOSX26.4.sdk/usr/lib/libSystem.tbd(/usr/lib/libSystem.B.dylib) is incompatible with arm64 (macOS)
ld64.lld: error: undefined symbol: ___stack_chk_fail
ld64.lld: error: undefined symbol: ___stack_chk_guard
ld64.lld: error: too many errors emitted, stopping now (use --error-limit=0 to see all errors)
```

## Expected result

A minimal hello world program should link successfully with the default Command Line Tools macOS SDK, or the compiler should document/reject unsupported SDK versions with a clearer diagnostic.

## Workaround

If I force Cangjie to use `MacOSX15.4.sdk`, the same program builds and runs:

```bash
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk
cjc hello.cj -o hello
./hello
```

Output:

```text
Hello, Cangjie
```

## Additional evidence

The default SDK's `libSystem.tbd` target list contains `arm64e-macos`, but not `arm64-macos`:

```text
MacOSX26.4.sdk/usr/lib/libSystem.tbd targets:
[ x86_64-macos, x86_64-maccatalyst, arm64e-macos, arm64e-maccatalyst ]
```

The older SDK contains both `arm64-macos` and `arm64e-macos`:

```text
MacOSX15.4.sdk/usr/lib/libSystem.tbd targets:
[ x86_64-macos, x86_64-maccatalyst, arm64-macos, arm64-maccatalyst, arm64e-macos, arm64e-maccatalyst ]
```

For comparison, system clang + Apple ld can link an arm64 C hello world with the default `MacOSX26.4.sdk`:

```bash
xcrun clang -arch arm64 hello.c -o hello-clang-default
./hello-clang-default
```

Output:

```text
Hello, clang
```

## Questions

1. Is macOS SDK 26.x currently unsupported by Cangjie 1.1.0 on macOS arm64?
2. Is setting `SDKROOT` to an older SDK such as `MacOSX15.4.sdk` the recommended workaround?
3. Is there a supported way to make `cjc` use the system Apple linker instead of bundled `ld64.lld`?
4. Would upgrading the bundled linker / TAPI support be the intended fix?
````

### CJ-20261008-001：1.1.3 macOS 大模块 O2 的 LLVM 优化成本

- 状态：`UNCLASSIFIED`；尚未证明编译器缺陷，也未对外提交。
- 优先级：`P2`；影响范围为 cold build，运行验收分别计量。
- 平台/版本：本机 macOS arm64，`/Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3`，Compiler 1.1.3。
- 影响：Mac E 正常包 cold build。此前普通 cjc 默认 O0；应用的 `override-compile-option = "-O2"` 会同时优化源码依赖。
- 复现入口：Pharos `tools/run_editor.sh --build-only`，隔离 `PHAROS_STAGE_DIR=/private/tmp/pharos-e-r3-final21`；本轮明确 `PHAROS_RUN_TIMEOUT=900`。命令/失败原件为 [/private/tmp/pharos-e-r3-final21-build3.log](/private/tmp/pharos-e-r3-final21-build3.log) 与产品 `artifacts/builds/run-20261008-044548-94975.log`。
- 实际观测：CJGUI 的 20,727,872B bitcode 在 `opt -passes=default<O2> --cangjie-pipeline`；一次样本中该子进程已运行11分16秒，CPU约98.8%，RSS 11,362,400KiB。它最终完成框架产物；该轮随后在应用新增日志的字符串语法处失败，修语法后的 build4 已复用框架缓存。编译等待不能归为开窗、输入或 renderer 延迟。
- 运行收益只在独立范围确认：同一冻结1GiB的公开 `fullFileHash`，O0=10.014s、O1=8.867s、O2=1.084s，长度/摘要相同；尚不能由此证明整体应用性能门。证据见 `artifacts/e-astra-mechanisms-20261005/caret-regression/hash-optimization.json`。
- 当前归因：已定位时间主要在 LLVM opt，尚未定位具体 pass/函数；不猜为语法、AX或GPU问题。普通输入机制及安全门不因此放宽。
- 新样本：应用入口 O2 的 build4 触及900秒编译上限，未启动验收窗口；O1入口仍呈同类高成本，画像后主动停止，未算通过。见 `artifacts/e-astra-mechanisms-20261005/caret-regression/compiler-cost.json`；选项顺序小工程证实顶层 override 后于主包选项，不能借包级设置只排除入口。
- 临时处理与移除条件：正常入口恢复原默认编译；O2限定到document_core、markdown_engine和macOS原生代码，不更改CJGUI共享清单、系统工具链或运行契约。正常包的cold build与运行收益均待实测；以后有单函数/单 pass 反例或工具链升级时复查，再判断入口优化或上游反馈。编译等待与运行验收分别记录，不以增量 build 时间冒充 cold build。

### CJ-20261028-001：OHOS 核心组合图 DFS 的 tuple 弹栈取值异常

- 状态：`SUSPECTED_CODEGEN / LOCAL_COMPATIBILITY_WORKAROUND`；未定位具体编译 pass，未对外提交。
- 原件：[指导核验的 H 完整函数对照](../../runtime/cjgui/platforms/ohos/evidence/harmonyos-common-integration-20261027/README.md#h-guidance-graph-copy-review-20261028)。当前 OHOS SDK 26.0.0.105；诊断 HAP b9fafa8e、旧核心 fba8d254，图函数0x66d960/4172B/SHA725c7614；同进程同definitions合法fieldGroup单叶子，无引用边，返回空名cycle。App仅改名的完整函数0x3ad6c/5568B/ce0c47cd返回空串；核心复用、App本轮编译，不是同一次cjc调用控制实验。
- 共同前像：root整文件795baf35与H冻结eebe2582的 `cjguiCompositionReferenceGraphIssue` 文本逐字一致；函数使用 `frame = stack.remove(at: last)` 后读tuple的name/phase。已核该旧目标取值路径先清tuple槽再读字段；证据限于此产物，不归因所有ArrayList或平台。
- 本地兼容处理：同一DFS先从末槽明确读取String name与Int64 phase，再删槽且不消费remove返回的tuple；未知引用、真环、finished/visiting集合及整批拒绝保旧契约保持。[独立函数前后文本、局部补丁与输入身份](../../runtime/cjgui/artifacts/ds51-normal-workspace-delivery-20261024/section-18-20261028/shared-graph/)保留。Mac原先可通过，不制造Mac RED；H真实失败按原身份复用，Mac定向检查不冒充OHOS修复。
- 复现/验证入口：`verify_cjpm_mac_testing_link.py --runtime <DS私有9e输入> --source-lock <shared-graph/source-lock.json> --output <shared-graph/mac-check> --filter '*compositionGraphFrame*'`，同时复用既有嵌套图合法/拒绝检查。H只重放函数hunk，随后须证明目标core真实重编、故障机器码取值路径改变及原单叶子/正常组合消费；本项未由DS运行OHOS。
- 移除条件：新工具链/目标核心在不依赖该绕行的原最小图函数上恢复name/phase取值，并经同目标机器码与标准入口反例确认；未取得此前保留等价绕行。第一新目标若失败保原件交指导，不扩大优化级矩阵、跳过环或永久App副本。

### CJ-20261110-001：OHOS CLI 缺少 Cangjie 启用环境，旧 daemon 保留未启用状态

- 状态：`RESOLVED_LOCAL_ENVIRONMENT`（schema/sync 及新工程冷建）；本次 schema 拒绝没有编译器或插件安装损坏的证据，未对外提交。
- 版本：本机 Cangjie SDK `26.0.0.105`、`@ohos/cangjie-build-support` `7.0.821`、CJGUI SDK `20261110l-final`。完整构建终态与候选身份见[恢复记录](../../work/harmonyos-port-20261109/REPORT.md#schema-recovery-20261110)。
- 现象：新工程真实 sync 报 `buildOption.cangjieOptions` 非法；热缓存曾掩盖该失败。重开 IDE 后裸 CLI 仍复现，不足以归因为需要重装 DevEco/Cangjie。
- 责任边界：实际插件的 `isPluginEnabled()` 要求有效 `DEVECO_CANGJIE_PATH`（目录带 `oh-uni-package.json`/`uni-package.json`），或 `DEVECO_CANGJIE_PLUGIN_ENABLED=true`；否则 `handleSchema()` 主动走禁用分支。旧项目 daemon 的实际启动环境无二者，后续给 CLI 补路径仍失败。
- 可区分结果：同一工程不改配置，裸 CLI 与仅补路径但复用旧 daemon 均失败；携正确 SDK 路径的 `--sync --no-daemon` 成功；只停该工程旧 daemon 后，携同一路径启动正常 daemon，真实 sync 成功。原件：[命令/退出码](../../work/harmonyos-port-20261109/evidence/schema-recovery-20261110/fresh-daemon-sync.json)、[环境观测](../../work/harmonyos-port-20261109/evidence/schema-recovery-20261110/daemon-environment-observations.json)。
- 处理：使用同版 SDK 的 `tools/build-and-run.sh`，它已加载正确 `env.sh`。必须直跑 CLI 时先加载同版环境；错误环境已启动的项目 daemon 只做一次项目级停止并在正确环境重启。不修改系统配置、插件或 schema，不清全局缓存，不绕过校验。此为正确调用方式，不是新增框架 workaround。
- 反馈：`a278ae72a34940deb976a6e8a23be0ac`，根目录 `work/harmonyos-port-20261109/evidence/feedback/`。后续 SDK/插件升级改变启用契约时再按实际版本复查；该结果不覆盖既有 llc 崩溃或物理设备验收。

### CJ-20261111-001：Windows 1.1.3 运行库模块枚举在最小程序启动时 AV

- 状态：`UPSTREAM_FIX_LOCAL_1_1_5_VERIFIED`（工具链启动与四入口 hello/cjpm）；CJGUI 正常消费的完整结果见[本轮报告](../../work/windows-physical-20261111/REPORT.md)，不从 hello 推断 GUI 已完成。
- 平台：物理 x64 Windows 11 Pro 26300；官方 Windows 1.1.3 ZIP SHA-256 `8bb65499c1b30271eaca422568bc9537677bd25debd8f5208e780a22c917da72`。最小程序可编译，但 exe 与 `cjpm --version` 都在 main 前以 `0xc0000005` 退出；干净 PATH、SSH 与交互会话均复现。
- 证据：GDB 捕获 `msvcrt!wcslen` 的 RCX=`0x620026`，调用方 `MapleRuntime::WinModuleManager::ReadWinModuleAtInit`；[原始堆栈](../../work/windows-physical-20261111/evidence/runtime-wcslen-trace.txt)、[官方源码核对](../../work/windows-physical-20261111/evidence/runtime-upstream/RESULT.md)。1.1.3 源使用 PEB 首模块作为终止值，可能把链表哨兵当模块；与[上游 #2](https://github.com/cangjielanguage/cangjie_runtime/issues/2) 的错误地址和路径一致。本机未单独证明 Windows 结构布局变化，源码标签与发行二进制的精确构建对应亦未确认。
- 上游：1.1 分支 [dc0c8b5e](https://github.com/cangjielanguage/cangjie_runtime/commit/dc0c8b5e9611853d582b2488f299b1d9dd119d6e) 改为有失败/容量检查的 `EnumProcessModules`；1.1.5 标签含该修复。本轮未发外部 issue、未二进制打补丁或混装运行库。
- 处理：用户明确授权仅 Windows 并置并切换官方 1.1.5，ZIP SHA-256 `28b72a653ebe206ee03d3fe1d521cdd8dc319d2e5912d6f5bc76f61c1b4f8739`。Mac 1.1.3 基线、Windows 原 1.1.3 安装与失败原件保留；[四入口证据与带冲突检查的回退方法](../../work/windows-physical-20261111/evidence/global-sdk/RESULT.md)。此选择是完整官方版本切换，不是 CJGUI 公共语义 workaround。

<a id="cj-20261118-001"></a>
### CJ-20261118-001 macOS 新文件发布存在并发覆盖窗口

- 状态为 `UPSTREAM_SUSPECTED / LOCAL_COMPATIBILITY_WORKAROUND`。实测范围为本机 macOS arm64、Cangjie 1.1.3 cjnative。
- 同一个拦截器在实际发布调用前创建目标。旧 `std.fs.rename(overwrite:false)` 仍调用普通 rename，正文文件和界面文档各自覆盖了竞争字节并报告保存成功。界面文档同时切换关联并清除 dirty。原失败二进制、实际目标内容和调用证据随阶段保留。[正文反例](../../work/prototype-public-observation-20261114/r66-first-document-save/tests/race-red.log) · [界面文档反例](../../work/prototype-public-observation-20261114/r67-generated-action-shortcuts/safety/red/run-result.json)
- 两个消费者共用 `cjguiPublishNewFile(Path, Path)`。macOS 的新目标在同一文件系统用 `renamex_np(RENAME_EXCL)` 发布。相同测试保住竞争者的 16 字节，界面文档保留原路径、摘要和 dirty。已有目标的协作基线比较继续使用原替换边界。非 macOS 发布仍沿现有 stdlib 调用，其原子性待各平台验证。[通过原件](../../work/prototype-public-observation-20261114/r67-generated-action-shortcuts/safety/green/run-result.json)
- 移除时须在升级后的本机工具链用原竞争时序直接验证标准库调用。正文和界面文档均需拒绝冲突、保住竞争字节及原绑定，无竞争的新目标保存仍需通过。关联反馈为正文 `6376d27617bd42fdab29e376294efed3` 和界面文档 `c7a154888b6949cba06ed477a1beed2c`。

## 8. 不进入本账本的问题

以下问题不默认进入本账本：

- GUI 自动截图权限问题，除非证明与仓颉 runtime 有关。
- AppKit / Metal 使用错误，除非最小复现证明仓颉 FFI 行为异常。
- 我们自己的 Objective-C shim 崩溃。
- 我们自己的构建脚本写错。
- 参考仓库自身的问题。

这些问题应该优先进入对应的 preflight、execution card、closure review 或 [GUI_RISK_LEDGER.md](/Users/jiangxuanyang/Desktop/cangjie/docs/core/GUI_RISK_LEDGER.md)。
