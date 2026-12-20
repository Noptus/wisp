import AppKit
import SwiftUI

struct Badge {
  var rect: CGRect
  var number: Int?
}
final class Glass: NSPanel {
  init(_ frame: CGRect) {
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isOpaque = false
    backgroundColor = .clear
    level = .statusBar
    ignoresMouseEvents = true
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    sharingType = .none
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
final class MarkView: NSView {
  var marks = [Badge]()
  var grid = false
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    var used = [CGRect]()
    for m in marks {
      let item = m.rect
      let outline = NSBezierPath(
        roundedRect: item.insetBy(dx: 1, dy: 1), xRadius: grid ? 2 : 6, yRadius: grid ? 2 : 6)
      let color = NSColor(calibratedRed: 0.19, green: 0.91, blue: 0.83, alpha: 1)
      if grid || m.number == nil {
        color.withAlphaComponent(grid ? 0.045 : 0.17).setFill()
        outline.fill()
        NSColor.black.withAlphaComponent(0.55).setStroke()
        outline.lineWidth = grid ? 3 : 5
        outline.stroke()
        color.setStroke()
        outline.lineWidth = grid ? 1 : 2.5
        outline.stroke()
      }
      guard let n = m.number else { continue }
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: grid ? 22 : 15, weight: .bold),
        .foregroundColor: NSColor.white,
      ]
      let text = "\(n)" as NSString
      let size = text.size(withAttributes: attrs)
      var rect = CGRect(
        x: grid ? item.midX - size.width / 2 - 6 : item.minX - 5,
        y: grid ? item.midY - size.height / 2 - 3 : item.minY - 8, width: size.width + 12,
        height: size.height + 6)
      rect.origin.x = max(0, min(rect.minX, bounds.width - rect.width))
      rect.origin.y = max(0, min(rect.minY, bounds.height - rect.height))
      for _ in 0..<4
      where used.contains(where: { $0.intersects(rect) }) && rect.maxY + rect.height < bounds.height
      { rect.origin.y += rect.height + 1 }
      used.append(rect)
      let tag = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
      NSColor(calibratedRed: 0.035, green: 0.14, blue: 0.19, alpha: 0.95).setFill()
      tag.fill()
      color.setStroke()
      tag.lineWidth = 1.3
      tag.stroke()
      text.draw(at: CGPoint(x: rect.minX + 6, y: rect.minY + 3), withAttributes: attrs)
    }
  }
}

struct Pill: View {
  var state: String, detail: String, level: Double, live: Bool
  var isApproval: Bool { state.contains("confirm action") }

  @ViewBuilder private var indicator: some View {
    if live {
      HStack(spacing: 3) {
        ForEach(0..<5, id: \.self) { i in
          Capsule().fill(.mint).frame(
            width: 3, height: 5 + min(21, level * 550) * [0.4, 0.8, 1, 0.64, 0.36][i])
        }
      }.animation(.easeOut(duration: 0.09), value: level)
    } else {
      Image(systemName: "waveform").foregroundStyle(.secondary)
    }
  }

  var body: some View {
    if isApproval {
      let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 11) {
          indicator.frame(height: 26)
          Text(verbatim: state).font(.system(size: 14, weight: .semibold))
        }
        Text(verbatim: detail)
          .font(.system(size: 16, weight: .medium))
          .lineSpacing(3)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .lineLimit(nil)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 20)
      .padding(.vertical, 16)
      .background(.regularMaterial, in: shape)
      .overlay(shape.stroke(.primary.opacity(0.12)))
      .padding(5)
    } else {
      HStack(spacing: 11) {
        indicator
        Text(state).font(.system(size: 14, weight: .semibold))
        if !detail.isEmpty {
          Text(verbatim: detail).minimumScaleFactor(0.8).lineLimit(1).truncationMode(.middle)
            .foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 18).frame(height: 44).background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.12))).padding(5)
    }
  }
}

@MainActor final class Overlay {
  private var panels = [Glass]()
  private var hud: Glass?
  private var hideTask: Task<Void, Never>?
  private var dismiss: Task<Void, Never>?
  func clear() {
    hideTask?.cancel()
    panels.forEach { $0.orderOut(nil) }
    panels = []
  }
  func draw(_ badges: [Badge], grid: Bool = false, brief: Bool = false) {
    clear()
    for screen in NSScreen.screens {
      let frame = screen.frame.flipped
      let local = badges.filter { frame.intersects($0.rect) }.map {
        Badge(rect: $0.rect.offsetBy(dx: -frame.minX, dy: -frame.minY), number: $0.number)
      }
      guard !local.isEmpty else { continue }
      let panel = Glass(screen.frame)
      let view = MarkView(frame: CGRect(origin: .zero, size: screen.frame.size))
      view.marks = local
      view.grid = grid
      panel.contentView = view
      panel.orderFrontRegardless()
      panels.append(panel)
    }
    if brief {
      hideTask = Task {
        try? await Task.sleep(nanoseconds: 500_000_000)
        if !Task.isCancelled { self.clear() }
      }
    }
  }
  func status(_ state: String, _ detail: String, live: Bool, level: Double) {
    dismiss?.cancel()
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.flipped.contains(pointer) })
        ?? NSScreen.main
    else { return }
    let frame = screen.visibleFrame
    let content = Pill(state: state, detail: detail, level: level, live: live)
    let confirmation = content.isApproval
    let width: CGFloat = confirmation ? min(frame.width, 660) : 510
    let current = hud?.contentViewController as? NSHostingController<Pill>
    let host = current ?? NSHostingController(rootView: content)
    let previous = current?.rootView
    if let current {
      current.rootView = content
    } else {
      // The panel frame is managed here, including when returning to the compact HUD.
      host.sizingOptions = []
    }
    let height: CGFloat
    if !confirmation {
      height = 56
    } else if let hud, hud.frame.width == width, previous?.state == state,
      previous?.detail == detail, previous?.live == live
    {
      // Only the meter changed. Its fixed row height cannot affect wrapping.
      height = hud.frame.height
    } else {
      // Measure the actual view at its final width so the last step is always visible.
      height = ceil(
        host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
    let box = CGRect(
      x: frame.midX - width / 2,
      y: pointer.y > frame.flipped.maxY - max(145, height + 42)
        ? frame.maxY - height - 20 : frame.minY + 22,
      width: width,
      height: height)
    let panel = hud ?? Glass(box)
    if current == nil { panel.contentViewController = host }
    panel.setFrame(box, display: true)
    panel.orderFrontRegardless()
    hud = panel
    if !live {
      dismiss = Task {
        try? await Task.sleep(nanoseconds: confirmation ? 12_000_000_000 : 2_700_000_000)
        if !Task.isCancelled { panel.orderOut(nil) }
      }
    }
  }
}
