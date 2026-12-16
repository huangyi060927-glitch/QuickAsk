QuickAsk（随手问）macOS 使用说明
================================

系统要求：macOS 14 或更高版本。发布包为 Universal 版本，支持 Apple Silicon 和 Intel Mac。

一、安装
--------
1. 下载 QuickAsk-<版本>-universal.dmg（推荐）或 QuickAsk-<版本>-universal.zip。
2. DMG：打开后把 QuickAsk 拖入“应用程序”。
   ZIP：解压后同样把 QuickAsk 拖入“应用程序”。

二、首次打开（重要）
--------------------
本软件使用 ad-hoc 签名，没有购买 Apple Developer 证书，也没有经过 Apple 公证。
首次打开可能提示“无法验证开发者”或“已损坏，无法打开”。任选一种方式放行：

  - 在“应用程序”中右键该 App（可能显示为“随手问”或 QuickAsk）→“打开”→ 再点“打开”；
  - 或打开“系统设置”→“隐私与安全性”，在底部找到被拦截的提示，点“仍要打开”；
  - 或终端执行：xattr -cr /Applications/QuickAsk.app

之后可以正常双击打开。因为不是 Developer ID 签名，升级到新版本后可能需要重新确认
屏幕录制权限（以及可能的钥匙串访问）。

三、屏幕录制权限
----------------
1. 打开 QuickAsk，在浮窗里点一次“截图”，或到 设置→屏幕录制权限 点“请求权限”。
2. 打开“系统设置”→“隐私与安全性”→“屏幕录制”（macOS 26+ 可能显示为“屏幕与系统音频录制”）。
3. 在列表中找到“随手问”（显示名不是 QuickAsk）并打开开关。
4. 如果切换后截图仍然失败，退出并重新打开 App。

如果系统设置里找不到 App：先在浮窗里点一次“截图”触发授权请求。
如果移动过 App 或更换过签名，可先退出 App，再执行：

  tccutil reset ScreenCapture com.quickask.app

四、填写模型 API Key
--------------------
打开 设置→模型服务；默认是 DeepSeek，也可以添加 OpenAI 兼容服务。
填入你自己的 API Key 并保存。Key 保存在本机 macOS 钥匙串中；
对话和截图只会发送到你在设置里配置的服务地址。

五、数据位置
------------
~/Library/Application Support/QuickAsk/
  history.json    会话索引
  conversations/  各会话内容
  attachments/    截图原图
  thumbnails/     缩略图

聊天记录默认保存在本机；可在 设置→会话与隐私 关闭保存聊天记录/截图原图，或清除全部历史。
历史存储默认上限为 200 MB，可在同一页调整。

六、更新与卸载
--------------
- 更新：下载新的 DMG/ZIP，退出 QuickAsk 后用新版本替换“应用程序”里的旧版本；
  本地会话保存在上面的数据目录中，不会被覆盖。
- 卸载：退出 QuickAsk，删除 /Applications/QuickAsk.app；
  如需删除数据，删除 ~/Library/Application Support/QuickAsk；
  如需删除 API Key，在“钥匙串访问”中搜索 com.quickask.app 并删除对应条目。

发布页附有 checksums.sha256，可用来校验下载文件的 SHA-256。
