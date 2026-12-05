// Draws the Barrica icon (1024×1024): a minimal glass barrel with a </> symbol.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let out = CommandLine.arguments[1]
let S = 1024.0
let image = NSImage(size: NSSize(width: S, height: S))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(calibratedRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// 1. Background squircle (macOS icon grid: 824 pt body, 100 pt margin).
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(60, 10, 28).setFill()
squircle.fill()
ctx.restoreGState()

ctx.saveGState()
squircle.addClip()
NSGradient(colors: [rgb(158, 36, 70), rgb(104, 18, 48), rgb(52, 8, 26)],
           atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!.draw(in: body, angle: -90)
// Soft light from the top left.
NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 330, y: 820), radius: 0, toCenter: NSPoint(x: 330, y: 820), radius: 560, options: [])
ctx.restoreGState()
// Thin glass rim around the squircle.
NSColor.white.withAlphaComponent(0.18).setStroke()
let rim = NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184)
rim.lineWidth = 4
rim.stroke()

// 2. Barrel silhouette.
let cx = S / 2
let top = 790.0, bottom = 234.0
let endHalf = 178.0      // half width at the lids
let bellyHalf = 236.0    // half width at the middle
let lidDepth = 46.0      // how round the lids look

func barrelPath() -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: cx - endHalf, y: top))
    p.curve(to: NSPoint(x: cx - endHalf, y: bottom),
            controlPoint1: NSPoint(x: cx - bellyHalf - 26, y: top - 150),
            controlPoint2: NSPoint(x: cx - bellyHalf - 26, y: bottom + 150))
    p.curve(to: NSPoint(x: cx + endHalf, y: bottom),
            controlPoint1: NSPoint(x: cx - endHalf + 40, y: bottom - lidDepth),
            controlPoint2: NSPoint(x: cx + endHalf - 40, y: bottom - lidDepth))
    p.curve(to: NSPoint(x: cx + endHalf, y: top),
            controlPoint1: NSPoint(x: cx + bellyHalf + 26, y: bottom + 150),
            controlPoint2: NSPoint(x: cx + bellyHalf + 26, y: top - 150))
    p.curve(to: NSPoint(x: cx - endHalf, y: top),
            controlPoint1: NSPoint(x: cx + endHalf - 40, y: top + lidDepth),
            controlPoint2: NSPoint(x: cx - endHalf + 40, y: top + lidDepth))
    p.close()
    return p
}

let barrel = barrelPath()

// Shadow under the barrel.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 40, color: NSColor.black.withAlphaComponent(0.38).cgColor)
NSColor.white.withAlphaComponent(0.10).setFill()
barrel.fill()
ctx.restoreGState()

// Frosted glass body.
ctx.saveGState()
barrel.addClip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.42), NSColor.white.withAlphaComponent(0.16),
                    NSColor.white.withAlphaComponent(0.24)],
           atLocations: [0, 0.6, 1], colorSpace: .deviceRGB)!
    .draw(in: NSRect(x: cx - 280, y: bottom - 60, width: 560, height: top - bottom + 120), angle: -90)
// Specular stripe on the left.
let stripe = NSBezierPath(roundedRect: NSRect(x: cx - 170, y: bottom + 40, width: 46, height: top - bottom - 80),
                          xRadius: 23, yRadius: 23)
NSColor.white.withAlphaComponent(0.20).setFill()
stripe.fill()
// Staves: faint vertical lines that follow the belly.
NSColor.white.withAlphaComponent(0.14).setStroke()
for offset in [-0.55, 0.0, 0.55] {
    let p = NSBezierPath()
    let xTop = cx + offset * endHalf, xMid = cx + offset * bellyHalf
    p.move(to: NSPoint(x: xTop, y: top + 10))
    p.curve(to: NSPoint(x: xTop, y: bottom - 10),
            controlPoint1: NSPoint(x: xMid + offset * 30, y: top - 150),
            controlPoint2: NSPoint(x: xMid + offset * 30, y: bottom + 150))
    p.lineWidth = 3
    p.stroke()
}
// Hoops.
for y in [top - 70.0, bottom + 70.0] {
    let half = endHalf + 34
    let hoop = NSBezierPath()
    hoop.move(to: NSPoint(x: cx - half - 20, y: y))
    hoop.curve(to: NSPoint(x: cx + half + 20, y: y),
               controlPoint1: NSPoint(x: cx - half * 0.5, y: y - 30),
               controlPoint2: NSPoint(x: cx + half * 0.5, y: y - 30))
    hoop.lineWidth = 16
    NSColor.white.withAlphaComponent(0.40).setStroke()
    hoop.stroke()
}
ctx.restoreGState()

// Top lid (slightly brighter ellipse).
let lid = NSBezierPath(ovalIn: NSRect(x: cx - endHalf, y: top - lidDepth * 0.95, width: endHalf * 2, height: lidDepth * 1.9))
NSColor.white.withAlphaComponent(0.20).setFill()
lid.fill()
NSColor.white.withAlphaComponent(0.55).setStroke()
lid.lineWidth = 4
lid.stroke()

// Glass edge.
NSColor.white.withAlphaComponent(0.62).setStroke()
barrel.lineWidth = 5
barrel.stroke()

// 3. </> symbol.
let config = NSImage.SymbolConfiguration(pointSize: 150, weight: .semibold)
    .applying(.init(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let s = symbol.size
    let rect = NSRect(x: cx - s.width / 2, y: (top + bottom) / 2 - s.height / 2 - 6, width: s.width, height: s.height)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: rgb(60, 6, 24, 0.55).cgColor)
    symbol.draw(in: rect)
    ctx.restoreGState()
}

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
