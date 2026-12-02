import AppKit
import SwiftUI

final class DemoPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

@MainActor
final class DemoWindowController: NSObject, NSWindowDelegate {
  let panel: DemoPanel
  private let model: DemoModel

  init(model: DemoModel) {
    self.model = model
    let available = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    panel = DemoPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: min(860, available.height - 60)),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
    super.init()
    panel.title = "Floating Simulator"
    panel.delegate = self
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = false
    panel.isMovableByWindowBackground = false
    // Keynote's presentation sits above ordinary floating palettes.
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
    panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.contentMinSize = NSSize(width: 360, height: 560)
    panel.contentView = NSHostingView(rootView: ContentView(model: model))
    panel.setFrameOrigin(CGPoint(x: available.maxX - panel.frame.width - 28, y: available.midY - panel.frame.height / 2))
    panel.setFrameAutosaveName("FloatingSimulatorDemo")
  }

  func toggle() { panel.isVisible ? hide() : show() }

  func show() {
    // Summon on the display containing the mouse, including a separate presentation display.
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
      let available = screen.visibleFrame
      var frame = panel.frame
      frame.size.width = min(frame.width, available.width - 24)
      frame.size.height = min(frame.height, available.height - 24)
      frame.origin.x = min(max(frame.minX, available.minX + 12), available.maxX - frame.width - 12)
      frame.origin.y = min(max(frame.minY, available.minY + 12), available.maxY - frame.height - 12)
      panel.setFrame(frame, display: false)
    }
    // Do NOT activate this app: Keynote must remain the active application.
    panel.orderFrontRegardless()
  }

  func hide() {
    model.canvas.cancelTouch()
    panel.resignKey()
    panel.orderOut(nil)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
}
