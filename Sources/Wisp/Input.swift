import AppKit
import Carbon.HIToolbox

let stamp: Int64 = 0x5749_5350
var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1 }
extension CGRect {
  var center: CGPoint { CGPoint(x: midX, y: midY) }
  var flipped: CGRect {
    CGRect(
      x: minX, y: (NSScreen.screens.first?.frame.height ?? 0) - maxY, width: width, height: height)
  }
  func cell(_ n: Int) -> CGRect {
    let w = width / 3
    let h = height / 3
    return CGRect(
      x: minX + CGFloat((n - 1) % 3) * w, y: minY + CGFloat((n - 1) / 3) * h, width: w, height: h)
  }
}
extension CGPoint {
  func distance(_ p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
  func limited(to displays: [CGRect]) -> CGPoint {
    if displays.contains(where: { $0.contains(self) }) { return self }
    return displays.map { r in
      CGPoint(x: max(r.minX, min(x, r.maxX - 1)), y: max(r.minY, min(y, r.maxY - 1)))
    }
    .min { distance($0) < distance($1) } ?? self
  }
}
extension CGEvent {
  func send(_ pid: pid_t? = nil) {
    setIntegerValueField(.eventSourceUserData, value: stamp)
    if let pid { postToPid(pid) } else { post(tap: .cghidEventTap) }
  }
}

/// All event pairs run synchronously on the main run loop. No held modifier keys.
final class Motor {
  private var timer: Timer?
  private var last = 0.0, began = 0.0, remainder = 0.0
  private var pos = CGPoint.zero
  private var screens = [CGRect]()
  private var pid: pid_t = -1
  var dx = 0, dy = 0, scroll = 0
  var scale = 1.0, precision = false
  var speed = 440.0, scrollSpeed = 300.0, ramp = 0.36
  private(set) var dragging = false
  var active: Bool { timer != nil || dragging }
  var onMove: ((CGPoint) -> Void)?
  let simulate: Bool
  init(simulate: Bool = false) { self.simulate = simulate }

  func move(to p: CGPoint) {
    if !simulate {
      CGEvent(
        mouseEventSource: nil, mouseType: dragging ? .leftMouseDragged : .mouseMoved,
        mouseCursorPosition: p, mouseButton: .left)?.send()
    }
    pos = p
  }
  func click(_ g: Gesture, at p: CGPoint) {
    guard !simulate else {
      dragging = g == .drag
      return
    }
    let right = g == .secondary
    for i in 1...(g == .double ? 2 : 1) {
      guard
        let down = CGEvent(
          mouseEventSource: nil, mouseType: right ? .rightMouseDown : .leftMouseDown,
          mouseCursorPosition: p, mouseButton: right ? .right : .left),
        let up = CGEvent(
          mouseEventSource: nil, mouseType: right ? .rightMouseUp : .leftMouseUp,
          mouseCursorPosition: p, mouseButton: right ? .right : .left)
      else {
        stop()
        return
      }
      for e in [down, up] {
        e.flags = g == .newTab ? .maskCommand : []
        e.setIntegerValueField(.mouseEventClickState, value: Int64(i))
      }
      down.send()
      if g == .drag { dragging = true } else { up.send() }
    }
  }
  func stop(release: Bool = true) {
    timer?.invalidate()
    timer = nil
    if dragging && release {
      if !simulate {
        CGEvent(
          mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: pointer,
          mouseButton: .left)?.send()
      }
      dragging = false
    }
  }
  func begin(_ x: Int, _ y: Int, _ s: Int, _ small: Bool) {
    stop(release: false)
    dx = x
    dy = y
    scroll = s
    remainder = 0
    pos = pointer
    pid = front
    screens = NSScreen.screens.map { $0.frame.flipped }
    last = now()
    began = last
    if small {
      if s != 0 {
        wheel(-s * (precision ? 36 : 132))
      } else {
        let step: CGFloat = precision ? 3 : 14
        move(
          to: CGPoint(x: pos.x + CGFloat(dx) * step, y: pos.y + CGFloat(dy) * step).limited(
            to: screens))
      }
      return
    }
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  func tick() {
    let time = now()
    let dt = min(0.045, time - last)
    last = time
    if !simulate && front != pid {
      stop()
      return
    }
    let factor = scale * (precision ? 0.18 : 1) * dt
    if scroll != 0 {
      remainder -= Double(scroll) * scrollSpeed * factor
      let pixels = Int(remainder)
      if pixels != 0 {
        wheel(pixels)
        remainder -= Double(pixels)
      }
    } else {
      let d =
        speed * factor * min(1, 0.28 + (time - began) / max(0.01, ramp))
        / hypot(Double(dx), Double(dy))
      let p = CGPoint(x: pos.x + Double(dx) * d, y: pos.y + Double(dy) * d).limited(to: screens)
      move(to: p)
      onMove?(p)
    }
  }
  private func wheel(_ d: Int) {
    if !simulate {
      CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(d), wheel2: 0,
        wheel3: 0)?.send()
    }
  }
  static func stroke(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t, text: String? = nil) {
    guard front == pid,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else { return }
    for e in [down, up] {
      e.flags = flags
      if let text {
        let u = Array(text.utf16)
        e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
      }
    }
    down.send(pid)
    up.send(pid)
  }
  static func key(_ key: Key, pid: pid_t) {
    let cmd = CGEventFlags.maskCommand
    let map: [Key: (Int, CGEventFlags)] = [
      .back: (33, cmd), .forward: (30, cmd), .next: (48, .maskControl),
      .previous: (48, [.maskControl, .maskShift]), .newTab: (17, cmd), .close: (13, cmd),
      .refresh: (15, cmd), .zoomIn: (24, cmd), .zoomOut: (27, cmd),
      .fullscreen: (3, [cmd, .maskControl]), .skip: (124, []), .rewind: (123, []), .info: (34, cmd),
      .selectAll: (0, cmd), .copy: (8, cmd), .address: (37, cmd), .find: (3, cmd), .top: (126, cmd),
      .bottom: (125, cmd),
    ]
    if let (k, f) = map[key] {
      stroke(CGKeyCode(k), f, pid)
    } else if [.louder, .quieter, .play].contains(key) {
      let k = key == .play ? 16 : key == .louder ? 0 : 1
      for state in [0xa00, 0xb00] {
        NSEvent.otherEvent(
          with: .systemDefined, location: .zero,
          modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)), timestamp: 0,
          windowNumber: 0, context: nil, subtype: 8, data1: (k << 16) | state, data2: -1)?.cgEvent?
          .send()
      }
    }
  }
}

final class Hotkeys {
  var handler: EventHandlerRef?
  var refs = [EventHotKeyRef]()
  var monitor: Any?, local: Any?
  var press: ((UInt32, Bool) -> Void)?
  var takeover: (() -> Void)?
  static let choices = ["⌃⌥Space", "⌃⌥V", "⌃⌥M", "⌃⌥Z"]
  func install(_ index: Int) -> Bool {
    refs.forEach { UnregisterEventHotKey($0) }
    refs.removeAll()
    if handler == nil {
      var events = [UInt32(kEventHotKeyPressed), UInt32(kEventHotKeyReleased)].map {
        EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: $0)
      }
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, ptr in
          guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
          var id = EventHotKeyID()
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout.size(ofValue: id), nil, &id)
          Unmanaged<Hotkeys>.fromOpaque(ptr).takeUnretainedValue().press?(
            id.id, GetEventKind(event) == UInt32(kEventHotKeyPressed))
          return noErr
        }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    for (i, key) in [53, [49, 9, 46, 6][max(0, min(3, index))], 8].enumerated() {
      var ref: EventHotKeyRef?
      let id = EventHotKeyID(signature: 0x5749_5350, id: UInt32(i))
      if RegisterEventHotKey(
        UInt32(key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
        == noErr, let ref
      {
        refs.append(ref)
      }
    }
    return refs.count == 3 && handler != nil
  }
  func watch() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let local { NSEvent.removeMonitor(local) }
    let mask: NSEvent.EventTypeMask = [
      .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .mouseMoved, .leftMouseDragged,
      .rightMouseDragged, .scrollWheel,
    ]
    let inspect: (NSEvent) -> Void = { [weak self] event in
      guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != stamp else { return }
      if event.type == .keyDown && event.modifierFlags.contains([.control, .option])
        && [53, 49, 9, 46, 6, 8].contains(Int(event.keyCode))
      {
        return
      }
      self?.takeover?()
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: inspect)
    local = NSEvent.addLocalMonitorForEvents(matching: mask) { e in
      inspect(e)
      return e
    }
  }
}
