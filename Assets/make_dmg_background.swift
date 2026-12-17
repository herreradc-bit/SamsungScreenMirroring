// Genera el fondo de la ventana del DMG (640×420, con versión @2x).
// Uso: swift Assets/make_dmg_background.swift <carpeta de salida>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Assets")
let W: CGFloat = 640, H: CGFloat = 420

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let blue = rgb(0x3A9BDC), blueLight = rgb(0x7CC3F0), blueDeep = rgb(0x1F6FAE)
let charcoal = rgb(0x2E3032)

func poly(_ ctx: CGContext, _ pts: [(CGFloat, CGFloat)], _ color: CGColor) {
    ctx.beginPath()
    ctx.addLines(between: pts.map { CGPoint(x: $0.0, y: H - $0.1) })   // y desde arriba
    ctx.closePath()
    ctx.setFillColor(color)
    ctx.fillPath()
}

func text(_ ctx: CGContext, _ s: String, font: String, size: CGFloat, color: NSColor,
          x: CGFloat, y: CGFloat, kern: CGFloat = 0, center: Bool = false) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont(name: font, size: size) ?? NSFont.systemFont(ofSize: size),
        .foregroundColor: color, .kern: kern,
    ]
    let str = NSAttributedString(string: s, attributes: attrs)
    let line = CTLineCreateWithAttributedString(str)
    let w = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.textPosition = CGPoint(x: center ? x - CGFloat(w) / 2 : x, y: H - y)
    CTLineDraw(line, ctx)
}

func draw(_ ctx: CGContext) {
    // Zona clara para los íconos (los nombres de Finder son oscuros).
    ctx.setFillColor(rgb(0xE9EAEC))
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

    // Encabezado carbón con franja diagonal azul.
    poly(ctx, [(0, 0), (W, 0), (W, 96), (0, 96)], charcoal)
    poly(ctx, [(0, 0), (392, 0), (352, 96), (0, 96)], blueLight)
    ctx.saveGState()
    ctx.beginPath()
    ctx.addLines(between: [(0, 0), (380, 0), (340, 96), (0, 96)].map { CGPoint(x: $0.0, y: H - $0.1) })
    ctx.closePath()
    ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [blueDeep, blue] as CFArray,
                       locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: 380, y: H), options: [])
    ctx.restoreGState()
    poly(ctx, [(404, 0), (414, 0), (374, 96), (364, 96)], rgb(0x3A9BDC, 0.55))

    text(ctx, "SAMSUNG", font: "AvenirNextCondensed-UltraLight", size: 34, color: .white, x: 28, y: 52)
    text(ctx, "MIRROR", font: "AvenirNextCondensed-Bold", size: 34, color: .white, x: 152, y: 52)
    text(ctx, "DUPLICA TU MAC EN LA TELE", font: "AvenirNextCondensed-DemiBold", size: 11,
         color: NSColor.white.withAlphaComponent(0.85), x: 30, y: 74, kern: 2)
    text(ctx, "INSTALAR", font: "AvenirNextCondensed-Bold", size: 15, color: NSColor(cgColor: blueLight)!,
         x: 540, y: 56, kern: 2.5)

    // Flecha entre la app (x=170) y Aplicaciones (x=470), a la altura de los íconos (y=215).
    let ay: CGFloat = H - 205
    ctx.setStrokeColor(blue)
    ctx.setLineWidth(6)
    ctx.setLineCap(.butt)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 262, y: ay))
    ctx.addLine(to: CGPoint(x: 362, y: ay))
    ctx.strokePath()
    ctx.setFillColor(blue)
    ctx.beginPath()
    ctx.addLines(between: [CGPoint(x: 360, y: ay + 14), CGPoint(x: 384, y: ay), CGPoint(x: 360, y: ay - 14)])
    ctx.closePath()
    ctx.fillPath()

    text(ctx, "ARRASTRA LA APP A APLICACIONES", font: "AvenirNextCondensed-DemiBold", size: 13,
         color: NSColor(cgColor: rgb(0x3D3F42))!, x: W / 2, y: 310, kern: 1.8, center: true)

    // Pie: cómo abrirla la primera vez (app sin firma de Apple).
    poly(ctx, [(0, 340), (W, 340), (W, H), (0, H)], rgb(0x3D3F42))
    poly(ctx, [(0, 340), (8, 340), (8, H), (0, H)], blue)
    text(ctx, "PRIMERA VEZ", font: "AvenirNextCondensed-Bold", size: 12, color: NSColor(cgColor: blueLight)!,
         x: 24, y: 362, kern: 2)
    text(ctx, "Si macOS bloquea la app: Ajustes del sistema → Privacidad y seguridad → ábrela de todos modos.",
         font: "AvenirNextCondensed-Regular", size: 13, color: .white, x: 24, y: 382)
    text(ctx, "Después permite la Grabación de pantalla y audio, y la Red local.",
         font: "AvenirNextCondensed-Regular", size: 13, color: NSColor.white.withAlphaComponent(0.75), x: 24, y: 400)

    // Franja azul inferior derecha.
    poly(ctx, [(500, 412), (W, 412), (W, H), (496, H)], blue)
}

func png(scale: CGFloat) -> Data {
    let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.current = ns
    draw(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = NSSize(width: W, height: H)
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let p1 = outDir.appendingPathComponent("dmg-bg.png"), p2 = outDir.appendingPathComponent("dmg-bg@2x.png")
try png(scale: 1).write(to: p1)
try png(scale: 2).write(to: p2)
let t = Process()
t.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
t.arguments = ["-cathidpicheck", p1.path, p2.path, "-out", outDir.appendingPathComponent("dmg-background.tiff").path]
try t.run()
t.waitUntilExit()
print("Fondo del DMG listo")
