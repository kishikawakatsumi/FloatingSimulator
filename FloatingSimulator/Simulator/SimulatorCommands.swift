import Foundation

struct SimulatorDevice: Identifiable {
  let id: String
  let name: String
  let runtime: String
  let booted: Bool
}

enum SimulatorCommands {
  static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 30) async throws -> Data {
    try await Task.detached {
      let process = Process(), pipe = Pipe()
      process.executableURL = URL(fileURLWithPath: executable)
      process.arguments = arguments
      process.standardOutput = pipe
      process.standardError = pipe

      try process.run()

      // Drain while running: bootstatus can otherwise fill the pipe and deadlock.
      let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)

      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      deadline.cancel()

      guard process.terminationStatus == 0 else {
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").suffix(3).joined(separator: "\n")
        throw simulatorError(lines.isEmpty ? "Simulator command timed out. Try again after Xcode finishes starting." : lines)
      }

      return data
    }.value
  }

  static func devices() async throws -> [SimulatorDevice] {
    struct Entry: Decodable {
      let udid: String
      let name: String
      let state: String
      let deviceTypeIdentifier: String?
    }

    struct Inventory: Decodable {
      let devices: [String: [Entry]]
    }

    let data = try await run("/usr/bin/xcrun", ["simctl", "list", "devices", "available", "--json"])
    let inventory = try JSONDecoder().decode(Inventory.self, from: data)

    return inventory.devices.keys.filter { $0.contains(".iOS-") }.sorted().reversed().flatMap { runtime in
      (inventory.devices[runtime] ?? []).filter {
        // This demo follows one portrait screen, not a foldable device's active display.
        !($0.deviceTypeIdentifier?.contains("Duo") ?? false) && !$0.name.hasPrefix("Studio-")
      }.map {
        SimulatorDevice(id: $0.udid, name: $0.name,
          runtime: "iOS " + runtime.components(separatedBy: ".iOS-").last!.replacingOccurrences(of: "-", with: "."),
          booted: $0.state == "Booted")
      }
    }
  }

  static func developerDirectory() async throws -> String {
    if let directory = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] {
      return directory
    }

    return String(decoding: try await run("/usr/bin/xcode-select", ["-p"]), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func boot(_ id: String) async throws {
    _ = try await run("/usr/bin/xcrun", ["simctl", "bootstatus", id, "-b"], timeout: 600)
  }
}
