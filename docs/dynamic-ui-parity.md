# Dynamic UI：Alfred 6 / Raycast 2 对齐清单

对照的是 Alfred 6 的 Alfred UI Toolkit，以及 Raycast 2 可供第三方使用的扩展视图。Raycast 内置 AI Chat、
Glaze 的独立应用生成、两家的服务侧集成都不等同于 UI API。竞品源码实例和证据边界见
[动态 UI 竞品研究](dynamic-ui-research.md)。当前 Tinycast 字段见 [v2 协议](dynamic-tools-protocol-v2.md)。

对齐的目标是**能实现同类工具**，不是兼容 `.alfredui`、运行 React 扩展，或让宿主接管工具的业务逻辑。
工具可以选任意语言；界面、用户事件及显示用状态由协议定义，任务、IO、持久化和业务导航由后端决定。

| 能力 | Alfred 6 | Raycast 2 扩展 | Tinycast 当前覆盖 |
| --- | --- | --- | --- |
| 表单输入 | 文本、密码、多行、复选框、选择器 | `Form` 有文本、密码、多行、复选框、日期、下拉、标签和文件选择器 | 文本、多行、密码、开关、原生单选、整数步进、日期。尚无原生文件、下拉、标签选择器及组件级错误展示。 |
| 搜索与筛选 | `typingstopped` 可触发脚本，结果更新后可重绘数据视图 | `List` / `Grid` 支持内置过滤、受控搜索、节流、下拉筛选和分页 | 搜索控件做 200ms 防抖，由后端过滤；可组合现有选择器。显式加载下一页与追加行已支持，不做自动到底加载。 |
| 列表、网格、表格 | `dataview` 有列数、模板与选中项事件，也能渲染自定义单元格 | `List` / `Grid` 有组、缩略图、附件和动作 | `list`、`grid`、`table` 共享行事件；支持空态、SF Symbol、标题和副标题，表格使用显式列和文本单元格。尚无组、任意单元格模板、排序和多选。 |
| 详情与预览 | `markdownarea`、`imageview`、可自定义布局 | `Detail` / `List.Item.Detail` 有 Markdown、结构化元数据、链接和标签，也有 Quick Look 动作 | Markdown、独立元数据组件、普通行布局可组成详情面板；支持 PNG/JPEG 数据预览。尚无 Quick Look、长视频、大图或多媒体资源协议。 |
| 布局、导航与弹层 | 叠放、边界、网格、行列、表单和 Flex 布局；窗口和子表单 | 宿主视图组件和 `push` / `pop` 页面栈 | 独立窗口、行／纵向分组、后端推动整页替换并保留有效输入。尚无通用网格布局、子表单、宿主导航栈、工具级窗口尺寸配置。 |
| 动作与键盘 | 组件事件、快捷键、脚本结果与 JSON 动作 | `ActionPanel`、动作角色、快捷键、`SubmitForm` 和宿主动作 | 按钮、选择、离散控件变更、防抖搜索和分页事件。没有工具定义的动作面板或键盘快捷键；不会执行后端提供的任意指令。 |
| 生命周期及显示通道 | 面板内或独立窗口，Pulse、窗口事件、WebKit 组件 | 启动器视图、无视图命令、菜单栏命令和部分后台刷新 | 只做独立窗口和显式启动；关窗会通知后端并结束会话。业务定时器留在后端。菜单栏小工具、嵌入 WebKit 不在本阶段。 |

## 落地顺序

1. **资源浏览器这一批**：搜索、分页、网格、表格、元数据、图片、密码、日期。用离线
   [Resource Gallery](../Examples/DynamicTools/Gallery.tinycast-tool) 验证大部分浏览路径。
2. **表单和键盘操作**：文件选择（只返回用户选择，不替后端读取）、单选下拉、标签多选、字段级错误，
   以及工具定义的动作面板、快捷键与返回事件。先定事件和焦点模型，再做交互密集的工具。
3. **复杂内容和表面**：独立媒体资源引用与 Quick Look/音视频预览；再评估可复用的单元格布局、子窗口、
   菜单栏。WebKit 若进入范围，必须先设计网络及脚本隔离，不作为绕过原生组件的默认渲染器。

来源：[Alfred UI 组件][alfred-components] · [Alfred 布局][alfred-layouts] · [DataView][alfred-data] ·
[Alfred 事件][alfred-events] · [WebKit 组件][alfred-web] · [Raycast List][raycast-list] ·
[Grid][raycast-grid] · [Form][raycast-form] · [Detail][raycast-detail] · [Actions][raycast-actions] ·
[Navigation][raycast-navigation] · [Menu Bar Commands][raycast-menu]

[alfred-components]: https://www.alfredapp.com/help/alfredui/components/
[alfred-layouts]: https://www.alfredapp.com/help/alfredui/layouts/
[alfred-data]: https://www.alfredapp.com/help/alfredui/components/dataview/
[alfred-events]: https://www.alfredapp.com/help/alfredui/events/
[alfred-web]: https://www.alfredapp.com/help/alfredui/components/webkitview/
[raycast-list]: https://developers.raycast.com/api-reference/user-interface/list
[raycast-grid]: https://developers.raycast.com/api-reference/user-interface/grid
[raycast-form]: https://developers.raycast.com/api-reference/user-interface/form
[raycast-detail]: https://developers.raycast.com/api-reference/user-interface/detail
[raycast-actions]: https://developers.raycast.com/api-reference/user-interface/actions
[raycast-navigation]: https://developers.raycast.com/api-reference/user-interface/navigation
[raycast-menu]: https://developers.raycast.com/api-reference/menu-bar-commands
