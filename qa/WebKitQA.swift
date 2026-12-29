import AppKit
import WebKit

@main struct WebKitQA {
  @MainActor static func main() async {
    let args=CommandLine.arguments
    guard args.count==4, let port=Int(args[1]), args[2]=="write" || args[2]=="read" else { fatalError("arguments: port phase identifiers-file") }
    let identifiersFile=URL(fileURLWithPath:args[3])
    let ids:[UUID]
    if args[2]=="write" {
      ids=(0..<8).map { _ in UUID() }
      try! ids.map(\.uuidString).joined(separator:"\n").write(to:identifiersFile,atomically:true,encoding:.utf8)
    } else {
      ids=try! String(contentsOf:identifiersFile,encoding:.utf8).split(separator:"\n").map { UUID(uuidString:String($0))! }
    }
    let app=NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let home=URL(string:"http://127.0.0.1:\(port)/read")!
    let pane=BrowserPane(identifiers:Array(ids.prefix(5)),initialURL:home)
    // A test-only in-memory window, never displayed or controlled through OS UI.
    let w=NSWindow(contentRect:NSRect(x:0,y:0,width:600,height:400),styleMask:.titled,backing:.buffered,defer:false)
    w.contentView=pane
    func wait(_ view:WKWebView,_ title:String) async throws {
      for _ in 0..<200 {
        if !view.isLoading && view.title==title,
           let id=view.configuration.websiteDataStore.identifier,
           (pane.snapshot()["readyIds"] as? [String] ?? []).contains(id.uuidString.lowercased()) { return }
        try await Task.sleep(nanoseconds:100_000_000)
      }
      throw NSError(domain:"QA timeout: \(title)",code:1)
    }
    func values(_ view:WKWebView) async throws->String {
      // This evaluates JS only on the synthetic localhost fixture, never a user page.
      guard view.url?.host=="127.0.0.1",view.url?.port==port else {fatalError("Unexpected fixture destination")}
      let result=try await view.evaluateJavaScript("(document.cookie.match(/qa_slot=([^;]+)/)?.[1] || 'none')+'|'+(localStorage.getItem('qa_slot') || 'none')")
      return result as? String ?? "invalid"
    }
    do {
      var original:[ObjectIdentifier]=[]
      for i in 0..<8 {
        if i==5 {
          guard pane.configure(ids) else {fatalError("Dynamic expansion failed")}
          print("PASS dynamically added three WebKit stores")
        }
        guard pane.selectStore(ids[i]) else {fatalError("Selection failed")}
        let v=pane.current!
        try await wait(v,"Fixture read")
        let before=try await values(v)
        let expected=args[2]=="write" ? "none|none" : "\(i+1)|\(i+1)"
        guard before==expected else {throw NSError(domain:"Profile \(i+1) expected \(expected), got \(before)",code:2)}
        guard v.configuration.websiteDataStore.identifier==ids[i] else {fatalError("Wrong identifier")}
        if args[2]=="write"{
          pane.navigate("http://127.0.0.1:\(port)/set?slot=\(i+1)")
          try await wait(v,"Fixture set \(i+1)")
          let marker=try await values(v)
          guard marker=="\(i+1)|\(i+1)" else {fatalError("Synthetic marker failed")}
        }
        original.append(ObjectIdentifier(v))
        print("PASS profile \(i+1): \(args[2]) distinct persistent store")
      }
      guard pane.configure(Array(ids.reversed())) else {fatalError("Reorder failed")}
      guard !pane.configure(Array(ids.prefix(5))) else {fatalError("Removal should reject")}
      guard !pane.configure(ids+[ids[0]]) else {fatalError("Duplicates should reject")}
      for i in (0..<8).reversed() {
        guard pane.selectStore(ids[i]) else {fatalError("Selection failed")}
        let v=pane.current!
        guard ObjectIdentifier(v)==original[i],!v.isLoading else {fatalError("Switch rebuilt/reloaded view")}
        let marker=try await values(v)
        guard marker=="\(i+1)|\(i+1)" else {fatalError("Session crossed")}
      }
      print("PASS all eight view identities preserved after reorder and switch")
      guard (pane.snapshot()["readyIds"] as? [String] ?? []).count==8 else {fatalError("Ready state lost after switch")}
      pane.navigate("http://127.0.0.1:\(port)/drop")
      for _ in 0..<100 {
        if (pane.snapshot()["failedIds"] as? [String] ?? []).contains(ids[0].uuidString.lowercased()) { break }
        try await Task.sleep(nanoseconds:100_000_000)
      }
      guard (pane.snapshot()["failedIds"] as? [String] ?? []).contains(ids[0].uuidString.lowercased()),
            !(pane.snapshot()["readyIds"] as? [String] ?? []).contains(ids[0].uuidString.lowercased()) else {fatalError("Failed load displayed ready")}
      pane.navigate(home.absoluteString)
      try await wait(pane.current!,"Fixture read")
      guard (pane.snapshot()["readyIds"] as? [String] ?? []).count==8 else {fatalError("Ready state did not recover")}
      print("PASS readiness: eight ready, failure clears ready, recovery restores ready")
      if args[2]=="read" {
        // Remove ONLY independently generated QA identifiers.
        // They are never the production BrowserPane.stores.
        for id in ids {
          guard !BrowserPane.stores.contains(id) else {fatalError("Not a test store")}
        }
      }
      try await Task.sleep(nanoseconds:1_000_000_000)
      withExtendedLifetime(w) {}
      print("PASS \(args[2]) phase")
      exit(0)
    } catch {
      print("FAIL: \(error)");exit(1)
    }
  }
}
