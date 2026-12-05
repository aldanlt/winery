// Draws the Winery icon (1024×1024): a tilted white wine glass whose wine sloshes in a wave,
// on a wine-coloured glass squircle.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let out = CommandLine.arguments[1]
let S = 1024.0

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(calibratedRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// MARK: Glass geometry

let cx = S / 2
let pivot = NSPoint(x: cx, y: 520)
let tilt = -11.0 // degrees, leaning right

func tilted(_ path: NSBezierPath) -> NSBezierPath {
    let t = NSAffineTransform()
    t.translateX(by: pivot.x, yBy: pivot.y)
    t.rotate(byDegrees: tilt)
    t.translateX(by: -pivot.x, yBy: -pivot.y)
    let copy = path.copy() as! NSBezierPath
    copy.transform(using: t as AffineTransform)
    return copy
}

// Balloon bowl
let bowlPath: NSBezierPath = {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: cx - 148, y: 812))
    p.curve(to: NSPoint(x: cx - 214, y: 640), controlPoint1: NSPoint(x: cx - 176, y: 770), controlPoint2: NSPoint(x: cx - 214, y: 712))
    p.curve(to: NSPoint(x: cx, y: 448), controlPoint1: NSPoint(x: cx - 214, y: 532), controlPoint2: NSPoint(x: cx - 126, y: 448))
    p.curve(to: NSPoint(x: cx + 214, y: 640), controlPoint1: NSPoint(x: cx + 126, y: 448), controlPoint2: NSPoint(x: cx + 214, y: 532))
    p.curve(to: NSPoint(x: cx + 148, y: 812), controlPoint1: NSPoint(x: cx + 214, y: 712), controlPoint2: NSPoint(x: cx + 176, y: 770))
    p.close()
    return tilted(p)
}()

// Stem and foot
let stemPath: NSBezierPath = {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: cx - 52, y: 470))
    p.curve(to: NSPoint(x: cx - 16, y: 392), controlPoint1: NSPoint(x: cx - 22, y: 452), controlPoint2: NSPoint(x: cx - 16, y: 420))
    p.line(to: NSPoint(x: cx - 16, y: 292))
    p.curve(to: NSPoint(x: cx - 66, y: 258), controlPoint1: NSPoint(x: cx - 16, y: 272), controlPoint2: NSPoint(x: cx - 40, y: 260))
    p.line(to: NSPoint(x: cx + 66, y: 258))
    p.curve(to: NSPoint(x: cx + 16, y: 292), controlPoint1: NSPoint(x: cx + 40, y: 260), controlPoint2: NSPoint(x: cx + 16, y: 272))
    p.line(to: NSPoint(x: cx + 16, y: 392))
    p.curve(to: NSPoint(x: cx + 52, y: 470), controlPoint1: NSPoint(x: cx + 16, y: 420), controlPoint2: NSPoint(x: cx + 22, y: 452))
    p.close()
    p.append(NSBezierPath(roundedRect: NSRect(x: cx - 156, y: 226, width: 312, height: 42), xRadius: 21, yRadius: 21))
    return tilted(p)
}()

// The wine stays level while the glass leans: a wave across the canvas.
let wineTop: NSBezierPath = {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: cx - 320, y: 636))
    p.curve(to: NSPoint(x: cx - 10, y: 640), controlPoint1: NSPoint(x: cx - 200, y: 700), controlPoint2: NSPoint(x: cx - 110, y: 590))
    p.curve(to: NSPoint(x: cx + 320, y: 652), controlPoint1: NSPoint(x: cx + 100, y: 700), controlPoint2: NSPoint(x: cx + 200, y: 600))
    p.line(to: NSPoint(x: cx + 320, y: 300))
    p.line(to: NSPoint(x: cx - 320, y: 300))
    p.close()
    return p
}()

// MARK: Silhouette layer

let silhouette = NSImage(size: NSSize(width: S, height: S))
silhouette.lockFocus()
let sctx = NSGraphicsContext.current!.cgContext
NSColor.white.setFill()
NSColor.white.setStroke()
bowlPath.fill()
stemPath.fill()

// Cut the wine out of the bowl so the background colour shows through.
sctx.saveGState()
bowlPath.addClip()
sctx.setBlendMode(.clear)
wineTop.fill()
sctx.restoreGState()

// Glass wall around the wine.
bowlPath.lineWidth = 30
bowlPath.lineJoinStyle = .round
bowlPath.stroke()

// Glossy highlight on the upper left of the bowl.
sctx.saveGState()
sctx.setBlendMode(.clear)
let shine = NSBezierPath()
shine.move(to: NSPoint(x: cx - 120, y: 770))
shine.curve(to: NSPoint(x: cx - 168, y: 676), controlPoint1: NSPoint(x: cx - 146, y: 748), controlPoint2: NSPoint(x: cx - 164, y: 714))
let shineT = tilted(shine)
shineT.lineWidth = 20
shineT.lineCapStyle = .round
shineT.stroke()
sctx.restoreGState()

silhouette.unlockFocus()

// MARK: Icon

let image = NSImage(size: NSSize(width: S, height: S))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(60, 10, 28).setFill()
squircle.fill()
ctx.restoreGState()

ctx.saveGState()
squircle.addClip()
NSGradient(colors: [rgb(178, 34, 74), rgb(112, 16, 50), rgb(52, 6, 28)],
           atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!.draw(in: body, angle: -90)
// Warm glow behind the glass
NSGradient(colors: [rgb(255, 120, 150, 0.30), rgb(255, 120, 150, 0)])!
    .draw(fromCenter: NSPoint(x: cx, y: 600), radius: 0, toCenter: NSPoint(x: cx, y: 600), radius: 380, options: [])
// Glass light from the top left
NSGradient(colors: [NSColor.white.withAlphaComponent(0.18), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 300, y: 840), radius: 0, toCenter: NSPoint(x: 300, y: 840), radius: 520, options: [])
ctx.restoreGState()

NSColor.white.withAlphaComponent(0.20).setStroke()
let rim = NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184)
rim.lineWidth = 4
rim.stroke()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(28, 2, 12, 0.5).cgColor)
silhouette.draw(in: NSRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
