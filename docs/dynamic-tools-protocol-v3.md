# Tinycast Dynamic Tools：v3 协议与组件参考

宿主只解析 v3；工具清单必须声明 `version:3`，没有能力协商、双轨实现或回退。打包、可执行示例、
规范字段顺序和更多原生控件用法见[随包创作手册](../Resources/DynamicToolAuthoring/README.md)。

## 建树与事务

宿主发送 `hello`（`version:3`），可选 `argument` 及会话图片暂存目录 `imageMaskSourceDirectory`。
工具在五秒内发送唯一一条 `snapshot`，字段为 `type, version, presentation?, components`。
初始化确认的 `revision` 和 `structureRevision` 均为 1；后续只使用 `transaction`。
`snapshot.presentation.initialFocus` 可指定一个已启用的 `text`、`multiline`、`search` 或 `password` 输入框（主窗口正文或底栏）。
仅在输入框首次显示时生效，不能与初始子窗同时使用，也不能在事务中再次请求焦点。

```jsonl
{"type":"snapshot","version":3,"components":[{"id":"refs","type":"flow","label":"参考图 (0)","children":["empty"]},{"id":"empty","type":"label","label":"还没有图片"}]}
{"type":"transaction","id":"refs-1","baseRevision":1,"operations":[{"op":"remove","id":"empty"},{"op":"put","node":{"id":"add","type":"filePicker","label":"+","selection":"image","filePickerStyle":"compact"}},{"op":"set","id":"refs","fields":{"children":["add"]}}]}
{"type":"committed","revision":2,"structureRevision":2,"transaction":"refs-1"}
```

- `put` 写完整节点，`set` 替换指定字段（含 `children`、`layers`；`null` 清除可选字段），`remove` 只删除指定节点，
  `append` 追加 Markdown 文本或集合行。`presentation` 可在同一事务中替换；省略即原样保留，`{}` 恢复默认。
- 最终候选图全部通过校验才发布；失败返回带关联 ID、当前双版本和原因的 `rejected`，不提交任何变化。
  `baseRevision` 必须严格等于已提交版本；异步任务应通过单一写入队列串行提交。
- `revision` 每次提交递增，`structureRevision` 只在归属、拓扑和节点身份变化时递增。组件拖拽仍校验原会话、
  源、目标和两个版本；任何提交均使已经开始的拖拽过期。用户事件带当前双版本，关闭会话的 `close` 除外。
- 稳定 ID/类型且合法的输入草稿保留。未改的节点不发布新的节点值；外部尺寸变化仍可能触发布局计算，
  重新挂载的控件不保证保留平台焦点。表单及对话框不因无关的局部事务被重建。
- 深度最多四层；`row` 最多四个子组件，`section`、`flow` 和 `stack` 最多 16 个。每个节点最多一个父节点，
  图不可成环。最多 96 个组件、13 个 `image`、4 个文件选择器和 1 个遮罩；每条 JSONL 不超过 64 KiB。

## 组件

| `type` | 字段 | 交互 |
| --- | --- | --- |
| `text`、`multiline` | `label`，可选字符串 `value`、`disabled`、`showLabel`；`multiline` 另支持 `editorHeight`（64–320 点）和 `submitOnEnter` | 默认草稿随下次操作发送，不逐键发送 |
| `search` | `label`，可选字符串 `value`、`disabled` | 用户停止输入约 200ms 后发出 `change`；后端过滤并更新结果 |
| `password` | `label`，可选字符串 `value`、`disabled` | 掩码输入，只随 `activate` 发送，不进入搜索、选择、分页或变更消息 |
| `date` | `label`，必填 `value`（公历 `YYYY-MM-DD`，无时间和时区），可选 `notifyOnChange`、`disabled` | 原生日期输入；可发送 `change` |
| `toggle` | `label`，可选布尔 `value`（默认 `false`），`notifyOnChange`，`disabled` | 开关；启用 `notifyOnChange` 时发送 `change` |
| `picker` | `label`，`options: [{"id":"...","label":"..."}]`，可选 `value`、`pickerStyle: "menu"`、`notifyOnChange`、`disabled` | 默认单选组，可用原生弹出菜单；选项 1–24 个，值为选项 ID |
| `stepper` | `label`，整数 `min`、`max`（`min < max`，范围在 ±1,000,000 内），可选整数 `value`（默认 `min`），`notifyOnChange`，`disabled` | 以 1 为单位步进，每次可触发 `change` |
| `filePicker` | `label`、`selection`（`image`、`images` 或 `folder`），可选 `filePickerStyle: "compact"`、`notifyOnChange`、`disabled` | 紧凑模式只显示按钮，值类型不变；`layout` 尺寸可直接设置按钮表面 |
| `imageMask` | `label`、`maskSource: {id, path}` 或 `{id, image}`，可选 `canvasHeight`（120–640 点，默认 320）、`notifyOnChange`、`disabled` | 原生加减笔刷、套索、撤销和清除；值为会话内 PNG 路径，空选区为 `""` |
| `button` | `label`，可选 `buttonStyle: "prominent"`、`disabled` | 原生按钮，可突出主操作；点击发送 `activate` |
| `list` | 可选 `label`、`disabled`、`rows`、`emptyText`、`hasMore` | 点击行发送 `select`，包含 `row` ID |
| `grid` | 与 `list` 一样，可选 `gridColumns`（1–6，默认 3） | 网格进入同一套行事件 |
| `table` | 与 `list` 一样，另有必填 `tableHeaders`（2–6 个列标题） | `rows` 的 `title` 是首列，`cells` 必须给出其余各列的文本 |
| `metadata` | 可选 `label` 和 `metadata: [{"id":"...","label":"...","value":"..."}]` | 可选择的键值详情，最多 32 项，ID 唯一 |
| `image` | 可选 `label`、`image`（PNG/JPEG 的 Base64）、`imageHeight`（16–640 点）、`activateOnClick`、`draggable`、`accessoryAction: {id, label, symbol}` | 支持独立的原生主操作、会话内拖动与右上角辅助按钮 |
| `label` | `label` 标题，可选 `text` 纯文本说明 | 无 |
| `markdown` | 可选 `label`、`text`，支持流式追加 | 可选择文本；不加载外链图片或打开链接 |
| `progress` | 可选 `label`、`progress`、`controlSize`、`showLabel`（见下方） | 无 |
| `section`、`row`、`flow` | `children`；`section` 和 `flow` 接受可选 `label`、`dropTarget` | `dropTarget` 支持 `"images"`；还支持 `"imagesAndItems"` 同时接收图像文件与当前会话的图像组件 |
| `divider`、`spacer` | 只需 `id`、`type`；可选 `layout` | 分隔线或伸缩空白 |

### 布局与对齐

每个组件可以单独声明 `layout`。不传时保留原样。修改布局时用事务的 `set` 替换该节点的 `layout` 字段。

| 字段 | 含义 |
| --- | --- |
| `alignment` | 组件在可用宽度内的位置：`leading`、`center`、`trailing`。也可给 `section` 的子组件设默认位置。 |
| `textAlignment` | 文字对齐：`leading`、`center`、`trailing`，不影响组件位置；原生控件仍保留系统约定。 |
| `verticalAlignment` | 仅 `row`：`top`（默认）、`center`、`bottom`、`firstTextBaseline`、`lastTextBaseline`。 |
| `distribution` | 仅 `row`：`equal`（默认弹性槽位）、`leading`、`center`、`trailing`（整组靠边或居中）、`spaceBetween`（分开排列）。 |
| `spacing` | `row`、`section` 和 `flow` 的子项间距：`none`、`xs`、`sm`、`md`、`lg`、`xl`、`xxl`。 |
| `padding`、`paddingHorizontal`、`paddingVertical` | 使用同一套间距值，单轴内边距优先于统一内边距。 |
| `width`、`minWidth`、`maxWidth`、`minHeight` | `fit` 贴合内容，`fill` 填充可用宽度；尺寸为整数点，宽度最多 1600（`maxWidth` 至少 1），最小高度最多 800。 |
| `height` | 仅 `section`、`flow`。64–800 点的可滚动区域，包含内边距但不含标签。不能与 `minHeight` 并用。 |
| `surface` | `flat` 无装饰、`bordered` 实线边框、`dashed` 虚线边框。分组的轮廓只包围子项区域。 |

例如，聊天消息可以分别用独立的 Markdown 组件展示。给用户消息设置 `alignment: "trailing"`、
`textAlignment: "leading"` 和 `maxWidth: 380`，在从左到右的界面中即可让消息靠右而文字左对齐。
横排里也可以用 `spacer` 把相邻控件推向两边。

对 `text` 和 `multiline`，在组件声明 中设置 `showLabel: false` 可隐藏输入框上方的标题；
必填的 `label` 仍用作辅助功能名称，并在输入为空时显示为占位提示（包括设置了 `editorHeight` 的 `multiline`）。
省略 `showLabel` 时继续显示标题。

`multiline` 可用 `submitOnEnter: true` 启用回车提交：`activate` 的 `source` 为输入框 ID，`values` 包含当前草稿。
Shift+Enter 换行，确认输入法候选或长按回车的重复事件不会发送 `activate`。默认保持原生编辑行为。

原生多行草稿不按字节截断。若包含所有值及元数据的事件在 JSON 编码后超过 64 KiB，Tinycast 保留草稿、提示缩短输入，不发送该事件。声明中的文本 `value` 和启动 `argument` 仍各限 8 KiB。

`multiline` 可在组件声明 中用 `notifyOnChange: true` 启用 200 ms 防抖的
`change`；换视图后丢弃待发事件。菜单式 `picker` 和 `stepper` 可用
`labelPlacement: "above"` 将标签置于原生控件上方，不改变值或事件。

`progress` 为 `0...1` 时显示进度条，省略时由 Tinycast 播放原生圆形 spinner，无需逐帧更新。
`controlSize` 接受 `mini`、`small`、`regular`、`large`、`extraLarge`，省略则沿用系统控件尺寸。
`showLabel` 默认为 `true`，设为 `false` 只隐藏可见标签，仍为辅助功能保留 `label`（未提供时为 `Progress`）。
进度控件的这两个选项修改时要发送更高 `revision` 的组件声明。例如，把以下组件放入 `components`，
即可在右侧显示「小转圈 + AI 正在思考…」：

```json
[
  {"id":"thinking","type":"row","children":["spinner","status"],
   "layout":{"verticalAlignment":"center","distribution":"trailing","spacing":"sm"}},
  {"id":"spinner","type":"progress","label":"等待回答","controlSize":"small","showLabel":false},
  {"id":"status","type":"label","label":"AI 正在思考…"}
]
```

`list`、`grid` 的行接受 `id`、`title` 和可选 `subtitle`、`symbol`；列表还支持尾部 `accessory` 文本。
集合为空时显示 `emptyText`（默认 `No results`）；当 `hasMore: true` 时显示 **Load More**，点击发送
`loadMore`，后端更新行与 `hasMore`。集合最多 256 行，行 ID 唯一。

原生控件的配色、字体、间距和焦点行为由 Tinycast 负责；协议不传 HTML、任意样式或系统权限。每个视图
最多 13 个图片组件；每张原始数据最多 40 KiB、长宽各最多 4096 像素，
整条 JSONL 仍最多 64 KiB。宿主按展示需要缩小解码。视频、音频、大型媒体及 Markdown 内嵌远程图片目前不支持。

本地选择、图像来源限制、EXIF 对齐、遮罩生命周期和兼容写法见[随应用发布的创作手册](../Resources/DynamicToolAuthoring/README.md#choose-files-or-folders)。

`accessoryAction` 允许在组件声明 中声明辅助按钮，不计入组件数量。辅助 ID 不可和组件或其他辅助 ID 重复。
鼠标悬停或键盘／VoiceOver 聚焦时显示。点击发出普通 `activate`，`source` 为辅助 ID，主按钮仍使用图片 ID。

组件拖放使用 `drop`，其中 `source` 为目标组件，`dragSource` 为来源组件 ID，不含 `paths`；`values` 不含密码。
仅接受同一会话且同一视图修订号的拖动，不移动来源。后端自行将来源 ID 映射到原始数据。
字段顺序和兼容写法见[创作手册](../Resources/DynamicToolAuthoring/README.md#drag-an-image-component-within-a-session)。

### 原生模态子窗口

`presentation.dialog` 打开原工具窗口拥有的原生子窗，使用系统标题栏和关闭按钮。父窗继续接收事务，但不能操作；两个窗口共用同一会话及组件图。
字段顺序为 `id, title, width, height, roots, footer?, apply?, resizable?, fillRoot?`；`roots` 和可选 `footer` 引用不属于父窗口的顶层组件。
系统关闭按钮、Esc 或 ⌘W 发出 `dismissDialog`，`source` 为对话框 ID，带当前双版本，不带 `values`。关闭父窗同时结束对话框和会话。
子窗口的遮罩在 `apply` 指定的普通按钮激活时才导出；丢弃草稿时不导出。详情见[创作手册](../Resources/DynamicToolAuthoring/README.md#files-masks-and-modal-dialogs)。

`resizable:true` 启用系统边缘／角调整大小；`width`、`height` 仅决定打开时的内容尺寸，同 ID 的可调整窗口不会因事务重置尺寸。调整大小不发工具事件，默认仍为固定大小。
`fillRoot` 必须是 `roots` 中的一个 ID，不能指向页脚或后代。它按根节点顺序占据其他根和固定页脚之外的剩余视区。
作为 `fillRoot` 的 `image` 忽略 `imageHeight` 和布局尺寸限制，保留标签和内边距，等比居中、不裁剪。文件图像可按实际视口及屏幕缩放异步升级位图，长边仍不超过 2560 px，升级期间保留旧位图。内联与路径来源均可用。

`image` 可用 `imageSource: {id, path}` 代替内联图像。源文件须在会话暂存目录内，
或由会话内的选择器或拖放批准。原始字节不进入 JSONL。非 `fillRoot` 的图像仍按 `layout.maxWidth` 和 `imageHeight` 的较大值两倍解码，
最长边不超过 2560 像素。安全限制与字段顺序见[创作手册](../Resources/DynamicToolAuthoring/README.md#images-and-dragdrop)。

遮罩编辑器支持重做、以源图像像素为单位的画笔直径、缩放及平移。快捷键只作用于聚焦的
画布，输出仍为二值 Alpha 遮罩。按键和手势见[创作手册](../Resources/DynamicToolAuthoring/README.md#edit-an-image-mask)。
