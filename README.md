# Muse Deck Tabs 2.2.4 · 可扩展独立工作区

在一个桌面应用里管理多个独立的 Muse 工作区，切换时保留各自网页与登录会话。

## 实机演示 / Demo

![Muse Deck Tabs macOS 实机操作：在独立工作区间切换](docs/media/muse-deck-switching.gif)

*macOS 2.2 实机录屏，展示同一个窗口内切换多个工作区。为保护隐私，网页会话内容及个人资料已遮挡。最新版 2.2.4 保留同样的侧栏布局，修复了网页上传文件点击无反应、视频全屏不可用与下载权限提示被覆盖等问题。*

[查看静态实机截图](docs/media/muse-deck-screenshot.png) · [下载最新版](#下载--downloads)

## 如何使用
使用下方构建命令生成 `Muse Deck Tabs.app`。如已运行旧版 Muse Deck Tabs 2.0，请先退出旧版，再启动 2.2.4。两版使用相同的应用标识，以保留已有的 WebKit 登录资料；旧版文件未覆盖。本地应用面向 Apple Silicon 和 macOS 14 及以上。

- **左侧切换**：首次选某个工作区时，网页在同一个 App 内加载。手动登录相应 Muse 账号。切换工作区仅隐藏/显示原 WKWebView，不主动重新加载。
- **新增**：点左侧「新增」生成新的独立工作区，可按需要增加，不限默认五个。初次打开需手动登录相应账号。
- **排序**：拖动每行右侧把手；也可在编辑侧栏点击上移/下移。仅改变列表顺序，登录资料不动。
- **改名**：双击左侧名称或点击铅笔，直接编辑；Enter/勾号保存、Esc/叉号取消。工具栏调整按钮仍能编辑名称、用途、手动任务状态与手记。新增后直接进入新网页，左侧可自由切换。编辑未保存的资料暂存在本次应用会话内，返回编辑可继续；保存后持久化，取消则舍弃草稿。
- **状态点**：灰色未打开、琥珀色加载中、绿色已成功加载、红色加载失败；绿色表示网页就绪，并不判断账号是否登录。切换回已加载的工作区不会主动刷新。
- **折叠**：左侧顶部双箭头收起工作区栏；数据数量较多时侧栏可独立滚动。窄窗口自动折叠。
- **上传与下载文件**：支持网页内点击上传单文件、多文件及文件夹（`webkitdirectory`），弹出系统原生文件选择面板；支持网页 HTML5 视频/元素全屏。内嵌网页点击下载或保存文件后，默认保存到当前用户的系统下载目录下的 Muse Deck Tabs 子目录。点击顶部文件夹图标「下载目录」可选择任意有写权限的目录或恢复默认；设置在当前 Mac 上持久保存，所有工作区共用。同名文件自动加序号，底部显示实际保存位置。
- **完整 Chrome 备用**：内嵌的是 macOS WebKit，不是 Chrome。若网站或身份提供商不支持内嵌登录，点击右上「Chrome」打开同编号的完整 Chrome 独立窗口，需要另行登录。不会搬运登录信息，不会绕过网站限制。

## 数据兼容性和安全
- 默认 01–05 保留原 2.0 的五个 WKWebsiteDataStore UUID 及同一 bundle ID `dev.ttplayai.musedeck.tabs`。
- 新工作区由系统安全随机源分配固定 UUID，关联独立的数据分区，与名称、顺序无关。只在首次选择时加载 WebView。工作区不自动删除、注销或清空资料。
- 任务资料首次从旧 `workspaces.json` 读取，新版更改写入独立原子持久化清单 `~/Library/Application Support/Muse Deck/workspaces-tabs-v21.json`。旧版文件保持不变；回到旧版不能看到新增的工作区。不要修改或分享这些私密数据目录。
- Chrome 备用路径仍按不可变编号保存；新增分区例如 workspace-06。
- 不访问账户密码、既有浏览器 Cookie 或聊天内容，手记请勿保存密码和验证码。
- 如果清单损坏，程序会提示读取失败且不覆盖原资料。

## 原生构建与发布规范
本机 Flutter 3.44.2/Xcode 27.3。本地构建运行 `bash build-mac.command`；在 Apple Silicon 上使用 Flutter 自带的 Xcode 架构参数解决当前多架构 lipo 验证兼容问题，未修改全局 SDK。生成的本地 ad-hoc 签名 App 未作为公开公证发行。

标准研发、测试回归与 GitHub Release 发版流程见 [CONTRIBUTING.md](CONTRIBUTING.md)（macOS 一键发布脚本见 [scripts/release-mac.sh](scripts/release-mac.sh)）。

## 实测范围
- 24 项 Flutter 逻辑/组件回归通过；其中验证 16 个工作区新增、重启持久化、重命名、拖拽与按钮排序、侧栏独立滚动、折叠、窗口缩放、连续新增、编辑草稿切换保留及安全拒绝错误清单。
- 本机真实 WKWebView、两次独立的仅本地回环服务器组件测试：初始 5 动态扩展至 8 个；各自合成 Cookie 与 localStorage 隔离；调整顺序后对象仍同一实例；进程重启后 8 个分区分别恢复原值。重复/删除分区的配置拒绝。测试仅使用独立随机 UUID 和合成数据，不是用户账号。
- 原生 arm64 应用构建、签名验证。真实 Muse 网页、登录供应商、非测试页面弹窗/下载需使用时另行验证。预览为真实 Flutter 外壳离屏渲染，中央是标注清楚的测试占位页，16 个工作区为演示数据。

## 许可证 / License

本项目的自有原创代码采用 [MIT + NO CLAUDE（MITNC-1.0）](LICENSE) 许可（SPDX: `LicenseRef-MITNC-1.0`）。它对非排除方提供 MIT 风格授权，但不授予 Anthropic 等许可中定义的排除方权利。依据 OSI 的定义，这是源码可见许可（source-available），并非标准 MIT 或 OSI 认可的开源许可证。

第三方依赖及上游模板中已有授权的材料仍遵循各自原始许可证；本许可不改变第三方材料的授权。许可原始模板：[MITNC-1.0](https://github.com/the-shop/mitnc/blob/main/versions/MITNC-1.0/LICENSE)。


## Windows 2.3 预览

Windows 版本独立位于 [windows_app/](windows_app/README.md)，复用同一套 Flutter 界面、工作区清单与标识，不改变 macOS 原生 WebKit 实现。Windows 使用 Microsoft Edge WebView2，每个 UUID 对应一个独立持久化数据目录，手动登录、按需加载、切换保留实例。不同系统登录状态不会互相搬运。

Windows x64 构建入口：进入 windows_app，运行 flutter pub get 与 flutter build windows --release。分发时需要完整 Release 目录。Windows 原生运行和账号登录需在 Windows 设备验证。

Android 可通过 AndroidX WebKit 的 MULTI_PROFILE / WebViewCompat.setProfile 实现类似的隔离。是否支持必须在运行时检查 WebViewFeature.MULTI_PROFILE；不支持的设备不应回退到共享 Cookie 的多账号模式。当前未实现 Android 版。

## 下载 / Downloads

👉 **[前往 GitHub Releases 下载已打包的应用](https://github.com/KevinZoro/Muse-Deck-Tabs/releases)**

- **macOS 2.2.4**：[直接下载 Apple Silicon ZIP](https://github.com/KevinZoro/Muse-Deck-Tabs/releases/download/v2.2.4-macos/Muse-Deck-Tabs-2.2.4-macOS-arm64.zip) · [SHA-256](https://github.com/KevinZoro/Muse-Deck-Tabs/releases/download/v2.2.4-macos/Muse-Deck-Tabs-2.2.4-macOS-arm64.zip.sha256)（macOS 14+，修复网页上传无反应、启用视频全屏、修复下载目录异常提示被覆盖及弹窗上限提示）。解压后打开 `.app`；预览版暂未经过 Apple 公证。最新 macOS 源码见 [2.2.4 标签](https://github.com/KevinZoro/Muse-Deck-Tabs/tree/v2.2.4-macos)。
- **Windows 2.3 预览版**：[直接下载 Windows x64 ZIP](https://github.com/KevinZoro/Muse-Deck-Tabs/releases/download/v2.3.0-windows/Muse-Deck-Tabs-2.3-windows-x64.zip)。解压整个文件夹后运行 `MuseDeckTabs.exe`，不要只复制 EXE；最新跨平台修复（含 Windows `Ctrl` 快捷键适配）将在下一次 Windows Release 发布。

每个 Release 提供对应版本、适用系统及测试说明；如附有 SHA-256 校验文件，请先核对下载包。
