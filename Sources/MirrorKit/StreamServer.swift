import Foundation
import Network

/// Servidor HTTP mínimo que transmite el MPEG-TS en vivo a todos los clientes conectados.
final class StreamServer {
    static let mime = "video/mpeg"
    static let dlnaFeatures = "DLNA.ORG_OP=00;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
    static var protocolInfo: String { "http-get:*:\(mime):\(dlnaFeatures)" }

    private final class Client {
        let conn: NWConnection
        var ready = false   // empieza a recibir en el siguiente keyframe
        var pending = 0     // bytes encolados sin enviar
        init(_ c: NWConnection) { conn = c }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "stream.server")
    private var clients: [ObjectIdentifier: Client] = [:]
    private let maxPending = 12_000_000
    private var sentBytes = 0

    /// Se llama (en una cola interna) si el servidor no puede escuchar, p. ej. puerto ocupado.
    var onFailure: ((Error) -> Void)?

    init(port: UInt16) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [weak self] c in self?.accept(c) }
    }

    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            if case let .failed(err) = state {
                logMsg("El servidor HTTP falló: \(err)")
                self?.onFailure?(err)
            }
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.cancel()
        queue.sync {
            for c in clients.values { c.conn.cancel() }
            clients.removeAll()
        }
    }

    /// Clientes conectados, cuántos ya reciben video y bytes enviados en total.
    func stats() -> (clients: Int, receiving: Int, bytes: Int) {
        queue.sync { (clients.count, clients.values.filter(\.ready).count, sentBytes) }
    }

    private func accept(_ c: NWConnection) {
        c.start(queue: queue)
        readRequest(c, buffer: Data())
    }

    private func readRequest(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let r = buf.range(of: Data("\r\n\r\n".utf8)) {
                self.handle(c, head: String(decoding: buf[..<r.lowerBound], as: UTF8.self))
            } else if err != nil || done || buf.count > 65536 {
                c.cancel()
            } else {
                self.readRequest(c, buffer: buf)
            }
        }
    }

    private func handle(_ c: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        let method = parts.first.map(String.init) ?? ""
        let path = parts.count > 1 ? String(parts[1]) : ""
        logMsg("HTTP \(method) \(path) desde \(c.endpoint)")

        guard path.hasPrefix("/stream.ts"), method == "GET" || method == "HEAD" else {
            let resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            c.send(content: Data(resp.utf8), completion: .contentProcessed { _ in c.cancel() })
            return
        }

        let header = [
            "HTTP/1.1 200 OK",
            "Content-Type: \(Self.mime)",
            "transferMode.dlna.org: Streaming",
            "contentFeatures.dlna.org: \(Self.dlnaFeatures)",
            "Cache-Control: no-cache",
            "Connection: close",
            "Server: macOS/1.0 UPnP/1.0 SamsungMirror/0.1",
            "", "",
        ].joined(separator: "\r\n")

        if method == "HEAD" {
            c.send(content: Data(header.utf8), completion: .contentProcessed { _ in c.cancel() })
            return
        }

        let client = Client(c)
        let id = ObjectIdentifier(client)
        clients[id] = client
        c.send(content: Data(header.utf8), completion: .contentProcessed { _ in })
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                if self?.clients.removeValue(forKey: id) != nil { logMsg("Cliente desconectado") }
            default: break
            }
        }
        watchForClose(c)
    }

    private func watchForClose(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, done, err in
            if done || err != nil { c.cancel() } else { self?.watchForClose(c) }
        }
    }

    /// Se puede llamar desde cualquier hilo.
    func broadcast(_ data: Data, keyframe: Bool) {
        queue.async {
            for client in self.clients.values {
                if !client.ready {
                    guard keyframe else { continue }
                    client.ready = true
                    logMsg("La tele está recibiendo video")
                }
                if client.pending > self.maxPending {
                    client.ready = false
                    logMsg("La tele no está leyendo a tiempo; salto al siguiente keyframe")
                    continue
                }
                let n = data.count
                client.pending += n
                client.conn.send(content: data, completion: .contentProcessed { [weak self] _ in
                    client.pending -= n
                    self?.sentBytes += n
                })
            }
        }
    }
}
