import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let artworkURL = URL(fileURLWithPath: CommandLine.arguments[2])
guard let artwork = NSImage(contentsOf: artworkURL) else {
    fatalError("Cannot load app icon artwork")
}
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let side = CGFloat(pixels)
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()
        NSColor(calibratedRed: 0.08, green: 0.16, blue: 0.19, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: side * 0.03, y: side * 0.03, width: side * 0.94, height: side * 0.94),
                     xRadius: side * 0.23, yRadius: side * 0.23).fill()
        artwork.draw(in: NSRect(x: side * 0.12, y: side * 0.12, width: side * 0.76, height: side * 0.76),
                     from: .zero, operation: .sourceOver, fraction: 1)
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("Cannot render app icon")
        }
        let suffix = scale == 2 ? "@2x" : ""
        try png.write(to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
