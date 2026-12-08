# Linux 文档工作台起步模板

单窗文档工作台：正文、文档身份/版本、撤销历史与文件绑定都由随 SDK 的共同核心
`CjguiTextDocumentWorkspace` 持有；窗口是可读、可编辑、可保存的投影。公开客户端
通过同一份 descriptor 读取 UTF-8 正文范围并按版本作局部替换。模板不含第二套
业务状态、平台栈或撤销实现。

## 双窗（可选）

同一份 `CjguiTextDocumentWorkspace` 可以开两个窗口：`./run.sh run -- --two-windows`。
两个窗口各自持有视口高度、路径输入与阅读模式状态，正文/版本/撤销历史仍只有一份；
任一侧编辑都会出现在另一侧。关掉一个窗口后另一个继续，全部关闭后应用退出。

## 建项与运行

```sh
SDK=/path/to/linux-sdk
"$SDK/framework/cjgui/platforms/linux/scripts/create_linux_application.sh" \
  document-workbench /path/to/my-doc-app
CJGUI_CANGJIE_TOOLCHAIN=/opt/cangjie/envsetup.sh /path/to/my-doc-app/run.sh build
DISPLAY=:0 CJGUI_CANGJIE_TOOLCHAIN=/opt/cangjie/envsetup.sh /path/to/my-doc-app/run.sh run
```

`run.sh` 的 `build` / `run` / `package DEST` / `clean` / `diagnose` 语义与其它 Linux
起步模板一致；输出默认在应用目录下的 `.cjgui/linux`。

## 授权文件

工作台只打开应用显式授权的文件。两种等价入口：

1. 在应用目录或运行目录放 `workbench.cfg`（UTF-8，一行一份）：

   ```
   A|/home/me/work/a.txt
   B|/home/me/work/b.txt
   ```

2. 启动前设置 `CJGUI_DOCUMENT_WORKBENCH=<workbench.cfg 的绝对路径>`。

窗口内也可以在“文件路径”里输入一份授权文件的绝对路径后按“打开路径”。
A/B 按钮只按配置顺序打开；`OPEN_DOCUMENT` 公开动作同样只消费该列表，不接受
调用方任意路径。模板随附 `workbench.example.cfg` 作为格式示例。

## 窗口操作

- **打开**：打开路径 / A / B；同一路径已打开时切换而不是重复登记。
- **保存**：把当前文档正文按文件绑定写回原路径（新目标不覆盖已有文件；外部变更
  返回 `external_file_conflict`，不静默覆盖）。
- **阅读模式**：正文可滚动、可选择、可复制；写入被业务层拒绝并重新投影 owner 正文，
  切回编辑后继续写同一正文档。
- **拖入文本**：把 `text/plain` 文本拖到正文上（X11 XDND，COPY）会在当前光标/选区插入，
  走与粘贴同一条 owner 路径，因此进入撤销历史并保持文件绑定；外部源收到
  `XdndFinished success=1 action=COPY`。Linux 原生目前只接收拖入、且尚未把指针位置
  换算成正文插入点（落点在光标处），从选区拖出到其它应用也未接入。
- **撤销/重做**：进入 workspace 历史，与窗口编辑、公开客户端替换共用同一条历史。
- **关闭文档/关闭窗口**：未保存时进入“保存并关闭 / 放弃更改 / 取消”；取消保留窗口
  和可继续编辑的正文；保存失败保留窗口并显示真实原因。

## 公开客户端

应用在 stdout 打印 `CJGUI_APP_DESCRIPTOR <path>`；若启动前设置
`CJGUI_DESCRIPTOR_FILE=<可写文件>`，应用还会把 descriptor 路径写入该文件。
模板生成的 `client.py` 使用同版 typed client（来自创建时记录的框架），并校验
SDK 清单 pin：

```sh
python3 -X utf8 -B ./client.py target  --resource 7201
python3 -X utf8 -B ./client.py read    --resource 7201 --all --output read.json
python3 -X utf8 -B ./client.py replace --resource 7201 --start 10 --end 19 --text "新的文本"
python3 -X utf8 -B ./client.py cas-demo --resource 7201
python3 -X utf8 -B ./client.py open
python3 -X utf8 -B ./client.py close   --resource 7201 --decision save
```

- `read`/`replace` 的 start/end 是 UTF-8 **字节**范围，不是 UTF-16 偏移。
- `replace` 使用目标当前文档版本；`cas-demo` 先做一次合法替换，再用旧目标重放，
  得到可见的过期 CAS 拒绝。
- 客户端不打开任意路径，也不新增 Undo/Redo/保存权限；这些仍由窗口的人机入口执行。

## 本模板已验证的范围

- 2026-12-07 在 openEuler 24.03 / GNOME X11 / Intel UHD 630 实窗：打开私有 UTF-8 稿，
  系统输入法（IBus libpinyin）选词提交中文，两次撤销复原、两次重做，保存后字节与
  预期逐字节一致，退出码 0；新进程重开同一路径，公开客户端读回与磁盘一致。
- 单篇正文上限 8 MiB；超过时业务层拒绝而不是截断。
- 未含：整篇跨稿复制粘贴、1 GiB 稿、读屏器（Orca）、多窗口、Wayland。
