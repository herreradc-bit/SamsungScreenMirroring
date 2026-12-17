import Foundation

struct Renderer {
    let name: String
    let location: URL
    let udn: String
    let avTransportType: String
    let avTransportControl: URL
    var host: String { location.host ?? "" }
}

extension Renderer: Identifiable {
    var id: String { udn.isEmpty ? avTransportControl.absoluteString : udn }
}

enum UPnPError: Error, CustomStringConvertible {
    case soap(action: String, status: Int, body: String)
    var description: String {
        switch self {
        case let .soap(action, status, body):
            return "\(action) falló (HTTP \(status)): \(body.prefix(400))"
        }
    }
}

private final class DeviceDescriptionParser: NSObject, XMLParserDelegate {
    var friendlyName = ""
    var udn = ""
    var urlBase: String?
    var services: [(type: String, control: String)] = []
    private var text = ""
    private var curType = ""
    private var curControl = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "service" { curType = ""; curControl = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "friendlyName": if friendlyName.isEmpty { friendlyName = t }
        case "UDN": if udn.isEmpty { udn = t }
        case "URLBase": urlBase = t
        case "serviceType": curType = t
        case "controlURL": curControl = t
        case "service": services.append((curType, curControl))
        default: break
        }
        text = ""
    }
}

enum UPnP {
    static func loadRenderer(location: URL) async -> Renderer? {
        guard let (data, _) = try? await URLSession.shared.data(from: location) else { return nil }
        let parser = XMLParser(data: data)
        let d = DeviceDescriptionParser()
        parser.delegate = d
        guard parser.parse(),
              let svc = d.services.first(where: { $0.type.hasPrefix("urn:schemas-upnp-org:service:AVTransport:") })
        else { return nil }
        let base = d.urlBase.flatMap(URL.init(string:)) ?? location
        guard let control = URL(string: svc.control, relativeTo: base)?.absoluteURL else { return nil }
        return Renderer(name: d.friendlyName.isEmpty ? (location.host ?? "?") : d.friendlyName,
                        location: location, udn: d.udn,
                        avTransportType: svc.type, avTransportControl: control)
    }

    static func discoverRenderers() async -> [Renderer] {
        let locations = await Task.detached { SSDP.discover() }.value
        var result: [Renderer] = []
        await withTaskGroup(of: Renderer?.self) { group in
            for l in locations { group.addTask { await loadRenderer(location: l) } }
            for await r in group {
                guard let r else { continue }
                let dup = result.contains {
                    (!r.udn.isEmpty && $0.udn == r.udn) || $0.avTransportControl == r.avTransportControl
                }
                if !dup { result.append(r) }
            }
        }
        return result
    }

    @discardableResult
    static func soap(_ r: Renderer, action: String, args: String) async throws -> String {
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:\(action) xmlns:u="\(r.avTransportType)">\(args)</u:\(action)></s:Body></s:Envelope>
        """
        var req = URLRequest(url: r.avTransportControl)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        req.setValue("\"\(r.avTransportType)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        req.httpBody = Data(body.utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let text = String(decoding: data, as: UTF8.self)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw UPnPError.soap(action: action, status: status, body: text) }
        return text
    }

    static func setURI(_ r: Renderer, url: String, protocolInfo: String, title: String = "Pantalla de la Mac") async throws {
        let didl = """
        <DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:dlna="urn:schemas-dlna-org:metadata-1-0/"><item id="0" parentID="-1" restricted="1"><dc:title>\(xmlEscape(title))</dc:title><upnp:class>object.item.videoItem</upnp:class><res protocolInfo="\(xmlEscape(protocolInfo))">\(xmlEscape(url))</res></item></DIDL-Lite>
        """
        try await soap(r, action: "SetAVTransportURI", args:
            "<InstanceID>0</InstanceID><CurrentURI>\(xmlEscape(url))</CurrentURI><CurrentURIMetaData>\(xmlEscape(didl))</CurrentURIMetaData>")
    }

    static func play(_ r: Renderer) async throws {
        try await soap(r, action: "Play", args: "<InstanceID>0</InstanceID><Speed>1</Speed>")
    }

    static func stop(_ r: Renderer) async throws {
        try await soap(r, action: "Stop", args: "<InstanceID>0</InstanceID>")
    }

    static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
