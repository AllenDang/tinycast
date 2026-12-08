# Tinycast 动态小工具：调研结论与实现提案

**状态：提案，尚未实现。** 调研日期：2026-12-08。本文根据官方发布说明和开发文档整理，
不代表对竞品进行了实机或性能测试。下文的类型名、文件格式和交互细节是设计建议，不是已发布 API。

## 结论

在 Tinycast 现有面板内，用版本化 JSON 描述工具的输入、结果和动作，由宿主渲染原生 SwiftUI。
**借 Alfred 的创作方式、Raycast 的面板交互、Glaze 的低创作门槛，但不复制它们的整个运行平台。**
先用 JSON 格式化和 CSV 检索验证两条完整工作流，再冻结 v1 格式。

## 竞品调研

### Alfred 6：Alfred UI Toolkit

[Alfred 6 发布说明][alfred-release]把 Alfred UI Toolkit 列为新功能。它是 JSON 驱动、事件驱动的原生
AppKit 工具箱：`.alfredui` 包中的 `ui.json` 声明界面，宿主直接解析，不需要编译。
[组件][alfred-components]支持文本输入、选择器、数据视图、进度、图片等，也可嵌入 WebKit。
界面既能[在 Alfred 内打开，也能独立开窗][alfred-workflow]。

[事件][alfred-events]可以响应按下按钮、值变化、停止输入等行为；[动作][alfred-actions]既可以直接
更新界面，也可以调用脚本，脚本的输出会被解析为 JSON 动作。这和更早的
[Script Filter][alfred-script-filter]不同：后者主要让脚本动态产生搜索列表，不是通用界面工具箱。

**借鉴：** 文件即定义、宿主渲染、事件和数据有明确的结构。首版不照搬任意布局、多窗口、后台轮询
或组件级脚本绑定。

### Raycast 2：扩展视图

Raycast 扩展用 React/TypeScript 描述交互。公开 API 有 [List][raycast-list]、[Form][raycast-form]、
[Detail][raycast-detail]、[Actions][raycast-actions] 和[页面导航][raycast-nav]。例如 List 支持宿主
筛选，也能让扩展接管查询回调。声明式扩展视图并不是 2.0 才出现；
[官方技术说明][raycast-architecture]区分了旧版扩展架构和 2.0 的跨平台重写，并说明 Node 随 2.0
打包。不要把 2.0 的底层改动当成 Tinycast 实现动态视图的前提。

**借鉴：** 少量用途明确的视图、键盘优先、动作紧挨结果。Tinycast 不因此引入 React、Node 或 WebView。

### Glaze：独立桌面应用的创作体验

[Glaze][glaze] 是 Raycast 团队的另一条产品路线：通过对话生成能独立运行的桌面应用，也有可视化编辑
和分享能力。它不是 Raycast 扩展视图 API 的另一种写法。

**借鉴：** 提供模板、文档、即时预览和可校验的文件格式，让用户或外部 AI 都能生成工具定义。
Tinycast 不需要内置在线生成服务，也不生成独立应用。

## Tinycast 首版范围

- **创作：** 在设置 → 小工具里从模板创建，或粘贴、导入 `.tinycast-tool.json`；先校验和预览，再保存。
  修改定义不需要重启 Tinycast。支持单独导出工具定义，不随之导出输入、结果或授权。
- **使用：** 启动器只搜索工具名称等元数据，不执行工具。`↵` 进入工具，`⌘K` 展示可用动作，`Esc` 从
  工具首页回到刚才的启动器搜索。详情若由列表进入，先返回列表。
- **界面：** 表单收集输入；可搜索列表展示多条结果；详情显示文本或结构化字段。固定布局、复用现有
  面板和设计系统，只支持宿主认识的动作，例如复制选中结果。
- **计算：** 只允许枚举中已有的本地纯计算。实时计算以用户主动输入为数据来源，不自动读剪贴板、文件
  或选中文本。不执行任意脚本、不联网、不做后台任务，也不恢复已退役的 Snippets、Quicklinks 或 Emoji。

### 两个垂直样板

| 样板 | 工作流 | 要验证的问题 |
| --- | --- | --- |
| JSON 格式化 | 粘贴文本 → 格式化结果或解析错误 → `⌘↵` 复制结果 | 表单焦点、实时计算、错误展示、复制 |
| CSV 检索 | 粘贴 CSV → 筛选结果 → 查看或复制选中行 | 异步刷新、稳定行 ID、列表和详情来回导航 |

时间戳转换可作为第三个样板：同一输入展示本地时间、UTC 和 ISO 8601，用来验证现有组件的复用能力。
不要为每个内置转换新做一个 SwiftUI 页面。

### 定义格式草案

```json
{
  "version": 1,
  "id": "com.example.json-format",
  "name": "JSON 格式化",
  "view": "form",
  "fields": [{ "id": "source", "type": "multiline", "label": "JSON" }],
  "compute": { "on": "change", "operation": "json.prettyPrint", "input": "source" },
  "result": "detail",
  "actions": [{ "type": "copyResult", "title": "复制结果" }]
}
```

`json.prettyPrint` 是宿主实现的纯操作，不是命令字符串。首版拒绝不支持的版本、操作、动作或字段引用，
并限制定义大小、输入大小和结果行数。预览和正式使用共享同一套校验及渲染逻辑。
纯操作能覆盖一批离线工具，但不等于可编程工具平台；不要把配置格式逐步扩成一门脚本语言。

## 接入现有架构

- **所有权：** 建议放在 `Tinycast/Features/Tools/`。定义、校验和纯计算保持 Foundation-only。
  `ToolStore` 按 bundle identifier 隔离持久化；`ToolSession` 保存当前输入、结果与任务；`ToolCoordinator`
  处理进入、退出和动作。由 `AppCore` 持有长期对象并在 `start()` 接线。输入和结果不进入持久化或备份。
- **启动器：** 小工具使用独立的 `AppEntry.Kind`；`AppIndex.publishEntries()` 和 `LauncherList.rows`
  用相同的分区顺序，避免排序和选中索引错位。现有自定义 Shell 命令保持原样。全局快捷键可后续接入；
  稳定工具 ID 不应随重命名或编辑而变化。
- **面板：** `ToolScreen` 接入 `PaletteScreen`，不纳入主面板的 Tab 模式轮转。渲染、高亮、`↵` 与 `⌘K`
  共用同一份可选行；列表刷新优先按稳定 ID 恢复选中项，找不到时再钳制索引。退出工具时恢复此前的
  启动器查询和选中项。表单必须让文本编辑和 IME 优先处理自身按键；菜单打开时不靠让搜索框失焦来冻结输入。
  `PaletteWindowController` 仍独占面板尺寸；不改 `EdgeDissolve` 和 `ThinScrollbar`。
- **任务：** 重计算移出主线程；新输入、离开页面或隐藏面板时取消旧任务，并在提交结果前验证会话和本次
  请求身份。仅取消任务不够：已结束或不响应取消的旧计算也不能覆盖新结果。

相关项目文档：[架构](architecture.md) · [启动器](launcher.md) · [面板](palette.md) · [UI](ui.md) ·
[自定义命令](custom-commands.md) · [开发与测试](development.md)。

## 后续阶段：可编程工具

先验证隔离方案，再选运行时。最小接口是：后端接收结构化事件，返回结构化的行、详情或错误；宿主校验
返回值并继续控制界面。首个可编程版本只在用户显式运行时执行，不因输入、搜索、导入或预览自动启动脚本。
现有 `ShellCommandRunner` 以用户环境运行命令，不能作为隔离边界。没有验证出能限制访问、超时、取消和
输出大小的方案，就不开放第三方脚本。文件和网络访问另行设计，默认关闭；导入不能授予权限。

## 首版验收

- 用手写定义创建两个样板。不改 Swift、不重启 Tinycast，修改后的定义可重新预览。
- Foundation-only 测试覆盖解码、版本和引用校验、大小限制、纯计算及动态行映射。
- UI 测试覆盖键盘往返、中文输入法确认、`⌘K` 与 `↵` 指向当前行；快速输入、切页或关闭面板后，旧结果
  不会覆盖新状态。
- 导入、启动器查询和打开面板均不执行脚本、不访问网络；发布前用既有启动器性能基线做对照。

[alfred-release]: https://www.alfredapp.com/blog/announcements/alfred-6-is-here/
[alfred-components]: https://www.alfredapp.com/help/alfredui/components/
[alfred-workflow]: https://www.alfredapp.com/help/workflows/user-interface/alfredui/
[alfred-events]: https://www.alfredapp.com/help/alfredui/events/
[alfred-actions]: https://www.alfredapp.com/help/alfredui/actions/
[alfred-script-filter]: https://www.alfredapp.com/help/workflows/inputs/script-filter/
[raycast-list]: https://developers.raycast.com/api-reference/user-interface/list
[raycast-form]: https://developers.raycast.com/api-reference/user-interface/form
[raycast-detail]: https://developers.raycast.com/api-reference/user-interface/detail
[raycast-actions]: https://developers.raycast.com/api-reference/user-interface/actions
[raycast-nav]: https://developers.raycast.com/api-reference/user-interface/navigation
[raycast-architecture]: https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast
[glaze]: https://www.raycast.com/blog/meet-glaze
