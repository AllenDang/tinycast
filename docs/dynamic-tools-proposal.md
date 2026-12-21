# Tinycast 动态工具：原生视图宿主与协议

**状态：原型。** 竞品资料见[动态 UI 竞品研究](dynamic-ui-research.md)。宿主只接受
[协议 v3](dynamic-tools-protocol-v3.md)，格式尚未冻结。竞品覆盖差距见[对齐清单](dynamic-ui-parity.md)。

## MVC 边界

**Tinycast 只提供 V。M 和 C 都由工具程序拥有。** Tinycast 绘制后端描述的原生界面，把用户事件送回，
并把后端发来的数据呈现到组件。初始界面、校验、业务状态、持久化、网络、AI、媒体和取消逻辑由后端实现。
用户当前编辑的文本是宿主的显示缓冲，点击时作为输入快照发送；不是 Tinycast 的业务模型。

Tinycast 负责工具发现、显式启动、管道和窗口生命周期。它不是工具的业务控制器。不内置或安装语言运行时，
不调用 AI，不监听 socket，不提供工具专属 HTTP/文件/媒体接口，也不保存「工具 ID → 本机程序」绑定。

## 安装与启动

1. 打开 **Settings → Dynamic Tools → Open Folder**。目录为
   `~/Library/Application Support/<bundle identifier>/Tools/`。稳定版和 Dev 是独立目录。
2. 放入一个 `.tinycast-tool` 目录或指向同后缀目录的符号链接，然后点 **Reload**；清单和入口文件不能是符号链接。
3. 从启动器按名称或关键词搜索后回车，或在设置列表点 **Open**，直接打开独立窗口并启动后端。
   已连接的工具再次打开时回到原窗口。也可以输入完整关键词、空格和参数（如 `ask 今天天气如何`）：回车
   开启新会话，宿主在 `hello` 中把后面的文字作为一个字符串交给工具，不打断已有会话。
   隐藏的小工具不参与启动参数匹配。扫描只读取清单，不运行程序。

```json
{
  "version": 3,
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

在启动器搜索 **Copy Dynamic Tool Authoring Path**（也可搜索「复制小工具资料路径」）并回车，
即可复制资料目录的绝对路径，粘贴给能访问本机文件的 AI 编程工具。也可以用
**Settings → Dynamic Tools → Authoring Guide → Show Files** 在 Finder 打开该目录。
任何渠道的 app 都将它打包在 `Contents/Resources/DynamicToolAuthoring/`。从 `README.md` 开始，目录里有
三份用于约束生成或参考的 GBNF，以及可复制到 Tools 的离线 Echo 示例。打包不会安装或执行该示例。
编写工具时，以目标安装版本随附的资料为 Tinycast UI DSL 和协议的唯一依据，不读 Tinycast 源码或仓库资料。
若 DSL 无法实现某项 UI，停止实现该部分，输出简短需求（期望行为、DSL 缺口、所需的最小宿主能力），不要硬凑。

## JSON Lines 协议

stdin 是宿主事件，stdout 是后端消息，一行一个 UTF-8 JSON 对象，发送后应 flush。stderr 不进入协议，
Tinycast 不保存其内容。每个窗口会话有一个按需启动的后端，顺序处理收到的消息。

宿主发 `{"type":"hello","version":3}`，后端发送一次 `snapshot`，此后只发送原子 `transaction`。组件、事件、更新规则和完整
消息示例见 [v3 协议与组件参考](dynamic-tools-protocol-v3.md)。没有旧版回退或自动迁移。

## 窗口与会话

工具窗口没有固定的宿主页脚。启动器的 `Esc` 不影响工具。`⌘W` 或红色关闭按钮关闭窗口并结束会话；
焦点在工具窗口或它的对话框时，`⌘Q` 也只关闭该工具，不退出 Tinycast。
菜单栏和设置中的 **End Session** 在确认后执行同样的操作。宿主发送最后一条 `{"type":"close"}` 并关闭
stdin，给后端两秒收尾，仍未退出时向直接子进程请求终止。不承诺停止后端自行创建的进程或远端任务。
工具自己的「Stop」由后端定义；**Tool Sessions** 只能切回仍打开的窗口，关闭后再次启动会创建新会话。
关闭窗口或正常退出时，Tinycast 按工具 ID 记住窗口大小、位置和显示器；这与工具会话独立。
再次打开优先恢复到原显示器。原显示器不在时在主屏居中；窗口超出可见区域时会移回，
必要时缩小，避开菜单栏和 Dock。已经打开的窗口也会在显示器配置变化时调整。

点击标题栏右侧的图钉可置顶，再点一次取消。置顶偏好按工具记忆；置顶窗口会浮在普通窗口之上，
并可跟随桌面空间切换。系统界面和全屏空间的显示仍由 macOS 决定。
退出 Tinycast 不保留会话，也不会自动重开窗口；工具的历史存储由后端负责。

## 样例与验证

[Examples/DynamicTools](../Examples/DynamicTools) 提供使用同一套 v3 协议的本地后端：

- **Ask (Offline Demo)**（Python）：复制整个 `Ask.tinycast-tool` 目录到 Tools。它离线模拟回答增量；
  回复以 Markdown 流式追加，输入区固定在底部，可连续发送多轮问题。输入校验、按钮状态和 Stop 都在脚本里。
  输入 `ask 今天天气如何` 会自动开始离线演示；示例不会请求真实模型。
- **Record Browser**（Rust）：在示例目录 `cargo build --release`，把 `target/release/records` 放到
  `Records.tinycast-tool` 目录顶层，再复制到 Tools。列表和详情均由 Rust 发出。
- **Report Composer (Offline Demo)**（Node.js）：将 `Composer.tinycast-tool` 复制到 Tools。
  示例展示类型化表单、嵌套布局、切换后保留草稿和批量更新。Tinycast 不负责安装 Node.js。
- **Resource Gallery (Offline Demo)**（Python）：复制 `Gallery.tinycast-tool` 到 Tools，搜索 `gallery`。
  示例展示网格、分页、搜索、表格、元数据和原生图片预览。

测试同时覆盖协议分帧、包入口约束、实际 Python/Rust 进程、独立窗口流式更新以及关闭通知与 stdin EOF。使用说明见
[开发与测试](development.md)。下一步才是补一份可复用的 Schema、更多内容组件，并根据工具作者的反馈冻结格式。
