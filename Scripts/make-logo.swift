import AppKit
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: 1) }
func drawMark(template: Bool = false) {
    let l = NSBezierPath()
    l.move(to: NSPoint(x: 342, y: 699))
    l.line(to: NSPoint(x: 342, y: 373))
    l.curve(to: NSPoint(x: 410, y: 305), controlPoint1: NSPoint(x: 342, y: 325), controlPoint2: NSPoint(x: 362, y: 305))
    l.line(to: NSPoint(x: 673, y: 305))
    l.lineWidth = 92; l.lineCapStyle = .round; l.lineJoinStyle = .round
    (template ? NSColor.black : color(52, 218, 204)).setStroke(); l.stroke()
    let bubble = NSBezierPath()
    bubble.move(to: NSPoint(x: 495, y: 700)); bubble.line(to: NSPoint(x: 639, y: 700))
    bubble.curve(to: NSPoint(x: 714, y: 625), controlPoint1: NSPoint(x: 683, y: 700), controlPoint2: NSPoint(x: 714, y: 671))
    bubble.line(to: NSPoint(x: 714, y: 531))
    bubble.curve(to: NSPoint(x: 639, y: 456), controlPoint1: NSPoint(x: 714, y: 486), controlPoint2: NSPoint(x: 683, y: 456))
    bubble.line(to: NSPoint(x: 583, y: 456)); bubble.line(to: NSPoint(x: 510, y: 404)); bubble.line(to: NSPoint(x: 510, y: 456))
    bubble.lineWidth = 44; bubble.lineCapStyle = .round; bubble.lineJoinStyle = .round
    (template ? NSColor.black : color(240, 248, 247)).setStroke(); bubble.stroke()
}
func render(size: Int, template: Bool = false) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    if !template {
        color(23, 29, 33).setFill()
        NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 200, yRadius: 200).fill()
        color(43, 52, 57).setStroke()
        let edge = NSBezierPath(roundedRect: NSRect(x: 65, y: 65, width: 894, height: 894), xRadius: 199, yRadius: 199)
        edge.lineWidth = 2; edge.stroke()
    } else {
        context.cgContext.translateBy(x: -245, y: -235)
        context.cgContext.scaleBy(x: 1.5, y: 1.5)
    }
    drawMark(template: template)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
let iconset = destination.appendingPathComponent("Luma.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try render(size: 128).write(to: destination.appendingPathComponent("luma-mark.png"))
try render(size: 1024).write(to: destination.appendingPathComponent("luma-logo.png"))
try render(size: 64, template: true).write(to: destination.appendingPathComponent("luma-menu.png"))
