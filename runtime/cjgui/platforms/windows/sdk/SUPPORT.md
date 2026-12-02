# 支持范围（CJGUI 开发预览 SDK，Windows x64）

本文件描述**本包**（包版本见 `VERSION.json` 的 `package_version`）在 Windows 真机上的
支持范围。早期证据与原始收据保存在开发仓库 `work/windows-application-sdk-20261112/`，
`workspace-workbench` 图片、`prototype-host` v2 工作区与模板资源的证据在
`work/windows-shared-core-migration-20261115/evidence/`；包内不复制仓库证据路径，也不把
仓库内文件当作包内可访问内容。

## 已验证（包外消费者）

- **建项与构建**：只拿本包在包外目录建项、原生构建、启动与正常关闭（`ui-only`、
  `mixed-form`，以及本版的 `workspace-workbench`、`asset-library`、`prototype-host`，后三者
  的应用根在含中文和空格的目录）；同一包构建不同包名的消费者。应用源码变化增量重建；框架缓存
  按编译输入复用。
- **起始模板自带运行所需文件**：`workspace-workbench` 新建项目自带 `resources/`（主窗图片）、
  `workspace.cfg` 与两份示例文档，不手工补文件即可构建并看到图片。`workingDirectory`（如
  `resources`）只是资源根；`tools/run_app.ps1` 另把应用根作为 `CJGUI_APP_ROOT` 传给应用，
  `workspace.cfg`、`workspace.session` 与界面文档按应用根解析，`workspace.cfg` 里的相对文档
  路径以该文件所在目录为准。导出器拒绝缺少工作目录或所引图片的模板；`create_app.ps1` 不补
  空目录。模板里的 `session.json`（运行中保存的工作会话）不进包。
- **业务扩展（混合应用）**：一个业务模块内的字段/规则扩展对手写区、运行时生成区和
  公开客户端同时生效。示例字段 `deliveryNote` 的标签、catalog、校验与错误提示使用同一
  单位（UTF-8 字节，上限 8）：超限草稿在应用时被拒（`note_too_long`），合法值三面一致。
  原复核帧输入为 `abc123456789`（12 个 ASCII 字节），不是精确 9 字节用例；超限拒绝与
  “已应用 v1”保持的结论不受影响。
- **基础文本输入**：
  - 键盘 `Shift+方向键` 选择后，选区可见，随后输入按实际范围替换；
  - 鼠标反向拖选同样产生可见选区并按范围替换；
  - 非 BMP 字符（如 emoji）作为**一个**标量输入与删除，选区/替换按 UTF-16 代理对处理，
    不会被拆成两个替换字符（`U+FFFD`）。
- **公开客户端**：同版 `framework/shared_operation_core/` 客户端可读目录/生成结构
  （`client.py read|create|reorder|reject`），也可通过生成客户端做字段编辑/应用；
  编辑→应用同步到窗口与 owner，过期草稿被拒（`stale_draft`）且不改变已应用值。
- **系统中文输入法**：混合应用手写输入框中的组合提交（候选上屏）与 `Esc` 取消。
- **窄窗滚动**：窗口收窄后滚动到字段与动作并继续操作。
- **多窗口工作区（`workspace-workbench` 模板）**：两个真实窗口同一进程、共享文档
  owner、两区域 target 定向结构读写与正文 CAS、关闭/重开窗口目标身份、保存后重启恢复
  逻辑工作区；公开客户端只需本 SDK 与应用 descriptor。窗口目标 token 使用协议
  identifier 字符（字母/数字/`_`/`-`），区域 target 使用 target-token 字符（另允许 `:`）。
  `CJGUI_WORKSPACE_TARGETED_ONLY=1` 时连接只由 targeted provider 建立；本包共同 transport
  已把 `GET/SUBMIT_GENERATED_UI` 动作声明接到 targeted provider（不要求 legacy provider），
  短链已发现 4 个 target、提交结构、公开编辑/Apply 与 unknown/bad-token 不改状态。
  模板自带 `resources/workspace-beacon.png`：两个窗口显示同一图片，关闭次窗后主窗继续
  显示并可操作，随后正常退出 exit0。随包两份示例文档下，主窗、次窗分别点“切到B”后该窗口
  显示文档 B；关闭次窗后主窗切到 B 同样显示；带会话通过“退出工作区”退出、不删会话再启动
  能恢复到各窗口原来的文档；“重开次窗”后重开的窗口显示选中对象的详情。带“次窗已关闭”的
  会话重启后点“重开次窗”会真实打开一个新代次的次窗（新进程 incarnation 的 target）；应用
  只在确认原生窗口已打开后才把布局记开并保存。窗口创建失败（同模板把次窗注册成超出渲染器
  8192 上限的 9000px）时没有窗口出现、布局仍记关闭、退出仍为 exit0。两窗打开的布局重启后
  恢复为两个真实窗口。以上在从本包正常建项的同一个项目里用真实点击验证。
- **原型宿主与公开集合（`prototype-host` 模板）**：同一业务 owner/窗口投影；`client.py`
  随包提供 r17 typed 集合 helper（declaration/summary/offscreen/parse/read），Windows
  owner+private-DACL descriptor 校验保留。200 条夹具上发现集合、预算续读、分段与单段一致、
  旧版本拒绝、屏外选择/恢复、未知/重复选择和空筛选恢复已在本包验证；185 条屏外按公开
  helper 校正（不是 186）。
- **原型宿主 v2 声明式工作区（`prototype-host` 模板，`workspace-project` 示例）**：声明多个
  `windows` 的项目走共同 `PrototypeWorkspaceSession` / `PrototypeWorkspaceMultiHost`，窗口
  生命周期由 `CjguiWindowsWorkspaceHost` 承担，公开协议、区域 target、owner 与关闭策略不变。
  在同一运行中验证：两个真实窗口四个区域启动落定；公开客户端发现两个窗口 target 与四个
  区域 target（token 用窗口的真实会话身份）；窗口选记录后编辑，公开 Apply 后另一窗口的同
  记录区域同步、固定绑定另一记录的区域不变；公开定向改写后窗口原焦点直接续输；旧版本写入
  返回 `stale_version` 且值不变；关闭一个窗口后另一窗口继续工作，已关闭窗口与区域的旧
  target 返回 `unknown_window_target` / `unknown_target`；公开重开动作得到新的窗口身份与
  区域 token，旧 token 仍被拒；保存会话、正常关闭 exit0，重启后读回保存值与记录绑定。
  项目通过公开参数 `--project <目录>` 打开（相对路径以应用根为准；1.1.5 运行时不能解码
  非 ASCII argv，含中文的绝对路径请用相对形式）。
- **规则集资产库（`asset-library` 模板）**：r17 业务/界面/生成定义原样复用；PNG 与 JPEG
  96×96 fit/fill 在实际生成区域可见，移除/重新加入不丢未 Apply 草稿和焦点；脏 UI 文档
  通过真实“放弃界面变更并关闭”后正常退出 exit0。
- **单窗文档工作台（`document-workbench` 模板）**：
  - 正文、文档身份/版本、撤销/重做历史与文件绑定都由同版 `CjguiTextDocumentWorkspace`
    持有，窗口只是投影；包外只拿本包即可建项、构建、运行。
  - A/B 两份已授权 UTF-8 文件按顺序打开与切换，正文/版本/保存目标互不串；同一路径再次
    打开是新实例（新 resource id）。
  - 多行正文支持中文、非 BMP、空行与滚动；编辑态支持键盘/鼠标选区、替换、换行、删除、
    剪切/复制/粘贴（系统剪贴板）与撤销/重做（进入同一 workspace 历史）。
  - 空间分配：工具栏/状态行按内容占高，正文获得窗口剩余高度并在内部滚动；窗口增高时
    新增高度给正文。窗口低于“固定 chrome + 正文最小高度”时整页滚动接管，可滚到状态行
    与动作行；窄宽度下动作按钮自动换行。已在最终候选用注入滚轮（复用真实 WndProc 路径）
    验证页面与正文滚动并留下 `SCROLL_STATE`/画面原件。
  - 阅读模式正文可滚动、可选择、可复制；写入被业务层拒绝并重新投影 owner 正文，不产生
    文档版本，也不改文件。切回编辑继续同一正文档。
  - 保存把 owner 正文按文件绑定写回原路径（UTF-8 字节与换行保持，无 BOM/无额外换行）；
    空文档可编辑保存；外部改动后用同一绑定保存返回 `external_file_conflict` 并保留窗口
    与正文，不静默覆盖。
  - 未保存关闭文档/窗口提供“保存并关闭 / 放弃更改 / 取消”；取消或保存失败保留窗口和
    可继续编辑的正文与版本。
  - 公开 typed document client 可读真实正文的 UTF-8 字节范围、按 `documentVersion` 做
    CAS 局部替换；过期版本返回 `version_conflict` 且值不变；`OPEN_DOCUMENT` 只消费
    应用授权队列，`CLOSE_DOCUMENT` 走同一未保存决策，已关闭的旧目标按名拒绝。模板会
    生成同版 `client.py`（只依赖本 SDK 与应用的 descriptor），提供 target/read/replace/
    cas-demo/open/close 命令；`CJGUI_DESCRIPTOR_FILE` 可把 descriptor 路径写入固定文件。
  - 外部修改后原焦点可直接继续输入：Windows 桥把 plain 编辑器的 UTF-16 光标/选区按
    被替换窗口重定位（native 来源见包内 `native/src`）。
- **随包技能**：`skill/cjgui-app-dev/scripts/identify.py` 与 `lookup.py` 可在包外运行
  （需要 Python ≥ 3.11，见 `DEVELOPER_GUIDE.md` 的依赖区分）。

## 依赖区分

- **纯 GUI 建项/构建/运行**只需要 Windows x64、PowerShell 7、仓颉 1.1.5、MinGW-w64
  （见 `README.md`），不需要 Python。
- **公开 Python 客户端**（混合表单生成客户端与文档 typed client）需要 Python 3
  （使用 `python -X utf8`；本轮验证环境为 3.14）。
- **随包技能脚本**要求 Python ≥ 3.11（脚本使用新语法）；不因此要求纯 GUI 用户安装 Python。
- 运行期需要系统 D3D11/DXGI/WIC 与已安装的仓颉运行库；包内**没有**独立运行库。

## 未验证或明确不支持

- **构建工作根需 ASCII**：应用与 SDK 可以放在含空格或中文的路径；但构建输出目录遇到
  非 ASCII 路径时 cjpm/cjc 的 `--scan-dependency` 会失败（`Invalid unicode scalar value`）。
  用 `build_app.ps1 -WorkRoot D:\cjgui\work\<ascii>`（`run_app.ps1` 传同一工作根）即可。
  这是工具链输入路径限制，不是 cjpm/cjc 已修复的缺陷。
- 不是正式稳定 SDK：不承诺跨仓颉版本的 C/C++ ABI 兼容，也不承诺跨包版本的二进制兼容；
  升级包请按新包重建。
- 未打包独立仓颉运行库，不支持“单 EXE 拷贝到任意电脑运行”；未做安装器、签名发布、
  商店分发或外网发布。
- 未验证 macOS/Linux 消费者使用本包（本包只含 Windows x64 桥）。
- 输入到像素的延迟未量化；高 DPI 只在本轮 216 DPI 真机观察，未做全 DPI 矩阵。
- 无障碍读屏实际朗读未验证；system 级输入法实现差异（第三方 IME）未逐一验证。
- 文档工作台未验证：超大文件（>64 KiB 单次范围读之外的分段策略）、多文档同时编辑/多窗口、
  富文本/Markdown、自动保存与版本历史 UI、跨进程同时保存的完整竞争矩阵、第三方 IME。
- 文档工作台的页面/正文滚动证据来自注入滚轮（复用应用同一 WndProc/命中/视口路径），
  真实系统滚轮与触摸板手势未单独验证；轮询式“滚轮→下一帧”数值未采到，滚动只按状态
  （`SCROLL_STATE`/`CJGUI_DOC_SCROLL`）与前后帧判定，不作为屏幕延迟指标。
- 非 BMP 单标量输入在 preview6 重新验证（注入 WM_CHAR 代理对 + 键盘步进/选区替换）；
  旧 preview10 的通过范围保留，不把本次注入证据当成真实系统 IME 输入证据。
- 框架内部 experimental 能力（如生成 UI 的 select/collection 等）不在本包支持承诺内，
  以源码声明为准。
- 原型宿主 v2 工作区只验证了随包 `workspace-project`（两窗四区域、一个实体两条记录）和
  上述操作；其他项目、更多窗口数、主题切换的原生窗口外观、系统目录选择器（Windows ABI
  仍返回不可用）未验证。v2 记录字段的公开 `selection` 读回不随窗口键入推进（草稿值正确），
  归属未定位。v2 平台接线为薄适配：每个声明窗口一个单窗宿主，公开连接在窗口打开后由
  平台启动并逐轮驱动。
- Windows 目录选择 ABI 当前返回不可用，不是可用系统目录选择器；不因链接成功写成支持。
- 资产库“更多”“视图预设”菜单（非 modal 层）执行动作或按 Esc 关闭后，原文本框可以直接
  继续输入：层关闭时键盘焦点和选区回到菜单打开前的文本编辑器。“视图预设”的锚点是普通
  编号按钮，且菜单自身第一个可聚焦控件是“视图名称”文本框——这一形态此前会丢失首笔，
  本版按层记住菜单打开前的文本书签，关闭时优先回到“层打开期间用户仍在场景中聚焦的编辑器”，
  其次回到“被该层顶掉的编辑器”，两者都失效才回锚点。真机验证：视图预设 → Esc、保存并
  选择一个视图预设、换字段后各自直接键入，首笔都落在原字段；编辑对话框内的菜单关闭后
  焦点回到对话框自己的字段。共同层针对性单测 9 条（含该自带文本框形态、对话框内菜单、
  编辑器已消失回锚点），在 macOS 同路径执行。鼠标打开的 modal 对话框把焦点还给打开它
  的按钮（沿用 preview28 的记录，本版没有重验）。
- workspace-workbench 的图片证据覆盖启动即见的 48×48 手写图片节点与关一窗后的另一窗；
  没有重做图片换版、fit/fill、损坏输入或在途关闭矩阵，这些沿用资产库旧证据范围。
- workspace-workbench 的“重开次窗”沿用启动时为该窗口选定的活动文档（会话恢复的文档，
  否则第一份已打开的文档），不恢复它关闭前正在看的文档和滚动位置；随包两行示例文档也没有
  可滚动溢出，重开窗口的滚动快照未能在真机上产生观测。
- 机器进入现代待机期间启动的应用窗口不呈现内容（整窗空白），唤醒后重新启动即恢复；
  这是运行环境现象，验收时需保持唤醒。
