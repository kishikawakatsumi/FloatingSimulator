import AppKit
import IOSurface

final class SimulatorSession {
  var onFailure: ((String) -> Void)?
  var inputReady: Bool { input?.ready == true }
  
  private var context: AnyObject?
  private var deviceSet: AnyObject?
  private var device: AnyObject?
  private var io: AnyObject?
  private var displays: [AnyObject] = []
  private var callbackID: UUID?
  private var input: SimulatorInput?
  private var selectedDisplay: AnyObject?
  private var onFrame: ((IOSurfaceRef) -> Void)?

  init() {}

  deinit {
    disconnect()
  }

  func connect(
    udid: String,
    developerDirectory directory: String,
    onFrame: @escaping (IOSurfaceRef) -> Void
  ) throws {
    disconnect()

    var modern = false
    var kit = directory + "/Library/PrivateFrameworks/SimulatorKit.framework/SimulatorKit"
    if !FileManager.default.fileExists(atPath: kit) {
      modern = true
      kit = URL(fileURLWithPath: directory).deletingLastPathComponent()
        .appending(path: "/SharedFrameworks/SimulatorKit.framework/SimulatorKit")
        .path
    }
    for path in ["/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", kit] {
      guard dlopen(path, RTLD_NOW | RTLD_GLOBAL) != nil else {
        let detail = dlerror().map { String(cString: $0) } ?? "Unknown loader error"
        throw simulatorError("Cannot load \(path): \(detail)")
      }
    }

    do {
      let context = try SimulatorAPI.context(directory: directory)
      self.context = context

      let deviceSet = try SimulatorAPI.deviceSet(context)
      self.deviceSet = deviceSet

      let devices = try SimulatorAPI.objects(deviceSet, "availableDevices")
      guard let device = try devices.first(where: {
          (try SimulatorAPI.object($0, "UDID") as? UUID)?.uuidString.caseInsensitiveCompare(udid) == .orderedSame
        }) else { throw simulatorError("Device not found in the default device set. Check the UDID.") }
      self.device = device
      input = try modern ? SimulatorModernInput(device: device) : SimulatorTouchInput(device: device)
      input?.failureHandler = { [weak self] message in self?.report(simulatorError(message)) }

      self.onFrame = onFrame
      let generation = UUID()
      callbackID = generation

      guard let io = try SimulatorAPI.object(device, "io") else {
        throw simulatorError("Device IO is unavailable.")
      }
      self.io = io

      try SimulatorAPI.updatePorts(io)
      var found = false
      for port in try SimulatorAPI.objects(io, "deviceIOPorts") {
        guard let descriptor = try SimulatorAPI.object(port, "descriptor") else { continue }
        // Xcode 27: enumerate the screen objects belonging to this adapter.
        if SimulatorAPI.supports(descriptor, "enumerateScreensWithCompletionQueue:completionHandler:") {
          try SimulatorAPI.enumerate(descriptor) { [weak self] (screens) in
            guard let self, self.callbackID == generation else {
              return
            }
            do {
              for screen in screens {
                try self.observe(screen as AnyObject)
              }
            } catch {
              self.report(error)
            }
          }
          found = true
        } else if try SimulatorAPI.object(port, "portIdentifier") as? String == "com.apple.framebuffer.display", SimulatorAPI.supports(descriptor, "framebufferSurface") {
          // Xcode 26: the descriptor is itself the screen object.
          try observe(descriptor)
          found = true
        }
      }

      guard found else {
        throw simulatorError(
          "No display port. Boot the simulator with simctl bootstatus <UDID> -b first.")
      }
    } catch {
      disconnect()
      throw error
    }
  }

  private func observe(_ display: AnyObject) throws {
    guard let generation = callbackID else { return }
    try SimulatorAPI.subscribe(display, id: generation, queue: .main) { [weak self] in
      guard let self, self.callbackID == generation else {
        return
      }
      do {
        try self.readFrame()
      } catch {
        self.report(error)
      }
    }

    displays.append(display)
    try readFrame()
  }

  private func readFrame() throws {
    var surface: IOSurfaceRef?
    var area = 0
    var chosen: AnyObject?
    for display in displays {
      guard let object = try SimulatorAPI.object(display, "framebufferSurface") else {
        continue
      }

      let candidate = object as! IOSurfaceRef
      let candidateArea = IOSurfaceGetWidth(candidate) * IOSurfaceGetHeight(candidate)
      if candidateArea > area {
        surface = candidate
        chosen = display
        area = candidateArea
      }
    }
    if let chosen, selectedDisplay !== chosen {
      selectedDisplay = chosen
      if let modern = input as? SimulatorModernInput,
         let properties = try SimulatorAPI.object(chosen, "screenProperties"),
         let identity = try SimulatorAPI.object(properties, "uniqueId") {
        modern.selectDisplay(String(describing: identity).uppercased())
      }
    }
    if let surface { onFrame?(surface) }
  }

  private func report(_ error: Error) {
    onFailure?(error.localizedDescription)
  }

  func pointer(_ point: CGPoint, phase: NSEvent.EventType) -> Bool {
    input?.sendPoint(point, eventType: phase) == true
  }

  func home(completion: @escaping (Bool) -> Void) {
    guard let input, input.ready else { completion(false); return }
    input.pressHome(completion: completion)
  }

  func disconnect() {
    let previous = callbackID
    callbackID = nil
    onFrame = nil
    if let previous {
      for display in displays {
        try? SimulatorAPI.unsubscribe(display, id: previous)
      }
    }

    displays = []
    input?.failureHandler = nil
    input = nil
    selectedDisplay = nil
    io = nil
    device = nil
    deviceSet = nil
    context = nil
  }
}
