import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = DemoModel()
  private(set) var demo: DemoWindowController!
  private var shortcut: GlobalHotKey?

  func applicationDidFinishLaunching(_ notification: Notification) {
    demo = DemoWindowController(model: model)
    do {
      shortcut = try GlobalHotKey { [weak self] in
        MainActor.assumeIsolated { self?.demo.toggle() }
      }
    } catch { model.shortcutError = error.localizedDescription }
    demo.show()
    Task { await model.reload(initial: true) }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationWillTerminate(_ notification: Notification) { model.stop() }
}
