import Carbon

/// Register a specific shortcut without a global keyboard monitor or Accessibility permission.
final class GlobalHotKey {
  static let label = "⌃⌥⌘S"
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private let action: () -> Void

  init(action: @escaping () -> Void) throws {
    self.action = action
    var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let context = Unmanaged.passUnretained(self).toOpaque()
    let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
      guard let event, let context else { return OSStatus(eventNotHandledErr) }
      var identity = EventHotKeyID()
      let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &identity)
      guard result == noErr, identity.signature == 0x4653494D, identity.id == 1 else {
        return OSStatus(eventNotHandledErr)
      }
      Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue().action()
      return noErr
    }, 1, &event, context, &handler)
    guard installed == noErr else { throw simulatorError("Could not install shortcut handler (\(installed)).") }
    let identity = EventHotKeyID(signature: 0x4653494D, id: 1)
    let registered = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey | cmdKey),
      identity, GetApplicationEventTarget(), 0, &hotKey)
    guard registered == noErr else {
      if let handler { RemoveEventHandler(handler); self.handler = nil }
      throw simulatorError("\(Self.label) is unavailable (\(registered)). Another app may use it. Use the menu bar icon to show this demo.")
    }
  }

  deinit {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    if let handler { RemoveEventHandler(handler) }
  }
}
