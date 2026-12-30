import AppKit
import WebKit

@main struct DownloadQA {
  @MainActor static func main() async throws {
    let port=Int(CommandLine.arguments[1])!
    let root=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
    let app=NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let ids=(0..<5).map { _ in UUID() }
    let suite="MuseDeck.DownloadQA.\(UUID())"
    let preferences=UserDefaults(suiteName:suite)!
    defer { preferences.removePersistentDomain(forName:suite) }
    let pane=BrowserPane(identifiers:ids,initialURL:URL(string:"http://127.0.0.1:\(port)/")!,downloadDirectory:root,downloadPreferences:preferences)
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:600,height:400),styleMask:.titled,backing:.buffered,defer:false)
    window.contentView=pane
    func wait(_ condition:()->Bool) async throws {
      for _ in 0..<200 {
        if condition() {return}
        try await Task.sleep(nanoseconds:100_000_000)
      }
      throw NSError(domain:"DownloadQA timed out: \(pane.snapshot())",code:1)
    }
    func verify(_ name:String,_ content:String,folder:URL?=nil) async throws {
      let file=(folder ?? root).appendingPathComponent(name)
      try await wait { (pane.snapshot()["notice"] as? String ?? "").hasPrefix("已保存：\(name)") &&
        (try? String(contentsOf:file,encoding:.utf8)) == content }
      print("PASS \(name) exact bytes and workspace notice")
    }
    guard pane.selectStore(ids[0]) else {fatalError("Cannot open fixture")}
    try await wait { pane.current?.title == "Download QA fixture" && !pane.current!.isLoading }
    // Programmatic clicks are allowed only on the synthetic loopback fixture.
    let view=pane.current!
    guard view.url?.host=="127.0.0.1",view.url?.port==port else {fatalError("Wrong fixture")}
    try await view.evaluateJavaScript("document.getElementById('file').click()")
    try await verify("fixture.txt","local attachment fixture")
    try await view.evaluateJavaScript("blobDownload()")
    try await verify("fixture (1).txt","local blob fixture")
    try await view.evaluateJavaScript("blobDownload()")
    try await verify("fixture (2).txt","local blob fixture")
    let custom=root.appendingPathComponent("custom folder 中文",isDirectory:true)
    try FileManager.default.createDirectory(at:custom,withIntermediateDirectories:true)
    try pane.setDownloadFolder(custom)
    let recreated=BrowserPane(identifiers:ids,downloadDirectory:root,downloadPreferences:UserDefaults(suiteName:suite)!)
    guard try recreated.currentDownloadFolder().standardizedFileURL == custom.standardizedFileURL else {fatalError("Preference not persisted")}
    try await view.evaluateJavaScript("blobDownload()")
    try await verify("fixture.txt","local blob fixture",folder:custom)
    try await view.evaluateJavaScript("blobDownload()")
    try await verify("fixture (1).txt","local blob fixture",folder:custom)
    do {
      try pane.setDownloadFolder(custom.appendingPathComponent("fixture.txt"))
      fatalError("Accepted a file instead of a folder")
    } catch {}
    guard try pane.currentDownloadFolder().standardizedFileURL == custom.standardizedFileURL else {fatalError("Invalid folder replaced preference")}
    // Missing custom folder must keep specific permission/folder error notice.
    let missing=root.appendingPathComponent("removed-drive",isDirectory:true)
    try FileManager.default.createDirectory(at:missing,withIntermediateDirectories:true)
    try pane.setDownloadFolder(missing)
    try FileManager.default.removeItem(at:missing)
    try await view.evaluateJavaScript("blobDownload()")
    try await wait { (pane.snapshot()["notice"] as? String ?? "").contains("无法写入下载目录") }
    try await Task.sleep(nanoseconds:300_000_000)
    guard (pane.snapshot()["notice"] as? String ?? "").contains("无法写入下载目录") else {
      fatalError("Download destination error notice was overwritten: \(pane.snapshot()["notice"] ?? "")")
    }
    print("PASS missing custom folder preserves destination error notice")
    try pane.setDownloadFolder(nil)
    guard try recreated.currentDownloadFolder().standardizedFileURL == root.standardizedFileURL else {fatalError("Default not restored")}
    try await view.evaluateJavaScript("blobDownload()")
    try await verify("fixture (3).txt","local blob fixture")
    print("PASS custom location, persisted preferences, invalid folder rejection, reset, and no overwrite")
    withExtendedLifetime(window){}
  }
}
