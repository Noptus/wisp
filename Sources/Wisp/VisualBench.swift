import AppKit

/// All frames are synthetic. This benchmark uses neither screen capture nor event dispatch.
enum VisualBench {
  private struct Probe {
    let query: String
    let box: CGRect?
  }

  private struct Scene {
    let shot: Snapshot
    let text: [Probe]
    let pictorial: [Probe]
  }

  /// The bitmap uses AppKit's bottom-left origin. Ground truth uses global top-left points.
  private static func render(_ n: Int) throws -> Scene {
    let dark = n % 2 == 1
    let scale = (n / 2) % 2 + 1
    let frame = CGRect(x: n % 3 == 0 ? -1040 : 120, y: dark ? -70 : 60, width: 800, height: 480)
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 800 * scale,
        pixelsHigh: 480 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let graphics = NSGraphicsContext(bitmapImageRep: bitmap)
    else {
      throw Fault("Could not allocate visual benchmark image")
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    func global(_ box: CGRect) -> CGRect {
      CGRect(
        x: frame.minX + box.minX, y: frame.maxY - box.maxY,
        width: box.width, height: box.height)
    }
    let ink = NSColor(white: dark ? 0.96 : 0.12, alpha: 1)
    let panel = NSColor(white: dark ? 0.18 : 1, alpha: 1)
    func block(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 10) {
      color.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
    func label(_ name: String, _ box: CGRect, _ size: CGFloat) {
      let text = NSAttributedString(
        string: name,
        attributes: [
          .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: ink,
        ])
      let dims = text.size()
      text.draw(at: CGPoint(x: box.midX - dims.width / 2, y: box.midY - dims.height / 2))
    }
    block(
      CGRect(origin: .zero, size: frame.size), NSColor(white: dark ? 0.09 : 0.92, alpha: 1),
      radius: 0)
    label("Media library", CGRect(x: 0, y: 409, width: 800, height: 66), 24)
    let labels = ["Overview", "Downloads", "Offline maps", "Help Center"]
    let names = ["red", "blue", "green", "purple"]
    let colors: [NSColor] = [.red, .blue, .green, .purple]
    let icons = ["play", "pause", "star", "magnifying glass"]
    let symbols = ["play.fill", "pause.fill", "star.fill", "magnifyingglass"]
    var text = [Probe]()
    var pictorial = [Probe]()
    let y = [82, 204, 330]
    for i in labels.indices {
      let x = 36 + 187 * i
      let name = labels[(i + n) % 4]
      let button = CGRect(x: x, y: y[(n + 2) % 3], width: 166, height: 52)
      block(button, panel)
      label(name, button, n % 3 == 2 ? 14 : 18)
      text.append(Probe(query: name.lowercased(), box: global(button)))

      let color = (i + 2 * n + n / 4 + 3) % 4
      let swatch = CGRect(x: x + 21, y: y[(n + 1) % 3], width: 124, height: 52)
      block(swatch, colors[color])
      if color == n % 4 {
        pictorial.append(Probe(query: names[color] + " button", box: global(swatch)))
      }

      let icon = (i + 2 * n + n / 4 + 2) % 4
      let size = n < 4 ? 54 : 32
      let tile = CGRect(
        x: x + 83 - size / 2, y: y[n % 3] + 26 - size / 2, width: size, height: size)
      block(tile, panel)
      let config = NSImage.SymbolConfiguration(pointSize: tile.width * 0.46, weight: .semibold)
        .applying(.init(paletteColors: [ink]))
      guard
        let image = NSImage(systemSymbolName: symbols[icon], accessibilityDescription: nil)?
          .withSymbolConfiguration(config)
      else { throw Fault("Missing benchmark symbol") }
      let bounds = CGRect(
        x: tile.midX - image.size.width / 2, y: tile.midY - image.size.height / 2,
        width: image.size.width, height: image.size.height)
      image.draw(in: bounds)
      if icon == (n + 1) % 4 {
        pictorial.append(Probe(query: icons[icon] + " icon", box: global(tile)))
      }
    }
    if n % 2 == 0 {
      let missing = ["trash can icon", "yellow button", "heart icon", "orange button"]
      pictorial.append(Probe(query: missing[n / 2], box: nil))
    }
    guard let image = bitmap.cgImage else { throw Fault("Empty benchmark image") }
    return Scene(
      shot: Snapshot(image: image, frame: frame, pid: 0), text: text, pictorial: pictorial)
  }

  /// Optional resolution experiment. Keep screen-space coordinates unchanged.
  private static func downsample(_ shot: Snapshot, width: Int) throws -> Snapshot {
    guard width > 0 && width < shot.image.width else { return shot }
    let height = width * shot.image.height / shot.image.width
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Fault("Could not allocate downsampled frame") }
    context.interpolationQuality = .high
    context.draw(shot.image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let output = context.makeImage() else { throw Fault("Could not scale benchmark frame") }
    return Snapshot(image: output, frame: shot.frame, pid: shot.pid)
  }

  private struct Scores {
    var times = [Double]()
    var hits = 0, present = 0, falsePositives = 0, absent = 0

    mutating func record(_ probe: Probe, _ targets: [Target], _ label: String) {
      guard let box = probe.box else {
        absent += 1
        if !targets.isEmpty {
          falsePositives += 1
          print(label, "false positive", probe.query)
        }
        return
      }
      present += 1
      if targets.count == 1 && box.contains(targets[0].rect.center) {
        hits += 1
      } else {
        print(label, "miss", probe.query)
      }
    }

    func summarize(_ name: String) {
      guard let first = times.first else { return }
      print(
        "\(name) correct \(hits)/\(present), absent-target suggestions \(falsePositives)/\(absent)")
      print(String(format: "%@ first call %.3f ms", name, first))
      report(name + " warm", Array(times.dropFirst()))
    }
  }

  static func run() async throws {
    let worker = Grounder()
    defer { worker.cancel() }
    let enabled = Grounder.installed
    let modelWidth = Int(ProcessInfo.processInfo.environment["VISUAL_MAX_WIDTH"] ?? "") ?? 0
    if modelWidth > 0 { print("Grounding input capped at \(modelWidth) pixels wide.") }
    print("Synthetic 800 × 480 pt windows at 1× and 2×, light and dark. No screen capture.")
    print("Each OCR call resolves four labels. Each visual model call resolves one query.")
    var fast = Scores()
    var accurate = Scores()
    var model = Scores()
    for n in 0..<8 {
      print("Window \(n+1)/8")
      fflush(stdout)
      let scene = try autoreleasepool { try render(n) }
      for useAccurate in [false, true] {
        let name = useAccurate ? "accurate" : "fast"
        var scores = useAccurate ? accurate : fast
        let t = now()
        let words = try autoreleasepool { try scene.shot.ocr(accurate: useAccurate) }
        let results = scene.text.map { Ranking.matches($0.query, words) }
        scores.times.append((now() - t) * 1000)
        for (probe, matches) in zip(scene.text, results) {
          scores.record(probe, matches, "scene \(n) \(name)")
        }
        let negative = Probe(query: "recent files", box: nil)
        scores.record(negative, Ranking.matches(negative.query, words), "scene \(n) \(name)")
        if useAccurate { accurate = scores } else { fast = scores }
      }
      if enabled {
        for probe in scene.pictorial {
          let t = now()
          let input = try downsample(scene.shot, width: modelWidth)
          let prediction = try await worker.point(input, query: probe.query)
          model.times.append((now() - t) * 1000)
          model.record(probe, prediction.map { [$0] } ?? [], "scene \(n) model")
        }
      }
    }
    fast.summarize("Vision fast + ranking")
    accurate.summarize("Vision accurate + ranking")
    if enabled {
      model.summarize("UI-Venus including PNG and IPC")
    } else {
      print("UI-Venus skipped. Install the optional model with scripts/vision.sh.")
    }
  }
}
