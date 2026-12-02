import AppKit
import Combine
import IOSurface

@MainActor
final class DemoModel: ObservableObject {
  @Published var devices: [SimulatorDevice] = []
  @Published var selectedID = ""
  @Published var busy = false
  @Published var connected = false
  @Published var inputReady = false
  @Published var status = "Loading simulators…"
  @Published var error: String?
  @Published var fps = 0.0
  @Published var dimensions = "— × —"
  @Published var pointer = "x —   y —"
  @Published var pointerPhase = "—"
  @Published var homeBusy = false
  @Published var shortcutError: String?
  let session = SimulatorSession()
  let canvas = SimulatorCanvas(frame: .zero)
  private var timer: Timer?
  private var previousFrames: UInt64 = 0
  private var sampleTime = ProcessInfo.processInfo.systemUptime

  init() {
    canvas.session = session
    canvas.onPointer = { [weak self] point, phase in
      self?.pointer = point.map { "x \(Int($0.x))   y \(Int($0.y))" } ?? "x —   y —"
      self?.pointerPhase = phase
    }
    session.onFailure = { [weak self] message in
      self?.canvas.inputEnabled = false
      self?.inputReady = false
      self?.error = message
      self?.status = "Reconnect to restore input"
    }
    timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.sample() }
    }
  }

  var selectedDevice: SimulatorDevice? { devices.first { $0.id == selectedID } }

  func reload(initial: Bool = false) async {
    guard !busy else { return }
    busy = true
    error = nil
    do {
      devices = try await SimulatorCommands.devices()
      if !devices.contains(where: { $0.id == selectedID }) {
        let arguments = CommandLine.arguments
        let requested = arguments.firstIndex(of: "--device").flatMap { index in
          arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        } ?? UserDefaults.standard.string(forKey: "selectedSimulator")
        selectedID = devices.first(where: { $0.id == requested })?.id
          ?? devices.first(where: { $0.booted })?.id ?? devices.first?.id ?? ""
      }
      if !connected { status = devices.isEmpty ? "Add an iOS simulator in Xcode" : "Choose a simulator" }
    } catch { self.error = error.localizedDescription; status = "Could not load simulators" }
    busy = false
    if initial && selectedDevice?.booted == true { await connect() }
  }

  func connect() async {
    guard !busy, !selectedID.isEmpty else { return }
    busy = true
    connected = false
    inputReady = false
    error = nil
    canvas.clear()
    session.disconnect()
    previousFrames = 0
    fps = 0
    dimensions = "— × —"
    defer { busy = false }
    let target = selectedID
    do {
      status = "Starting simulator…"
      let directory = try await SimulatorCommands.developerDirectory()
      try await SimulatorCommands.boot(target)
      status = "Connecting display…"
      try session.connect(udid: target, developerDirectory: directory) { [weak self] surface in
        guard let self else { return }
        self.canvas.display(surface)
        self.dimensions = "\(IOSurfaceGetWidth(surface)) × \(IOSurfaceGetHeight(surface))"
      }
      for _ in 0..<450 {
        if let message = error { throw simulatorError(message) }
        if canvas.frameCount > 0 && session.inputReady {
          connected = true
          inputReady = true
          canvas.inputEnabled = true
          status = "Connected · \(selectedDevice?.name ?? "Simulator")"
          UserDefaults.standard.set(target, forKey: "selectedSimulator")
          return
        }
        try await Task.sleep(for: .milliseconds(100))
      }
      throw simulatorError("No display or input within 45 seconds. Wait for iOS to finish booting, then reconnect.")
    } catch {
      canvas.inputEnabled = false
      session.disconnect()
      self.error = error.localizedDescription
      status = "Connection failed"
    }
  }

  func home() {
    guard inputReady, !homeBusy else { return }
    canvas.cancelTouch()
    homeBusy = true
    session.home { [weak self] success in
      self?.homeBusy = false
      if !success { self?.error = "Home could not be delivered. Reconnect the simulator." }
    }
  }

  private func sample() {
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - sampleTime
    guard elapsed >= 1 else { return }
    fps = Double(canvas.frameCount >= previousFrames ? canvas.frameCount - previousFrames : 0) / elapsed
    previousFrames = canvas.frameCount
    sampleTime = now
  }

  func stop() {
    timer?.invalidate()
    canvas.cancelTouch()
    canvas.inputEnabled = false
    session.disconnect()
  }
}
