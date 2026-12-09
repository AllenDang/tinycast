# Tinycast Dynamic Tools: v2 协议与组件参考

这是 [Tinycast 动态工具](dynamic-tools-proposal.md) 的唯一协议版本，支持布局、表单和多组件更新。
Tinycast 只渲染原生界面、处理显示状态并转发事件；业务数据、任务状态和行为由工具后端持有。
可运行样例：[Report Composer](../Examples/DynamicTools/Composer.tinycast-tool)（Node.js）和
[Resource Gallery](../Examples/DynamicTools/Gallery.tinycast-tool)（Python），都不联网。
竞品能力及尚未覆盖的条目见[对齐清单](dynamic-ui-parity.md)。

## 版本与视图

在 `tool.json` 中声明 `"version": 2`。Tinycast 发送 `{"type":"hello","version":2}`，后端应发送
`{"type":"view","version":2,"revision":1,"components":[...]}`。宿主拒绝其他版本。

v2 允许发新的完整 `view`，从而增加、删除和重新排列组件。`revision` 是正整数，每次完整视图替换须增大。
同 ID、同类型的输入在没有显式初值且原值仍合法时保留当前草稿；显式初值会覆盖草稿。布局调整仍使用原窗口。
后端字段更新不会反过来生成用户事件。

```json
{
  "type": "view",
  "version": 2,
  "revision": 1,
  "components": [
    {"id":"settings","type":"section","label":"Report settings","children":["controls","run"]},
    {"id":"controls","type":"row","children":["details","copies"]},
    {"id":"details","type":"toggle","label":"Show details","value":false,"notifyOnChange":true},
    {"id":"copies","type":"stepper","label":"Copies","min":1,"max":5,"value":2},
    {"id":"run","type":"button","label":"Build Report"},
    {"id":"status","type":"label","label":"Status","text":"Ready"}
  ]
}
```

组件数组是平的：`section` 和 `row` 通过 `children` 按顺序引用其他组件的 ID。未被引用的组件按数组顺序
成为根节点。每个组件只能有一个父节点，不得循环引用；最多 48 个组件，布局深度最多四层，`row` 最多
四个子组件，`section` 最多 16 个子组件。

## 组件

| `type` | 字段 | 交互 |
| --- | --- | --- |
| `text`、`multiline` | `label`，可选字符串 `value`，可选 `disabled` | 草稿随下次按钮、列表或离散控件事件送给后端；不逐键发送 |
| `search` | `label`，可选字符串 `value`、`disabled` | 用户停止输入约 200ms 后发出 `change`；后端过滤并更新结果 |
| `password` | `label`，可选字符串 `value`、`disabled` | 掩码输入，只随 `activate` 发送，不进入搜索、选择、分页或变更消息 |
| `date` | `label`，必填 `value`（公历 `YYYY-MM-DD`，无时间和时区），可选 `notifyOnChange`、`disabled` | 原生日期输入；可发送 `change` |
| `toggle` | `label`，可选布尔 `value`（默认 `false`），`notifyOnChange`，`disabled` | 开关；启用 `notifyOnChange` 时发送 `change` |
| `picker` | `label`，`options: [{"id":"...","label":"..."}]`，可选字符串 `value`（选项 ID，默认第一项），`notifyOnChange`，`disabled` | 原生单选组；选项 1–24 个，ID 唯一 |
| `stepper` | `label`，整数 `min`、`max`（`min < max`，范围在 ±1,000,000 内），可选整数 `value`（默认 `min`），`notifyOnChange`，`disabled` | 以 1 为单位步进，每次可触发 `change` |
| `button` | `label`，可选 `disabled` | 点击发送 `activate` |
| `list` | 可选 `label`、`disabled`、`rows`、`emptyText`、`hasMore` | 点击行发送 `select`，包含 `row` ID |
| `grid` | 与 `list` 一样，可选 `gridColumns`（1–6，默认 3） | 网格进入同一套行事件 |
| `table` | 与 `list` 一样，另有必填 `tableHeaders`（2–6 个列标题） | `rows` 的 `title` 是首列，`cells` 必须给出其余各列的文本 |
| `metadata` | 可选 `label` 和 `metadata: [{"id":"...","label":"...","value":"..."}]` | 可选择的键值详情，最多 32 项，ID 唯一 |
| `image` | 可选 `label` 和 `image`（PNG/JPEG 原始数据的 Base64 字符串） | 只显示数据，不读取本地路径或远程 URL |
| `label` | `label` 标题，可选 `text` 纯文本说明 | 无 |
| `markdown` | 可选 `label`、`text`，支持流式追加 | 可选择文本；不加载外链图片或打开链接 |
| `progress` | 可选 `label`、`progress`（`0...1`，省略表示不定进度） | 无 |
| `section`、`row` | `children`，只有 `section` 可提供 `label` | 原生分组或横向布局 |
| `divider` | 只需 `id`、`type` | 无 |

`list`、`grid` 的行接受 `id`、`title` 和可选 `subtitle`、`symbol`；列表还支持尾部 `accessory` 文本。
集合为空时显示 `emptyText`（默认 `No results`）；当 `hasMore: true` 时显示 **Load More**，点击发送
`loadMore`，后端更新行与 `hasMore`。集合最多 256 行，行 ID 唯一。

原生控件的配色、字体、间距和焦点行为由 Tinycast 负责；协议不传 HTML、任意样式或系统权限。每个视图
最多四个图片组件，每张原始数据最多 40 KiB、长宽各最多 4096 像素，宿主按展示需要缩小解码。视频、音频、
大型媒体及 Markdown 内嵌远程图片目前不支持。

## 事件和更新

`activate`、`select`、`change`、`loadMore` 都带当前 `revision`、组件 `source` 与表单 `values` 快照。
文本、日期与选项 ID 是 JSON 字符串，开关是布尔，步进值是整数。密码只在显式的按钮 `activate` 里出现；
它仅为掩码显示，工具后端仍会收到明文。搜索只做防抖，后端应自行丢弃同一 `revision` 下的过时异步结果。例如：

```json
{"type":"change","revision":1,"source":"details","values":{"details":true,"copies":2}}
```

后端可用 `revision` 忽略已经换页的事件。发送 `update` 或 `batch` 时必须带目标视图的 `revision`。
目标比当前版本旧时，Tinycast 忽略更新；目标缺失或尚未发布时是协议错误。`update` 仍可只修改一个组件；
`batch` 最多包含 32 条，按顺序校验，任何一条不合法都不提交该批次。

```json
{
  "type":"batch",
  "revision":1,
  "updates":[
    {"target":"status","op":"replace","text":"Working"},
    {"target":"run","op":"replace","disabled":true}
  ]
}
```

`replace` 可更新目标组件允许的 `label`、`text`、`rows`、`progress`、`disabled`、`value`、`options`、
`emptyText`、`hasMore`、`metadata` 或 `image`；
未提供字段不变。选择器换选项时，同一更新可提供显式的合法 `value`；如果旧草稿失效而后端没有提供初值，
显示新选项的默认值。`append` 用于给 Markdown 追加文本，或给集合追加 `rows`。要改列、组件类型、布局
或清除某个可选字段，
请发送完整的下一版 `view`。每行仍限制 64 KiB，文本输入每项 8 KiB，Markdown 累积上限 256 KiB。
