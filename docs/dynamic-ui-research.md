# 动态 UI 竞品研究：Alfred 6、Raycast 2 与 Glaze

调研日期：2026-12-08。证据来自官方手册、SDK、技术文章，以及版本固定的公开示例源码。Alfred 工作流包仅
下载并静态读取，Raycast 扩展源码也未执行；本文不声称实机测到关闭、失焦、进程退出时的行为或性能。
Tinycast 的设计见[动态小工具提案](dynamic-tools-proposal.md)。

## 先分清三件事

| 路线 | 谁产出什么 | 运行表面 | 实时数据怎么到界面 |
| --- | --- | --- | --- |
| Alfred 6 Alfred UI | 工作流作者写 `.alfredui` JSON，按需搭配脚本；JSON 是可供 AI 生成的格式，但官方工具箱本身不等于 AI 应用生成器 | 同一 Workflow 对象可在 Alfred 内展示，也能用 **Launch Externally** 独立打开 | 原生组件、事件、变量、JSON 动作；脚本可异步返回动作，也可用 Pulse 周期更新 |
| Raycast 2 扩展 SDK | 作者写 TypeScript/React 扩展，发布物是 Raycast 扩展 | `view` 命令进入 Raycast 视图栈；另有 `no-view`、`menu-bar` | 扩展用 JS 状态和事件描述视图；流式模型 API 可返回增量，由扩展决定呈现 |
| Raycast 2 内置 AI | Raycast 自己实现，用户输入问题而不是生成应用 | Quick AI 留在 Root Search 窗口；AI Chat 是独立工作区 | 都能流式回答；可以从 Quick AI 把对话和上下文交接给 AI Chat |
| Glaze | AI Agent 根据自然语言生成和修改应用源代码，构建可运行应用 | 默认有自己的窗口和 Dock 图标；可做多窗口、浮动、无边框等 | 应用有 UI 与后端；Glaze 提供可授权的运行时 AI 能力，含流式文本和生图 |

**窗口归属、会话寿命、创作方式是三个独立选择。** Raycast Quick AI 反例说明「流式」不必等于「独立窗口」；
独立窗口本身也不保证关窗后请求继续。Tinycast 的 Ask 选独立窗口，是因为要保留、找回并接着看结果；
不是因为协议用了 streaming，也不是因为要生成另外一个应用。

## Alfred 6：从包到原生窗口，再到真实流式问答

### 格式和更新契约

[Alfred UI Toolkit][alfred-toolkit] 是 Alfred 6 新增的原生工具箱。Workflow 的 Keyword 或 Hotkey 进入
[Alfred UI 对象][alfred-object]，后者加载 `.alfredui` 包的 `ui.json`。窗口、组件树、布局与稳定 ID
由定义描述；[变量][alfred-variables]可绑定上游参数，也可显式标为持久化或暴露给脚本。
`preload`、`launched`、`quit`、`actioned`、`typingstopped` 等[事件][alfred-events]负责触发动作。

[脚本动作][alfred-actions]不是 UI 树：脚本返回 JSON 动作，宿主再按 ID 应用[更新][alfred-update]。
`async: true` 让脚本在后台完成后才处理返回，不等于将脚本 stdout 每段直接送进视图。
[Pulse][alfred-pulse]单独提供周期脚本；背景 Pulse 不能直接取控件值，但可读变量，其输出可更新组件、
修改周期或把 `interval` 置为 0 停止。外部窗口还定义了尺寸、缩放等[窗口属性][alfred-window]。

同一份 UI 可选 `Open within Alfred` 或 `Launch Externally`，面板内还可以选择是否堆栈返回。
**这验证了展示位置不必由工具逻辑决定**，但文档没有保证所有外部窗口关闭后作业都会继续运行。
早期 [Script Filter][alfred-script-filter] 只解决脚本生成候选结果，并不是这种组件和窗口模型。

### 官方实例：Brain Outsourcing 26.1

[Gallery][alfred-brain] 的 [26.1 发布包][alfred-brain-package]包含 `chatwindow.alfredui`、脚本和 `info.plist`。
包内 `External` 复选框的默认值是 `true`，显示文案是 `Open in a separate window`；同一个定义也能在
Alfred 内运行。默认入口关键字是 `chat`，还可绑热键。这是 Alfred 对 Tinycast Ask 最直接的参考。

实际响应链路：

1. `ui.json` 定义输入框、历史列表和回答区域；提交动作先运行 `prepare-for-streaming`，再异步运行
   `submit-prompt`，并给回答区域追加占位内容。
2. `submit-prompt` 用 OpenAI 兼容格式发 `stream: true` 请求，将原始流写到工作流缓存 `stream.txt`，
   另记进程号。`prepare-for-streaming` 将 Pulse 从停用切到 `0.1` 秒，使用 delay 模式。
3. `loop-chat` 周期读取流、解析已到达的内容，以 `replacelast` 替换当前回答段。结束时保存聊天记录；
   显式中断的路径也会保存已生成的部分。`end-streaming` 负责终止本地进程、清理流文件并停止 Pulse。
4. 侧栏通过读取聊天文件构建历史列表。这是样例自身的恢复策略，不是 Alfred UI 自动替所有工具保存会话。

这证明了通用定义可以接上真实流，不只是静态表单。**不照搬传输方式**：Tinycast 有进程内流式传输，
不需要把 SSE 写临时文件再读回，也不该用一个工作流级的流文件和 PID 作为多会话身份。

另两个官方样例展示不同类型的动态性：[Timers 26.2][alfred-timers] 使用外部窗口，Pulse 更新活动计时器，
没有活动计时器时停用；[Try Alfred UI 26.2][alfred-preview] 也是外部窗口，`render` 脚本解析 JSON 文本，
按 ID 更新预览区并请求重新布局。它说明**创作预览**和**工具运行**可以是两条不同路径。

## Raycast 2：扩展渲染与自带 AI 工作区不能混为一谈

[扩展技术回顾][raycast-v1-tech]显示，React/TypeScript 的声明式扩展早于 2.0；
[2.0 技术说明][raycast-v2-tech]讲的是跨平台应用架构及打包 Node，不是新增一个第三方独立窗口 API。
[Manifest][raycast-manifest]定义 `view`、`no-view`、`menu-bar`，[导航][raycast-navigation]用 `push`/`pop`
管理宿主页面。[List][raycast-list]、[Form][raycast-form] 和 [Detail][raycast-detail] 是宿主组件；
此次核查的公开 API 未找到一个与 Alfred `Launch Externally` 对等的通用扩展开窗模式。
不能把 Raycast 自带窗口的行为当成扩展的 API 保证。[Script Commands][raycast-scripts]同样不是一套应用 UI SDK。

可以把两个确实可核查的 Ask 拆开看：

- **公开扩展的 Ask Question。** Raycast 扩展仓库中的 [ChatGPT 样例版本][raycast-chatgpt-source] 在
  `package.json` 把 `ask` 声明为 `mode: view`。`ask.tsx`、`hooks/useChat.tsx` 和 `views/answer-detail.tsx`
  将流、取消控制和展示拆开：请求使用 `AbortController`，增量展示按约 50ms 节流；当前回答绑定到
  `List.Item.Detail` 的 Markdown。这是宿主面板内能流式渲染的源码证据，不是开新窗口的例子。
- **内置 Quick AI / AI Chat。** [Quick AI][raycast-quick-ai] 从 Root Search 进入、在同一窗口流式回答，
  `⌘J` 转入[独立的 AI Chat][raycast-ai-chat]，带上历史、模型与附件。AI Chat 有会话历史，另可为
  非前台时完成的回答开启通知。手册证明了可交接状态和非前台完成；没有据此推断按红色关闭按钮后仍续跑。

SDK 也把「答案流」与「模型要求用户澄清」分开：[AI.ask][raycast-ai-api] 返回 Promise 和可订阅增量的
事件源，支持取消信号；同页的提问接口返回结构化答案而不是文本流。模型触发宿主可识别的控件，和让模型
生成可安装工具的 UI 定义，是不同的能力。

**Tinycast 借鉴两点：** 秒级入口不要求结果视图也短命；宿主组件消费明确的流式数据，不需要模型在每次
回复时重建界面。v1 Ask 可以直接进独立窗口，不必先复制一套 Quick AI 再实现升级交接按钮。

## Glaze：AI 创建代码，运行能力另行授权

[核心概念][glaze-concepts]把 Project（创作项目）和 App（产物）分开：Agent 通过自然语言创建与改动应用；
[源码文档][glaze-code]明确可编辑内容包括 UI renderer 和 backend，修改后重新构建、启动。
[运行手册][glaze-running]说明产物有自己窗口及 Dock 图标，[窗口手册][glaze-windows]还介绍多窗口、浮动
和文档式窗口。**Glaze 不是用 Raycast 扩展组件拼接静态 JSON，也不是给 Quick AI 多开一个窗。**

这条路线有两种 AI：制作应用的 Agent，以及应用中的[运行时 Glaze AI][glaze-ai]。后者支持流式文本、
图像理解和生成；首次使用由 Glaze 代为提示，按用户、按应用授予，用户可在设置里撤回。无须应用自己配置
模型提供商密钥是 Glaze 的产品选择，不宜推断 Tinycast 也能复用创作时的模型登录。此次没有把视频生成
列为 Glaze 内建 AI 能力，手册列出的媒体生成示例是图像。

对 AI 创作最有参考价值的不只是「有聊天框」，还包括：每次成功修改保存一个[可回退版本][glaze-versions]，
用户能从已工作的样例 [Remix][glaze-remix]，Preview/运行状态和源定义有明确区分。Tinycast 可以用体量更小
的方式落地这些原则：可生成的定义、预览可失败、发布有显式确认、无效改动不覆盖最后可用定义。

## 本轮调研对 Tinycast 的影响

1. **把会话身份放到窗外。** 一个工具定义可以开出不同会话；视图是否可见、请求是否在跑、数据是否保存
   要分别决定。Ask 的「关窗后继续」是 Tinycast 的设计选择，需配套找回入口、可见运行状态和明确的停止操作。
2. **分离创作和运行。** AI 可以同时生成工具定义和后端，Tinycast 不负责生成或执行模型请求。
   用公开协议和两个不同语言的样例验证通用性，不拿一个内置 Ask 的成功证明扩展性。
3. **区分协议与进程权限。** 宿主校验协议数据，不因此获得约束任意外部程序的能力。Tinycast 不解释远端
   内容为宿主指令，不给后端现有 AI 凭据；外部程序是否可运行由明确的本机执行信任或可验证的隔离决定。
   文本增量、图片结果和视频进度可使用同一会话协议，不需要共享后端的网络实现。
4. **需要实机时有明确验题。** 对同一次任务分别测试 `Esc`、切应用、最小化、关闭窗口、重开、退出应用；
   记录结果可见性、后台是否继续、是否新发请求及恢复来源。对比创作链路时，另测一个无预制模板的新工具
   能否被 AI 生成并运行，避免把样板导入成功当成通用创作能力。

[alfred-toolkit]: https://www.alfredapp.com/help/alfredui/
[alfred-object]: https://www.alfredapp.com/help/workflows/user-interface/alfredui/
[alfred-window]: https://www.alfredapp.com/help/alfredui/window/
[alfred-variables]: https://www.alfredapp.com/help/alfredui/variables/
[alfred-events]: https://www.alfredapp.com/help/alfredui/events/
[alfred-actions]: https://www.alfredapp.com/help/alfredui/actions/
[alfred-update]: https://www.alfredapp.com/help/alfredui/actions/json/
[alfred-pulse]: https://www.alfredapp.com/help/alfredui/pulse/
[alfred-script-filter]: https://www.alfredapp.com/help/workflows/inputs/script-filter/
[alfred-brain]: https://alfred.app/workflows/alfredapp/brain-outsourcing/
[alfred-brain-package]: https://raw.githubusercontent.com/alfredapp/gallery-workflows/22e5c1971e7a106cb88afdfc4f964c2016d84127/workflows/alfredapp/brain-outsourcing.alfredworkflow
[alfred-timers]: https://raw.githubusercontent.com/alfredapp/gallery-workflows/5cceb3ed09d126ea2743a3db2922b5559e3965b5/workflows/alfredapp/timers.alfredworkflow
[alfred-preview]: https://raw.githubusercontent.com/alfredapp/gallery-workflows/3cb14ec54e6233c41be0bd2a66d93fb7124b2240/workflows/alfredapp/try-alfred-ui.alfredworkflow
[raycast-v1-tech]: https://www.raycast.com/blog/how-raycast-api-extensions-work
[raycast-v2-tech]: https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast
[raycast-manifest]: https://developers.raycast.com/information/manifest
[raycast-navigation]: https://developers.raycast.com/api-reference/user-interface/navigation
[raycast-list]: https://developers.raycast.com/api-reference/user-interface/list
[raycast-form]: https://developers.raycast.com/api-reference/user-interface/form
[raycast-detail]: https://developers.raycast.com/api-reference/user-interface/detail
[raycast-scripts]: https://manual.raycast.com/script-commands
[raycast-chatgpt-source]: https://github.com/raycast/extensions/tree/a1c5dd447869b2e81b1035e081c647066923ebf9/extensions/chatgpt
[raycast-quick-ai]: https://manual.raycast.com/ai/quick-ai
[raycast-ai-chat]: https://manual.raycast.com/ai/ai-chat
[raycast-ai-api]: https://developers.raycast.com/api-reference/ai
[glaze-concepts]: https://manual.glaze.app/basics/core-concepts
[glaze-code]: https://manual.glaze.app/advanced/editing-code
[glaze-running]: https://manual.glaze.app/capabilities/running-your-app
[glaze-windows]: https://manual.glaze.app/capabilities/windows
[glaze-ai]: https://manual.glaze.app/capabilities/ai
[glaze-versions]: https://manual.glaze.app/prompting/version-history
[glaze-remix]: https://manual.glaze.app/share/remix
