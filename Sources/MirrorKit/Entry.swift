import Foundation

/// Lo usa la interfaz gráfica para mostrar el registro.
nonisolated(unsafe) var logHandler: ((String) -> Void)?

func logMsg(_ s: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    let line = "[\(f.string(from: Date()))] \(s)"
    print(line)
    logHandler?(line)
}

public enum SamsungMirrorEntry {
    /// Sin argumentos (o abierta desde el Finder) → interfaz gráfica.
    /// Con --cli o cualquier opción de consola → modo consola.
    @MainActor
    public static func run() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        let cliFlags: Set<String> = ["--cli", "--list", "--serve-only", "--no-audio", "--tv", "--port",
                                     "--fps", "--bitrate", "-h", "--help"]
        if CommandLine.arguments.dropFirst().contains(where: { cliFlags.contains($0) }) {
            let opts = parseOptions()
            Task { await runCLI(opts) }
            dispatchMain()
        } else {
            MirrorApp.main()
            exit(0)
        }
    }
}
