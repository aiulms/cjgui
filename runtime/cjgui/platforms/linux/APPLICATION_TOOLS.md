# Linux 普通应用构建与启动入口

更新：2026-11-14。范围：`scripts/run_linux_application.sh`（Linux 本机入口）、
`scripts/linux_application.py`（实现）、`scripts/build_sidecar.sh`（native 归档）、
`scripts/linux_guest.sh`（可选 SSH 运输）、`scripts/create_linux_application.sh`
（ui-only / mixed-form / edit-preview / document-workbench / rule-set / visual-card 建项）与 `scripts/resolve_source_closure.py`（显式诊断）。

本入口面向任意普通应用目录：显式接收应用、框架与工具链，每应用独立准备和编译，
运行本轮实际构建的二进制。它不保存作者机器地址、来宾目录或预编译样例；SSH 只是可选运输。

## 前置

- Linux 本机（`build` 会拒绝其他宿主；跨机请用 `linux_guest.sh` 运输后在 Linux 上执行）。
- Python 3.11+（`tomllib`）。
- 仓颉工具链：可 `source` 的 `envsetup.sh`，其中 `cjpm` 可用。
- `cc`、`ar`、`flock`、`pkg-config`，以及 `vulkan xcb x11 x11-xcb xkbcommon freetype2 harfbuzz fontconfig libpng libjpeg dbus-1` 开发包。
- 目录选择使用桌面会话的 D-Bus 和 XDG FileChooser（接口版本至少为 3）。同步选择期间当前应用暂缓 owner 分派，窗口关闭会终止选择并回到主循环处理。
  `chooseDirectoryResult()` 返回 `Selected(path)`、`Cancelled` 或 `Failed`，原有 `chooseDirectory()` 直接返回路径或空串。
- X11 应用可通过会话的 AT-SPI registry 被系统客户端发现。平台从已接受场景投影窗口、控件、状态和文本；焦点、按钮动作及编辑仍走普通 owner 的输入队列。系统目录选择期间可读取已接受状态，变更请求会被拒绝。
- `run` 需要调用会话里已有显示环境（如桌面会话的 `DISPLAY`，或 `Xvfb :99` 的 `DISPLAY=:99`）。

### X11 动效与单行编辑

普通 Linux 宿主用窗口所属回合推进共同动画驱动。X11 Unmap 后收敛该窗口，Map 后恢复，
其余窗口、宿主连接和业务 owner 随各自生命周期继续。减少动态优先读取显式进程环境
`CJGUI_LINUX_REDUCE_MOTION` / `GTK_ENABLE_ANIMATIONS`，再读取 XSETTINGS
`Gtk/EnableAnimations`。XSETTINGS 属性和管理者变化经既有 X11 事件唤醒；没有该事实时，
宿主每秒最多检查一次现有 GTK 配置。宿主按 X11 的实际映射状态收敛，覆盖、最小化及系统设置
具体行为取决于桌面发布的事实。

批量位移和透明度继续用共同动效驱动。`cancelNodeMotion` 可按节点身份一次恢复声明的
透明度和位移，当前为实验入口。帧回调内提交的终值随下一轮绘制提交。Linux 外阴影使用
有限轮廓插值，并遵守绘制和命中的同一祖先裁切。阴影覆盖范围独立于点击范围。

原型单行文本的 Home/End 定位完整正文开头和末尾。去往超宽位置时，输入框横向移动其文字视口，
光标、选区、命中和输入法定位共用塑形坐标。外部提交的 ASCII 换行符和制表符在单行框绘为
空格，公开读回与正常编辑仍使用完整原输入。

## 命令

```bash
scripts/run_linux_application.sh build \
  --app /abs/path/to/application \
  --framework /abs/path/to/runtime/cjgui \
  --toolchain /abs/path/to/cangjie/envsetup.sh \
  --output /abs/path/to/application-output

scripts/run_linux_application.sh run --output /abs/path/to/application-output -- --app-arg
scripts/run_linux_application.sh clean --output /abs/path/to/application-output
scripts/run_linux_application.sh diagnose --app … --framework … --toolchain … --output …
```

- `--app` / `--framework` / `--toolchain` / `--output` 均为 Linux 路径，必需且显式。
- `--framework-sources FILE` 可用于重放明确列出的 `src/` 相对 `.cj` 路径。普通构建按
  框架包生产目录派生。Linux 通过 `scripts/legacy_macos_renderer_sources.txt` 排除
  依赖 AppKit/Metal 旧 ABI 的一组已知文件。开发 SDK 导出用同一选择函数。
  实际原始输入、所选文件、原目录命中的旧文件及选择模式写入 build receipt。
- `--gcc-lib-dir`：编译器无法自报 libgcc 目录时显式给出。
- `--link-option`：追加到生成的链接参数；`--jobs`、`--timeout` 控制编译并发与每步超时。
- `run` 后的应用参数放在 `--` 之后；`run` 返回应用进程的真实退出码。
- `diagnose` 才执行闭包诊断：一次显式构建后把未声明符号与源码建议写入
  `closure-diagnostic.json`；不自动重试、不删除 target、不把建议直接纳入输入。
- `package --output … --destination … [--name …]`：重新核对 build receipt、全部输入哈希和
  二进制身份，生成相对资源、明确运行库依赖的 `.tar.gz` 预览包（`bin/main`、`lib/`、
  manifest、`run.sh` 与复现说明）。解压后不依赖原工作区、源码或构建缓存；系统库仍由
  目标机提供，不打包工具链或整个 SDK。

## 普通应用建项（ui-only / mixed-form / edit-preview / document-workbench / rule-set / visual-card）

```bash
scripts/create_linux_application.sh ui-only /abs/path/to/new-application \
  --framework /abs/path/to/runtime/cjgui
scripts/create_linux_application.sh mixed-form /abs/path/to/new-application \
  --framework /abs/path/to/runtime/cjgui
scripts/create_linux_application.sh edit-preview /abs/path/to/new-application \
  --framework /abs/path/to/runtime/cjgui
scripts/create_linux_application.sh document-workbench /abs/path/to/new-application \
  --framework /abs/path/to/runtime/cjgui
```

- `visual-card` 为 F6 视觉状态卡：渐变/圆角/阴影、tween/spring 与 reduce-motion、折线/多边形矢量徽章，
  自带 `F6_ASSERT` 相位断言；`--phase-dir` 用 ack 文件让外部截图/点击逐相位驱动。
- `rule-set` 为单窗规则集编辑器：规则列表、草稿表单、新建/应用/撤销/重做、原子保存与从磁盘重开，
  全部经由共享 `CjguiRuleSetEditingDomain`（与 macOS 规则集应用同一业务域）。启动参数
  `--rules <绝对路径>` 指定规则文件。
- `document-workbench` 为单窗 UTF-8 文档工作台：正文、文档版本、撤销历史与文件绑定都由
  随包的共同核心 `CjguiTextDocumentWorkspace` 持有，窗口只是投影；带同版公开客户端
  （`client.py`）与 `workbench.example.cfg`。只打开 `workbench.cfg`
  （`KEY|PATH` 一行一份）或 `CJGUI_DOCUMENT_WORKBENCH` 指到的授权文件，单篇上限 8 MiB。
  打开/保存/阅读模式/撤销重做/关闭决策都在同一 business owner 上，公开客户端
  读的是同一份正文与版本。2026-12-07 在 mini 真机实窗跑通中文输入、撤销重做、
  保存退出与从磁盘重开（详见 `evidence/first-version-sync-20261207/README.md`）。
- `edit-preview` 为显式 opt-in：生成一个编辑主窗和一个共享同一通知 owner、字体注册表与
  生成区域的预览窗，经 `CjguiLinuxApplicationHostGroup` 泵送，不引入第二套平台栈或业务
  状态机。模板在 `templates/application/edit_preview/`，复制 `src/`（含
  `notification_generated.cj`、`preview_window.cj`）、`resources/fonts/`、Linux
  `cjpm.toml`、`run.sh` 和 README，并忽略 macOS `._*`/`.DS_Store`（共 8 个文件）；
  默认 ui-only 不增重。
  2026-10-22 起模板与通知示例都只提供控制器工厂和业务决定：打开、关闭、重开、整体退出
  由 Linux 宿主在派发外回合边界执行，应用不再维护 `openPending`/`closePending`/
  `finishTurn` 私有生命周期。本机含空格目录建项构建 `13bac4e8…`，打包后 `env -i`
  解包运行“启动→关预览→关主窗” exit 0、`FONT_EXIT active=0 live=0 bytes=0`；同一
  源码的通知链、ui-only 双薄窗链和宿主反例均通过。
  **边界：** 派发内打开相关、延迟到回合末有效已被差分证明；首个损坏点和旧 134/139
  是否同因仍未证实。共享运行时是否在 `internalRendererPumpEvent` 层排队会话生命周期
  仍属共同核心（交 Sol/DS），本轮只在应用/宿主边界延迟。
  证据见 `evidence/font-styled-multiwindow-20261022/public-host-r24-20261022/`。

- 默认 `ui-only` 提供两个文本字段、按钮、弹层、公共图片节点和状态反馈。
  `mixed-form` 使用同一份打印预设模板、A/B owner、主详情与摘要生成区和界面文档工作区。
  模板源在 `templates/application/ui_only/`；业务/UI 控制器与公共
  `cjguiCreatePlatformApplicationHost` 共用，平台差异留在宿主和构建适配。
- ui-only 建项复制 `src/`、Linux `cjpm.toml`、`run.sh`、README 和两张 starter 图片。
  mixed-form 直接复制打印预设业务、控制器和 Linux 宿主入口，带同一模板的客户端示例和图片。
  document-workbench 复制 `src/`、`cjpm.toml`、`run.sh`、README、`client.py` 与
  `workbench.example.cfg`；`client.py` 写入框架相对路径，并从导出的 SDK 记录 manifest 校验 pin。
  目标已存在时拒绝，不复制 target、`.cjgui` 等构建产物。
- mixed-form 的 `client.py` 由建项入口写入框架相对路径，使用随 SDK 提供的
  `GeneratedUiSession` 和 `SharedOperationClient`。双区域以显式目标发现和修改。
  路径保存在各自的界面文档工作区，可用绝对路径启动或在窗口中指定文件。
- 新应用 `run.sh` 用 `CJGUI_CANGJIE_TOOLCHAIN`（envsetup.sh 或工具链目录）显式配置，
  默认 `all`（build + run），也支持 `build/run/package DEST/clean/diagnose`；输出默认为
  应用目录下 `.cjgui/linux`，可用 `CJGUI_LINUX_OUTPUT` 指定。
- 默认应用构建不需要额外清单。仓库的 `platforms/linux/framework-sources.txt` 是
  Windows 物理机导出仍使用的历史清单。已使用显式清单的旧应用可更新其 `run.sh`，
  省略 `--framework-sources` 走新版默认入口。
- 两个输入框显式声明 `pointerInteractive: true`，否则共同层会拒绝点击捕获；应用在首个
  accepted 场景（`acceptedNodeCount() > 0`）后一次性聚焦字段 A 并打印
  `CJGUI_UI_ONLY_FOCUS node=6`，`pumpOneTurn()` 返回 true 不算 accepted，之后不在泵循环
  里重复抢焦。
- Linux native 从 accepted 节点安装普通文本编辑代理（`TEXT_INPUT` / `INTEGER_INPUT` /
  `MULTILINE_TEXT_INPUT`）；左键命中文本或 Tab/ShiftTab 切焦时安装/复用代理、放置 caret
  并推送 FOCUS；点击/聚焦字段 B 后按键不再写入 A。owned/range 目标的点击保留原
  POINTER_BEGIN/MOVE/END 捕获，不被普通文本分流吞掉；空代理恢复按匹配的真实声明解析
  kind，不依赖调用方显式传入。换焦、节点退役、只读拒绝、accepted 值同步和归属都在后端
  完成，普通模态返回/页签书签的 restore 不再把代理无条件升级为 owned。
- 键盘：Tab/ShiftTab 按 accepted 顺序和 `inputScope` 切焦（X11 ISO_Left_Tab 同
  Shift+Tab），跳过禁用/只读；按钮 Enter/Space 激活，布尔切换；文本焦点在按钮获得焦点时
  释放，打字不写旧字段；弹层初始焦点由 `cjguiComposableDialogLayer(initialFocusNodeId:)`
  给出，Esc 在 native 发 `DISMISS_LAYER("escape")`，应用只在事件 36 中关闭弹层。组合输入
  中或带 Ctrl/Alt/Super 时不拦截 Tab。键盘 Enter/Esc 取消后共同层把焦点还回打开弹层的
  按钮，需 Tab/ShiftTab 回字段再续写（鼠标路径仍走上包 bookmark 恢复）；可见焦点由共同
  FOCUS 身份绘制。
- ui-only 的正常链：鼠标链 `alpha` → 点击 B `beta` → 回 A 打开/取消弹层 → 续写 →
  `alphaz!`/`beta`；键盘链 `alpha` → Tab B `beta` → ShiftTab → 按钮键入不写 → Space 开 →
  Enter 取消 → ShiftTab×2 → `alpha!z` → Enter 开/Esc 关；两条链均精确读回两字段、画面
  一致、正常关闭，见 `evidence/application-scaffold-20261020/RESULT.md` 第二、三包。
- 图片行同时声明两张公共 `cjguiComposableImage`：A=`composable-beacon.png`
  （身份 `ui-only-beacon-a`，140×90），B=`composable-beacon-coral.png`（身份
  `ui-only-beacon-b`，150×96）。Tab 至「替换图片」按 Space/Enter 只递增 A 的版本并
  切换 fit/fill，「移除图片」隐藏 B；owner 回执带
  `image_a_version/image_a_mode/image_b_visible/image_b_version`，应用不持有资源状态机。
  Linux 按文件签名选用系统 libpng 或 libjpeg-turbo 解码 PNG/JPEG，手写与生成图片走同一资源域。
  单个文件最多 8 MiB，最大边 2048，解码输出最多 16 MiB。损坏或超限的文件进入 FAILED，
  可用合法的新资源版本恢复。剪贴板与拖放图片使用 PNG 运输。
  异步图片域有 2 个 worker、4 个待处理项、64 MiB 在途解码输出预算、16 项记录和 8 项/32 MiB ready 缓存。
  ready 满时只淘汰无引用项，
  仍无空间则该项进入可重试 FAILED（`reason=ready_capacity`），引用释放后自动重试。
  每张图片的上传 staging 在该次上传的 fence 完成后释放，不再随缓存纹理保留；
  退休纹理同时要求“该代上传序号已证明”和“最后使用它的 frame 提交已完成”，
  维护点在图片 pump/begin_frame，只轮询真实 fence，不等设备、不依赖额外绘制帧。
  `CJGUI_LINUX_IMAGE_TRACE=1` 输出 create/settle/evict/预算与容量失败，
  `CJGUI_LINUX_GPU_TRACE=1` 输出 release_staging/retire/reclaim 与关闭时的
  `image_usage`；本负载的证据、资源账与边界见
  `evidence/application-image-reclaim-20261021/RESULT.md`。

可选 SSH 运输（不设默认地址；应用、框架与输出仍是 Linux 路径）：

```bash
scripts/linux_guest.sh --guest user@host -- build \
  --app /linux/app --framework /linux/runtime/cjgui \
  --toolchain /linux/envsetup.sh --output /linux/app-output
```

运输只发送工具脚本；构建与运行发生在 Linux 上。

## 输出、隔离与锁

`--output` 是一个应用独占根，必须与源码根分离，且不能是符号链接。布局：

```
output/
  output-owner.json          # 应用归属；不同应用不能复用同一输出根
  .lock                      # 输出根互斥锁
  inputs/packages/…          # 冻结的源码快照与生成的 cjpm.toml
  inputs/native/…            # 冻结的 Linux native 源码与头文件
  native/lib/…               # 本应用私有 native 归档（含 sidecar 锁）
  target/                    # 本应用私有 cjpm target
  bin/main                   # 本轮成功构建后提升的二进制
  build-receipt.json         # 成功收据与全部输入身份
  last-build.json            # 最近一次构建结果（含失败退出码）
  logs/                      # native/build 原始合并日志（有上限）
```

- 锁从输入准备一直覆盖到编译和收据发布；`run` 在应用完整运行期间持有该锁，避免同一
  输出根的并发构建/运行。旁路直接调用 `build_sidecar.sh` 时另有私有目录锁。
- 每步 `--timeout` 使用绝对 deadline；stdout 已 EOF 也只等剩余时间，耗尽返回 124，
  不会因子进程提前关闭输出而绕过超时。
- `SIGTERM`/`SIGHUP` 先转为受控退出：入口终止并等待本次构建或运行的自有子进程（子进程
  忽略 `SIGTERM` 时升级终止），确认收回后才释放输出锁；清理期间的重复 `TERM`/`HUP`
  延后处理，不打断进程组回收或提前解锁。`run` 在应用启动后若回执写入失败，也先清理该
  子进程再退出，不留下脱离锁的进程。
- 若进程组在清理后仍存活，入口写 `logs/residual-process-group.json` 并回退出码 2；
  之后的 `build`/`clean` 取得输出锁后先核对 marker，组仍活则拒绝复用该输出根，组已消失
  才移除 marker 并继续。抛错不等于继续持锁。
- 每次构建先撤销旧的成功收据，再开始准备；失败、缺二进制或源码在构建期间变化都不会
  留下可运行的旧授权。
- `clean` 只退役本应用 `target/`，保留快照、native 归档、二进制和收据。

## 原生回归测试

在 Linux 源码树运行以下命令。测试先用普通 sidecar 入口构建归档，再链接测试程序。全套中的
GPU 生命周期测试需要可用的 X11 显示和 Vulkan 设备。

```bash
bash platforms/linux/tests/run_native_tests.sh /abs/path/to/private-output
bash platforms/linux/tests/run_native_tests.sh /abs/path/to/private-output linux_scene_paint_harness_test
```

测试日志留在输出目录。应用 runner 和 `linux-dev` SDK 共用 Linux 原生 `.c/.h` 文件枚举，
新编译单元及其私有头随正常归档和 SDK 导出进入消费方。

## 身份与退出码

`build-receipt.json` 记录准备文件与生成配置的 SHA-256、native 归档与二进制的 SHA-256、
构建 ID、工具链环境脚本、链接配置路径。`run` 启动前逐一核对；任一输入变化即拒绝运行。

退出码：构建/诊断返回真实失败码（`cjpm`/编译器原码，超时 124，日志超限 125）；
参数、路径、工具链等准备错误或清理后残留进程组返回 2；`run` 返回应用自身退出码；
`SIGTERM`/`SIGHUP` 返回 143/129。中断时 `run-result.json` 记录被终止子进程的真实结果和 `interrupted` 信号；
生成配置不可手改，需要变体时修改原应用/框架清单后重新构建。

## 边界

本入口只解决 Linux 上普通应用的准备、构建与启动，不改变平台功能范围。它不自动同步
源码、不推断缺失文件、不清理其他任务或他人输出，也不替代渲染/输入验收；显示环境与
窗口操作仍由 Linux 会话或测试驱动提供。

## X11 系统输入法

使用桌面已配置的 UTF-8 locale 和 XIM 服务。以 IBus 为例，应用继承 `DISPLAY`、
`XAUTHORITY`、`LANG` 与 `XMODIFIERS=@im=ibus`，拼音引擎由桌面的 IBus 设置选择。
每个窗口会在启动和 XIM 服务发布时尝试建立输入上下文。服务退出会取消本次组字，恢复后
仍可在原窗口和字段继续输入；服务不可用期间可以直接键入英文。

候选窗由系统输入法绘制。CJGUI 随焦点、首次有效预编辑、caret 和窗口几何发布窗口内坐标。IBus 1.5.34
的 GTK3 候选窗在下一次候选内容刷新时应用新位置。私有 X11 会话验收可用
`CJGUI_IME_DEBUG=1` 查看 XIC、预编辑和坐标；日志含键入的组字文本，仅在临时测试数据上开启。

## 已验预览包（2026-10-22）

`~/CJ GUI Delivery/run space/cjgui-notification-linux`（目录含空格）由既有 `package`
入口生成：`run.sh` 只补包内 `lib/`，启动前用 `ldd` 报缺失系统库。已在 openEuler 26.09
aarch64 的真实 Xorg `:0` 用 `env -i`（仅 PATH/HOME/DISPLAY/XAUTHORITY/locale/XIM）启动；
外部客户端建项后手写与生成区域共用同一草稿，owner 读取成功，`driver2 close` 正常关闭，
wrapper 记录退出码 0。二进制 `4e93ae67…`，build id `2cf582e3…`，manifest `50b4dbb3…`，
冻结 66 个 `.cj` 与 build receipt 106 个输入。

- 范围：X11 + Vulkan(llvmpipe)、公共滚动区/焦点 reveal/对话框、owned 与普通文本、
  系统 XIM 预编辑与 caret spot、外部 SharedOperation 读写。
- 组合边界已用真实反例核对：同文双字段切焦、生成绑定替换、组合期间外部改值；
  空格提交后 owner 分别为原值/原值/外部值，旧预编辑未混入。组合期间窗口缩放、外部
  样式属性刷新或无关生成树重排不打断合法预编辑；被拒绝的生成结构候选（`unknown_field`）
  也未被组合重绘提升，预编辑继续，见 `evidence/ime-candidate-spot-20261022/` 的
  `reject-candidate/`。Escape 取消后画面立即只余 accepted 文本。
- 候选 look-up 窗：根截图与窗口树核对。旧候选把 XIM spot 预翻译成 root，ibus-x11
  又平移一次 client window 原点，滚动后候选窗整体落到屏幕外；平台桥改为按窗口内像素
  发送，最终候选上候选窗几何等于窗口原点+spot，随字段和滚动移动、贴在 caret 下方。
  候选窗仍由 IBus/UKUI 绘制；窗口局部截图看不到它（独立 override-redirect）。
  证据 `evidence/ime-candidate-spot-20261022/RESULT.md`。
- 不宣称：Wayland、Android、硬件 GPU、其他发行版。
- 唤醒已接通（2026-10-22）：Linux 共享调度门为真，`pumpOneTurn` 安静窗最多阻塞
  250ms；传输通知、图片完成、输入与关闭都走既有 self-pipe + X11 `poll`，动画/活动
  由共享 `ownerIdleWaitAllowance` 压到 16ms。同一 :99 空闲 10s 实测 0.30% CPU、
  3.9 次自愿切换/s、外部只读中位 0.26ms（candidate2 为 2.00%、53.8/s、12.37ms）；
  输入到 owner 读回 43ms，关闭 44ms。最终包 `f1cfe4b2…` 在同一 :99 复测为 0.30%、
  3.9 次/s、中位 0.29ms、RSS 176MB、关闭 26ms，确认 spot 修复未改变调度路径
  （`evidence/ime-candidate-spot-20261022/final-perf/`）。
  真实 `:0` + IBus 的独立包已在最终候选 `f1cfe4b2…`（包 `1ee32ceb…`）上重跑完整
  长表单链（缩窗/滚动/Tab 揭示/preedit+提交/弹层/外改即续写/生成 Apply/owner 全读回/
  关闭），候选窗贴 caret 的根截图核对见 `evidence/ime-candidate-spot-20261022/RESULT.md`；
  旧候选 `92065ad8…` 的同链留在 `evidence/longform-wake-20261022/RESULT.md`，四项组合
  身份反例见 `evidence/composition-final-20261022/RESULT.md`。Mac 同源短链已由本线用
  冻结共同源在隔离主机树实跑（WeType `nihao`→`你好` v1→正常关闭退出 0；非 Sol
  候选/交付包），见 `evidence/mac-samesource-20261021/RESULT.md`；冻结
  transport/清单/app 源仍在 `evidence/ime-candidate-spot-20261022/frozen-inputs/`。
  详见 `evidence/wake-20261022/RESULT.md`。
