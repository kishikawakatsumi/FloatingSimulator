import SwiftUI

@main
struct FloatingSimulatorApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

  var body: some Scene {
    MenuBarExtra("Floating Simulator", systemImage: "iphone.gen3") {
      Button("Show / Hide") {
        delegate.demo?.toggle()
      }
      Divider()
      Button("Quit Floating Simulator") {
        NSApplication.shared.terminate(nil)
      }
      .keyboardShortcut("q")
    }
  }
}
