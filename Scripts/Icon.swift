import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let pixels = size * factor
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let base = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
    NSGradient(
      starting: NSColor(red: 0.65, green: 0.49, blue: 0.9, alpha: 1),
      ending: NSColor(red: 0.3, green: 0.21, blue: 0.49, alpha: 1))!.draw(in: base, angle: -65)
    NSColor.white.setStroke()
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: 286, y: 516))
    mark.line(to: NSPoint(x: 447, y: 354))
    mark.line(to: NSPoint(x: 744, y: 682))
    mark.lineWidth = 103
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    mark.stroke()
    NSGraphicsContext.current = nil
    let suffix = factor == 2 ? "@2x" : ""
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
  }
}
