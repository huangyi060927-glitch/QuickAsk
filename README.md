# QuickAsk（随手问）

一个独立的 macOS 悬浮问答小工具：全局快捷键唤起、菜单栏常驻、可选悬浮球，直接在浮窗里与 DeepSeek 或其它 OpenAI 兼容服务多轮对话，支持截图提问、会话持久化、Markdown 渲染和深色模式。

## 下载安装

从 [GitHub Releases](https://github.com/huangyi060927-glitch/QuickAsk/releases/latest) 下载最新版本：

- `QuickAsk-<版本>-universal.dmg`（推荐）：打开后把 QuickAsk 拖入“应用程序”。
- `QuickAsk-<版本>-universal.zip`：解压后把 QuickAsk 拖入“应用程序”。

首次打开：

1. 发布版使用 **ad-hoc 签名，未经过 Apple 公证**。若提示“无法验证开发者”或“已损坏，无法打开”，在“应用程序”中右键该 App（可能显示为“随手问”或 QuickAsk）→“打开”，或在 系统设置 → 隐私与安全性 中点击“仍要打开”，或执行 `xattr -cr /Applications/QuickAsk.app`。
2. 第一次点「截图」时，允许 **随手问** 的屏幕录制权限（系统设置 → 隐私与安全性 → 屏幕录制，macOS 26+ 可能显示为“屏幕与系统音频录制”）；首次授权后如果仍然失败，重启一次 App。
3. 打开设置，填入自己的模型服务 API Key（默认 DeepSeek，也可以添加 OpenAI 兼容服务）。

完整的安装、权限、数据位置、更新与卸载说明见 [README-mac.txt](README-mac.txt)。

## 已实现

- 可配置全局快捷键：默认 `⌥Space` 显示 / 收起浮窗、`⌥⇧Space` 直接截图；设置页可录制新组合、恢复默认，冲突会明确提示（Carbon 注册，不需要辅助功能权限）
- 菜单栏常驻图标：左键切换浮窗，右键打开菜单（打开、新对话、截图、设置、退出）
- 悬浮球：默认显示，可拖动、可跨桌面显示；点击打开浮窗；设置里可关闭
- 会话列表与持久化：本地 JSON 保存会话和图片引用，自动按第一条消息生成标题；支持切换、重命名、删除、导出 Markdown/JSON；可在设置里关闭保存
- 历史按需加载与存储控制：启动时只读取会话索引，切换会话时才加载消息；原图在预览或发送时读取，列表使用缓存的缩略图；可在设置里设置本地历史存储上限（默认 200 MB），超出时自动清理最早更新的会话
- 上下文管理：本地 token 估算、按预算自动裁剪较早消息，显示本次回答和本会话的 token 用量；预算可在设置里调整
- 浮窗内多轮对话：流式输出、Markdown 渲染（标题、列表、引用、表格、链接）、代码块语法高亮与复制、每条回答可复制全文
- 截图提问：支持区域 / 窗口 / 整屏三种模式，可连续添加多张；支持从剪贴板粘贴图片、拖入图片文件、缩略图与大图预览；权限失败时提供直接打开系统设置的按钮
- Provider：内置 DeepSeek，可添加多个 OpenAI 兼容服务（自定义名称、Base URL、模型名）；模型支持预设选择与自定义输入；API Key 按 Provider 分开保存在 Keychain
- 模型能力：每个模型可配置是否支持图片、是否支持深度思考；当前模型不支持图片时禁用截图、阻止添加附件，并提示历史图片不会随请求发送；测试连接会验证当前 Provider
- 深度思考：DeepSeek 使用 `thinking` + `reasoning_effort`，OpenAI 兼容服务在模型声明支持时使用 `reasoning_effort`；思考过程可折叠查看
- 外观：跟随系统 / 浅色 / 深色，颜色、面板、代码块自适应；为按钮、输入框、附件、图片预览等补充 VoiceOver 标签，并尊重“减少动态效果”
- 置顶开关（默认置顶，跨 Space、全屏辅助显示）
- 发送方式：默认 `⌘↩` 发送、回车换行；可在设置里切换为回车发送、`Shift+↩` 换行；生成中可点「停止」，或按 `Esc` 先停止生成，再按 `Esc` 收起浮窗
- 设置窗口覆盖模型服务、API Key、模型能力、系统提示词、上下文预算、历史/隐私、屏幕录制权限、快捷键和外观
- 流式输出批量刷新（约 20fps）；接近底部时自动跟随，向上翻看时不会强制拉回，并可点“回到底部”
- 网络错误自动重试：对 429 / 5xx / 超时最多自动重试 2 次（有 Retry-After 且不超过 15 秒时按其等待）
- 失败后可重试；最新回答下方可“重新生成”
- 设置页“测试连接”：发送一个极小请求验证 Base URL、API Key 和模型
- 首次启动且未配置 Key 时自动打开三步引导：配置模型服务、允许屏幕录制、开始提问（引导里的权限按钮会同时触发系统授权请求）
- 隐私控制：输入区说明草稿/发送内容的去向；可关闭保存聊天记录/截图、清除全部历史、按 Provider 清除 Key

## 构建与运行

需要 macOS 14+ 和 Xcode Command Line Tools（Swift 5.9+）。

```bash
cd ~/Documents/deepseek-harness/QuickAsk
./build.sh
open dist/QuickAsk.app
```

`build.sh` 默认构建 Universal 二进制（arm64 + x86_64），打包 `AppIcon.icns`、`Info.plist`、`PkgInfo` 到 `dist/QuickAsk.app`，并使用本地签名身份（没有则回退 ad-hoc）。  
如果只是本地快速迭代，可以设置 `QUICKASK_FAST_BUILD=1 ./build.sh` 只构建当前机器架构。

开发时也可以直接跑：

```bash
swift build
.build/debug/QuickAsk --open        # 直接打开浮窗
.build/debug/QuickAsk --settings    # 直接打开设置
```

## 测试

```bash
./test.sh
```

- 本机只有 CommandLineTools、没有完整 Xcode 时，脚本会自动给 Swift Testing 补上 `Testing.framework` 路径。
- 有完整 Xcode 或 CI 环境时，脚本等价于 `swift test`。
- 当前测试覆盖：SSE 与 usage 解析、请求体（文本/多图/多轮/thinking/Provider 能力）、重试策略、设置 JSON 兼容性、截图附件、会话持久化/迁移/导出、历史懒加载与缩略图、存储上限清理、上下文裁剪、Markdown 解析、快捷键配置。
- 应用级回归覆盖：Carbon 全局快捷键事件分发、回车发送/换行与输入法组合、剪贴板与拖放图片导入、截图模式参数。
- 启动基准（默认跳过，需要手动开启）：

  ```bash
  QUICKASK_BENCHMARK=1 ./test.sh --filter StartupBenchmarkTests
  ```

  会生成 50 个会话、400 条消息、69 张 1200×800 图片（其中 20 张位于最新会话），并输出摘要加载、ChatStore 初始化耗时和内存增量。本机 2026-12-15 实测：摘要加载约 0.2 ms、ChatStore 初始化约 0.8 ms、启动内存增量约 0.1 MB。

## 图标

App 图标由 [scripts/make-icon.sh](scripts/make-icon.sh) 生成：

```bash
./scripts/make-icon.sh   # 生成 Resources/AppIcon.icns
```

源图由 `scripts/make-icon.swift` 用 AppKit 绘制：蓝色圆角底 + 白色气泡 + “问”。

## 签名与发布

- 本机开发：如果登录钥匙串里有 `QuickAsk Dev` 自签名 Code Signing 证书，`build.sh` 会自动使用它；没有则回退为 ad-hoc。固定身份可让重复构建后 TCC / Keychain 授权复用。换一台 Mac 可在 Keychain Access 的 Certificate Assistant 中创建同名自签名证书。
- 公开发布：`.github/workflows/release.yml` 在推送 `v*` tag 时构建，显式设置 `QUICKASK_SIGN_IDENTITY=-` 使用 **ad-hoc 签名**，并校验签名与 Universal 架构。发布包没有 Developer ID、未公证，首次打开需要按上节手动放行；ad-hoc 身份升级后可能需要重新确认屏幕录制权限。
- 要消除 Gatekeeper 提示以及更新后的重新授权问题，需要 Apple Developer Program 的 Developer ID 签名并公证（见路线图 P3）。

## 第一次使用

1. 启动 `dist/QuickAsk.app`。菜单栏会出现对话框图标，屏幕右侧会出现蓝色悬浮球。
2. 打开设置：右键菜单栏图标 →「设置…」，或在浮窗里点齿轮。
3. 默认选中 DeepSeek 服务，填入 API Key 并点「保存 Key」。Key 从 <https://platform.deepseek.com/api_keys> 获取。需要其它服务时，在设置里添加 OpenAI 兼容 Provider，填写 Base URL、模型名和对应 Key，并按服务实际能力设置“支持图片输入 / 支持深度思考”。
4. 截图提问时，首次使用需要允许屏幕录制权限：在浮窗里点一次「截图」触发系统授权，再到 系统设置 → 隐私与安全性 → 屏幕录制（macOS 26+ 可能显示为「屏幕与系统音频录制」）中允许 **随手问**（App 的显示名是 `随手问`，不是 QuickAsk）。首次授权后如果截图仍失败，重启一次 App。
5. 按 `⌥Space` 唤起浮窗，输入问题，`⌘↩` 发送。如果更习惯回车发送，可在设置的“输入”里选择“发送（Shift+↩ 换行）”。
6. 浮窗标题处可打开会话列表；标题栏的“新对话”按钮会保留当前会话并创建一个新会话。截图快捷键、全局快捷键和外观都可以在设置里调整。

### 屏幕录制权限排查

- App 只有在真正请求过屏幕录制后才会出现在系统设置列表里；引导里的权限按钮和浮窗里的「截图」都会触发请求。刚重置过权限或列表里看不到时，先点一次「截图」或引导里的权限按钮。
- 移动 App 位置、更换签名证书或从 ad-hoc 切换到固定证书后，旧的 TCC 授权会失效；系统还可能记住旧路径而不再弹窗。退出 App 后执行：

  ```bash
  tccutil reset ScreenCapture com.quickask.app
  ```

  重新打开 `dist/QuickAsk.app`，点「截图」重新授权，并按系统提示重启 App。

## 数据与存储

- API Key：macOS 登录钥匙串（service `com.quickask.app`）。默认 DeepSeek 沿用旧 account `deepseek-api-key`；其它 Provider 使用 `provider.<id>`，互相不覆盖。旧版本如果还留有 `~/Library/Application Support/QuickAsk/api_key`，启动时会自动迁移进 Keychain 并删除旧文件。
- 设置：`UserDefaults`（bundle id `com.quickask.app`）。
- 会话历史：`~/Library/Application Support/QuickAsk/history.json` 只保存会话索引；每个会话的消息在 `conversations/<uuid>.json`；图片原图在 `attachments/`，缩略图缓存位于 `thumbnails/`。旧版单文件 `history.json` 会在启动时自动迁移。默认保存，可在设置里关闭“保存聊天记录到本机”“保存截图原图”，或清除全部历史。
- 存储上限：本地历史（索引、会话、原图、缩略图）默认总上限 200 MB，可在设置里调整或设为不限制；超过上限时自动清理最早更新的会话，当前会话会保留并给出提示。
- 截图临时文件：系统临时目录 `QuickAsk-<uuid>/selection.png`，读完后删除。
- 数据流向：API Key、提问和截图只发送给当前选择 Provider 的 Base URL；请求直接由本机发出，不经过 QuickAsk 的服务器。

## Provider 与接口说明

- 传输格式：当前 Provider 都走 OpenAI 兼容的 Chat Completions：`POST {baseURL}/chat/completions`，SSE 流式；请求会带 `stream_options.include_usage` 获取 token 用量。
- 内置 DeepSeek Provider：默认 Base URL 为 `https://api.deepseek.com`，预设 `deepseek-flash`（支持图片、支持思考）与 `deepseek-v4-pro`（仅文本、支持思考）。
- OpenAI 兼容 Provider：可添加多个，自定义名称、Base URL、模型名和 Key；模型名可直接输入自定义值，也可从预设菜单选择。
- 模型能力：每个模型有“支持图片输入”“支持深度思考”两个能力标志，可在设置中修改；发送前按当前模型的能力校验。
- 图片：以 `image_url` 的 base64 data URL（OpenAI 兼容格式）发送。当前模型不支持图片时，不能添加截图、粘贴或拖入图片；历史消息中的图片不会随请求发送。
- 深度思考：DeepSeek 发送 `thinking` 与 `reasoning_effort`；OpenAI 兼容服务只在模型声明支持思考时发送 `reasoning_effort`。
- Provider 配置结构支持额外请求头（`extraHeaders`），设置页暂未提供编辑入口。

## 已知限制 / 后续可做

详细的不足分析和分阶段改进路线见 [ROADMAP.md](ROADMAP.md)。

- 公开下载版使用 ad-hoc 签名、未公证；首次打开需要手动放行，升级后可能需要重新确认屏幕录制权限（彻底解决需要 Developer ID + 公证）
- 没有开机自启（`SMAppService`）
- 没有把问题再次发送到 Codex 对话的按钮
- 没有文本选中后弹出工具栏、OCR、语音输入、网页搜索、文件上传、云同步、LaTeX 等豆包里的高级能力
- 上下文只做本地 token 估算和裁剪，不做模型摘要；会话标题按第一条消息截断生成，不调用模型生成
- 传输层目前只支持 OpenAI 兼容的 Chat Completions；接入其它协议需要新增适配层
- 核心逻辑和应用级事件有回归测试，但还没有完整的 UI 自动化测试；VoiceOver、键盘导航和深色模式需要人工回归

## 目录结构

```text
Sources/QuickAskCore/
├── ChatStore.swift          # 多轮会话、流式消费、重试/重新生成
├── ConversationPersistence.swift  # 会话索引/分文件存储、懒加载、缩略图与存储清理
├── ContextBudget.swift      # token 估算与上下文裁剪
├── ReturnKeyPolicy.swift    # 回车发送 / 换行行为
├── DeepSeekClient.swift     # SSE 客户端、重试循环、测试连接
├── DeepSeekRequest.swift    # 请求体构建
├── DeepSeekRetryPolicy.swift  # 重试分类与退避
├── KeychainStore.swift      # Keychain 读写
├── APIKeyStore.swift        # 旧文件 Key 的迁移
├── MarkdownParser.swift     # Markdown 块级解析
├── HotKey.swift             # Carbon 全局快捷键与事件 ID 分发
├── ScreenCapture.swift      # 调用系统 screencapture 的参数与流程
└── Models.swift             # ChatMessage / Attachment / Conversation / Provider / AppSettings
Sources/QuickAsk/
├── main.swift               # NSApplication 启动
├── AppDelegate.swift        # 菜单栏、快捷键、菜单、设置窗、悬浮球生命周期
├── PanelController.swift    # 浮窗面板、截图流程
├── ChatView.swift           # 浮窗 UI（消息、输入、附件）
├── ConversationListView.swift # 会话列表 Popover（切换、重命名、删除、导出）
├── SettingsView.swift       # 设置 UI
├── HotKeyRecorder.swift     # 快捷键录制控件
├── MarkdownView.swift       # Markdown / 代码块 / 表格渲染
├── AttachmentPreviewView.swift # 图片大图预览
├── Appearance.swift         # 外观模式到 AppKit / SwiftUI 的映射
├── FloatingBall.swift       # 悬浮球
└── Theme.swift              # 自适应颜色
Tests/QuickAskTests/         # 核心逻辑、懒加载、事件回归与启动基准测试
Resources/AppIcon.icns       # App 图标
scripts/make-icon.*          # 图标生成脚本
.github/workflows/ci.yml     # GitHub Actions
.github/workflows/release.yml # v* tag 自动发布
LICENSE                      # MIT 许可证
README-mac.txt               # 发布版安装、权限与数据说明
```

## 许可证

本项目使用 [MIT License](LICENSE) 发布。
