# AGENTS.md

在本仓库进行开发、修复、构建或发版时，必须遵守以下规范（详细说明见 `CONTRIBUTING.md`）：

## 必守红线
- 不得修改前 5 个默认工作区的永久 UUID（`4d555345-4445-434b-8000-000000000001..05`）和 macOS Bundle ID（`dev.ttplayai.musedeck.tabs`）。
- 不得破坏独立 WebKit / WebView2 数据分区隔离，不得读取或转移用户其他浏览器的登录态。
- 提交到仓库的图片、录屏、日志必须完全脱敏。

## 修改后必跑验证
- 公共 Dart / UI 修改：`flutter test --no-pub`
- macOS 原生代码修改（`macos/**`）：运行 `qa/UploadQA.swift`、`qa/DownloadQA.swift`（涉及数据分区时加跑 `qa/WebKitQA.swift`），以及 `bash build-mac.command`。
- Windows 相关修改（`windows_app/**` 或公共 `lib/**`）：在 `windows_app/` 下运行 `flutter analyze --no-pub` 与 `flutter test --no-pub`。

## 发版硬性规范
- 每次打包新的 Release **必须同步版本号**（`pubspec.yaml`、`versionLabel`、`README.md`），**必须生成 `.zip` 和 `.sha256`**，**必须创建规范 Tag（`v<ver>-macos` / `v<ver>-windows`）并上传到 GitHub Releases 页面**。
- macOS 发版优先使用 `scripts/release-mac.sh`（先 `--dry-run` 验证，确认后正式发布）；未经用户明确要求不要自行执行 `git push` 或对外发布 Release。
- Windows 发版通过推送 `v<ver>-windows` Tag 触发 `.github/workflows/windows.yml` 自动打包并上传到 GitHub Releases。
