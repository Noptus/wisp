import AppKit

let dir = URL(fileURLWithPath: "dist/AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let mask = NSBezierPath(
      roundedRect: NSRect(x: 75, y: 75, width: 874, height: 874), xRadius: 205, yRadius: 205)
    NSGradient(colors: [
      NSColor(srgbRed: 0.11, green: 0.82, blue: 0.7, alpha: 1),
      NSColor(srgbRed: 0.05, green: 0.28, blue: 0.5, alpha: 1),
      NSColor(srgbRed: 0.15, green: 0.09, blue: 0.34, alpha: 1),
    ])!.draw(in: mask, angle: -62)
    NSColor.white.setFill()
    for (i, h) in [120, 320, 540, 370, 210, 120].enumerated() {
      NSBezierPath(
        roundedRect: NSRect(x: 204 + i * 108, y: 545 - h / 2, width: 72, height: h), xRadius: 36,
        yRadius: 36
      ).fill()
    }
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 492, y: 568))
    for p in [(811, 391), (693, 349), (762, 222), (677, 179), (612, 308), (525, 217)] {
      arrow.line(to: NSPoint(x: p.0, y: p.1))
    }
    arrow.close()
    NSColor(srgbRed: 0.04, green: 0.22, blue: 0.35, alpha: 1).setStroke()
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 44
    arrow.stroke()
    NSColor(srgbRed: 0.6, green: 1, blue: 0.92, alpha: 1).setFill()
    arrow.fill()
    let suffix = scale == 1 ? "" : "@2x"
    try image.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
  }
}
