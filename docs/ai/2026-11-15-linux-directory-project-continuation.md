# Linux 下一整包：系统目录选择与正常项目打开

2026-11-15。指导 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，执行 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。图片与集合阶段已独立批准，review `5a228b88ec2e4f12a4942274aa028272`（[复核](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/independent-review/REVIEW.md)）；本页收到指导下发后实施。沿[连续推进授权](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)，阶段交付后由指导复核并继续派工；可按需使用 6.1 Sol、6.1 Terra、Luna 协作。

## 目标与取舍

让人从普通 Linux 应用的起始界面使用系统目录选择打开/创建项目，已有项目内也能浏览另一目录并按既有规则切换；取消、失败、未保存草稿和系统服务退出都保持明确结果，之后可继续操作。同一候选接入 Mac 已独立批准的 r19 业务动作版本与选择修复，保持公开集合发现后的人/模型共同操作。

本包推进的是框架窗口所属的系统目录服务及正常消费，不做应用私有文件浏览器、全文件管理器或新的文档 owner。Linux 图片/集合基线是 SDK `81e02ecb7046d86e8431967eab31d38a5d5f503f042feae19488c7055af89348`；原型、打印预设、多窗口、UI 文档、PNG/JPEG、长值、IME 和动效均按各自已批准范围复用。当前无障碍、进一步绘制效果、正常分发和硬件平台仍留有缺口；本次先去掉普通项目打开的直接阻断，再安排后续能力，不以新增样例数量代替框架进度。

## 已核事实与复用

开工读 AGENTS、ACTIVE、本页及直接源码，按 `cjgui-app-dev` 识别消费 SDK；查询反馈并在实修前原子认领。按[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)核责任与活跃写集，不整树同步他线或平台快照。

- 公共 `CjguiComposableUiWindow.chooseDirectory()` 已存在，内部到 `cjgui_internal_renderer_choose_directory`。Linux 当前函数清空输出并返回 INTERNAL_ERROR，日志 `CJGUI_LINUX_DIRECTORY_CHOOSER unavailable`。这是源码事实，开工用普通起始页“浏览…”形成真实 RED，不能只以代码符号宣布现场失败。
- `prototype_welcome.cj::browseDirectoryInto`、`prototype_controller.cj` 的 `PROTOTYPE_BROWSE_PROJECT` 已调用公共入口。它们只在选中时更新路径输入，实际创建/打开/切换继续归现有项目加载器、controller 与保存决策。复用这些正常调用，不把路径和项目规则塞进 native。
- 来宾已装 `xdg-desktop-portal 1.22.1`、GTK/GNOME 后端和 `dbus-devel 1.16.2`，这是指导只读查包结果，不代表服务已可用。优先从窄平台桥使用系统 XDG portal，经 D-Bus 请求 FileChooser；系统对话框由系统服务提供，CJGUI 不链接、嵌入或启动 GTK/Qt/SDL 作为自己的 UI 后端。不采用 shell 拼路径或调用 zenity 的旁路。
- 协议依据：[FileChooser](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.FileChooser.html) 的 `OpenFile`、`directory=true` 与结果 URI；[Request](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Request.html) 的 Response/Close；[窗口标识](https://flatpak.github.io/xdg-desktop-portal/docs/window-identifiers.html) 的 `x11:<hex XID>`。先核实际服务接口版本。方法返回 handle 不等于用户已选择；Close 后不会再发 Response，取消必须自己结算。
- 本地只读参考：[SDL_portaldialog.c](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/SDL/SDL/src/dialog/unix/SDL_portaldialog.c>) 的 D-Bus 参数、窗口标识、响应解码和资源释放，以及同仓 `src/core/linux/SDL_dbus.c`。已看到其响应订阅晚于调用的 TODO；CJGUI 应按协议在调用前订阅预期请求路径并核实际 handle，不能照搬这个竞态，也不能引入 SDL 依赖。

## 必要旧问题：接入已批准 r19 业务修复

上包为保护 E 在途代码保留了旧 controller/domain。现在两项均已 completed：`b5a06833c8b242c1b31b4f3bff5a8899` submission `6e0aac7c8786461997ac35ab234712b3`；`752c92f2378b469192f706a74e4f5f6b` 最终 submission `d1cbd6215bb6431b8a06202f1671a193`。r19 controller SHA `58736e1e4f9025ead4e9474cc610b49d64a2aa9caed1246347c0e80fa87ca6c1`，domain SHA `70dea84baffec994792cfdd91e8104dc70151379135ff2d23cf6ce264506a321`；准确原件按[Mac 唯一任务](2026-11-14-prototype-public-observation-workflow.md#public-discovery-guidance-next)和反馈库找，不把更早的 r18 domain 当 r19。

仅接入正式批准的应用改动及必要依赖，复用当前 r17 共同集合/客户端。真实 Linux 普通资产库验证：旧版本 SELECT/FILTER/RESTORE 在 mutation 前拒绝、选中/草稿/applied 保持；当前版本正常选择和重复选择反馈准确；空集合及不存在 key 拒绝；空标题按选中身份表达。选中后真实输入与公开 Apply/Cancel 接续。Mac 的可信公开指路 `69f381cf…` 当前另由 E 推进；不抢其写集，不把 v1 不开放的 window-targets/window-interaction 伪装成可用。开工若已有更晚正式批准版本，按其冻结来源接入并说明增量，未批准在途不吸入最终包。

## 新能力：窗口所属的系统目录请求

先沿已有同步公共入口和窄平台职责实现可用服务，保持已发布签名兼容。系统协议虽是异步，响应/取消、窗口身份与 owner 结算必须清楚；不要在后台线程直接改仓颉 owner 或保留已释放窗口裸指针。只为本目标补必要的取消/失败结果和应用可理解反馈，不建立另一套通用任务调度器。若现有同步接口无法安全衔接关闭或响应，需要实质公共契约调整，集中提交可区分反例和推荐方案给指导；其他独立工作继续，不逐补丁停工。

请求至少绑定窗口代次和唯一请求身份。订阅正确 sender/interface/path，区分方法错误、用户取消、其他终止和成功，拒绝迟到/重复/串窗结果。成功只接受本请求的一个合法本地目录；正确处理中文、空格、百分号与 URI 解码，容量不足、嵌入 NUL、错误类型、非本地 URI 和非目录不得截断成另一个成功路径。返回路径仍由应用的既有创建/打开规则验证，不用 native 自动加载项目或修改持久状态。

服务未运行/不支持、服务中途退出、调用失败和用户取消后都应释放本请求资源并允许下一次合法操作。方法响应等待有界，正常用户选择不被任意短超时催停；不得忙轮询、无限重试或把方法回包当完成。关闭窗口、取消请求或替换实例后撤销匹配规则/回调；不能等待一个按协议不会再来的 Response。模态范围按实际实现声明并验证，不能通过无条件重入整个 owner 分派来“保持响应”，也不能遗失对话框期间的关闭或把旧输入投到新项目。

不修改用户持久 portal/桌面设置，不杀归属不明服务。优先私有 HOME、D-Bus、Xvfb 和自己的 portal/后端；真实桌面链按已有桌面授权在空闲时做独立标题/临时项目，保留用户实例。系统服务调用的真实成功/取消与受控假服务的错误/竞态反例分别记录，假服务不能替代系统对话框验收。

## 同一最终候选的验收

1. 普通包外含空格建项，使用默认无参数起始页，点击浏览打开系统目录框，取消保持旧路径与项目状态；选择带中文/空格/% 的私有目录，路径精确回填，再由正常创建或打开动作进入项目。真实窗口反馈、持久文件与公开事实对应。
2. 已有项目中浏览/切换另一个项目；有草稿时仍走原保存/放弃/取消，不串 owner，不覆盖私有旧文件。取消目录选择后原焦点可继续输入；成功切换后的旧公开目标/旧请求不写新项目。
3. 至少两个窗口的请求归属、服务退出/恢复、对话框取消、父窗退役/重开及错误返回有区分力的反例。验证不遗留请求、match、FD/进程；服务恢复后同进程可再次正常选择。原始失败材料保留。
4. 将 r19 业务修复、目录服务及相关接线汇合进一个 SDK，默认 build/run；源码、source-lock、实际 ELF/native 对应。必要时用普通第二消费者的既有窗口调用同一公共目录入口，证明不是 prototype 特例。受影响输入/关闭/公开操作补一次回归，不重跑无关 JPEG、IME 八项或动效全矩阵。

按 AGENTS 做影响检查、针对性测试、正常 `cjpm build --skip-script`、`git diff --check`、公共签名/禁止依赖扫描。没有原生句柄外泄，运行时副本不是第二个长期核心。系统文件保存对话框、多文件、多选、Wayland、读屏及全无障碍不在本包，不因此删除后续缺口。

遵守[产物容量](../../AGENTS.md#artifact-space-budget)及[验证投入](../../AGENTS.md#verification-value)：每线新增保留默认 ≤10 GiB，宿主峰值后 ≥20 GiB，来宾余量另查；同 cjpm target 串行，默认 jobs=2；复用每消费者一个构建目录。临时进程、请求、socket、descriptor 与测试目录按准确归属在成功/失败/取消时收尾，必要原件归档后才回收，不动他线和用户资产。

本页追加一次整包交付，说明 source_fix / sdk_inclusion / consumer_verification、系统服务和版本、旧资产复用、实际模态/失败语义、未验边界、反馈和空间账。ACTIVE 只改 L 段至 ≤600 字；开发者提交 pending_review，回报指导后由独立复核裁定，继续下一整包。

## 集中交付

Linux 起始页与项目中的“浏览…”通过窗口所属 XDG portal 打开系统目录选择，成功路径回填后由原项目 owner 创建、打开或切换。`chooseDirectory()` 保持字符串入口，应用用新增 `chooseDirectoryResult()` 分辨选中、取消和失败。失败时可手动填目录，原路径和业务状态保留。同步选择只在原生层等待，普通事件由原 owner 执行，关窗可终止等待。Mac 已批准 r19 业务版本与选择修复进入同一候选。[原件索引](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/README.md)

| 交付字段 | 实际结果 |
| --- | --- |
| `source_fix` | Linux libdbus 窄协议桥、X11 模态等待、依赖接线与目录结果消费。复用既有公共签名、项目 owner 和路径校验。采用前包锁定 r17 接口及批准 r19 domain/controller，controller 仅叠加目录浏览的结果处理。 |
| `sdk_inclusion` | [Linux 候选](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/package/linux-dev-directory-project.tar.gz) SHA-256 `4b1f4c077970b763920011b45fac0d9ab8b7e572193f7a2abb0343910008327a`，闭包 297 项，默认包外构建打印预设和普通原型。两目标的实际链接和编译输入已回核。 |
| `consumer_verification` | openEuler 的 portal 1.22.1、GTK 后端 1.15.3 和 FileChooser 4。真实取消、新建、重启后打开、项目内切换、待确认草稿、旧文件与切换后旧请求已验证。受控桥 21 项 sanitizer 检查通过；实际两窗的 B 关闭/重开、A 请求中断、父窗关闭、服务恢复与 FD 11→11 通过。r19 旧版本拒绝、选中与公开草稿操作在同一最终 ELF 复验。 |

反馈 `82dd85d26fa647a1b343c7b833c8d4e2` 第 2 代，实修失败累计 0。欢迎页 RED、精确路径、实际选择器和关闭原件归档。部分驱动曾误用 GTK 标题定位、等待业务版本变化或只把 `ERROR` 当具名拒绝，原诊断随包证据保留，最终结论来自实际画面和公开读回。[反馈收据](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/resources/feedback-receipt.json) · [驱动诊断](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/red/harness-diagnostics.tar.gz)

实体键鼠、普通桌面窗口管理器的焦点策略、Wayland、读屏、硬件 GPU、其他平台以及坏 D-Bus 地址建链等待未验。当前保留一份最终候选、实际消费 ELF 与必要验证原件。空间与进程收尾按实测记录。[来宾收尾](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/resources/guest-cleanup.txt) · [宿主收尾](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/resources/host-cleanup.txt)

<a id="linux-directory-independent-review"></a>
## 指导独立复核与接续

2026-11-15，review `f64be97f4fd241338ebd300664554423` 已批准 submission `3a9fffe29f754b97b11a1ecca679df9b`，读回 completed、实修失败累计 0。指导核 17 项冻结快照和两个默认构建的真实输入/产物，重编协议 sanitizer 探针，并独立运行实际 native 双窗与交付 ELF 的真实 GTK 项目链、无服务反馈、旧请求拒绝和 r19。保留应用级同步模态及真实 WM/读屏/硬件边界；没有声称指导重复完整默认构建。[独立报告](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/independent-review/REVIEW.md) · [批准回执](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/independent-review/review-receipt.txt)

指导私有来宾复核目录回收 246.53 MiB，宿主回收搬运包约 24.77 MiB，必要原件约 4.1 MiB 保留；执行者交付未动。下一整包为[系统无障碍与同 owner 操作](2026-11-15-linux-accessibility-continuation.md)，沿用户连续授权接续。本段在批准事件后追加，冻结提交原件及指导复核报告不重写。
