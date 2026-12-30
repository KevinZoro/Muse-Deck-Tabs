#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

DRY_RUN=false
NOTES=""
NOTES_FILE=""
PRERELEASE=false
ALLOW_DIRTY=false

usage() {
  cat <<'EOF'
用法: bash scripts/release-mac.sh [选项]

选项:
  --dry-run             仅执行校验、测试、构建与本地打包，不创建 Tag 也不上传 GitHub Release
  --notes <text>        指定 GitHub Release 说明文本
  --notes-file <path>   从文件读取 GitHub Release 说明
  --prerelease          标记为 GitHub Pre-release
  --allow-dirty         允许存在未提交变更（仅建议配合 --dry-run 调试使用）
  -h, --help            显示帮助

流程:
  1. 校验 pubspec.yaml 与 lib/workspace_app.dart 版本号一致
  2. 运行 Flutter 单元测试、UploadQA、DownloadQA
  3. 执行 build-mac.command 构建 Release .app
  4. 使用 ditto 打包 ZIP 并生成 SHA-256 校验文件（输出至 build/release/）
  5. 非 dry-run 模式下：创建并推送 v<version>-macos Tag，调用 gh release create 上传 ZIP 与 .sha256
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --notes) NOTES="${2:-}"; shift 2 ;;
    --notes-file) NOTES_FILE="${2:-}"; shift 2 ;;
    --prerelease) PRERELEASE=true; shift ;;
    --allow-dirty) ALLOW_DIRTY=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "错误：scripts/release-mac.sh 必须在 macOS 上运行。" >&2
  exit 1
fi

if [[ "$ALLOW_DIRTY" == false ]]; then
  DIRTY=$(git status --porcelain -- ':(exclude)macos/Flutter/GeneratedPluginRegistrant.swift')
  if [[ -n "$DIRTY" ]]; then
    echo "错误：工作区存在未提交改动，请先提交后再发版（调试可加 --dry-run --allow-dirty）：" >&2
    echo "$DIRTY" >&2
    exit 1
  fi
fi

VERSION=$(awk '/^version:/ { sub(/\+.*/, "", $2); print $2; exit }' pubspec.yaml)
UI_VERSION=$(sed -nE "s/.*String get versionLabel => '([^']+)'.*/\1/p" lib/workspace_app.dart | head -n 1)

if [[ -z "$VERSION" ]]; then
  echo "错误：无法从 pubspec.yaml 解析版本号。" >&2
  exit 1
fi

if [[ "$VERSION" != "$UI_VERSION" ]]; then
  echo "错误：版本号不一致 — pubspec.yaml 为 '$VERSION'，lib/workspace_app.dart 为 '$UI_VERSION'。" >&2
  exit 1
fi

if [[ "$(uname -m)" == arm64 || "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
  ARCH="arm64"
else
  ARCH="x86_64"
fi
TAG="v${VERSION}-macos"
ARTIFACT_DIR="build/release"
ZIP_NAME="Muse-Deck-Tabs-${VERSION}-macOS-${ARCH}.zip"
ZIP_PATH="${ARTIFACT_DIR}/${ZIP_NAME}"
SHA_PATH="${ZIP_PATH}.sha256"
APP_PATH="build/macos/Build/Products/Release/Muse Deck Tabs.app"

if [[ "$DRY_RUN" == false ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "错误：未找到 gh CLI，请先安装并执行 gh auth login。" >&2
    exit 1
  fi
  if ! gh auth status >/dev/null 2>&1; then
    echo "错误：gh CLI 未登录，请先执行 gh auth login。" >&2
    exit 1
  fi
  if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
    echo "错误：本地已存在 Tag ${TAG}，请先递增版本号。" >&2
    exit 1
  fi
fi

echo "==> [1/4] 运行 macOS WebKit 上传与下载 QA..."
TMP_QA=$(mktemp -d)
cleanup() {
  kill "${UPLOAD_PID:-}" "${DOWNLOAD_PID:-}" 2>/dev/null || true
  rm -rf "$TMP_QA"
}
trap cleanup EXIT

swiftc -parse-as-library -framework AppKit -framework WebKit macos/Runner/BrowserPane.swift qa/UploadQA.swift -o "$TMP_QA/UploadQA"
python3 qa/upload_fixture.py "$TMP_QA/upload_port" &
UPLOAD_PID=$!
for _ in $(seq 1 50); do [[ -s "$TMP_QA/upload_port" ]] && break; sleep 0.1; done
mkdir -p "$TMP_QA/upload_files"
"$TMP_QA/UploadQA" "$(cat "$TMP_QA/upload_port")" "$TMP_QA/upload_files"
kill "$UPLOAD_PID" 2>/dev/null || true
unset UPLOAD_PID

swiftc -parse-as-library -framework AppKit -framework WebKit macos/Runner/BrowserPane.swift qa/DownloadQA.swift -o "$TMP_QA/DownloadQA"
python3 qa/download_fixture.py "$TMP_QA/download_port" &
DOWNLOAD_PID=$!
for _ in $(seq 1 50); do [[ -s "$TMP_QA/download_port" ]] && break; sleep 0.1; done
mkdir -p "$TMP_QA/download_files"
"$TMP_QA/DownloadQA" "$(cat "$TMP_QA/download_port")" "$TMP_QA/download_files"
kill "$DOWNLOAD_PID" 2>/dev/null || true
unset DOWNLOAD_PID

echo "==> [2/4] 运行 Flutter 测试并构建 macOS Release..."
bash build-mac.command

if [[ ! -d "$APP_PATH" ]]; then
  echo "错误：未找到构建产物 $APP_PATH" >&2
  exit 1
fi

BUILT_ARCHS=$(lipo -archs "${APP_PATH}/Contents/MacOS/Muse Deck Tabs")
if [[ " ${BUILT_ARCHS} " != *" ${ARCH} "* ]]; then
  echo "错误：构建产物架构 (${BUILT_ARCHS}) 与预期 (${ARCH}) 不一致。" >&2
  exit 1
fi

echo "==> [3/4] 打包 ZIP 与生成 SHA-256 校验文件..."
mkdir -p "$ARTIFACT_DIR"
rm -f "$ZIP_PATH" "$SHA_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
(cd "$ARTIFACT_DIR" && shasum -a 256 "$ZIP_NAME" > "${ZIP_NAME}.sha256")
cat "$SHA_PATH"

if [[ "$DRY_RUN" == true ]]; then
  echo "==> [4/4] Dry-run 完成（未打 Tag、未上传 GitHub Release）："
  echo "    ZIP: $ZIP_PATH"
  echo "    SHA: $SHA_PATH"
  exit 0
fi

echo "==> [4/4] 创建 Tag ${TAG} 并上传至 GitHub Releases..."
git tag -a "$TAG" -m "Release macOS ${VERSION}"
git push origin "$TAG"

GH_ARGS=(
  release create "$TAG"
  "$ZIP_PATH"
  "$SHA_PATH"
  --title "Muse Deck Tabs ${VERSION} (macOS ${ARCH})"
)

if [[ "$PRERELEASE" == true ]]; then
  GH_ARGS+=(--prerelease)
fi

if [[ -n "$NOTES_FILE" ]]; then
  GH_ARGS+=(--notes-file "$NOTES_FILE")
elif [[ -n "$NOTES" ]]; then
  GH_ARGS+=(--notes "$NOTES")
else
  GH_ARGS+=(--generate-notes)
fi

gh "${GH_ARGS[@]}"
echo "发布完成：已上传 ${ZIP_NAME} 及校验文件至 GitHub Release ${TAG}。请记得同步更新 README.md 中的下载链接。"
