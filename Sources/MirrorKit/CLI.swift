import Foundation

struct Options {
    var tv: String?
    var port: UInt16 = 8090
    var fps = 30
    var bitrateMbps = 6.0
    var audio = true
    var list = false
    var serveOnly = false
}

func usage() -> Never {
    print("""
    SamsungMirror: duplica la pantalla de la Mac en una tele por DLNA.

    Uso: SamsungMirror            (abre la interfaz gráfica)
         SamsungMirror --cli [opciones]
      --list              Solo lista las teles encontradas
      --tv <n|texto>      Elige la tele por número de la lista, nombre o IP
      --serve-only        No busca tele; solo sirve el stream (para probar con VLC)
      --port <n>          Puerto HTTP (8090 por defecto)
      --fps <n>           Cuadros por segundo (30 por defecto)
      --bitrate <Mbps>    Bitrate de video (6 por defecto)
      --no-audio          No captura el audio del sistema
    """)
    exit(0)
}

func parseOptions() -> Options {
    var o = Options()
    var args = CommandLine.arguments.dropFirst().makeIterator()
    while let a = args.next() {
        switch a {
        case "--cli": break
        case "--list": o.list = true
        case "--serve-only": o.serveOnly = true
        case "--no-audio": o.audio = false
        case "--tv": o.tv = args.next()
        case "--port": o.port = UInt16(args.next() ?? "") ?? o.port
        case "--fps": o.fps = Int(args.next() ?? "") ?? o.fps
        case "--bitrate": o.bitrateMbps = Double(args.next() ?? "") ?? o.bitrateMbps
        case "-h", "--help": usage()
        default: print("Opción desconocida: \(a)"); usage()
        }
    }
    return o
}

func choose(_ list: [Renderer], _ hint: String?) -> Renderer {
    if let hint {
        if let i = Int(hint), list.indices.contains(i - 1) { return list[i - 1] }
        if let r = list.first(where: { $0.name.localizedCaseInsensitiveContains(hint) || $0.host == hint }) { return r }
        print("Ninguna tele coincide con \"\(hint)\"")
        exit(1)
    }
    if list.count == 1 { return list[0] }
    while true {
        print("¿Cuál tele? [1-\(list.count)]: ", terminator: "")
        fflush(stdout)
        if let line = readLine(), let i = Int(line), list.indices.contains(i - 1) { return list[i - 1] }
    }
}

func runCLI(_ opts: Options) async {

    var renderer: Renderer?
    if !opts.serveOnly {
        logMsg("Buscando teles en la red…")
        let found = await UPnP.discoverRenderers()
        if found.isEmpty {
            print("""
            No encontré ninguna tele DLNA. Revisa:
              • La tele está encendida y en la misma red Wi-Fi/LAN que la Mac.
              • Ajustes del sistema → Privacidad → Red local: permite tu Terminal.
              • En la tele: Menú → Red → Configuración de expertos → (Device/AllShare) permitido.
            """)
            exit(1)
        }
        for (i, r) in found.enumerated() { print("  [\(i + 1)] \(r.name)  (\(r.host))") }
        if opts.list { exit(0) }
        renderer = choose(found, opts.tv)
    }
    let target = renderer

    let server: StreamServer
    do {
        server = try StreamServer(port: opts.port)
    } catch {
        print("No pude abrir el puerto \(opts.port): \(error)")
        exit(1)
    }
    server.start()

    let muxer = TSMuxer()
    muxer.output = { data, key in server.broadcast(data, keyframe: key) }

    let pipeline = MirrorPipeline(muxer: muxer, fps: opts.fps, bitrate: Int(opts.bitrateMbps * 1_000_000))
    do {
        let (w, h) = try await pipeline.start(withAudio: opts.audio)
        logMsg("Capturando pantalla a \(w)x\(h), \(opts.fps) fps, \(opts.bitrateMbps) Mbps\(opts.audio ? " + audio" : "")")
    } catch {
        print("""
        No pude iniciar la captura: \(error)
        Da permiso en Ajustes del sistema → Privacidad y seguridad → Grabación de pantalla y audio
        a tu app de Terminal, ciérrala y vuelve a abrirla.
        """)
        exit(1)
    }

    let ip = localIP(toward: target?.host ?? "8.8.8.8") ?? "127.0.0.1"
    let streamURL = "http://\(ip):\(opts.port)/stream.ts"

    signal(SIGINT, SIG_IGN)
    let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    sigSource.setEventHandler {
        print("\nDeteniendo…")
        let sem = DispatchSemaphore(value: 0)
        Task {
            if let target { try? await UPnP.stop(target) }
            await pipeline.stop()
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 3)
        exit(0)
    }
    sigSource.resume()

    if let target {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        logMsg("Enviando a \(target.name): \(streamURL)")
        try? await UPnP.stop(target)
        do {
            try await UPnP.setURI(target, url: streamURL, protocolInfo: StreamServer.protocolInfo)
            try await UPnP.play(target)
            logMsg("▶︎ Listo. Si la tele pregunta si permites el dispositivo, acepta. Ctrl+C para terminar.")
        } catch {
            logMsg("La tele rechazó el stream: \(error)")
            logMsg("El stream sigue disponible en \(streamURL) (puedes probarlo con VLC).")
        }
    } else {
        logMsg("Stream disponible en \(streamURL), ábrelo con VLC. Ctrl+C para terminar.")
    }

    while true {
        try? await Task.sleep(nanoseconds: 3_600_000_000_000)
    }
}
