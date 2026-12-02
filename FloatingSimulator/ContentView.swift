import SwiftUI

struct ContentView: View {
  @ObservedObject var model: DemoModel

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 8) {
        Picker("Simulator", selection: $model.selectedID) {
          if model.devices.isEmpty { Text("No simulators").tag("") }
          ForEach(model.devices) { device in
            Text("\(device.name) · \(device.runtime)").tag(device.id)
          }
        }
        .labelsHidden().frame(maxWidth: .infinity).disabled(model.busy || model.homeBusy)
        Button { Task { await model.reload() } } label: {
          Image(systemName: "arrow.clockwise")
        }
        .help("Reload simulator list").disabled(model.busy || model.homeBusy)
        Button("Connect") { Task { await model.connect() } }
          .disabled(model.busy || model.homeBusy || model.selectedID.isEmpty)
      }
      HStack(spacing: 6) {
        Circle().fill(model.inputReady ? Color.green : .orange).frame(width: 6, height: 6)
        Text(model.status).font(.caption).lineLimit(1)
        Spacer(minLength: 0)
        if model.busy { ProgressView().controlSize(.mini) }
      }
      if let message = model.error ?? model.shortcutError {
        Text(message).font(.caption).foregroundStyle(.orange)
          .frame(maxWidth: .infinity, alignment: .leading).lineLimit(3).help(message)
      }
      ZStack {
        SimulatorCanvasView(canvas: model.canvas)
        if model.canvas.frameCount == 0 {
          VStack(spacing: 12) {
            Image(systemName: "iphone.gen3").font(.system(size: 38))
            Text(model.busy ? "Preparing simulator…" : "Choose a simulator to begin")
              .font(.caption)
          }.foregroundStyle(.white.opacity(0.65)).allowsHitTesting(false)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black).clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
      HStack {
        Text(String(format: "%.1f FPS", model.fps))
          .help("Display updates received per second. Static screens may update less frequently.")
        Spacer()
        Text(model.dimensions)
          .help("Simulator resolution in pixels")
      }
      .font(.system(size: 16, weight: .medium, design: .monospaced)).monospacedDigit()
      HStack(spacing: 8) {
        Image(systemName: "cursorarrow.rays").foregroundStyle(.secondary)
        Text(model.pointer).monospacedDigit()
        Spacer()
        Text(model.pointerPhase)
          .foregroundStyle(model.pointerPhase == "HOVER" ? Color.secondary : Color.accentColor)
      }
      .font(.system(size: 11, design: .monospaced)).padding(9)
      .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
      .help("Pixel coordinates from the simulator’s top-left corner. Click to tap; drag to swipe.")
      HStack {
        Button(action: model.home) { Label("Home", systemImage: "house.fill") }
          .buttonStyle(.bordered)
          .disabled(!model.inputReady || model.homeBusy || model.busy)
        Spacer()
      }
    }
    .padding(16)
    .frame(minWidth: 360, minHeight: 560)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}
