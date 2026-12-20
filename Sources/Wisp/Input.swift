import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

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

/// Ask AppKit to translate key positions with the current input source. Command can select
/// a different layout, for example on Dvorak – QWERTY Command. Never guess a US letter.
private enum KeyboardLayout {
  static func code(_ character: String, modifiers: NSEvent.ModifierFlags = []) -> CGKeyCode? {
    // Limit the search to typing keys. A matching keypad '+' has different shortcut semantics.
    let keys = Array(0...kVK_ANSI_Grave) + [kVK_JIS_Yen, kVK_JIS_Underscore]
    for key in keys {
      let code = CGKeyCode(key)
      // The event only supplies a virtual key for translation. It is never posted.
      let probe = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, characters: "",
        charactersIgnoringModifiers: "",
        isARepeat: false, keyCode: code)
      if probe?.characters(byApplyingModifiers: modifiers)?.lowercased() == character {
        return code
      }
    }
    return nil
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
  @discardableResult
  static func stroke(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t, text: String? = nil)
    -> Bool
  {
    guard front == pid,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else { return false }
    for e in [down, up] {
      e.flags = flags
      if let text {
        let u = Array(text.utf16)
        e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
      }
    }
    down.send(pid)
    up.send(pid)
    return true
  }

  @discardableResult
  static func key(_ key: Key, pid: pid_t) -> Bool {
    switch key {
    case .back: return stroke(CGKeyCode(kVK_LeftArrow), .maskCommand, pid)
    case .forward: return stroke(CGKeyCode(kVK_RightArrow), .maskCommand, pid)
    case .next: return stroke(CGKeyCode(kVK_Tab), .maskControl, pid)
    case .previous: return stroke(CGKeyCode(kVK_Tab), [.maskControl, .maskShift], pid)
    case .skip: return stroke(CGKeyCode(kVK_RightArrow), [], pid)
    case .rewind: return stroke(CGKeyCode(kVK_LeftArrow), [], pid)
    case .top: return stroke(CGKeyCode(kVK_UpArrow), .maskCommand, pid)
    case .bottom: return stroke(CGKeyCode(kVK_DownArrow), .maskCommand, pid)
    case .play: return media(NX_KEYTYPE_PLAY, pid: pid)
    case .louder: return media(NX_KEYTYPE_SOUND_UP, pid: pid)
    case .quieter: return media(NX_KEYTYPE_SOUND_DOWN, pid: pid)
    case .zoomIn, .zoomOut:
      let symbol = key == .zoomIn ? "+" : "-"
      if let code = KeyboardLayout.code(symbol, modifiers: .command) {
        return stroke(code, .maskCommand, pid)
      }
      if let code = KeyboardLayout.code(symbol, modifiers: [.command, .shift]) {
        return stroke(code, [.maskCommand, .maskShift], pid)
      }
      return false
    default:
      let letters: [Key: String] = [
        .newTab: "t", .close: "w", .refresh: "r", .fullscreen: "f", .info: "i", .selectAll: "a",
        .copy: "c", .address: "l", .find: "f",
      ]
      guard let letter = letters[key], let code = KeyboardLayout.code(letter, modifiers: .command)
      else { return false }
      return stroke(code, key == .fullscreen ? [.maskCommand, .maskControl] : .maskCommand, pid)
    }
  }

  private static func media(_ key: Int32, pid: pid_t) -> Bool {
    func event(_ action: Int32) -> CGEvent? {
      let state = Int(action) << 8
      return NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)),
        timestamp: GetCurrentEventTime(),
        windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
        data1: (Int(key) << 16) | state, data2: -1)?.cgEvent
    }
    guard front == pid, let down = event(NX_KEYDOWN), let up = event(NX_KEYUP) else { return false }
    down.send()
    up.send()
    return true
  }
}

/// A passive tap recognizer. Use event time for the hold interval, and receipt time
/// to reject events queued while the app was busy. Never consume a modifier event.
struct RightShiftGesture {
  private var began: TimeInterval?
  private var latest: TimeInterval = 0
  private var jitter = CGPoint.zero
  private let limit = 0.45

  mutating func cancel(through time: TimeInterval) {
    began = nil
    jitter = .zero
    latest = max(latest, time)
  }

  /// Ignore a few pixels of incidental motion only while an isolated tap is pending.
  mutating func tolerates(_ delta: CGPoint, at time: TimeInterval) -> Bool {
    guard let began, time >= began, time - began <= limit else { return false }
    jitter.x += delta.x
    jitter.y += delta.y
    return hypot(jitter.x, jitter.y) <= 5
  }

  mutating func flagsChanged(
    code: UInt16, flags: NSEvent.ModifierFlags, chord: Bool,
    at time: TimeInterval, received: TimeInterval
  ) -> Bool {
    guard time > latest else { return false }
    let start = began
    cancel(through: time)
    guard code == kVK_RightShift, !chord, received - time <= limit,
      flags.rawValue & UInt(NX_DEVICELSHIFTKEYMASK) == 0
    else { return false }
    let modifiers = flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
    if modifiers == .shift {
      // Ignore a second down without a release. Once the old tap has expired,
      // a missed release cannot invalidate the next genuine tap.
      if start.map({ time - $0 > limit }) ?? true { began = time }
      return false
    }
    guard modifiers.isEmpty, flags.rawValue & UInt(NX_DEVICERSHIFTKEYMASK) == 0,
      let start
    else { return false }
    return time - start <= limit
  }
}

final class Hotkeys {
  private var handler: EventHandlerRef?
  private var registrations = [UInt32: (ref: EventHotKeyRef, code: CGKeyCode)]()
  private var monitor: Any?, local: Any?
  private var tap: CFMachPort?
  private var canObserveKeys = false
  private var observers = [NSObjectProtocol]()
  private var asleep = false, inactive = false
  private var resetTime: TimeInterval = 0
  private var lastStart: TimeInterval = 0
  private var held = Set<UInt32>()
  var press: ((UInt32, Bool) -> Void)?
  var takeover: (() -> Void)?
  private var shift = RightShiftGesture()
  var rightShiftTap: (() -> Void)?
  var f6Enabled = false
  var rightShiftStatus: String {
    if !rightShiftEnabled { return "Right Shift is off" }
    if let tap, CGEvent.tapIsEnabled(tap: tap) { return "Right Shift · passive system listener" }
    return canObserveKeys
      ? "Right Shift · AppKit fallback"
      : "Right Shift may only work inside WhisperMouse. Try ⌃⌥C."
  }
  var rightShiftEnabled = true {
    didSet { if oldValue != rightShiftEnabled { shift.cancel(through: now()) } }
  }
  static let choices = ["⌃⌥Space", "⌃⌥V", "⌃⌥M", "⌃⌥Z"]

  func registered(_ id: UInt32) -> Bool { registrations[id] != nil }

  private func handle(_ event: EventRef) -> OSStatus {
    var id = EventHotKeyID()
    guard
      GetEventParameter(
        event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout.size(ofValue: id), nil, &id) == noErr,
      id.signature == OSType(stamp), registered(id.id)
    else { return OSStatus(eventNotHandledErr) }
    shift.cancel(through: GetEventTime(event))
    let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    if down {
      if id.id != 0 && (asleep || inactive || GetEventTime(event) <= resetTime) { return noErr }
      // Prevent key repeat from toggling a conversation or restarting a cancelled hold.
      if id.id != 0 {
        guard held.insert(id.id).inserted else { return noErr }
        lastStart = GetEventTime(event)
      }
    } else {
      held.remove(id.id)
    }
    press?(id.id, down)
    return noErr
  }

  func install(_ index: Int) -> Bool {
    shift.cancel(through: now())
    for registration in registrations.values { UnregisterEventHotKey(registration.ref) }
    registrations.removeAll()
    held.removeAll()
    if handler == nil {
      var events = [UInt32(kEventHotKeyPressed), UInt32(kEventHotKeyReleased)].map {
        EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: $0)
      }
      let status = InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, ptr in
          guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
          return Unmanaged<Hotkeys>.fromOpaque(ptr).takeUnretainedValue().handle(event)
        }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
      guard status == noErr, handler != nil else { return false }
    }
    let keys: [CGKeyCode?] = [
      CGKeyCode(kVK_Space), KeyboardLayout.code("v"), KeyboardLayout.code("m"),
      KeyboardLayout.code("z"),
    ]
    let talk = keys[keys.indices.contains(index) ? index : 0]
    var shortcuts: [CGKeyCode?] = [CGKeyCode(kVK_Escape), talk, KeyboardLayout.code("c")]
    if f6Enabled { shortcuts.append(CGKeyCode(kVK_F6)) }
    for (i, key) in shortcuts.enumerated() {
      guard let code = key else { continue }
      var ref: EventHotKeyRef?
      let id = EventHotKeyID(signature: OSType(stamp), id: UInt32(i))
      if RegisterEventHotKey(
        UInt32(code), i == 3 ? 0 : UInt32(controlKey | optionKey), id, GetApplicationEventTarget(),
        0, &ref)
        == noErr, let ref
      {
        registrations[id.id] = (ref, code)
      }
    }
    return registered(0) && registered(1) && registered(2)
  }

  // Carbon supplies the current keyboard bitmap in one main-thread call.
  // Read only whether another key is held. Never save a bitmap or characters.
  private static func anotherKeyDown() -> Bool {
    var keys: KeyMap = (.init(), .init(), .init(), .init())
    let word = type(of: keys.0)
    withUnsafeMutablePointer(to: &keys) { map in
      map.withMemoryRebound(to: word, capacity: 4) { GetKeys($0) }
    }
    return withUnsafeMutableBytes(of: &keys, anotherKey)
  }

  private static func anotherKey(_ bytes: UnsafeMutableRawBufferPointer) -> Bool {
    // KeyMap is a byte array with bit n % 8 at n / 8, including on Apple Silicon.
    // Shift handedness is checked via the event itself, not the aggregate bitmap.
    for key in [kVK_RightShift, kVK_Shift, kVK_CapsLock] {
      bytes[key / 8] &= ~(UInt8(1) << (key % 8))
    }
    return bytes.contains { $0 != 0 }
  }

  private static func matchesShortcut(_ id: UInt32, flags: NSEvent.ModifierFlags) -> Bool {
    let mods = flags.intersection([.command, .control, .option, .shift])
    return mods == (id == 3 ? [] : [.control, .option])
  }

  private func inspect(
    _ type: CGEventType, at time: TimeInterval, code: CGKeyCode, flags: NSEvent.ModifierFlags,
    delta: CGPoint
  ) {
    guard !asleep, !inactive else { return }
    // Carbon may already have delivered a shortcut ahead of earlier queued input.
    if time > 0 && time < lastStart { return }
    if type == .flagsChanged {
      guard rightShiftEnabled else { return }
      let chord =
        code == kVK_RightShift
        && (NSEvent.pressedMouseButtons != 0
          || (canObserveKeys && flags.contains(.shift) && Self.anotherKeyDown()))
      if shift.flagsChanged(code: code, flags: flags, chord: chord, at: time, received: now()) {
        lastStart = time
        rightShiftTap?()
      }
      return
    }
    if type == .mouseMoved && shift.tolerates(delta, at: time) { return }
    shift.cancel(through: time)
    // Releases invalidate a gesture, but must not immediately cancel a registered shortcut.
    switch type {
    case .keyUp, .leftMouseUp, .rightMouseUp, .otherMouseUp: return
    case .keyDown:
      if registrations.contains(where: { id, binding in
        binding.code == code && Self.matchesShortcut(id, flags: flags)
      }) {
        return
      }
    default: break
    }
    takeover?()
  }

  private func reset() {
    resetTime = now()
    lastStart = resetTime
    shift.cancel(through: resetTime)
  }

  private func observeSession() {
    guard observers.isEmpty else { return }
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
      NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) {
          [weak self] note in
          guard let self else { return }
          self.reset()
          switch note.name {
          case NSWorkspace.willSleepNotification: self.asleep = true
          case NSWorkspace.didWakeNotification: self.asleep = false
          case NSWorkspace.sessionDidResignActiveNotification: self.inactive = true
          default: self.inactive = false
          }
        })
    }
  }

  private func receive(_ type: CGEventType, _ event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      reset()
      if type == .tapDisabledByTimeout, let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
        if CGEvent.tapIsEnabled(tap: tap) { return }
      }
      stopMonitors()
      fallback()
      return
    }
    guard event.getIntegerValueField(.eventSourceUserData) != stamp else { return }
    let keyboard = type == .flagsChanged || type == .keyDown
    let code =
      keyboard
      ? CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)) : 0
    let delta =
      type == .mouseMoved
      ? CGPoint(
        x: CGFloat(event.getIntegerValueField(.mouseEventDeltaX)),
        y: CGFloat(event.getIntegerValueField(.mouseEventDeltaY))) : .zero
    inspect(
      type, at: Double(event.timestamp) * 1e-9, code: code,
      flags: NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)), delta: delta)
  }

  private static let events: CGEventMask = [
    CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .mouseMoved,
    .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel, .flagsChanged,
    .keyUp, .leftMouseUp, .rightMouseUp, .otherMouseUp,
  ].reduce(0) { $0 | (1 << $1.rawValue) }

  private func stopMonitors() {
    if let tap { CFMachPortInvalidate(tap) }
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let local { NSEvent.removeMonitor(local) }
    tap = nil
    monitor = nil
    local = nil
  }

  func watch() {
    reset()
    observeSession()
    stopMonitors()
    canObserveKeys = AXIsProcessTrusted() || CGPreflightListenEventAccess()
    guard canObserveKeys,
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
        eventsOfInterest: Self.events,
        callback: { _, type, event, context in
          if let context {
            Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue().receive(type, event)
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
      let source = CFMachPortCreateRunLoopSource(nil, port, 0)
    else {
      fallback()
      return
    }
    tap = port
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
  }

  // AppKit and Quartz share the event numbers for this mask. Keep exactly
  // one observation path active, including when Settings refreshes permissions.
  private func fallback() {
    let mask = NSEvent.EventTypeMask(rawValue: Self.events)
    let consume: (NSEvent) -> Void = { [weak self] event in
      guard let self, self.tap == nil,
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) != stamp,
        let type = CGEventType(rawValue: UInt32(event.type.rawValue))
      else { return }
      let code = type == .keyDown || type == .flagsChanged ? event.keyCode : 0
      let delta = type == .mouseMoved ? CGPoint(x: event.deltaX, y: event.deltaY) : .zero
      self.inspect(type, at: event.timestamp, code: code, flags: event.modifierFlags, delta: delta)
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: consume)
    local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
      consume(event)
      return event
    }
  }

  deinit {
    stopMonitors()
    for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    for registration in registrations.values { UnregisterEventHotKey(registration.ref) }
    if let handler { RemoveEventHandler(handler) }
  }

  static func checkRightShiftGesture() -> Bool {
    var gesture = RightShiftGesture()
    func event(
      _ time: Double, _ modifiers: NSEvent.ModifierFlags = [], left: Bool = false,
      chord: Bool = false, delay: Double = 0
    ) -> Bool {
      gesture.flagsChanged(
        code: UInt16(left ? kVK_Shift : kVK_RightShift), flags: modifiers, chord: chord,
        at: time, received: time + delay)
    }
    guard !event(1, .shift), event(1.1), !event(1.1), !event(1, .shift), !event(1.2),
      !event(2, .shift), !event(2.5), !event(3, .shift, left: true), !event(3.1, left: true),
      !event(4, [.shift, .command]), !event(4.1), !event(5, .shift, chord: true), !event(5.1),
      !event(6, .shift), !event(6.1, .shift), !event(6.2), !event(7, .shift)
    else { return false }
    gesture.cancel(through: 7.1)  // Any typing, repeat, mouse input or registered shortcut.
    guard !event(7.2), !event(8, .shift), !event(8.1, delay: 1), !event(9, .shift),
      !event(9.1, .shift, left: true), !event(9.2), !event(10, .shift), event(10.3)
    else { return false }
    let right = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERSHIFTKEYMASK))
    let left = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICELSHIFTKEYMASK))
    guard !event(11, [.shift, .capsLock, right]), event(11.12, .capsLock),
      !event(12, [.shift, left, right]), !event(12.1),
      !event(13, [.shift, right]), !event(13.1, right), !event(13.2),
      !event(14, .shift), !event(15, .shift), event(15.1),
      !event(16, .shift), gesture.tolerates(CGPoint(x: 2, y: 1), at: 16.03), event(16.1),
      !gesture.tolerates(CGPoint(x: 1, y: 0), at: 16.11), !event(17, .shift),
      gesture.tolerates(CGPoint(x: 3, y: 0), at: 17.01),
      !gesture.tolerates(CGPoint(x: 3, y: 0), at: 17.02)
    else { return false }
    gesture.cancel(through: 17.02)
    guard !event(17.1), !event(18, .shift) else { return false }
    gesture.cancel(through: 18.1)  // Sleep, lock, tap interruption or listener refresh.
    guard !event(18.05, .shift), !event(18.2), !event(19, .shift), event(19.2)
    else { return false }
    // A held typing key must block a tap, regardless of Caps Lock.
    var bitmap = [UInt8](repeating: 0, count: 16)
    bitmap[7] = 0x13  // Shift + Right Shift + Caps Lock.
    guard !bitmap.withUnsafeMutableBytes(anotherKey) else { return false }
    bitmap[7] = 0x12
    bitmap[0] = 1
    guard bitmap.withUnsafeMutableBytes(anotherKey) else { return false }
    return matchesShortcut(3, flags: [.function, .capsLock])
      && !matchesShortcut(3, flags: [.control, .option])
      && matchesShortcut(2, flags: [.control, .option]) && !matchesShortcut(2, flags: [])
  }
}
