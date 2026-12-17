import SwiftUI

// Vistas previas para el Canvas de Xcode (Editor → Canvas, ⌥⌘↩).
// Usan datos de ejemplo: no buscan teles ni capturan la pantalla.

extension MirrorController {
    static func preview(streaming: Bool = false, error: String? = nil, empty: Bool = false) -> MirrorController {
        let c = MirrorController()
        if !empty {
            c.renderers = [
                Renderer(name: "[TV] Samsung Sala", location: URL(string: "http://192.168.1.65:9197/dmr")!,
                         udn: "uuid:demo-1", avTransportType: "urn:schemas-upnp-org:service:AVTransport:1",
                         avTransportControl: URL(string: "http://192.168.1.65:9197/upnp/control/AVTransport1")!),
                Renderer(name: "[TV] Recámara", location: URL(string: "http://192.168.1.80:9197/dmr")!,
                         udn: "uuid:demo-2", avTransportType: "urn:schemas-upnp-org:service:AVTransport:1",
                         avTransportControl: URL(string: "http://192.168.1.80:9197/upnp/control/AVTransport1")!),
            ]
            c.selectedID = c.renderers.first?.id
        }
        c.log = [
            LogLine(text: "[23:45:14] Buscando teles en la red…"),
            LogLine(text: "[23:45:17] Encontrada: [TV] Samsung Sala (192.168.1.65)"),
        ]
        if streaming {
            c.phase = .streaming
            c.statusText = "Transmitiendo a [TV] Samsung Sala"
            c.targetName = "[TV] Samsung Sala"
            c.tvAccepted = true
            c.resolution = "1920 × 1080"
            c.streamURL = "http://192.168.1.20:8090/stream.ts"
            c.clients = 1
            c.receiving = 1
            c.mbps = 5.8
            c.startedAt = Date().addingTimeInterval(-754)
        }
        if let error {
            c.errorText = error
            c.statusText = "No se pudo transmitir"
            c.needsScreenPermission = true
        }
        return c
    }
}

#Preview("Inactivo") {
    ContentView()
        .environmentObject(MirrorController.preview())
        .preferredColorScheme(.dark)
}

#Preview("Transmitiendo") {
    ContentView()
        .environmentObject(MirrorController.preview(streaming: true))
        .preferredColorScheme(.dark)
}

#Preview("Error de permisos") {
    ContentView()
        .environmentObject(MirrorController.preview(
            error: "Falta el permiso de Grabación de pantalla y audio. Actívalo para Samsung Mirror en "
                + "Ajustes del sistema → Privacidad y seguridad, luego cierra y vuelve a abrir la app."))
        .preferredColorScheme(.dark)
}

#Preview("Sin teles") {
    ContentView()
        .environmentObject(MirrorController.preview(empty: true))
        .preferredColorScheme(.dark)
}
