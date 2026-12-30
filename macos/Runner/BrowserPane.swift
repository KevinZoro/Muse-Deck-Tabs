import AppKit
import WebKit

// Each account has its own permanent, documented WebKit data-store identifier.
// No cookies, passwords, fingerprint, or user-agent manipulation.
@available(macOS 14.0, *)
final class BrowserPane: NSView, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
  static let home = URL(string:"https://muse.ai/")!
  static let stores = (1...5).map { UUID(uuidString:String(format:"4D555345-4445-434B-8000-%012d",$0))! }
  private(set) var identifiers: [UUID]
  let initialURL: URL
  private(set) var viewStacks: [UUID:[WKWebView]] = [:]
  private var errors: [UUID:String] = [:]
  private var loadedViews = Set<ObjectIdentifier>()
  private var downloads: [WKDownload] = []
  private struct DownloadRecord { let store: UUID; var destination: URL?; var customError = false }
  private var downloadRecords: [ObjectIdentifier: DownloadRecord] = [:]
  private var downloadNotices: [UUID:String] = [:]
  private let downloadDirectory: URL?
  private let downloadPreferences: UserDefaults
  private static let downloadFolderKey = "downloadFolder.v1"
  private var downloadSettingsOpen = false
  typealias OpenPanelPresenter = (NSOpenPanel, NSWindow?, @escaping ([URL]?) -> Void) -> Void
  private let openPanelPresenter: OpenPanelPresenter
  private(set) var selected: UUID
  var changed: (([String:Any])->Void)?
  private var observations: [ObjectIdentifier:[NSKeyValueObservation]] = [:]

  // Test harness may provide fresh UUIDs and a loopback fixture; production uses defaults.
  init(identifiers: [UUID] = BrowserPane.stores, initialURL: URL = BrowserPane.home, downloadDirectory: URL? = nil, downloadPreferences: UserDefaults = .standard, openPanelPresenter: OpenPanelPresenter? = nil) {
    precondition(!identifiers.isEmpty && Set(identifiers).count == identifiers.count)
    self.selected = identifiers[0]
    self.identifiers = identifiers
    self.initialURL = initialURL
    self.downloadDirectory = downloadDirectory
    self.downloadPreferences = downloadPreferences
    self.openPanelPresenter = openPanelPresenter ?? BrowserPane.defaultOpenPanelPresenter
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
  }
  private static func defaultOpenPanelPresenter(_ panel:NSOpenPanel, in window:NSWindow?, completion:@escaping ([URL]?)->Void) {
    guard let window=window else { completion(nil); return }
    panel.beginSheetModal(for:window) { response in
      completion(response == .OK && !panel.urls.isEmpty ? panel.urls : nil)
    }
  }
  required init?(coder: NSCoder) { fatalError("Not used") }
  var current: WKWebView? { viewStacks[selected]?.last }
  private func index(_ view: WKWebView) -> UUID? {
    viewStacks.first(where: { $0.value.contains { $0 === view } })?.key
  }
  private func makeView(_ i: UUID, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
    let config = configuration ?? WKWebViewConfiguration()
    if configuration == nil {
      config.websiteDataStore = WKWebsiteDataStore(forIdentifier: i)
    }
    config.preferences.isElementFullscreenEnabled = true
    let view = WKWebView(frame:.zero, configuration:config)
    view.navigationDelegate = self
    view.uiDelegate = self
    view.allowsBackForwardNavigationGestures = true
    view.translatesAutoresizingMaskIntoConstraints = false
    view.isHidden = true
    addSubview(view)
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo:leadingAnchor),
      view.trailingAnchor.constraint(equalTo:trailingAnchor),
      view.topAnchor.constraint(equalTo:topAnchor),
      view.bottomAnchor.constraint(equalTo:bottomAnchor)
    ])
    viewStacks[i,default:[]].append(view)
    observations[ObjectIdentifier(view)] = [
      view.observe(\.url, options:[.new]) { [weak self] _,_ in self?.publish() },
      view.observe(\.title, options:[.new]) { [weak self] _,_ in self?.publish() },
      view.observe(\.isLoading, options:[.new]) { [weak self] _,_ in self?.publish() }
    ]
    return view
  }
  // Catalog updates may add/reorder stores, never remove or reassign them.
  @discardableResult func configure(_ ids: [UUID]) -> Bool {
    guard !ids.isEmpty, Set(ids).count == ids.count,
          Set(identifiers).isSubset(of: Set(ids)) else { return false }
    identifiers = ids
    publish()
    return true
  }
  func select(_ i: Int) {
    guard identifiers.indices.contains(i) else { return }
    _ = selectStore(identifiers[i])
  }
  @discardableResult func selectStore(_ store: UUID) -> Bool {
    guard identifiers.contains(store) else { return false }
    selected = store
    if viewStacks[store,default:[]].isEmpty {
      let v = makeView(store)
      v.load(URLRequest(url:initialURL))
    }
    reveal()
    return true
  }
  private func reveal() {
    let v = current
    for stack in viewStacks.values {
      for web in stack { web.isHidden = web !== v }
    }
    publish()
  }
  // Only normal navigation URLs are accepted in the address bar.
  func navigate(_ value: String) {
    let input = value.trimmingCharacters(in:.whitespacesAndNewlines)
    guard !input.isEmpty else { return }
    let normalized = input.contains("://") ? input : "https://"+input
    guard let url=URL(string:normalized), let scheme=url.scheme?.lowercased(),
          ["http","https"].contains(scheme), url.host != nil, url.user == nil, url.password == nil else {
      issue(selected,"请输入有效的 HTTP 或 HTTPS 地址。"); return
    }
    errors[selected] = ""
    current?.load(URLRequest(url:url))
    publish()
  }
  func back() { if current?.canGoBack == true { current?.goBack() } else { closePopup() } }
  func forward() { if current?.canGoForward == true { current?.goForward() } }
  func reload() { errors[selected] = ""; if current?.url == nil { current?.load(URLRequest(url:initialURL)) } else { current?.reload() }; publish() }
  func openHome() { navigate(BrowserPane.home.absoluteString) }
  func closePopup() {
    guard viewStacks[selected,default:[]].count > 1, let top=viewStacks[selected]?.last else { return }
    removePopup(top)
  }
  private func removePopup(_ view: WKWebView) {
    guard let i=index(view), viewStacks[i,default:[]].count > 1, viewStacks[i]?.first !== view else { return }
    observations.removeValue(forKey:ObjectIdentifier(view))
    loadedViews.remove(ObjectIdentifier(view))
    view.stopLoading()
    view.navigationDelegate=nil; view.uiDelegate=nil
    viewStacks[i,default:[]].removeAll { $0 === view }
    view.removeFromSuperview()
    reveal()
  }
  private func issue(_ index:UUID,_ message:String) {
    errors[index]=message
    publish()
  }
  // Address is UI-only: omit queries/fragments (which can contain auth codes).
  private func visibleURL(_ url:URL?) -> String {
    guard let url=url, var parts=URLComponents(url:url,resolvingAgainstBaseURL:false) else { return "" }
    parts.query=nil; parts.fragment=nil; parts.user=nil; parts.password=nil
    return parts.string ?? ""
  }
  func snapshot()->[String:Any] {
    let v=current
    return [
      "storeId": selected.uuidString.lowercased(),
      "url": visibleURL(v?.url),
      "loading": v?.isLoading ?? false,
      "title": v?.title ?? "",
      "canBack": v?.canGoBack ?? false,
      "canForward": v?.canGoForward ?? false,
      "popupCount": max(0,viewStacks[selected,default:[]].count-1),
      "startedIds": identifiers.filter { !(viewStacks[$0]?.isEmpty ?? true) }.map { $0.uuidString.lowercased() },
      "readyIds": identifiers.filter { id in
        guard let top = viewStacks[id]?.last else { return false }
        return loadedViews.contains(ObjectIdentifier(top)) && !top.isLoading && (errors[id] ?? "").isEmpty
      }.map { $0.uuidString.lowercased() },
      "failedIds": identifiers.filter { !(errors[$0] ?? "").isEmpty }.map { $0.uuidString.lowercased() },
      "notice": downloadNotices[selected] ?? "",
      "error": errors[selected] ?? ""
    ]
  }
  func publish() { changed?(snapshot()) }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
    let scheme=navigationAction.request.url?.scheme?.lowercased() ?? ""
    guard ["http","https","about","blob","data"].contains(scheme) else {
      if let i=index(webView) { issue(i,"该链接需要外部应用或浏览器；可手动使用完整 Chrome。") }
      decisionHandler(.cancel); return
    }
    decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
  }
  func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler:@escaping (WKNavigationResponsePolicy)->Void) {
    let disposition = (navigationResponse.response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased() ?? ""
    decisionHandler(!navigationResponse.canShowMIMEType || disposition.split(separator:";").first?.trimmingCharacters(in:.whitespaces) == "attachment" ? .download : .allow)
  }
  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation:WKNavigation!) {
    loadedViews.remove(ObjectIdentifier(webView))
    if let i=index(webView) { errors[i]="" }
    publish()
  }
  func webView(_ webView: WKWebView, didCommit navigation:WKNavigation!) { publish() }
  func webView(_ webView: WKWebView, didFinish navigation:WKNavigation!) {
    loadedViews.insert(ObjectIdentifier(webView))
    publish()
  }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation:WKNavigation!, withError error:Error) { failed(webView,error) }
  func webView(_ webView: WKWebView, didFail navigation:WKNavigation!, withError error:Error) { failed(webView,error) }
  private func failed(_ v:WKWebView,_ error:Error) {
    let ns=error as NSError
    if ns.domain==NSURLErrorDomain && ns.code==NSURLErrorCancelled { return }
    loadedViews.remove(ObjectIdentifier(v))
    if let i=index(v) { issue(i,"网页加载失败（\(ns.code)）。请检查网络，或使用完整 Chrome。") }
  }
  func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
    loadedViews.remove(ObjectIdentifier(webView))
    if let i=index(webView) { issue(i,"页面进程已退出。请点击刷新恢复。") }
  }
  // The WebKit-provided configuration preserves normal window.opener semantics.
  // Do not open popups in the system browser or another workspace's data store.
  func webView(_ webView: WKWebView, createWebViewWith configuration:WKWebViewConfiguration, for navigationAction:WKNavigationAction, windowFeatures:WKWindowFeatures)->WKWebView? {
    guard let i=index(webView) else { return nil }
    guard viewStacks[i,default:[]].count<4 else {
      issue(i,"当前工作区弹窗数量已达上限（3 个），请先关闭部分弹窗。"); return nil
    }
    guard configuration.websiteDataStore.identifier == i else {
      issue(i,"无法安全地在当前工作区打开此弹窗。请使用完整 Chrome。"); return nil
    }
    let popup=makeView(i,configuration:configuration)
    reveal()
    return popup
  }
  func webViewDidClose(_ webView:WKWebView) { removePopup(webView) }

  // Ordinary WebKit JavaScript dialogs remain explicitly user-controlled.
  func webView(_ webView:WKWebView, runJavaScriptAlertPanelWithMessage message:String, initiatedByFrame frame:WKFrameInfo, completionHandler:@escaping ()->Void) {
    let a=NSAlert(); a.messageText=frame.securityOrigin.host; a.informativeText=String(message.prefix(500))
    a.addButton(withTitle:"确定")
    if let w=window { a.beginSheetModal(for:w) { _ in completionHandler() } } else { completionHandler() }
  }
  func webView(_ webView:WKWebView, runJavaScriptConfirmPanelWithMessage message:String, initiatedByFrame frame:WKFrameInfo, completionHandler:@escaping (Bool)->Void) {
    let a=NSAlert(); a.messageText=frame.securityOrigin.host; a.informativeText=String(message.prefix(500))
    a.addButton(withTitle:"确定"); a.addButton(withTitle:"取消")
    if let w=window { a.beginSheetModal(for:w) { completionHandler($0 == .alertFirstButtonReturn) } } else { completionHandler(false) }
  }
  func webView(_ webView:WKWebView, runJavaScriptTextInputPanelWithPrompt prompt:String, defaultText:String?, initiatedByFrame frame:WKFrameInfo, completionHandler:@escaping (String?)->Void) {
    let a=NSAlert(); a.messageText=frame.securityOrigin.host; a.informativeText=String(prompt.prefix(500))
    let field=NSTextField(frame:NSRect(x:0,y:0,width:260,height:26)); field.stringValue=defaultText ?? ""
    a.accessoryView=field; a.addButton(withTitle:"确定"); a.addButton(withTitle:"取消")
    if let w=window { a.beginSheetModal(for:w) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue:nil) } } else { completionHandler(nil) }
  }
  // Ordinary WebKit file upload pickers remain explicitly user-controlled.
  func webView(_ webView:WKWebView, runOpenPanelWith parameters:WKOpenPanelParameters, initiatedByFrame frame:WKFrameInfo, completionHandler:@escaping ([URL]?)->Void) {
    let panel=NSOpenPanel()
    panel.canChooseFiles = !parameters.allowsDirectories
    panel.canChooseDirectories = parameters.allowsDirectories
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.resolvesAliases = true
    openPanelPresenter(panel, webView.window ?? window, completionHandler)
  }
  // Camera and microphone access are not granted inside embedded workspaces.
  func webView(_ webView:WKWebView, requestMediaCapturePermissionFor origin:WKSecurityOrigin, initiatedByFrame frame:WKFrameInfo, type:WKMediaCaptureType, decisionHandler:@escaping (WKPermissionDecision)->Void) {
    if let i=index(webView) {
      issue(i,"内嵌浏览器未启用麦克风或摄像头权限；如需使用请点击右上「Chrome」。")
    }
    decisionHandler(.deny)
  }
  func webView(_ webView:WKWebView, navigationAction:WKNavigationAction, didBecome download:WKDownload) { register(download, from:webView) }
  func webView(_ webView:WKWebView, navigationResponse:WKNavigationResponse, didBecome download:WKDownload) { register(download, from:webView) }

  private func register(_ download:WKDownload, from view:WKWebView) {
    guard let store=index(view) else { download.cancel { _ in }; return }
    let key=ObjectIdentifier(download)
    if downloadRecords[key] == nil {
      downloads.append(download)
      downloadRecords[key]=DownloadRecord(store:store,destination:nil)
    }
    download.delegate=self
    if view.url != nil && !(view.title ?? "").isEmpty { loadedViews.insert(ObjectIdentifier(view)) }
    downloadNotices[store]="正在准备下载…"
    publish()
  }

  // Preferences belong to the app, not to an individual website/account.
  // The shipped app is not sandboxed; a user-selected local folder persists
  // as a path and normal macOS filesystem permissions still apply.
  func defaultDownloadFolder() throws -> URL {
    if let folder=downloadDirectory { return folder }
    guard let base=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first else {
      throw CocoaError(.fileNoSuchFile)
    }
    return base.appendingPathComponent("Muse Deck Tabs",isDirectory:true)
  }

  func currentDownloadFolder() throws -> URL {
    if let path=downloadPreferences.string(forKey:Self.downloadFolderKey), path.hasPrefix("/") {
      return URL(fileURLWithPath:path,isDirectory:true)
    }
    return try defaultDownloadFolder()
  }

  func setDownloadFolder(_ folder:URL?) throws {
    if let folder=folder {
      var directory:ObjCBool=false
      guard folder.isFileURL,
            FileManager.default.fileExists(atPath:folder.path,isDirectory:&directory),
            directory.boolValue, FileManager.default.isWritableFile(atPath:folder.path) else {
        throw CocoaError(.fileWriteNoPermission)
      }
      downloadPreferences.set(folder.standardizedFileURL.path,forKey:Self.downloadFolderKey)
    } else {
      downloadPreferences.removeObject(forKey:Self.downloadFolderKey)
    }
  }

  func showDownloadSettings(completion:@escaping ()->Void) {
    guard !downloadSettingsOpen, let window=window else { completion(); return }
    downloadSettingsOpen=true
    let store=selected
    let alert=NSAlert()
    alert.messageText="下载目录"
    alert.informativeText="当前保存位置：\n\((try? currentDownloadFolder().path) ?? "系统下载目录")\n\n适用于所有工作区。已保存的文件不会移动。"
    alert.addButton(withTitle:"选择文件夹…")
    alert.addButton(withTitle:"恢复默认")
    alert.addButton(withTitle:"取消")
    func finish(_ notice:String?=nil) {
      if let notice=notice { self.downloadNotices[store]=notice; self.publish() }
      self.downloadSettingsOpen=false
      completion()
    }
    alert.beginSheetModal(for:window) { response in
      if response == .alertSecondButtonReturn {
        do { try self.setDownloadFolder(nil); finish("已恢复默认下载目录。") }
        catch { finish("无法恢复下载目录，请重试。") }
      } else if response == .alertFirstButtonReturn {
        DispatchQueue.main.async {
          let picker=NSOpenPanel()
          picker.title="选择下载文件夹"
          picker.prompt="使用此文件夹"
          picker.canChooseFiles=false
          picker.canChooseDirectories=true
          picker.allowsMultipleSelection=false
          picker.canCreateDirectories=true
          if let directory=try? self.currentDownloadFolder(), FileManager.default.fileExists(atPath:directory.path) {
            picker.directoryURL=directory
          } else {
            picker.directoryURL=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
          }
          picker.beginSheetModal(for:window) { result in
            guard result == .OK, let folder=picker.url else { finish(); return }
            do {
              try self.setDownloadFolder(folder)
              finish("下载目录已更新：\(folder.path)")
            } catch { finish("无法使用此文件夹，原下载目录未更改。") }
          }
        }
      } else { finish() }
    }
  }

  // Never create a missing custom folder (for example, a disconnected drive).
  // Never overwrite or open a downloaded file; report the actual destination.
  private func destination(_ suggested:String) throws -> URL {
    let fm=FileManager.default
    let folder=try currentDownloadFolder()
    if downloadPreferences.string(forKey:Self.downloadFolderKey) != nil {
      var directory:ObjCBool=false
      guard fm.fileExists(atPath:folder.path,isDirectory:&directory), directory.boolValue else {
        throw CocoaError(.fileNoSuchFile)
      }
    } else {
      try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    }
    let raw=URL(fileURLWithPath:suggested).lastPathComponent
    let clean=raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0 != "/" && $0 != "\\" }
    let filename=String(String.UnicodeScalarView(clean)).trimmingCharacters(in:.whitespacesAndNewlines)
    let portable=(filename.isEmpty || filename.hasPrefix(".")) ? "download" : String(filename.prefix(100))
    let base=(portable as NSString).deletingPathExtension
    let ext=(portable as NSString).pathExtension
    let reserved=Set(downloadRecords.values.compactMap { $0.destination?.path })
    for n in 0..<10000 {
      let stem=n==0 ? base : "\(base) (\(n))"
      let candidate=folder.appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)",isDirectory:false)
      if !fm.fileExists(atPath:candidate.path) && !reserved.contains(candidate.path) { return candidate }
    }
    throw CocoaError(.fileWriteFileExists)
  }

  func download(_ download:WKDownload, decideDestinationUsing response:URLResponse, suggestedFilename:String, completionHandler:@escaping (URL?)->Void) {
    let key=ObjectIdentifier(download)
    guard var rec=downloadRecords[key] else {completionHandler(nil);return}
    do {
      let url=try destination(suggestedFilename)
      rec.destination=url
      downloadRecords[key]=rec
      downloadNotices[rec.store]="正在下载：\(url.lastPathComponent)"
      publish()
      completionHandler(url)
    } catch {
      rec.customError=true
      downloadRecords[key]=rec
      downloadNotices[rec.store]="无法写入下载目录，请检查权限或目录是否存在。"
      publish();completionHandler(nil)
    }
  }

  func downloadDidFinish(_ download:WKDownload) {
    if let rec=downloadRecords.removeValue(forKey:ObjectIdentifier(download)) {
      downloadNotices[rec.store]="已保存：\(rec.destination?.lastPathComponent ?? "文件") · \(rec.destination?.deletingLastPathComponent().path ?? "下载目录")"
    }
    downloads.removeAll { $0 === download }
    publish()
  }

  func download(_ download:WKDownload, didFailWithError error:Error, resumeData:Data?) {
    if let rec=downloadRecords.removeValue(forKey:ObjectIdentifier(download)), !rec.customError {
      downloadNotices[rec.store]="下载失败或取消，请重试。"
    }
    downloads.removeAll { $0 === download }
    publish()
  }
}
