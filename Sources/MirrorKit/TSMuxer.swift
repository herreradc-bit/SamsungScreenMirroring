import Foundation

/// Muxer MPEG-TS mínimo: H.264 (Annex B) + AAC (ADTS), 188 bytes por paquete.
final class TSMuxer {
    static let pmtPID: UInt16 = 0x1000
    static let videoPID: UInt16 = 0x100
    static let audioPID: UInt16 = 0x101

    /// (datos, empiezaEnKeyframe)
    var output: (Data, Bool) -> Void = { _, _ in }

    private var cc: [UInt16: UInt8] = [:]
    private let lock = NSLock()

    func writeVideo(annexB: Data, pts: Int64, keyframe: Bool) {
        lock.lock(); defer { lock.unlock() }
        var out = Data()
        if keyframe {
            out.append(psiPacket(pid: 0, section: pat()))
            out.append(psiPacket(pid: Self.pmtPID, section: pmt()))
        }
        let pes = makePES(streamID: 0xE0, payload: annexB, pts: pts)
        out.append(packetize(pid: Self.videoPID, pes: pes, pcr: max(0, pts - 9000), randomAccess: keyframe))
        output(out, keyframe)
    }

    func writeAudio(adts: Data, pts: Int64) {
        lock.lock(); defer { lock.unlock() }
        let pes = makePES(streamID: 0xC0, payload: adts, pts: pts)
        output(packetize(pid: Self.audioPID, pes: pes, pcr: nil, randomAccess: false), false)
    }

    // MARK: - PES

    private func makePES(streamID: UInt8, payload: Data, pts: Int64) -> Data {
        let headerDataLen = 5
        let len = 3 + headerDataLen + payload.count
        let pesLen = (streamID == 0xE0 || len > 0xFFFF) ? 0 : len
        var d = Data([0, 0, 1, streamID, UInt8(pesLen >> 8), UInt8(pesLen & 0xFF), 0x80, 0x80, UInt8(headerDataLen)])
        d.append(contentsOf: encodeTimestamp(pts, prefix: 0x2))
        d.append(payload)
        return d
    }

    private func encodeTimestamp(_ v: Int64, prefix: UInt8) -> [UInt8] {
        let t = UInt64(bitPattern: v) & 0x1_FFFF_FFFF
        return [
            (prefix << 4) | UInt8((t >> 29) & 0x0E) | 1,
            UInt8((t >> 22) & 0xFF),
            UInt8((t >> 14) & 0xFE) | 1,
            UInt8((t >> 7) & 0xFF),
            UInt8((t << 1) & 0xFE) | 1,
        ]
    }

    // MARK: - Paquetes TS

    private func nextCC(_ pid: UInt16) -> UInt8 {
        let v = cc[pid, default: 0]
        cc[pid] = (v + 1) & 0x0F
        return v
    }

    private func packetize(pid: UInt16, pes: Data, pcr: Int64?, randomAccess: Bool) -> Data {
        let bytes = [UInt8](pes)
        var out = Data(capacity: (bytes.count / 184 + 1) * 188)
        var offset = 0
        var first = true
        while offset < bytes.count {
            let remaining = bytes.count - offset
            var hasAF = false
            var af: [UInt8] = []
            if first && (pcr != nil || randomAccess) {
                hasAF = true
                var flags: UInt8 = randomAccess ? 0x40 : 0
                if pcr != nil { flags |= 0x10 }
                af.append(flags)
                if let pcr {
                    let b = UInt64(pcr) & 0x1_FFFF_FFFF
                    af += [UInt8((b >> 25) & 0xFF), UInt8((b >> 17) & 0xFF), UInt8((b >> 9) & 0xFF),
                           UInt8((b >> 1) & 0xFF), UInt8((b & 1) << 7) | 0x7E, 0x00]
                }
            }
            var space = 184 - (hasAF ? 1 + af.count : 0)
            if remaining < space {
                let stuff = space - remaining
                if !hasAF {
                    hasAF = true
                    if stuff > 1 {
                        af.append(0x00)
                        af += [UInt8](repeating: 0xFF, count: stuff - 2)
                    }
                } else {
                    af += [UInt8](repeating: 0xFF, count: stuff)
                }
                space = remaining
            }

            var pkt: [UInt8] = [
                0x47,
                (first ? 0x40 : 0) | UInt8((pid >> 8) & 0x1F),
                UInt8(pid & 0xFF),
                (hasAF ? 0x30 : 0x10) | nextCC(pid),
            ]
            if hasAF {
                pkt.append(UInt8(af.count))
                pkt += af
            }
            pkt += bytes[offset..<(offset + space)]
            assert(pkt.count == 188)
            out.append(contentsOf: pkt)
            offset += space
            first = false
        }
        return out
    }

    private func psiPacket(pid: UInt16, section: [UInt8]) -> Data {
        var pkt: [UInt8] = [0x47, 0x40 | UInt8((pid >> 8) & 0x1F), UInt8(pid & 0xFF), 0x10 | nextCC(pid), 0x00]
        pkt += section
        pkt += [UInt8](repeating: 0xFF, count: 188 - pkt.count)
        return Data(pkt)
    }

    private func pat() -> [UInt8] {
        let p = Self.pmtPID
        var s: [UInt8] = [0x00, 0xB0, 0x0D, 0x00, 0x01, 0xC1, 0x00, 0x00,
                          0x00, 0x01, 0xE0 | UInt8(p >> 8), UInt8(p & 0xFF)]
        s += crcBytes(s)
        return s
    }

    private func pmt() -> [UInt8] {
        let v = Self.videoPID, a = Self.audioPID
        var s: [UInt8] = [0x02, 0xB0, 0x17, 0x00, 0x01, 0xC1, 0x00, 0x00,
                          0xE0 | UInt8(v >> 8), UInt8(v & 0xFF), 0xF0, 0x00,
                          0x1B, 0xE0 | UInt8(v >> 8), UInt8(v & 0xFF), 0xF0, 0x00,
                          0x0F, 0xE0 | UInt8(a >> 8), UInt8(a & 0xFF), 0xF0, 0x00]
        s += crcBytes(s)
        return s
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i) << 24
        for _ in 0..<8 { c = (c & 0x8000_0000) != 0 ? (c << 1) ^ 0x04C1_1DB7 : c << 1 }
        return c
    }

    private func crcBytes(_ d: [UInt8]) -> [UInt8] {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = (c << 8) ^ Self.crcTable[Int(((c >> 24) ^ UInt32(b)) & 0xFF)] }
        return [UInt8(c >> 24), UInt8((c >> 16) & 0xFF), UInt8((c >> 8) & 0xFF), UInt8(c & 0xFF)]
    }
}
