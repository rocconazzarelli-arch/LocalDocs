import AppKit

// LocalDocs icon: a quiet beige tile with one clear, rounded search glyph.
// Keeping the mark single-colour and monoline makes it read well at every size.
let output = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))

func color(_ hex: UInt32) -> NSColor {
    NSColor(calibratedRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255,
            alpha: 1)
}

let cream = color(0xECE6D9)
let olive = color(0x7E8768)
let shadowColor = color(0x626C50)

image.lockFocus()
let tile = NSBezierPath(roundedRect: NSRect(x: 58, y: 58, width: 908, height: 908),
                        xRadius: 212, yRadius: 212)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = shadowColor.withAlphaComponent(0.14)
shadow.shadowBlurRadius = 18
shadow.shadowOffset = NSSize(width: 0, height: -7)
shadow.set()
cream.setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()

// A single, generous magnifying-glass stroke: the app's purpose at a glance.
let ring = NSBezierPath(ovalIn: NSRect(x: 274, y: 286, width: 392, height: 392))
ring.lineWidth = 70
ring.lineCapStyle = .round
olive.setStroke()
ring.stroke()

let handle = NSBezierPath()
handle.move(to: NSPoint(x: 620, y: 330))
handle.line(to: NSPoint(x: 780, y: 170))
handle.lineWidth = 70
handle.lineCapStyle = .round
olive.setStroke()
handle.stroke()

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
