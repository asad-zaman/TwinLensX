import Cocoa
import FlutterMacOS
import PDFKit

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private var channel: FlutterMethodChannel?

  override func awakeFromNib() {
    // Flutter on macOS does not hand command-line arguments to Dart by itself.
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
    let flutterViewController = FlutterViewController(project: project)
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1300, height: 820))
    self.center()
    self.delegate = self
    // The tabs take the place of the title bar.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.contentMinSize = NSSize(width: 760, height: 480)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // One panel for files and folders; Flutter's picker package offers them only separately.
    channel = FlutterMethodChannel(name: "twinlens/picker", binaryMessenger: flutterViewController.engine.binaryMessenger)
    registerForDraggedTypes([.fileURL])
    channel?.setMethodCallHandler { [unowned self] call, result in
        if call.method == "pdfText", let path = call.arguments as? String {
          // Large documents take a while, so not on the main thread.
          DispatchQueue.global(qos: .userInitiated).async {
            let document = PDFDocument(url: URL(fileURLWithPath: path))
            let text = document.flatMap { pdf in
              pdf.isLocked ? nil : (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }.joined(separator: "\n")
            }
            DispatchQueue.main.async { result(text) }
          }
          return
        }
        if call.method == "drag" {
          if let event = NSApp.currentEvent { self.performDrag(with: event) }
          return result(nil)
        }
        if call.method == "zoom" {
          self.performZoom(nil)
          return result(nil)
        }
        guard call.method == "pick" else { return result(FlutterMethodNotImplemented) }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.showsHiddenFiles = true
        if let start = call.arguments as? String { panel.directoryURL = URL(fileURLWithPath: start) }
        panel.beginSheetModal(for: self) { response in
          result(response == .OK ? panel.url?.path : nil)
        }
      }

    super.awakeFromNib()
    placeButtons()
  }

  // As high as the row of tabs in tabs.dart, so the window buttons sit level with them.
  private let tabRow: CGFloat = 42

  /// macOS puts the buttons back whenever it lays out the title bar.
  private func placeButtons() {
    guard !styleMask.contains(.fullScreen),
          let bar = standardWindowButton(.closeButton)?.superview, let container = bar.superview
    else { return }
    container.frame = NSRect(x: 0, y: frame.height - tabRow, width: frame.width, height: tabRow)
    for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
      guard let button = standardWindowButton(kind) else { continue }
      button.setFrameOrigin(NSPoint(x: 14 + CGFloat(i) * 20, y: (tabRow - button.frame.height) / 2))
    }
  }

  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    placeButtons()
  }

  func windowDidResize(_ notification: Notification) { placeButtons() }
  func windowDidBecomeKey(_ notification: Notification) { placeButtons() }
  func windowWillEnterFullScreen(_ notification: Notification) { channel?.invokeMethod("fullScreen", arguments: true) }
  func windowDidExitFullScreen(_ notification: Notification) {
    channel?.invokeMethod("fullScreen", arguments: false)
    placeButtons()
  }

  // Files dragged from Finder. Flutter does not receive these by itself.
  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
    guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
          !urls.isEmpty
    else { return false }
    channel?.invokeMethod("drop", arguments: [
      "paths": urls.map { $0.path },
      "x": Double(sender.draggingLocation.x / max(frame.width, 1)),
    ])
    return true
  }

  // The close button quits through the app, so Dart can ask about unsaved changes.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}
