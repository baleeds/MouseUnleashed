// Renders the app icon: a Magic Mouse seen from above, two fingertips on it,
// and a swipe arrow, on a macOS-style rounded square. Writes a 1024px PNG.
// Usage: swift scripts/make-icon.swift out.png
import AppKit

let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Background tile on Apple's icon grid: 824pt square, centred, with shadow.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor.black.setFill(); tilePath.fill()
ctx.restoreGState()
tilePath.addClip()
NSGradient(colors: [NSColor(srgbRed: 0.33, green: 0.36, blue: 0.98, alpha: 1),
                    NSColor(srgbRed: 0.56, green: 0.25, blue: 0.86, alpha: 1)])!
    .draw(in: tile, angle: -60)

// The mouse and its marks are tilted a little, as a hand holds it.
ctx.translateBy(x: 512, y: 512)
ctx.rotate(by: -14 * .pi / 180)
ctx.translateBy(x: -512, y: -512)

// Mouse body: a tall capsule, slightly off-white, with a soft shadow.
let body = NSRect(x: 342, y: 212, width: 340, height: 600)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 170, yRadius: 170)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor.black.withAlphaComponent(0.3).cgColor)
NSColor.white.setFill(); bodyPath.fill()
ctx.restoreGState()
NSGradient(colors: [NSColor.white, NSColor(white: 0.88, alpha: 1)])!.draw(in: bodyPath, angle: -90)

// Two fingertips mid-swipe with fading trails, and one arrow ahead of them.
let accent = NSColor(srgbRed: 0.40, green: 0.33, blue: 0.95, alpha: 1)
for x in [466.0, 558.0] {
    let trail = NSBezierPath(roundedRect: NSRect(x: x - 32, y: 300, width: 64, height: 300),
                             xRadius: 32, yRadius: 32)
    NSGradient(colors: [accent.withAlphaComponent(0.0), accent.withAlphaComponent(0.5)])!
        .draw(in: trail, angle: 90)
    accent.setFill()
    NSBezierPath(ovalIn: NSRect(x: x - 38, y: 556, width: 76, height: 76)).fill()
}
let arrow = NSBezierPath()
arrow.lineWidth = 30
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 444, y: 676))
arrow.line(to: NSPoint(x: 512, y: 736))
arrow.line(to: NSPoint(x: 580, y: 676))
NSColor(srgbRed: 1, green: 0.72, blue: 0.2, alpha: 1).setStroke()
arrow.stroke()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
