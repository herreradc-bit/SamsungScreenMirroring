import SwiftUI

/// Paleta y tipografía inspiradas en el folleto: grises carbón, azul brillante,
/// letra condensada (delgada + negrita) y franjas diagonales.
enum Theme {
    static let blue = Color(hex: 0x3A9BDC)
    static let blueLight = Color(hex: 0x7CC3F0)
    static let blueDeep = Color(hex: 0x1F6FAE)
    static let charcoal = Color(hex: 0x4B4D50)
    static let charcoalDark = Color(hex: 0x3D3F42)
    static let charcoalDeep = Color(hex: 0x2E3032)
    static let line = Color.white.opacity(0.08)
    static let textDim = Color(white: 0.74)
    static let textFaint = Color(white: 0.55)

    enum Weight: String {
        case thin = "AvenirNextCondensed-UltraLight"
        case regular = "AvenirNextCondensed-Regular"
        case medium = "AvenirNextCondensed-Medium"
        case demi = "AvenirNextCondensed-DemiBold"
        case bold = "AvenirNextCondensed-Bold"
    }

    static func font(_ w: Weight, _ size: CGFloat) -> Font { .custom(w.rawValue, size: size) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Polígono en coordenadas unitarias (0…1), para las franjas diagonales.
struct Poly: Shape {
    var points: [CGPoint]
    init(_ pts: [(CGFloat, CGFloat)]) { points = pts.map { CGPoint(x: $0.0, y: $0.1) } }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines(points.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) })
        p.closeSubpath()
        return p
    }
}

/// Polígono con x en puntos (`.infinity` = borde derecho) e y en fracción de la altura.
/// Así las franjas diagonales mantienen su ángulo aunque la ventana se ensanche.
struct SlantPoly: Shape {
    var points: [(x: CGFloat, y: CGFloat)]
    init(_ pts: [(CGFloat, CGFloat)]) { points = pts.map { (x: $0.0, y: $0.1) } }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines(points.map {
            CGPoint(x: $0.x.isInfinite ? r.maxX : r.minX + $0.x, y: r.minY + $0.y * r.height)
        })
        p.closeSubpath()
        return p
    }
}

/// Título de sección estilo "ABOUT **US**": palabra delgada blanca + palabra negrita azul.
struct SectionTitle: View {
    let light: String
    let bold: String
    var size: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Text(light).font(Theme.font(.thin, size)).foregroundColor(.white)) \(Text(bold).font(Theme.font(.bold, size)).foregroundColor(Theme.blue))")
            HStack(spacing: 3) {
                Rectangle().fill(Theme.blue).frame(width: 34, height: 3)
                Rectangle().fill(Theme.blueLight).frame(width: 10, height: 3)
            }
        }
    }
}

/// Cuadro azul con ícono, como los del bloque de contacto del folleto.
struct SquareIcon: View {
    let symbol: String
    var size: CGFloat = 30
    var color: Color = Theme.blue

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundColor(.white))
    }
}

/// Botón principal en forma de paralelogramo.
struct SlantButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        SlantButtonBody(configuration: configuration, filled: filled)
    }

    private struct SlantButtonBody: View {
        let configuration: Configuration
        let filled: Bool
        @Environment(\.isEnabled) private var enabled

        private var shape: Poly { Poly([(0.035, 0), (1, 0), (0.965, 1), (0, 1)]) }

        var body: some View {
            configuration.label
                .font(Theme.font(.bold, 21))
                .tracking(2.5)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    ZStack {
                        shape.fill(Theme.blueLight).offset(x: 7)
                        shape.fill(filled ? Theme.blue : Theme.charcoalDeep)
                        if !filled { shape.stroke(Theme.blue, lineWidth: 2) }
                    }
                )
                .contentShape(shape)
                .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.4)
                .scaleEffect(configuration.isPressed ? 0.985 : 1)
        }
    }
}

/// Botón secundario: contorno azul, texto en mayúsculas.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OutlineBody(configuration: configuration)
    }

    private struct OutlineBody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(Theme.font(.demi, 13))
                .tracking(1.5)
                .foregroundColor(configuration.isPressed ? .white : Theme.blueLight)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(configuration.isPressed ? Theme.blue : Color.clear)
                .overlay(Rectangle().stroke(Theme.blue, lineWidth: 1.5))
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

/// Casilla cuadrada azul.
struct SquareCheck: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(isOn ? Theme.blue : Color.clear)
                    .frame(width: 18, height: 18)
                    .overlay(Rectangle().stroke(Theme.blue, lineWidth: 1.5))
                    .overlay(Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.white)
                        .opacity(isOn ? 1 : 0))
                Text(title)
                    .font(Theme.font(.medium, 15))
                    .foregroundColor(.white)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
    }
}
