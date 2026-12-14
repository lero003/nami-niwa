import AppKit

let folder = URL(fileURLWithPath: ".build/Garden.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.scaleBy(x: Double(pixels)/1024, y: Double(pixels)/1024)
        let mask = NSBezierPath(roundedRect: NSRect(x: 75, y: 75, width: 874, height: 874), xRadius: 196, yRadius: 196)
        NSGradient(starting: NSColor(red: 0.01, green: 0.025, blue: 0.085, alpha: 1),
                   ending: NSColor(red: 0.055, green: 0.115, blue: 0.2, alpha: 1))!.draw(in: mask, angle: 90)
        mask.addClip()
        cg.setBlendMode(.plusLighter)
        let gradient = NSGradient(colors: [.systemMint, .cyan, .systemIndigo, .systemPink, .systemOrange])!
        for k in 0...32 {
            let z = Double(k)/32
            for i in 0...130 {
                let x = Double(i)/130
                let phase = 6.6*x + 2.2*z - 1.1
                let y = 510 + 148*sin(phase) + (z-0.5)*285 + 43*cos(10*x - 2*z)
                let color = gradient.interpolatedColor(atLocation: x)
                let r = 3.5 + 3.5*pow(sin(z*8), 4)
                for glow in [false, true] {
                    let radius = glow ? r * 3.3 : r
                    color.withAlphaComponent(glow ? 0.028 : 0.57).setFill()
                    NSBezierPath(ovalIn: NSRect(x: 72+880*x-radius, y: y-radius, width: 2*radius, height: 2*radius)).fill()
                }
            }
        }
        NSGraphicsContext.current = nil
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
