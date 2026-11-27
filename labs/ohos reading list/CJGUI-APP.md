# 阅读清单

由 CJGUI 鸿蒙 SDK 建项（bundle `com.example.cjgui_reading`，ability `EntryAbility`）。

- 业务代码：`entry/reading_app/src`（包 `cjgui_reading_list_application`）
- 宿主接线：`entry/src/main/cangjie/ohos_app.cj` 只调用 `cjguiOhosConsumer*` 接缝函数
- 构建/运行：`bash <SDK>/tools/build-and-run.sh /Users/jiangxuanyang/Desktop/cangjie/labs/ohos reading list --core-profile main`
- 只读诊断：`python3 <SDK>/runtime/cjgui/skills/cjgui-app-dev/scripts/identify.py --app /Users/jiangxuanyang/Desktop/cangjie/labs/ohos reading list/entry`
