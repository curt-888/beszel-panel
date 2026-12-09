import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(size)/128, y: CGFloat(size)/128)
        let tile = NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 114, height: 114), xRadius: 26, yRadius: 26)
        NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.23, blue: 0.17, alpha: 1), ending: .black)!.draw(in: tile, angle: -60)
        let green = NSColor(calibratedRed: 0.32, green: 0.88, blue: 0.46, alpha: 1)
        green.setFill()
        NSBezierPath(ovalIn: NSRect(x: 26, y: 87, width: 9, height: 9)).fill()
        for (i, length) in [68, 50, 59].enumerated() {
            (i == 1 ? NSColor.systemOrange : green).setFill()
            NSBezierPath(roundedRect: NSRect(x: 26, y: 67-i*17, width: length, height: 6), xRadius: 3, yRadius: 3).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(filename))
    }
}
