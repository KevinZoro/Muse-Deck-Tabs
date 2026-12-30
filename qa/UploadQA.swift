import AppKit
import WebKit

@main struct UploadQA {
  struct PanelSnapshot {
    let canChooseFiles: Bool
    let canChooseDirectories: Bool
    let allowsMultipleSelection: Bool
    let resolvesAliases: Bool
    let hasWindow: Bool
  }

  @MainActor static func main() async throws {
    let port = Int(CommandLine.arguments[1])!
    let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    let singleFile = root.appendingPathComponent("alpha.txt")
    let secondFile = root.appendingPathComponent("中文文件.txt")
    let nestedDir = root.appendingPathComponent("folder", isDirectory: true)
    let nestedFile = nestedDir.appendingPathComponent("inside.txt")
    try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
    try "single-upload-payload".write(to: singleFile, atomically: true, encoding: .utf8)
    try "second-upload-payload".write(to: secondFile, atomically: true, encoding: .utf8)
    try "nested-folder-payload".write(to: nestedFile, atomically: true, encoding: .utf8)

    var plannedResponses: [[URL]?] = [
      [singleFile],
      nil,
      [singleFile, secondFile],
      [nestedDir],
      [secondFile]
    ]
    var observedPanels: [PanelSnapshot] = []

    let ids = (0..<5).map { _ in UUID() }
    let pane = BrowserPane(
      identifiers: ids,
      initialURL: URL(string: "http://127.0.0.1:\(port)/")!,
      openPanelPresenter: { panel, window, completion in
        observedPanels.append(PanelSnapshot(
          canChooseFiles: panel.canChooseFiles,
          canChooseDirectories: panel.canChooseDirectories,
          allowsMultipleSelection: panel.allowsMultipleSelection,
          resolvesAliases: panel.resolvesAliases,
          hasWindow: window != nil
        ))
        let next = plannedResponses.isEmpty ? nil : plannedResponses.removeFirst()
        DispatchQueue.main.async { completion(next) }
      }
    )
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
      styleMask: .titled,
      backing: .buffered,
      defer: false
    )
    window.contentView = pane

    func wait(_ condition: () async throws -> Bool) async throws {
      for _ in 0..<200 {
        if try await condition() { return }
        try await Task.sleep(nanoseconds: 100_000_000)
      }
      throw NSError(domain: "UploadQA timed out", code: 1)
    }

    guard pane.selectStore(ids[0]) else { fatalError("Cannot open fixture") }
    try await wait { pane.current?.title == "Upload QA fixture" && !(pane.current?.isLoading ?? true) }
    let view = pane.current!
    guard view.url?.host == "127.0.0.1", view.url?.port == port else { fatalError("Wrong fixture") }

    // 0. Element fullscreen enabled
    guard view.configuration.preferences.isElementFullscreenEnabled else {
      fatalError("Element fullscreen was not enabled")
    }
    print("PASS element fullscreen enabled")

    // 1. Single file upload
    try await view.evaluateJavaScript("document.getElementById('single').click()")
    try await wait {
      let event = try await view.evaluateJavaScript("window.lastEvent") as? String ?? ""
      return event.contains("single-upload-payload") && event.contains("alpha.txt")
    }
    guard observedPanels.count == 1,
          observedPanels[0].canChooseFiles,
          !observedPanels[0].canChooseDirectories,
          !observedPanels[0].allowsMultipleSelection,
          observedPanels[0].resolvesAliases,
          observedPanels[0].hasWindow else {
      fatalError("Unexpected single-file panel configuration: \(observedPanels)")
    }
    print("PASS single file upload")

    // 2. Cancel keeps existing selection and does not emit change
    let countBeforeCancel = try await view.evaluateJavaScript("window.changeCount") as? Int ?? -1
    try await view.evaluateJavaScript("document.getElementById('single').click()")
    try await wait { observedPanels.count == 2 }
    try await Task.sleep(nanoseconds: 300_000_000)
    let countAfterCancel = try await view.evaluateJavaScript("window.changeCount") as? Int ?? -1
    guard countBeforeCancel == 1, countAfterCancel == 1 else {
      fatalError("Cancel unexpectedly triggered change: before=\(countBeforeCancel) after=\(countAfterCancel)")
    }
    print("PASS cancel panel preserves state")

    // 3. Multiple file upload
    try await view.evaluateJavaScript("document.getElementById('multi').click()")
    try await wait {
      let event = try await view.evaluateJavaScript("window.lastEvent") as? String ?? ""
      return event.contains("single-upload-payload") && event.contains("second-upload-payload") && event.contains("中文文件.txt")
    }
    guard observedPanels.count == 3,
          observedPanels[2].canChooseFiles,
          !observedPanels[2].canChooseDirectories,
          observedPanels[2].allowsMultipleSelection else {
      fatalError("Unexpected multi-file panel configuration: \(observedPanels[2])")
    }
    print("PASS multiple file upload")

    // 4. Directory upload (webkitdirectory)
    try await view.evaluateJavaScript("document.getElementById('dir').click()")
    try await wait {
      let event = try await view.evaluateJavaScript("window.lastEvent") as? String ?? ""
      return event.contains("nested-folder-payload") && event.contains("folder/inside.txt")
    }
    guard observedPanels.count == 4,
          !observedPanels[3].canChooseFiles,
          observedPanels[3].canChooseDirectories else {
      fatalError("Unexpected directory panel configuration: \(observedPanels[3])")
    }
    print("PASS directory upload")

    // 5. Upload inside popup window
    try await view.evaluateJavaScript("document.getElementById('openPopup').click()")
    try await wait {
      (pane.snapshot()["popupCount"] as? Int ?? 0) == 1 &&
      pane.current?.title == "Upload QA popup" &&
      !(pane.current?.isLoading ?? true)
    }
    let popup = pane.current!
    try await popup.evaluateJavaScript("document.getElementById('popupFile').click()")
    try await wait {
      let event = try await popup.evaluateJavaScript("window.lastEvent") as? String ?? ""
      return event.contains("second-upload-payload") && event.contains("中文文件.txt")
    }
    guard observedPanels.count == 5, observedPanels[4].hasWindow else {
      fatalError("Unexpected popup panel state")
    }
    print("PASS popup file upload")

    // 6. Popup limit emits explicit user-facing error instead of silently failing
    try await pane.current!.evaluateJavaScript("document.getElementById('openPopup').click()")
    try await wait {
      (pane.snapshot()["popupCount"] as? Int ?? 0) == 2 &&
      pane.current?.title == "Upload QA popup" &&
      !(pane.current?.isLoading ?? true)
    }
    try await pane.current!.evaluateJavaScript("document.getElementById('openPopup').click()")
    try await wait {
      (pane.snapshot()["popupCount"] as? Int ?? 0) == 3 &&
      pane.current?.title == "Upload QA popup" &&
      !(pane.current?.isLoading ?? true)
    }
    try await pane.current!.evaluateJavaScript("document.getElementById('openPopup').click()")
    try await wait { (pane.snapshot()["error"] as? String ?? "").contains("弹窗数量已达上限") }
    print("PASS popup limit notice")

    withExtendedLifetime(window) {}
  }
}
