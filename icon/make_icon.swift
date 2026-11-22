// "My Router" ikonkasi: ko'k iOS uslubidagi gradient fon, oq Wi-Fi belgisi.
// Ishga tushirish: swift make_icon.swift <chiqish.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS ikonka to'ri: 824x824 maydon, 100 px chekka.
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)

// Yengil soya
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: 1).setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// iOS ko'k gradienti: tepada och (#5AC8FA), pastda to'q (#007AFF)
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.353, green: 0.784, blue: 0.980, alpha: 1),
    NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 1),
])!
gradient.draw(in: shape, angle: -90)

// Oq Wi-Fi belgisi (SF Symbol)
let config = NSImage.SymbolConfiguration(pointSize: 430, weight: .semibold)
    .applying(.init(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "wifi", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let s = symbol.size
    let origin = NSPoint(x: (size - s.width) / 2, y: (size - s.height) / 2 + 10)
    symbol.draw(in: NSRect(origin: origin, size: s))
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("yozildi:", out)
