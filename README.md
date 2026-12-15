# QuickAsk（随手问）

一个独立的 macOS 悬浮问答小工具：全局快捷键唤起、菜单栏常驻、可选悬浮球，直接在浮窗里与 DeepSeek 多轮对话，支持截图提问。

## 已实现

- `⌥Space` 全局快捷键：显示 / 收起浮窗（Carbon 注册，不需要辅助功能权限）
- 菜单栏常驻图标：左键切换浮窗，右键打开菜单（设置、新对话、退出）
- 悬浮球：默认显示，可拖动、可跨桌面显示；点击打开浮窗；设置里可关闭
- 浮窗内直接对话：流式输出、Markdown 渲染、多轮追问
- 截图提问：浮窗内点「截图」框选屏幕区域，可连续添加多张；发送时把图片作为 `image_url` 交给 DeepSeek（`deepseek-flash` 支持图片）
- 模型选择：`deepseek-flash`（推荐，支持图片）/ `deepseek-v4-pro`（仅文本）
- 深度思考开关：关闭时请求 `thinking: disabled`，开启时 `thinking: enabled` + `reasoning_effort: high`，思考过程可折叠查看
- 置顶开关（默认置顶，跨 Space、全屏辅助显示）
- `⌘↩` 发送；生成中可点「停止」，或按 `Esc` 先停止生成，再按 `Esc` 收起浮窗
- 新建对话按钮；设置窗口（API Key、模型、Base URL、系统提示词、思考开关、悬浮球开关）
- 流式输出批量刷新（约 20fps）；接近底部时自动跟随，向上翻看时不会强制拉回，并可点“回到底部”
- 网络错误自动重试：对 429 / 5xx / 超时最多自动重试 2 次（有 Retry-After 且不超过 15 秒时按其等待）
- 失败后可重试；最新回答下方可“重新生成”
- 设置页“测试连接”：发送一个极小请求验证 Base URL、API Key 和模型
- 首次启动且未配置 Key 时自动打开三步引导：填 Key、允许屏幕录制、开始提问
- 隐私提示：输入区说明草稿/发送内容的去向，设置页可清除 Key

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
- 当前测试覆盖：SSE 解析、DeepSeek 请求体（文本/多图/多轮/thinking）、设置 JSON 兼容性、截图附件解析。

## 图标

App 图标由 [scripts/make-icon.sh](scripts/make-icon.sh) 生成：

```bash
./scripts/make-icon.sh   # 生成 Resources/AppIcon.icns
```

源图由 `scripts/make-icon.swift` 用 AppKit 绘制：蓝色圆角底 + 白色气泡 + “问”。

## 本地签名

本机登录钥匙串里已创建 `QuickAsk Dev` 自签名 Code Signing 证书，`build.sh` 会自动使用它；没有该证书的机器（例如 CI）会回退为 ad-hoc 签名。

- 使用固定签名身份后，App 的 designated requirement 不再随每次编译变化，屏幕录制授权、后续的 Keychain 授权可以复用。
- 证书只用于本机开发，不用于对外分发；对外分发需要 Developer ID 和 notarization。
- 如果换一台 Mac 想重新配置：在 Keychain Access 的 Certificate Assistant 中创建自签名 Code Signing 证书，命名为 `QuickAsk Dev`；不想配置也可以直接构建，脚本会回退 ad-hoc。

## 第一次使用

1. 启动 `dist/QuickAsk.app`。菜单栏会出现对话框图标，屏幕右侧会出现蓝色悬浮球。
2. 打开设置：右键菜单栏图标 →「设置…」，或在浮窗里点齿轮。
3. 填入 DeepSeek API Key，点「保存 Key」。Key 从 <https://platform.deepseek.com/api_keys> 获取。
4. 截图提问时，首次使用需要允许屏幕录制权限：在浮窗里点一次「截图」触发系统授权，再到 系统设置 → 隐私与安全性 → 屏幕录制（macOS 26+ 可能显示为「屏幕与系统音频录制」）中允许 **随手问**（App 的显示名是 `随手问`，不是 QuickAsk）。首次授权后如果截图仍失败，重启一次 App。
5. 按 `⌥Space` 唤起浮窗，输入问题，`⌘↩` 发送。

### 屏幕录制权限排查

- App 只有在真正请求过屏幕录制后才会出现在系统设置列表里；刚重置过权限或列表里看不到时，先在浮窗里点一次「截图」。只点首次引导里的「打开系统设置」不会让 App 出现。
- 移动 App 位置、更换签名证书或从 ad-hoc 切换到固定证书后，旧的 TCC 授权会失效；系统还可能记住旧路径而不再弹窗。退出 App 后执行：

  ```bash
  tccutil reset ScreenCapture com.quickask.app
  ```

  重新打开 `dist/QuickAsk.app`，点「截图」重新授权，并按系统提示重启 App。

## 数据与存储

- API Key：macOS 登录钥匙串（service `com.quickask.app`，account `deepseek-api-key`）。
  如果旧版本还留有 `~/Library/Application Support/QuickAsk/api_key`，启动时会自动迁移进 Keychain 并删除旧文件。
- 设置：`UserDefaults`（bundle id `com.quickask.app`）。
- 截图：系统临时目录 `QuickAsk-<uuid>/selection.png`，读完后删除。
- 对话历史：仅当前进程内存，退出 App 后清空（后续可加本地持久化）。
- API Key 只发送给 DeepSeek 的 `https://api.deepseek.com`；请求直接由本机发出，不经过第三方服务器。

## DeepSeek 接口说明

- 接口：`POST {baseURL}/chat/completions`，SSE 流式。
- 默认 Base URL：`https://api.deepseek.com`。
- 模型：`deepseek-flash`（当前 V4.1-Flash-1214，支持 JPEG/PNG/GIF/WebP 图片输入）、`deepseek-v4-pro`。
- 截图走 `image_url` 的 base64 data URL（OpenAI 兼容格式）。
- 若使用自定义模型名或代理地址，可在设置里修改 Base URL；模型名目前在 Picker 中固定为上面两个，需要其他模型时可改 `SettingsView.swift` 的 Picker。

## 已知限制 / 后续可做

详细的不足分析和分阶段改进路线见 [ROADMAP.md](ROADMAP.md)。

- 全局快捷键暂固定为 `⌥Space`，还没有做成可配置
- 对话历史不持久化
- 使用本地自签名证书，未公证；仅适合本机使用，正式分发需要 Developer ID 和公证
- 没有开机自启（`SMAppService`）
- 没有把问题再次发送到 Codex 对话的按钮
- 没有文本选中后弹出工具栏、OCR、网页搜索、文件上传等豆包里的高级能力

## 目录结构

```text
Sources/QuickAskCore/
├── ChatStore.swift          # 多轮会话、流式消费、重试/重新生成
├── DeepSeekClient.swift     # SSE 客户端、重试循环、测试连接
├── DeepSeekRequest.swift    # 请求体构建
├── DeepSeekRetryPolicy.swift  # 重试分类与退避
├── KeychainStore.swift      # Keychain 读写
├── APIKeyStore.swift        # 旧文件 Key 的迁移
└── Models.swift             # ChatMessage / Attachment / AppSettings
Sources/QuickAsk/
├── main.swift               # NSApplication 启动
├── AppDelegate.swift        # 菜单栏、快捷键、菜单、设置窗、悬浮球生命周期
├── PanelController.swift    # 浮窗面板、截图流程
├── ChatView.swift           # 浮窗 UI（消息、输入、附件）
├── SettingsView.swift       # 设置 UI
├── HotKey.swift             # Carbon 全局快捷键
├── FloatingBall.swift       # 悬浮球
├── ScreenCapture.swift      # 调用系统 screencapture
└── Theme.swift              # 颜色
Tests/QuickAskTests/         # SSE、请求体、设置、附件、重试策略测试
Resources/AppIcon.icns       # App 图标
scripts/make-icon.*          # 图标生成脚本
.github/workflows/ci.yml     # GitHub Actions
```
