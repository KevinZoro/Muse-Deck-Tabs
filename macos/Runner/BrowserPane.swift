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
  private(set) var selected: UUID
  var changed: (([String:Any])->Void)?
  private var observations: [ObjectIdentifier:[NSKeyValueObservation]] = [:]

  // Test harness may provide fresh UUIDs and a loopback fixture; production uses defaults.
  init(identifiers: [UUID] = BrowserPane.stores, initialURL: URL = BrowserPane.home) {
    precondition(!identifiers.isEmpty && Set(identifiers).count == identifiers.count)
    self.selected = identifiers[0]
    self.identifiers = identifiers
    self.initialURL = initialURL
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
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
    decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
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
    guard let i=index(webView), viewStacks[i,default:[]].count<4 else { return nil }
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
  func webView(_ webView:WKWebView, navigationAction:WKNavigationAction, didBecome download:WKDownload) { register(download) }
  func webView(_ webView:WKWebView, navigationResponse:WKNavigationResponse, didBecome download:WKDownload) { register(download) }
  private func register(_ download:WKDownload) { downloads.append(download); download.delegate=self }
  func download(_ download:WKDownload, decideDestinationUsing response:URLResponse, suggestedFilename:String, completionHandler:@escaping (URL?)->Void) {
    let panel=NSSavePanel()
    panel.nameFieldStringValue=URL(fileURLWithPath:suggestedFilename).lastPathComponent
    let complete:(NSApplication.ModalResponse)->Void = { result in
      guard result == .OK, let url=panel.url, !FileManager.default.fileExists(atPath:url.path) else { completionHandler(nil); return }
      completionHandler(url)
    }
    if let w=window { panel.beginSheetModal(for:w,completionHandler:complete) } else { completionHandler(nil) }
  }
  func downloadDidFinish(_ download:WKDownload) { downloads.removeAll { $0 === download } }
  func download(_ download:WKDownload, didFailWithError error:Error, resumeData:Data?) { downloads.removeAll { $0 === download }; issue(selected,"下载未完成，请重试。") }
}
