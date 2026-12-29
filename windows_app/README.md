# Muse Deck Tabs for Windows (2.3 preview)

This Windows Flutter executable reuses the macOS app's shared workspace UI and workspace catalog. It uses Microsoft Edge WebView2 via flutter_inappwebview 6.1.5 (Windows implementation 0.6.0).

Requirements: Windows 10/11 x64, Evergreen WebView2 Runtime, Microsoft Visual C++ runtime. Development: Flutter 3.44.2, Visual Studio C++ desktop workload, NuGet.

From this directory:
```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```
Distribute the complete Release directory, not the EXE alone.

Each workspace lazily creates a separate environment with a permanent UUID-based directory under `%LOCALAPPDATA%\Muse Deck Tabs\WebView2Workspaces`. No profile is shared or cleared, and the logged-in state is never read or transferred between platforms. Other webviews stay mounted when toggling; each popup belongs only to its originating environment. Sign in manually. If a provider declines embedded authentication, use the independent Chrome fallback, which requires separate sign-in. Camera and microphone WebView permissions are not automatically granted; the preview rejects them. No automatic signups or bypassing service restrictions.

For a native synthetic isolation test, on a real Windows desktop:
```powershell
flutter test integration_test/webview2_isolation_test.dart -d windows
```
It uses only a new temporary directory and a loopback HTTP server, not production Muse sessions.
