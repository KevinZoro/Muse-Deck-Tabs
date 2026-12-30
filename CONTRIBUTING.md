# 研发与发布流程规范

本文档定义 Muse Deck Tabs 的标准研发、验证与 Release 发布流程，适用于所有维护者与自动化工具。

## 1. 分支与提交规范

- `main` 分支保持随时可构建、可测试状态。
- 功能开发与缺陷修复建议使用独立分支（如 `fix/macos-upload`、`feat/windows-downloads`），经自测通过后合并回 `main`。
- Commit message 采用 Conventional Commits 风格，跨平台改动注明平台 scope：
  - `fix(macOS): enable WKWebView file upload open panel`
  - `feat(windows): support custom download folder`
  - `docs: update release workflow and download links`
  - `test: add end-to-end upload QA fixture`

## 2. 数据安全与兼容性红线

任何改动都不得违反以下约束：

1. **既有工作区标识不可变更**：默认 01–05 工作区的永久 UUID（`4d555345-4445-434b-8000-000000000001..05`）和 macOS Bundle ID（`dev.ttplayai.musedeck.tabs`）必须保持不变。
2. **数据清单向后兼容**：持久化清单变更须保持原子写入与文件锁保护，损坏清单必须拒绝加载且不得覆盖原文件。
3. **会话严格隔离**：不得读取、搬运或共享用户其他浏览器的 Cookie/密码，也不得在工作区间串用数据分区。
4. **隐私脱敏**：提交到仓库的截图、录屏、日志与 Release 附图不得包含真实账号信息或私人网页内容。

## 3. 变更验证清单

提交或合入代码前，按改动范围完成以下验证：

### 通用 / Flutter 变更
```bash
flutter pub get
flutter test --no-pub
```

### macOS 原生变更（`macos/**`）
除 Flutter 单元测试外，还必须运行相关 WebKit 端到端 QA，并验证 Release 构建：
- 上传回归：`qa/UploadQA.swift` + `qa/upload_fixture.py`
- 下载回归：`qa/DownloadQA.swift` + `qa/download_fixture.py`
- 多分区隔离回归（涉及 data store / 会话改动时）：`qa/WebKitQA.swift` + `qa/fixture.py`
- 完整构建：`bash build-mac.command`

### Windows 变更（`windows_app/**` 或公共 `lib/**`）
```bash
cd windows_app
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```
并确认 GitHub Actions `Windows build and WebView2 smoke` 通过。

## 4. 版本号同步清单

每次发布新版本前，必须先同步对应平台的全部版本号，避免包名、界面显示与文档脱节：

### macOS 发版需同步
1. `pubspec.yaml`：`version: X.Y.Z+N`
2. `lib/workspace_app.dart`：`CatalogBrowser.versionLabel`（设为 `'X.Y.Z'`）
3. `README.md`：顶部版本标题、说明及「下载 / Downloads」区直链与校验链接

### Windows 发版需同步
1. `windows_app/pubspec.yaml`：`version: X.Y.Z+N`
2. `windows_app/lib/windows_browser.dart`：`WindowsCatalogBrowser.versionLabel`（设为 `'X.Y.Z'`）
3. `README.md`：Windows 预览章节与「下载 / Downloads」区直链

## 5. 标准 Release 发布流程（强制上传 GitHub Releases）

**原则：每次打包新的 Release，必须生成校验文件、打对应 Git Tag，并将构建产物上传到 GitHub Releases 页面，再同步 `README.md` 下载入口。**

### Tag 与产物命名规范
- **macOS**
  - Git Tag：`v<version>-macos`（例如 `v2.2.4-macos`）
  - 压缩包：`Muse-Deck-Tabs-<version>-macOS-<arch>.zip`（例如 `Muse-Deck-Tabs-2.2.4-macOS-arm64.zip`）
  - 校验文件：`Muse-Deck-Tabs-<version>-macOS-<arch>.zip.sha256`
- **Windows**
  - Git Tag：`v<version>-windows`（例如 `v2.3.1-windows`）
  - 压缩包：`Muse-Deck-Tabs-<version>-windows-x64.zip`
  - 校验文件：`Muse-Deck-Tabs-<version>-windows-x64.zip.sha256`

### macOS 标准发版步骤
1. 同步版本号并提交到 `main`，确保 `git status` 干净。
2. 先执行预演构建与全量 QA（不打 tag、不上传）：
   ```bash
   bash scripts/release-mac.sh --dry-run
   ```
3. 确认产物与实机抽检无误后，执行正式发布（自动校验版本一致性、跑测试与 QA、打包 ZIP + SHA-256、创建并推送 Tag、上传至 GitHub Releases）：
   ```bash
   bash scripts/release-mac.sh --notes "本次变更摘要"
   ```
4. 检查 GitHub Releases 页面确认 ZIP 与 `.sha256` 附件完整可下载，且 `README.md` 指向最新 Release。

### Windows 标准发版步骤
1. 同步 Windows 版本号并提交推送到 `main`。
2. 创建并推送 `v<version>-windows` Tag：
   ```bash
   git tag -a v2.3.1-windows -m "Release Windows 2.3.1"
   git push origin v2.3.1-windows
   ```
3. GitHub Actions（`.github/workflows/windows.yml`）会自动构建 Windows x64 Release、生成 `.sha256` 校验文件并发布到 GitHub Releases 页面。
4. 校验 GitHub Releases 页面附件完整并更新 `README.md` 下载链接。

### Release 说明必含内容
每个 GitHub Release 描述应包含：
- 适用系统与架构（如 `macOS 14+ / Apple Silicon` 或 `Windows 10/11 x64`）
- 本次新增功能与修复项
- 已执行的自动化测试与实机验证范围
- 已知限制（如未经过 Apple 公证时的打开方式提示）
- SHA-256 校验说明
