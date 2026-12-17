import AppKit
import Foundation

struct LogLine: Identifiable {
    let id = UUID()
    let text: String
}

/// Estado de la app y orquestación: buscar teles, arrancar y detener la transmisión.
@MainActor
final class MirrorController: ObservableObject {
    static let shared = MirrorController()

    enum Phase: Equatable { case idle, starting, streaming, stopping }

    // Teles
    @Published var renderers: [Renderer] = []
    @Published var selectedID: String?
    @Published var searching = false

    // Ajustes
    @Published var fps = 30
    @Published var bitrate = 6.0
    @Published var audio = true
    @Published var port = "8090"
    @Published var serveOnly = false

    // Estado
    @Published var phase: Phase = .idle
    @Published var statusText = "Listo para transmitir"
    @Published var errorText: String?
    @Published var needsScreenPermission = false
    @Published var streamURL: String?
    @Published var resolution: String?
    @Published var targetName: String?
    @Published var tvAccepted = false
    @Published var clients = 0
    @Published var receiving = 0
    @Published var mbps = 0.0
    @Published var startedAt: Date?
    @Published var log: [LogLine] = []

    private var server: StreamServer?
    private var pipeline: MirrorPipeline?
    private var target: Renderer?
    private var statsTask: Task<Void, Never>?

    var isActive: Bool { phase != .idle }
    var selected: Renderer? { renderers.first { $0.id == selectedID } }
    var canStart: Bool { phase == .idle && (serveOnly || selected != nil) }

    init() {
        logHandler = { line in
            Task { @MainActor in MirrorController.shared.append(line) }
        }
    }

    private func append(_ line: String) {
        log.append(LogLine(text: line))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    // MARK: - Búsqueda

    func discover() {
        guard !searching else { return }
        searching = true
        logMsg("Buscando teles en la red…")
        Task {
            let found = await UPnP.discoverRenderers()
            renderers = found
            if selected == nil { selectedID = found.first?.id }
            searching = false
            if found.isEmpty {
                logMsg("No encontré ninguna tele DLNA")
            } else {
                for r in found { logMsg("Encontrada: \(r.name) (\(r.host))") }
            }
        }
    }

    // MARK: - Transmisión

    func start() {
        guard canStart else { return }
        let target = serveOnly ? nil : selected
        errorText = nil
        needsScreenPermission = false
        phase = .starting
        statusText = "Iniciando captura…"
        Task { await run(target: target) }
    }

    private func run(target: Renderer?) async {
        let portNum = UInt16(port) ?? 8090
        let server: StreamServer
        do {
            server = try StreamServer(port: portNum)
        } catch {
            fail("No pude abrir el puerto \(portNum): \(error)")
            return
        }
        server.onFailure = { err in
            Task { @MainActor in MirrorController.shared.captureEnded("El servidor HTTP falló: \(err)") }
        }
        server.start()

        let muxer = TSMuxer()
        muxer.output = { data, key in server.broadcast(data, keyframe: key) }
        let pipeline = MirrorPipeline(muxer: muxer, fps: fps, bitrate: Int(bitrate * 1_000_000))
        pipeline.onStop = { err in
            Task { @MainActor in
                MirrorController.shared.captureEnded("La captura se detuvo: \(err.localizedDescription)")
            }
        }

        self.server = server
        self.pipeline = pipeline
        self.target = target

        do {
            let (w, h) = try await pipeline.start(withAudio: audio)
            resolution = "\(w) × \(h)"
            logMsg("Capturando pantalla a \(w)x\(h), \(fps) fps, \(bitrate) Mbps\(audio ? " + audio" : "")")
        } catch {
            server.stop()
            self.server = nil
            self.pipeline = nil
            let ns = error as NSError
            if ns.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" && ns.code == -3801 {
                logMsg("No pude iniciar la captura: \(error)")
                fail("Falta el permiso de Grabación de pantalla y audio. Actívalo para Samsung Mirror en "
                    + "Ajustes del sistema → Privacidad y seguridad, luego cierra y vuelve a abrir la app.")
                needsScreenPermission = true
            } else {
                fail("No pude iniciar la captura: \(error.localizedDescription)")
            }
            return
        }

        let ip = localIP(toward: target?.host ?? "8.8.8.8") ?? "127.0.0.1"
        let url = "http://\(ip):\(portNum)/stream.ts"
        streamURL = url
        targetName = target?.name
        startedAt = Date()
        phase = .streaming
        startStats()

        if target != nil {
            statusText = "Enviando a la tele…"
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await sendToTV()
        } else {
            statusText = "Stream disponible: ábrelo con VLC"
            logMsg("Stream disponible en \(url), ábrelo con VLC.")
        }
    }

    /// Le (re)envía el stream a la tele elegida.
    func sendToTV() async {
        guard let target, let url = streamURL, phase == .streaming else { return }
        logMsg("Enviando a \(target.name): \(url)")
        try? await UPnP.stop(target)
        do {
            try await UPnP.setURI(target, url: url, protocolInfo: StreamServer.protocolInfo)
            try await UPnP.play(target)
            tvAccepted = true
            errorText = nil
            statusText = "Transmitiendo a \(target.name)"
            logMsg("▶︎ Listo. Si la tele pregunta si permites el dispositivo, acepta.")
        } catch {
            tvAccepted = false
            errorText = "La tele rechazó el stream: \(error)"
            statusText = "La tele no aceptó el stream"
            logMsg("La tele rechazó el stream: \(error)")
            logMsg("El stream sigue disponible en \(url) (puedes probarlo con VLC).")
        }
    }

    func stop() {
        guard phase == .streaming || phase == .starting else { return }
        Task { await stopAsync() }
    }

    func stopAsync() async {
        guard phase != .idle, phase != .stopping else { return }
        phase = .stopping
        statusText = "Deteniendo…"
        logMsg("Deteniendo…")
        if let target { try? await UPnP.stop(target) }
        await teardown()
        statusText = "Transmisión detenida"
    }

    private func teardown() async {
        statsTask?.cancel()
        statsTask = nil
        await pipeline?.stop()
        server?.stop()
        pipeline = nil
        server = nil
        target = nil
        streamURL = nil
        resolution = nil
        targetName = nil
        tvAccepted = false
        startedAt = nil
        clients = 0
        receiving = 0
        mbps = 0
        phase = .idle
    }

    private func captureEnded(_ message: String) {
        guard phase == .streaming || phase == .starting else { return }
        Task {
            if let target { try? await UPnP.stop(target) }
            await teardown()
            fail(message)
        }
    }

    private func fail(_ message: String) {
        logMsg(message)
        errorText = message
        statusText = "No se pudo transmitir"
        phase = .idle
    }

    private func startStats() {
        statsTask?.cancel()
        statsTask = Task { [weak self] in
            var lastBytes = 0
            var lastTime = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, let server = self.server else { return }
                let s = server.stats()
                let now = Date()
                let dt = now.timeIntervalSince(lastTime)
                if dt > 0 { self.mbps = Double(s.bytes - lastBytes) * 8 / dt / 1_000_000 }
                lastBytes = s.bytes
                lastTime = now
                self.clients = s.clients
                self.receiving = s.receiving
            }
        }
    }

    func openScreenRecordingSettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    func copyURL() {
        guard let streamURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(streamURL, forType: .string)
        logMsg("URL copiada al portapapeles")
    }
}
