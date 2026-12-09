# Tinycast 动态工具：原生视图宿主与协议

**状态：原型。** 竞品资料见[动态 UI 竞品研究](dynamic-ui-research.md)。宿主只接受
[协议 v2](dynamic-tools-protocol-v2.md)，格式尚未冻结。竞品覆盖差距见[对齐清单](dynamic-ui-parity.md)。

## MVC 边界

**Tinycast 只提供 V。M 和 C 都由工具程序拥有。** Tinycast 绘制后端描述的原生界面，把用户事件送回，
并把后端发来的数据呈现到组件。初始界面、校验、业务状态、持久化、网络、AI、媒体和取消逻辑由后端实现。
用户当前编辑的文本是宿主的显示缓冲，点击时作为输入快照发送；不是 Tinycast 的业务模型。

Tinycast 负责工具发现、显式启动、管道和窗口生命周期。它不是工具的业务控制器。不内置或安装语言运行时，
不调用 AI，不监听 socket，不提供工具专属 HTTP/文件/媒体接口，也不保存「工具 ID → 本机程序」绑定。
已有面板内的 AI Commands 不受影响。

## 安装与启动

1. 打开 **Settings → Dynamic Tools → Open Folder**。目录为
   `~/Library/Application Support/<bundle identifier>/Tools/`。稳定版和 Dev 是独立目录。
2. 放入一个 `.tinycast-tool` 目录，包含 `tool.json` 和有执行权限的入口文件，然后点 **Reload**。
3. 从启动器按名称或关键词搜索后回车，或在设置列表点 **Open**，直接打开独立窗口并启动后端。
   已连接的工具再次打开时回到原窗口。扫描只读取清单，不运行程序。

```json
{
  "version": 2,
  "id": "com.tinycast.examples.ask",
  "name": "Ask (Offline Demo)",
  "keyword": "ask",
  "entry": "ask.py"
}
```

`entry` 是包内的单个普通文件名，不是 shell 命令、绝对路径或符号链接。Tinycast 直接执行文件，工作目录
为工具包，提供有限的 `PATH` 和 `LANG`，不把自身环境和密钥转给工具。解释器由可执行脚本的 shebang
选择；也可放自行编译的程序。工具自行准备依赖。**协议不是沙箱**：后端可使用当前用户能访问的文件和
网络，因此只应把信得过的本地包放入 Tools 目录。Tinycast 不绕过 macOS 对可执行文件的系统检查。

## 给 AI 的创作资料

**Settings → Dynamic Tools → Authoring Guide → Show Files** 在 Finder 打开应用内的资料目录。
任何渠道的 app 都将它打包在 `Contents/Resources/DynamicToolAuthoring/`。从 `README.md` 开始，目录里有
三份用于约束生成或参考的 GBNF，以及可复制到 Tools 的离线 Echo 示例。打包不会安装或执行该示例。

## JSON Lines 协议

stdin 是宿主事件，stdout 是后端消息，一行一个 UTF-8 JSON 对象，发送后应 flush。stderr 不进入协议，
Tinycast 不保存其内容。每个窗口会话有一个按需启动的后端，顺序处理收到的消息。

宿主发 `{"type":"hello","version":2}`，后端发送第一个带 `revision` 的 `view`。组件、事件、更新规则和完整
消息示例见 [v2 协议与组件参考](dynamic-tools-protocol-v2.md)。没有旧版回退或自动迁移。

## 窗口与会话

工具窗口没有固定的宿主页脚。启动器的 `Esc` 不影响工具；`⌘W` 或标题栏关闭按钮关闭工具窗口，不结束会话。
从菜单栏 **Tool Sessions** 或设置中的会话记录可重新打开。宿主保留渲染状态和未提交的输入，不重新触发业务事件。
工具自己的「Stop」由后端定义。菜单栏和设置中的 **End Session** 是另一个动作：确认后关闭窗口、断开协议并向
运行中的直接子进程请求终止；不承诺停止后端自行创建的其他进程或远端任务。
退出 Tinycast 不保留会话，工具的历史存储由后端负责。

## 样例与验证

[Examples/DynamicTools](../Examples/DynamicTools) 提供使用同一套 v2 协议的本地后端：

- **Ask (Offline Demo)**（Python）：复制整个 `Ask.tinycast-tool` 目录到 Tools。它离线模拟回答增量；
  输入校验、请求进行时的按钮状态和 Stop 都在脚本里。
- **Record Browser**（Rust）：在示例目录 `cargo build --release`，把 `target/release/records` 放到
  `Records.tinycast-tool` 目录顶层，再复制到 Tools。列表和详情均由 Rust 发出。
- **Report Composer (Offline Demo)**（Node.js）：将 `Composer.tinycast-tool` 复制到 Tools。
  示例展示类型化表单、嵌套布局、切换后保留草稿和批量更新。Tinycast 不负责安装 Node.js。
- **Resource Gallery (Offline Demo)**（Python）：复制 `Gallery.tinycast-tool` 到 Tools，搜索 `gallery`。
  示例展示网格、分页、搜索、表格、元数据和原生图片预览。

测试同时覆盖协议分帧、包入口约束、实际 Python/Rust 进程、独立窗口流式更新以及关闭后会话仍在。使用说明见
[开发与测试](development.md)。下一步才是补一份可复用的 Schema、更多内容组件，并根据工具作者的反馈冻结格式。
