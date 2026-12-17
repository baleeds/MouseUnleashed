// Draws the DMG window background for a 600×400 window: a soft tint, an
// arrow from the app to the Applications folder, and a one-line hint.
// Usage: swift scripts/make-dmg-background.swift out.png [scale]
// Make background.png at scale 1 and background@2x.png at scale 2;
// dmgbuild combines them so Retina screens get the sharp one.
import AppKit

let scale = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2]) ?? 1) : 1
let w: CGFloat = 600 * scale, h: CGFloat = 400 * scale
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: 600, height: 400)
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
// Drawing is in points: the context already maps the 600×400 point size
// onto the bitmap's pixels.

NSGradient(colors: [NSColor(srgbRed: 0.97, green: 0.96, blue: 1.0, alpha: 1),
                    NSColor(srgbRed: 0.90, green: 0.88, blue: 0.99, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: 600, height: 400), angle: -90)

// Icons sit centred at x 160 and 440, y 210 from the top (190 from the bottom).
let accent = NSColor(srgbRed: 0.45, green: 0.36, blue: 0.93, alpha: 1)
let arrow = NSBezierPath()
arrow.lineWidth = 6
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 250, y: 190))
arrow.line(to: NSPoint(x: 350, y: 190))
arrow.move(to: NSPoint(x: 332, y: 208))
arrow.line(to: NSPoint(x: 350, y: 190))
arrow.line(to: NSPoint(x: 332, y: 172))
accent.setStroke()
arrow.stroke()

let style = NSMutableParagraphStyle(); style.alignment = .center
NSAttributedString(string: "Drag Mouse Unleashed into Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 15, weight: .medium),
    .foregroundColor: NSColor(white: 0.3, alpha: 1),
    .paragraphStyle: style,
]).draw(in: NSRect(x: 0, y: 60, width: 600, height: 24))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
