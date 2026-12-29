import Cocoa
import FlutterMacOS
import WebKit

@available(macOS 14.0, *)
final class MuseBrowserFactory: NSObject, FlutterPlatformViewFactory {
  private var channel:FlutterMethodChannel!
  private weak var browser:BrowserPane?
  init(messenger:FlutterBinaryMessenger) {
    super.init()
    channel = FlutterMethodChannel(name:"dev.ttplayai.musedeck/browser21",binaryMessenger:messenger)
    channel.setMethodCallHandler { [weak self] call,result in
      guard let pane=self?.browser else { result(FlutterError(code:"NOT_READY",message:"网页区域尚未加载",details:nil)); return }
      switch call.method {
      case "configure":
        guard let strings=call.arguments as? [String] else { result(FlutterError(code:"BAD_CATALOG",message:nil,details:nil)); return }
        let ids=strings.compactMap { UUID(uuidString:$0) }
        guard ids.count==strings.count, pane.configure(ids) else { result(FlutterError(code:"BAD_CATALOG",message:"工作区标识无效",details:nil)); return }
      case "selectStore":
        guard let raw=call.arguments as? String, let id=UUID(uuidString:raw), pane.selectStore(id) else { result(FlutterError(code:"BAD_INDEX",message:nil,details:nil)); return }
      case "navigate": if let url=call.arguments as? String { pane.navigate(url) }
      case "back": pane.back()
      case "forward": pane.forward()
      case "reload": pane.reload()
      case "home": pane.openHome()
      case "closePopup": pane.closePopup()
      case "downloadSettings":
        pane.showDownloadSettings { result(pane.snapshot()) }
        return
      case "state": break
      default: result(FlutterMethodNotImplemented); return
      }
      result(pane.snapshot())
    }
  }
  func create(withViewIdentifier viewId:Int64, arguments args:Any?)->NSView {
    let pane=BrowserPane()
    browser=pane
    pane.changed = { [weak self] state in self?.channel.invokeMethod("changed",arguments:state) }
    return pane
  }
}

class MainFlutterWindow: NSWindow {
  // Retain the factory/channel for the lifespan of this app window.
  private var museBrowserFactory: NSObject?
  override func awakeFromNib() {
    let controller = FlutterViewController()
    let frame = NSRect(x:self.frame.minX,y:self.frame.minY,width:1250,height:790)
    contentViewController=controller
    contentMinSize=NSSize(width:720,height:480)
    setFrame(frame,display:true)
    center()
    RegisterGeneratedPlugins(registry:controller)
    if #available(macOS 14.0, *) {
      let registrar=controller.registrar(forPlugin:"MuseEmbeddedBrowser")
      let factory=MuseBrowserFactory(messenger:registrar.messenger)
      registrar.register(factory,withId:"dev.ttplayai.musedeck/webkit")
      museBrowserFactory=factory
    }
    super.awakeFromNib()
  }
}
