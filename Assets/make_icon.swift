// Genera el ícono de la app (AppIcon.icns) con el estilo del folleto.
// Uso: swift Assets/make_icon.swift <carpeta de salida>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Assets")

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let blue = rgb(0x3A9BDC), blueLight = rgb(0x7CC3F0), blueDeep = rgb(0x1F6FAE)

func poly(_ ctx: CGContext, _ pts: [(CGFloat, CGFloat)], _ color: CGColor) {
    ctx.beginPath()
    ctx.addLines(between: pts.map { CGPoint(x: $0.0, y: $0.1) })
    ctx.closePath()
    ctx.setFillColor(color)
    ctx.fillPath()
}

/// Dibuja el ícono en un lienzo de 1024×1024 (coordenadas con origen abajo a la izquierda).
func drawIcon(_ ctx: CGContext) {
    // Placa con esquinas redondeadas según la retícula de íconos de macOS (824 pt, radio ~185).
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let platePath = CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.45))
    ctx.addPath(platePath)
    ctx.setFillColor(rgb(0x3D3F42))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()

    // Fondo carbón con degradado.
    let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: [rgb(0x55575A), rgb(0x2E3032)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Franja diagonal superior: filo celeste + banda azul con degradado.
    poly(ctx, [(100, 924), (700, 924), (440, 640), (100, 640)], blueLight)
    ctx.saveGState()
    ctx.beginPath()
    ctx.addLines(between: [CGPoint(x: 100, y: 924), CGPoint(x: 672, y: 924),
                           CGPoint(x: 412, y: 640), CGPoint(x: 100, y: 640)])
    ctx.closePath()
    ctx.clip()
    let band = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [blueDeep, blue] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(band, start: CGPoint(x: 100, y: 640), end: CGPoint(x: 672, y: 924), options: [])
    ctx.restoreGState()
    poly(ctx, [(735, 924), (765, 924), (505, 640), (475, 640)], rgb(0x3A9BDC, 0.55))

    // Franja diagonal inferior, como el pie del folleto.
    poly(ctx, [(560, 100), (924, 100), (924, 196), (640, 196)], blueLight)
    poly(ctx, [(600, 100), (924, 100), (924, 196), (680, 196)], blue)

    // Tele: marco blanco, pantalla carbón oscura.
    let screen = CGRect(x: 232, y: 330, width: 560, height: 370)
    let screenPath = CGPath(roundedRect: screen, cornerWidth: 34, cornerHeight: 34, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x000000, 0.4))
    ctx.addPath(screenPath)
    ctx.setFillColor(rgb(0x2A2C2E))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(screenPath)
    ctx.setStrokeColor(rgb(0xFFFFFF))
    ctx.setLineWidth(34)
    ctx.strokePath()

    // Pie de la tele.
    poly(ctx, [(472, 313), (552, 313), (572, 262), (452, 262)], rgb(0xFFFFFF))
    let base = CGPath(roundedRect: CGRect(x: 382, y: 236, width: 260, height: 30),
                      cornerWidth: 15, cornerHeight: 15, transform: nil)
    ctx.addPath(base)
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillPath()

    // Ondas de transmisión desde la esquina inferior izquierda de la pantalla.
    let origin = CGPoint(x: 300, y: 380)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen.insetBy(dx: 17, dy: 17), cornerWidth: 20, cornerHeight: 20, transform: nil))
    ctx.clip()
    ctx.setLineCap(.round)
    for (i, r) in [CGFloat(110), 200, 290].enumerated() {
        ctx.beginPath()
        ctx.addArc(center: origin, radius: r, startAngle: .pi * 0.04, endAngle: .pi * 0.46, clockwise: false)
        ctx.setStrokeColor(i == 2 ? blueLight : blue)
        ctx.setLineWidth(40)
        ctx.strokePath()
    }
    ctx.restoreGState()
    ctx.setFillColor(blueLight)
    ctx.fillEllipse(in: CGRect(x: origin.x - 30, y: origin.y - 30, width: 60, height: 60))

    ctx.restoreGState()

    // Borde sutil de la placa.
    ctx.addPath(platePath)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.10))
    ctx.setLineWidth(3)
    ctx.strokePath()
}

func png(size: Int) -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    drawIcon(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let iconset = outDir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try png(size: 1024).write(to: outDir.appendingPathComponent("AppIcon-1024.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", outDir.appendingPathComponent("AppIcon.icns").path]
try p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "AppIcon.icns listo" : "iconutil falló")
