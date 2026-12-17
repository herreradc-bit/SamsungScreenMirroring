import SwiftUI

struct ContentView: View {
    @EnvironmentObject var c: MirrorController

    /// Tamaño mínimo: el diseño original. La ventana puede crecer hasta pantalla completa.
    static let minWidth: CGFloat = 940
    static let minCenterHeight: CGFloat = 480

    var body: some View {
        GeometryReader { geo in
            let devicesWidth = min(max(330, geo.size.width * 0.3), 440)
            let logHeight = min(max(120, geo.size.height * 0.18), 240)

            VStack(spacing: 0) {
                HeaderView()
                HStack(spacing: 0) {
                    DevicesPanel()
                        .frame(width: devicesWidth)
                        .frame(maxHeight: .infinity)
                        .background(Theme.charcoal)
                    // El contenido no pasa de 760 de ancho y se centra, para que no se estire.
                    ControlPanel()
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.charcoalDark)
                }
                .frame(minHeight: Self.minCenterHeight, maxHeight: .infinity)
                LogPanel()
                    .frame(height: logHeight)
                FooterBand()
                    .frame(height: 22)
            }
        }
        .frame(minWidth: Self.minWidth, maxWidth: .infinity, minHeight: 720, maxHeight: .infinity)
        .background(Theme.charcoalDark)
        .onAppear { if c.renderers.isEmpty { c.discover() } }
    }
}

// MARK: - Encabezado

private struct HeaderView: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text("SAMSUNG").font(Theme.font(.thin, 40))) \(Text("MIRROR").font(Theme.font(.bold, 40)))")
                    .foregroundColor(.white)
                Text("DUPLICA TU MAC EN LA TELE  ·  DLNA / UPnP")
                    .font(Theme.font(.demi, 12))
                    .tracking(2.2)
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(.leading, 30)
            Spacer()
            LiveBadge()
                .padding(.trailing, 30)
        }
        .frame(height: 84)
        .padding(.bottom, 6)
        .background(
            // Franja diagonal azul con filo celeste, como el folleto. Se extiende
            // detrás de la barra de título.
            ZStack {
                Theme.charcoalDeep
                // Posiciones en puntos (no proporcionales): el ángulo no cambia con el ancho.
                SlantPoly([(0, 0), (602, 0), (550, 1), (0, 1)]).fill(Theme.blueLight)
                SlantPoly([(0, 0), (588, 0), (536, 1), (0, 1)])
                    .fill(LinearGradient(colors: [Theme.blueDeep, Theme.blue],
                                         startPoint: .leading, endPoint: .trailing))
                SlantPoly([(620, 0), (635, 0), (583, 1), (568, 1)]).fill(Theme.blue.opacity(0.55))
            }
            .ignoresSafeArea(edges: .top)
        )
    }
}

private struct LiveBadge: View {
    @EnvironmentObject var c: MirrorController
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(live ? Theme.blueLight : Theme.textFaint)
                    .frame(width: 10, height: 10)
                    .scaleEffect(live && pulse ? 1.35 : 1)
                    .animation(live ? .easeInOut(duration: 0.8).repeatForever() : .default, value: pulse)
                Text(label)
                    .font(Theme.font(.bold, 16))
                    .tracking(2)
                    .foregroundColor(live ? .white : Theme.textDim)
            }
            if let start = c.startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(from: start, to: ctx.date))
                        .font(Theme.font(.thin, 26))
                        .monospacedDigit()
                        .foregroundColor(.white)
                }
            }
        }
        .onAppear { pulse = true }
    }

    private var live: Bool { c.phase == .streaming }
    private var label: String {
        switch c.phase {
        case .idle: return "INACTIVO"
        case .starting: return "INICIANDO"
        case .streaming: return "EN VIVO"
        case .stopping: return "DETENIENDO"
        }
    }

    private func elapsed(from a: Date, to b: Date) -> String {
        let s = max(0, Int(b.timeIntervalSince(a)))
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}

// MARK: - Teles

private struct DevicesPanel: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                SectionTitle(light: "TELES", bold: "EN LA RED")
                Spacer()
                if c.searching { ProgressView().controlSize(.small).padding(.top, 6) }
            }

            if c.renderers.isEmpty {
                if c.searching {
                    Text("Buscando teles DLNA…")
                        .font(Theme.font(.regular, 15))
                        .foregroundColor(Theme.textDim)
                } else {
                    EmptyHelp()
                }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(c.renderers) { r in
                            DeviceRow(renderer: r, selected: !c.serveOnly && c.selectedID == r.id)
                                .onTapGesture { if !c.isActive { c.selectedID = r.id; c.serveOnly = false } }
                        }
                    }
                }
                .opacity(c.serveOnly ? 0.5 : 1)
            }

            Spacer(minLength: 0)

            SquareCheck(title: "Solo servidor (abrir en VLC)", isOn: $c.serveOnly)
                .disabled(c.isActive)

            Button { c.discover() } label: {
                Label("BUSCAR DE NUEVO", systemImage: "arrow.clockwise")
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(c.searching || c.isActive)
        }
        .padding(26)
    }
}

private struct DeviceRow: View {
    let renderer: Renderer
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            SquareIcon(symbol: "tv", size: 36, color: selected ? Theme.blue : Theme.charcoalDeep)
                .overlay(Rectangle().stroke(Theme.blue, lineWidth: selected ? 0 : 1.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(renderer.name)
                    .font(Theme.font(.demi, 16))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(renderer.host)
                    .font(Theme.font(.regular, 13))
                    .foregroundColor(Theme.textDim)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.blueLight)
            }
        }
        .padding(10)
        .background(selected ? Theme.blue.opacity(0.18) : Theme.charcoalDark.opacity(0.6))
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.blue).frame(width: 4).opacity(selected ? 1 : 0)
        }
        .contentShape(Rectangle())
    }
}

private struct EmptyHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No encontré ninguna tele. Revisa:")
                .font(Theme.font(.demi, 15))
                .foregroundColor(.white)
            ForEach([
                "La tele está encendida y en la misma red que la Mac.",
                "Ajustes del sistema → Privacidad → Red local: permite esta app.",
                "En la tele: Red → Configuración de expertos → permitir dispositivos.",
            ], id: \.self) { tip in
                HStack(alignment: .top, spacing: 8) {
                    Rectangle().fill(Theme.blue).frame(width: 7, height: 7).padding(.top, 6)
                    Text(tip)
                        .font(Theme.font(.regular, 14))
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Ajustes y estado

private struct ControlPanel: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if c.isActive {
                StatusSection()
            } else {
                SettingsSection()
            }

            if let err = c.errorText {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(Theme.blueLight)
                    Text(err)
                        .font(Theme.font(.regular, 14))
                        .foregroundColor(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    if c.needsScreenPermission {
                        Button("ABRIR AJUSTES") { c.openScreenRecordingSettings() }
                            .buttonStyle(OutlineButtonStyle())
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.charcoalDeep)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.blueLight).frame(width: 3) }
            }

            Spacer(minLength: 0)

            Text(c.statusText.uppercased())
                .font(Theme.font(.demi, 13))
                .tracking(1.5)
                .foregroundColor(Theme.textDim)

            HStack(spacing: 14) {
                if c.isActive {
                    Button { c.stop() } label: {
                        Label("DETENER", systemImage: "stop.fill")
                    }
                    .buttonStyle(SlantButtonStyle(filled: false))
                    .disabled(c.phase != .streaming && c.phase != .starting)
                } else {
                    Button { c.start() } label: {
                        Label(c.serveOnly ? "INICIAR SERVIDOR" : "TRANSMITIR", systemImage: "play.fill")
                    }
                    .buttonStyle(SlantButtonStyle())
                    .disabled(!c.canStart)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
    }
}

private struct SettingsSection: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(light: "AJUSTES", bold: "DE TRANSMISIÓN")

            SettingRow(symbol: "film", title: "Cuadros por segundo") {
                HStack(spacing: 6) {
                    ForEach([24, 30, 60], id: \.self) { v in
                        Button { c.fps = v } label: {
                            Text("\(v)")
                                .font(Theme.font(.demi, 15))
                                .foregroundColor(.white)
                                .frame(width: 46, height: 28)
                                .background(c.fps == v ? Theme.blue : Theme.charcoalDeep)
                                .overlay(Rectangle().stroke(Theme.blue, lineWidth: c.fps == v ? 0 : 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            SettingRow(symbol: "speedometer", title: "Calidad de video") {
                HStack(spacing: 12) {
                    Slider(value: $c.bitrate, in: 2...16, step: 1)
                        .tint(Theme.blue)
                        .frame(width: 190)
                    Text("\(Int(c.bitrate)) Mbps")
                        .font(Theme.font(.demi, 15))
                        .foregroundColor(.white)
                        .frame(width: 70, alignment: .leading)
                }
            }

            SettingRow(symbol: "speaker.wave.2.fill", title: "Audio del sistema") {
                SquareCheck(title: c.audio ? "Enviar audio" : "Sin audio", isOn: $c.audio)
            }

            SettingRow(symbol: "network", title: "Puerto HTTP") {
                TextField("8090", text: $c.port)
                    .textFieldStyle(.plain)
                    .font(Theme.font(.demi, 15))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .frame(width: 90, height: 28)
                    .background(Theme.charcoalDeep)
                    .overlay(Rectangle().stroke(Theme.blue, lineWidth: 1))
            }

            Text("La tele agrega de 2 a 8 s de retraso por su buffer: ideal para presentaciones y video.")
                .font(Theme.font(.regular, 13))
                .foregroundColor(Theme.textFaint)
        }
    }
}

private struct SettingRow<Content: View>: View {
    let symbol: String
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 14) {
            SquareIcon(symbol: symbol)
            Text(title.uppercased())
                .font(Theme.font(.demi, 14))
                .tracking(1.2)
                .foregroundColor(.white)
                .frame(width: 180, alignment: .leading)
            content
            Spacer(minLength: 0)
        }
    }
}

private struct StatusSection: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(light: "TRANSMISIÓN", bold: "EN VIVO")

            InfoRow(symbol: "tv", title: "Destino",
                    value: c.targetName ?? "Solo servidor (VLC)",
                    detail: c.targetName == nil ? nil : (c.tvAccepted ? "La tele aceptó el stream" : "Esperando a la tele…"))

            InfoRow(symbol: "rectangle.on.rectangle", title: "Video",
                    value: c.resolution.map { "\($0)  ·  \(c.fps) fps" } ?? "—",
                    detail: "\(Int(c.bitrate)) Mbps objetivo\(c.audio ? "  ·  con audio" : "  ·  sin audio")")

            InfoRow(symbol: "antenna.radiowaves.left.and.right", title: "Tráfico",
                    value: String(format: "%.1f Mbps", c.mbps),
                    detail: c.clients == 0 ? "Sin clientes conectados"
                        : "\(c.clients) cliente\(c.clients == 1 ? "" : "s")  ·  \(c.receiving) recibiendo video")

            HStack(spacing: 14) {
                SquareIcon(symbol: "link")
                VStack(alignment: .leading, spacing: 1) {
                    Text("URL DEL STREAM")
                        .font(Theme.font(.demi, 12)).tracking(1.2).foregroundColor(Theme.textDim)
                    Text(c.streamURL ?? "—")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(Theme.blueLight)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
                Button("COPIAR") { c.copyURL() }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(c.streamURL == nil)
                if c.targetName != nil {
                    Button("REENVIAR") { Task { await c.sendToTV() } }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(c.phase != .streaming)
                        .help("Vuelve a mandar el stream a la tele si dejó de reproducir")
                }
            }
        }
    }
}

private struct InfoRow: View {
    let symbol: String
    let title: String
    let value: String
    var detail: String?

    var body: some View {
        HStack(spacing: 14) {
            SquareIcon(symbol: symbol)
            VStack(alignment: .leading, spacing: 0) {
                Text(title.uppercased())
                    .font(Theme.font(.demi, 12)).tracking(1.2).foregroundColor(Theme.textDim)
                Text(value)
                    .font(Theme.font(.demi, 18)).foregroundColor(.white)
                if let detail {
                    Text(detail).font(Theme.font(.regular, 13)).foregroundColor(Theme.textFaint)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Registro y pie

private struct LogPanel: View {
    @EnvironmentObject var c: MirrorController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Rectangle().fill(Theme.blue).frame(width: 8, height: 8)
                Text("REGISTRO").font(Theme.font(.bold, 13)).tracking(2).foregroundColor(Theme.textDim)
                Spacer()
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(c.log) { line in
                            Text(line.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(Theme.textDim)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }
                    }
                }
                .onChange(of: c.log.count) { _ in
                    if let last = c.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .background(Theme.charcoalDeep)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

private struct FooterBand: View {
    var body: some View {
        ZStack {
            Theme.charcoalDeep
            SlantPoly([(282, 0), (.infinity, 0), (.infinity, 1), (263, 1)]).fill(Theme.blueLight)
            SlantPoly([(301, 0), (.infinity, 0), (.infinity, 1), (282, 1)]).fill(Theme.blue)
            SlantPoly([(0, 0.55), (254, 0.55), (249, 1), (0, 1)]).fill(Theme.blue.opacity(0.6))
        }
    }
}
