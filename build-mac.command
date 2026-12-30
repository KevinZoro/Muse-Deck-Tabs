#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
flutter pub get
flutter test --no-pub
if [[ "$(uname -m)" == arm64 || "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
  FLUTTER_XCODE_ARCHS=arm64 FLUTTER_XCODE_EXCLUDED_ARCHS=x86_64 flutter build macos --release --no-pub
else
  FLUTTER_XCODE_ARCHS=x86_64 FLUTTER_XCODE_EXCLUDED_ARCHS=arm64 flutter build macos --release --no-pub
fi
echo "构建完成：$PWD/build/macos/Build/Products/Release/Muse Deck Tabs.app"
