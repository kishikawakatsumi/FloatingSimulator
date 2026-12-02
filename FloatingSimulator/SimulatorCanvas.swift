import AppKit
import IOSurface
import QuartzCore
import SwiftUI

/// One aspect-fit rectangle is used for painting, pointer telemetry and touch input.
final class SimulatorCanvas: NSView {
  weak var session: SimulatorSession?
  var onPointer: ((CGPoint?, String) -> Void)?
  var inputEnabled = false { didSet { if !inputEnabled { cancelTouch() } } }
  private(set) var pixelSize = CGSize.zero
  private(set) var frameCount: UInt64 = 0
  private let imageLayer = CALayer()
  private let pointerLayer = CAShapeLayer()
  private var tracking: NSTrackingArea?
  private var resignObserver: NSObjectProtocol?
  private var touching = false
  private var lastPoint = CGPoint.zero
  private var laidOutSize = CGSize.zero

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.addSublayer(imageLayer)
    imageLayer.contentsGravity = .resizeAspect
    layer?.addSublayer(pointerLayer)
    pointerLayer.strokeColor = NSColor.systemTeal.cgColor
    pointerLayer.lineWidth = 2
    pointerLayer.isHidden = true
  }
  required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
  deinit { if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) } }

  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    window?.acceptsMouseMovedEvents = true
    if let window {
      resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
        object: window, queue: .main) { [weak self] _ in self?.cancelTouch() }
    }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(rect: .zero,
      options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag],
      owner: self)
    addTrackingArea(area)
    tracking = area
  }

  override func layout() {
    super.layout()
    if bounds.size != laidOutSize {
      cancelTouch()
      laidOutSize = bounds.size
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = bounds
    pointerLayer.frame = bounds
    CATransaction.commit()
  }

  func display(_ surface: IOSurfaceRef) {
    let size = CGSize(width: IOSurfaceGetWidth(surface), height: IOSurfaceGetHeight(surface))
    if size != pixelSize { cancelTouch(); pixelSize = size }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.contents = nil
    imageLayer.contents = surface
    CATransaction.commit()
    frameCount += 1
  }

  func clear() {
    cancelTouch()
    inputEnabled = false
    imageLayer.contents = nil
    pixelSize = .zero
    frameCount = 0
  }

  private func point(_ event: NSEvent, clamp: Bool = false) -> CGPoint? {
    var result = CGPoint.zero
    return SimulatorNormalizePoint(convert(event.locationInWindow, from: nil), bounds, pixelSize, clamp, &result)
      ? result : nil
  }

  private func showPointer(_ point: CGPoint?, phase: String) {
    guard let point else {
      pointerLayer.isHidden = true
      onPointer?(nil, "—")
      return
    }

    let scale = min(bounds.width / pixelSize.width, bounds.height / pixelSize.height)
    let size = CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)
    let center = CGPoint(
      x: bounds.midX + (point.x - 0.5) * size.width,
      y: bounds.midY + (0.5 - point.y) * size.height
    )

    let path = CGMutablePath()
    path.addEllipse(in: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
    path.move(to: CGPoint(x: center.x - 15, y: center.y))
    path.addLine(to: CGPoint(x: center.x + 15, y: center.y))
    path.move(to: CGPoint(x: center.x, y: center.y - 15))
    path.addLine(to: CGPoint(x: center.x, y: center.y + 15))

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    pointerLayer.path = path
    pointerLayer.fillColor = NSColor.systemTeal.withAlphaComponent(touching ? 0.3 : 0.05).cgColor
    pointerLayer.isHidden = false
    CATransaction.commit()

    onPointer?(
      CGPoint(
        x: min(pixelSize.width - 1, point.x * pixelSize.width),
        y: min(pixelSize.height - 1, point.y * pixelSize.height)
      ),
      phase
    )
  }

  override func mouseMoved(with event: NSEvent) {
    showPointer(point(event), phase: "HOVER")
  }

  override func mouseEntered(with event: NSEvent) {
    mouseMoved(with: event)
  }

  override func mouseExited(with event: NSEvent) {
    if !touching {
      showPointer(nil, phase: "—")
    }
  }

  override func mouseDown(with event: NSEvent) {
    cancelTouch()
    guard inputEnabled, session?.inputReady == true, let point = point(event) else {
      return
    }
    window?.makeFirstResponder(self)

    lastPoint = point
    touching = session?.pointer(point, phase: .leftMouseDown) == true
    showPointer(point, phase: touching ? "TOUCH" : "HOVER")
  }

  override func mouseDragged(with event: NSEvent) {
    guard touching, let point = point(event, clamp: true) else {
      return
    }
    lastPoint = point
    _ = session?.pointer(point, phase: .leftMouseDragged)
    showPointer(point, phase: "SWIPE")
  }

  override func mouseUp(with event: NSEvent) {
    guard touching else {
      return
    }
    if let point = point(event, clamp: true) { lastPoint = point }
    cancelTouch()
    showPointer(point(event), phase: "HOVER")
  }

  func cancelTouch() {
    if touching {
      touching = false
      _ = session?.pointer(lastPoint, phase: .leftMouseUp)
    }
    showPointer(nil, phase: "—")
  }
}

struct SimulatorCanvasView: NSViewRepresentable {
  let canvas: SimulatorCanvas
  func makeNSView(context: Context) -> SimulatorCanvas { canvas }
  func updateNSView(_ view: SimulatorCanvas, context: Context) {}
}
