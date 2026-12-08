# CJGUI Linux 开发预览

在有 Vulkan 驱动的 Linux X11 会话中使用。需要仓颉 1.1.3、Python 3.11+、
`cc`、`ar`、`flock`、`pkg-config` 及以下开发库。

```bash
pkg-config --exists vulkan xcb x11 x11-xcb xkbcommon freetype2 harfbuzz fontconfig libpng libjpeg dbus-1
sha256sum -c manifest.sha256
```

在解包目录下创建并构建轻量应用和打印预设混合工作区。

```bash
export CJGUI_CANGJIE_TOOLCHAIN="/实际工具链/envsetup.sh"
creator="$PWD/framework/cjgui/platforms/linux/scripts/create_linux_application.sh"
"$creator" ui-only "$PWD/Starter App"
"$creator" mixed-form "$PWD/Print Preset App"
(cd "Starter App" && ./run.sh build && ./run.sh run)
(cd "Print Preset App" && ./run.sh build && ./run.sh run -- \
  --collaboration --ui-document "$PWD/打印预设界面.cjgui")
```

混合工作区中，卡片 A/B 的手写控件、运行时生成控件和本地客户端编辑各自的打印预设。
生成应用的 README 说明如何打开和保存界面文档。需要从外部查询和修改时，用启动输出的
`DESCRIPTOR_PATH` 运行生成应用中的 `python3 client.py "$descriptor" inspect`。
SDK 带同版 Python 客户端和显式双目标协议，见 [生成编辑](framework/cjgui/shared_operation_core/GENERATED_EDITING.md)
与 [文档客户端](framework/cjgui/shared_operation_core/DOCUMENT_CLIENT.md)。

单窗文档工作台把一份显式授权的 UTF-8 文件交给共同文档 owner（正文、版本、撤销历史
与文件绑定都在 `CjguiTextDocumentWorkspace`，窗口只是投影），并带同版公开客户端。

```bash
"$creator" document-workbench "$PWD/Document Workbench"
# 规则集编辑器（共享 CjguiRuleSetEditingDomain）
"$creator" rule-set "$PWD/Rule Set"
# F6 视觉状态卡（渐变/动画/矢量徽章 + 相位断言）
"$creator" visual-card "$PWD/Visual Card"
echo "A|$PWD/样稿.txt" > "Document Workbench/workbench.cfg"
(cd "Document Workbench" && ./run.sh build && ./run.sh run)
```

应用打开时打印 descriptor；在应用目录用 `python3 client.py read --resource 7201 --all`
可读同一份正文和版本，`replace` 按 UTF-8 字节范围作局部替换。授权文件、阅读模式、
保存退出与关闭决策的说明随应用复制。

原型宿主可用同一可执行文件运行外部声明的 v2 多窗口项目。复制模板后在自己的项目
目录编辑数据和界面文件，或从运行中的公开区域目标修改界面。

```bash
"$creator" prototype-host "$PWD/Prototype Host"
cp -R "Prototype Host/prototype-templates/workspace" "$PWD/External Project"
(cd "Prototype Host" && ./run.sh build --jobs 2 && ./run.sh run -- \
  --project "$PWD/../External Project" --collaboration)
```

[原型宿主操作、保存和公开连接说明](framework/cjgui/examples/prototype_host_app/linux/README.md)随应用复制。

每个应用的构建输入、日志和回执都在自己的 `.cjgui/linux`。
正常构建选择本包中的 Linux 生产源。更改源码后用 `./run.sh build` 重新获得执行回执。
用 `./run.sh package "/独立目录/Preview.tar.gz"` 生成已构建应用的运行包。运行包携带仓颉
运行库，目标 Linux 系统提供 X11/Vulkan 等系统库。可用 `./run.sh clean` 清理应用编译缓存。
参阅 [构建与隔离说明](framework/cjgui/platforms/linux/APPLICATION_TOOLS.md)。

`source-lock.json`（format 2）记录发布源闭包的原文件 SHA-256。
`source-manifest.json` 和 `manifest.sha256` 记录交付字节。验证过的 Linux 目标见本次交付报告。
原型宿主的起始页和项目路径栏可手动输入目录，也可在 X11 桌面会话中通过“浏览…”使用系统目录选择。
浏览需要会话 D-Bus 和 XDG FileChooser 3 或更新版本。Wayland、硬件 Vulkan 和系统输入法覆盖取决于独立平台验收。

启动应用的 X11 会话有 AT-SPI 服务时，可用系统客户端从桌面发现 CJGUI 的窗口并操作已支持的控件。普通应用的编辑结果仍由表单和项目自身读取与提交。
