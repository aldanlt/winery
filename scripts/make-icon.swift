// Draws the Winery icon (1024×1024): a soft, liquid "W" drawn as a pale outline and filled with
// wine up to a wavy level, on a light squircle. Flat, two colours, readable at Dock size.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let out = CommandLine.arguments[1]
let S = 1024.0

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let paper = rgb(0xF3ECEE)   // background
let empty = rgb(0xE3C7D0)   // the W above the wine
let wine  = rgb(0x7D1538)   // the W below the wine

// The artwork is designed on a 200-unit grid whose squircle spans 10…190 (y pointing down);
// it maps onto the macOS icon grid, an 824-point body inset 100 points.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let k = body.width / 180
func p(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: body.minX + (x - 10) * k, y: body.maxY - (y - 10) * k) }

// Liquid W
let w = NSBezierPath()
w.move(to: p(44, 74))
w.curve(to: p(78, 136), controlPoint1: p(60, 74), controlPoint2: p(64, 136))
w.curve(to: p(100, 90), controlPoint1: p(92, 136), controlPoint2: p(92, 90))
w.curve(to: p(122, 136), controlPoint1: p(108, 90), controlPoint2: p(108, 136))
w.curve(to: p(156, 74), controlPoint1: p(136, 136), controlPoint2: p(140, 74))
w.lineWidth = 22 * k
w.lineCapStyle = .round
w.lineJoinStyle = .round

// Wine level: two quadratic swells (written as cubics) and everything below them.
func quad(_ path: NSBezierPath, from a: (Double, Double), control q: (Double, Double), to b: (Double, Double)) {
    path.curve(to: p(b.0, b.1),
               controlPoint1: p(a.0 + 2.0 / 3 * (q.0 - a.0), a.1 + 2.0 / 3 * (q.1 - a.1)),
               controlPoint2: p(b.0 + 2.0 / 3 * (q.0 - b.0), b.1 + 2.0 / 3 * (q.1 - b.1)))
}
let level = NSBezierPath()
level.move(to: p(0, 114))
quad(level, from: (0, 114), control: (50, 100), to: (100, 114))
quad(level, from: (100, 114), control: (150, 128), to: (200, 114))
level.line(to: p(200, 200))
level.line(to: p(0, 200))
level.close()

let image = NSImage(size: NSSize(width: S, height: S))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.25).cgColor)
paper.setFill()
squircle.fill()
ctx.restoreGState()

ctx.saveGState()
squircle.addClip()
empty.setStroke()
w.stroke()
level.addClip()
wine.setStroke()
w.stroke()
ctx.restoreGState()

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
