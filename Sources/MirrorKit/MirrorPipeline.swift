import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import VideoToolbox

enum PipelineError: Error, CustomStringConvertible {
    case noDisplay, encoder(OSStatus)
    var description: String {
        switch self {
        case .noDisplay: return "No encontré ninguna pantalla para capturar"
        case let .encoder(s): return "No pude crear el codificador H.264 (OSStatus \(s))"
        }
    }
}

/// Captura pantalla + audio del sistema, codifica H.264/AAC por hardware y lo pasa al muxer.
final class MirrorPipeline: NSObject, SCStreamOutput, SCStreamDelegate {
    private let muxer: TSMuxer
    private let fps: Int
    private let bitrate: Int

    private var stream: SCStream?
    private var session: VTCompressionSession?
    private let captureQueue = DispatchQueue(label: "capture")
    private var baseTime: CMTime?
    private var lastPixelBuffer: CVPixelBuffer?
    private var lastEncodeTime: CMTime = .invalid
    private var repeatTimer: DispatchSourceTimer?

    /// Si se asigna, se llama cuando la captura se detiene sola (p. ej. el usuario la corta
    /// desde el menú de macOS). Si no, el programa termina como en el modo consola.
    var onStop: ((Error) -> Void)?

    // Audio
    private var converter: AVAudioConverter?
    private var pcmFormat: AVAudioFormat?
    private var aacFormat: AVAudioFormat?
    private var sampleRate: Int64 = 48000
    private var channels = 2
    private var audioAnchor: Int64 = 0
    private var fedFrames: Int64 = 0
    private var outPackets: Int64 = 0

    init(muxer: TSMuxer, fps: Int, bitrate: Int) {
        self.muxer = muxer
        self.fps = fps
        self.bitrate = bitrate
    }

    /// Devuelve el tamaño del video que se envía.
    func start(withAudio: Bool) async throws -> (Int, Int) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { throw PipelineError.noDisplay }

        // Encajar en 1920x1080 (H.264 nivel 4.1, lo que soportan las teles viejas).
        let mode = CGDisplayCopyDisplayMode(display.displayID)
        let pw = Double(mode?.pixelWidth ?? display.width)
        let ph = Double(mode?.pixelHeight ?? display.height)
        let scale = min(1.0, min(1920.0 / pw, 1080.0 / ph))
        let w = Int(pw * scale) & ~1
        let h = Int(ph * scale) & ~1

        try makeEncoder(width: w, height: h)

        let config = SCStreamConfiguration()
        config.width = w
        config.height = h
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.queueDepth = 6
        config.showsCursor = true
        if withAudio {
            config.capturesAudio = true
            config.sampleRate = 48000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true
        }

        // La ventana de esta app no se manda a la tele (p. ej. si está en pantalla completa).
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
        if withAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: captureQueue)
        }
        try await stream.startCapture()
        self.stream = stream
        startRepeatTimer()
        return (w, h)
    }

    func stop() async {
        repeatTimer?.cancel()
        try? await stream?.stopCapture()
        stream = nil
        captureQueue.sync {
            if let session { VTCompressionSessionInvalidate(session) }
            session = nil
            lastPixelBuffer = nil
        }
    }

    // MARK: - Video

    private func makeEncoder(width: Int, height: Int) throws {
        var s: VTCompressionSession?
        let spec = [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary
        let st = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                            codecType: kCMVideoCodecType_H264, encoderSpecification: spec,
                                            imageBufferAttributes: nil, compressedDataAllocator: nil,
                                            outputCallback: nil, refcon: nil, compressionSessionOut: &s)
        guard st == noErr, let s else { throw PipelineError.encoder(st) }
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber)
        let limits = [Double(bitrate) * 1.5 / 8, 1.0] as CFArray
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_DataRateLimits, value: limits)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 1.0 as CFNumber)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: fps as CFNumber)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
        VTCompressionSessionPrepareToEncodeFrames(s)
        session = s
    }

    /// ScreenCaptureKit no manda cuadros si la pantalla no cambia; la tele necesita
    /// flujo continuo, así que repetimos el último cuadro.
    private func startRepeatTimer() {
        let t = DispatchSource.makeTimerSource(queue: captureQueue)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in
            guard let self, let pb = self.lastPixelBuffer, self.lastEncodeTime.isValid else { return }
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            if CMTimeGetSeconds(CMTimeSubtract(now, self.lastEncodeTime)) >= 0.1 {
                self.encode(pb, at: now)
            }
        }
        t.resume()
        repeatTimer = t
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        switch type {
        case .screen: handleVideo(sb)
        case .audio: handleAudio(sb)
        default: break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        logMsg("La captura se detuvo: \(error.localizedDescription)")
        repeatTimer?.cancel()
        if let onStop { onStop(error) } else { exit(1) }
    }

    private func handleVideo(_ sb: CMSampleBuffer) {
        guard let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = atts.first?[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete,
              let pb = sb.imageBuffer else { return }
        lastPixelBuffer = pb
        encode(pb, at: sb.presentationTimeStamp)
    }

    private func encode(_ pb: CVPixelBuffer, at time: CMTime) {
        guard let session else { return }
        var t = time
        if lastEncodeTime.isValid, CMTimeCompare(t, lastEncodeTime) <= 0 {
            t = CMTimeAdd(lastEncodeTime, CMTime(value: 1, timescale: 1000))
        }
        if baseTime == nil { baseTime = t }
        lastEncodeTime = t
        VTCompressionSessionEncodeFrame(session, imageBuffer: pb, presentationTimeStamp: t, duration: .invalid,
                                        frameProperties: nil, infoFlagsOut: nil) { [weak self] status, _, out in
            guard status == noErr, let out, let self else { return }
            self.handleEncoded(out)
        }
    }

    private func to90k(_ t: CMTime) -> Int64 {
        guard let base = baseTime else { return 90000 }
        return Int64(CMTimeGetSeconds(CMTimeSubtract(t, base)) * 90000) + 90000
    }

    private func handleEncoded(_ sb: CMSampleBuffer) {
        guard let fmt = sb.formatDescription, let block = sb.dataBuffer else { return }
        let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[CFString: Any]]
        let keyframe = !((atts?.first?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)

        var out = Data([0, 0, 0, 1, 0x09, 0xF0]) // Access Unit Delimiter
        var psCount = 0
        var nalLen: Int32 = 4
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(fmt, parameterSetIndex: 0, parameterSetPointerOut: nil,
                                                           parameterSetSizeOut: nil, parameterSetCountOut: &psCount,
                                                           nalUnitHeaderLengthOut: &nalLen)
        if keyframe {
            for i in 0..<psCount {
                var p: UnsafePointer<UInt8>?
                var size = 0
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(fmt, parameterSetIndex: i, parameterSetPointerOut: &p,
                                                                   parameterSetSizeOut: &size, parameterSetCountOut: nil,
                                                                   nalUnitHeaderLengthOut: nil)
                if let p {
                    out.append(contentsOf: [0, 0, 0, 1])
                    out.append(p, count: size)
                }
            }
        }

        let total = CMBlockBufferGetDataLength(block)
        var bytes = [UInt8](repeating: 0, count: total)
        guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: total, destination: &bytes) == noErr else { return }
        let n = Int(nalLen)
        var i = 0
        while i + n <= total {
            var len = 0
            for k in 0..<n { len = (len << 8) | Int(bytes[i + k]) }
            i += n
            guard len > 0, i + len <= total else { break }
            out.append(contentsOf: [0, 0, 0, 1])
            out.append(contentsOf: bytes[i..<(i + len)])
            i += len
        }
        muxer.writeVideo(annexB: out, pts: to90k(sb.presentationTimeStamp), keyframe: keyframe)
    }

    // MARK: - Audio

    private func handleAudio(_ sb: CMSampleBuffer) {
        guard let desc = sb.formatDescription,
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(desc) else { return }
        let t = sb.presentationTimeStamp
        if baseTime == nil { baseTime = t }

        if converter == nil {
            var asbd = asbdPtr.pointee
            guard let inFmt = AVAudioFormat(streamDescription: &asbd),
                  let outFmt = AVAudioFormat(settings: [
                      AVFormatIDKey: kAudioFormatMPEG4AAC,
                      AVSampleRateKey: asbd.mSampleRate,
                      AVNumberOfChannelsKey: Int(asbd.mChannelsPerFrame),
                  ]),
                  let conv = AVAudioConverter(from: inFmt, to: outFmt) else {
                logMsg("No pude crear el codificador AAC; sigo sin audio")
                return
            }
            conv.bitRate = 128_000
            converter = conv
            pcmFormat = inFmt
            aacFormat = outFmt
            sampleRate = Int64(asbd.mSampleRate)
            channels = Int(asbd.mChannelsPerFrame)
        }
        guard let conv = converter, let inFmt = pcmFormat, let outFmt = aacFormat else { return }

        let frames = AVAudioFrameCount(sb.numSamples)
        guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: inFmt, frameCapacity: frames) else { return }
        pcm.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(frames),
                                                           into: pcm.mutableAudioBufferList) == noErr else { return }

        // Anclar los timestamps de audio al reloj de captura (re-sincroniza si hubo huecos).
        let actual = to90k(t)
        let expected = audioAnchor + fedFrames * 90000 / sampleRate
        if fedFrames == 0 || abs(actual - expected) > 9000 {
            audioAnchor = actual - fedFrames * 90000 / sampleRate
        }
        fedFrames += Int64(frames)

        var supplied = false
        while true {
            let outBuf = AVAudioCompressedBuffer(format: outFmt, packetCapacity: 16,
                                                 maximumPacketSize: conv.maximumOutputPacketSize)
            var err: NSError?
            let status = conv.convert(to: outBuf, error: &err) { _, inStatus in
                if supplied { inStatus.pointee = .noDataNow; return nil }
                supplied = true
                inStatus.pointee = .haveData
                return pcm
            }
            if outBuf.packetCount > 0 { emitAAC(outBuf) }
            if status != .haveData || outBuf.packetCount < outBuf.packetCapacity { break }
        }
    }

    private func emitAAC(_ buf: AVAudioCompressedBuffer) {
        guard let descs = buf.packetDescriptions else { return }
        let pts = audioAnchor + outPackets * 1024 * 90000 / sampleRate
        var data = Data()
        for k in 0..<Int(buf.packetCount) {
            let d = descs[k]
            let size = Int(d.mDataByteSize)
            let p = buf.data.advanced(by: Int(d.mStartOffset)).assumingMemoryBound(to: UInt8.self)
            data.append(contentsOf: adtsHeader(payload: size))
            data.append(p, count: size)
        }
        outPackets += Int64(buf.packetCount)
        muxer.writeAudio(adts: data, pts: pts)
    }

    private func adtsHeader(payload: Int) -> [UInt8] {
        let rates: [Int64] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000]
        let freq = UInt8(rates.firstIndex(of: sampleRate) ?? 3)
        let ch = UInt8(channels)
        let len = payload + 7
        return [
            0xFF, 0xF1,
            (1 << 6) | (freq << 2) | (ch >> 2),
            ((ch & 3) << 6) | UInt8((len >> 11) & 0x03),
            UInt8((len >> 3) & 0xFF),
            UInt8((len & 7) << 5) | 0x1F,
            0xFC,
        ]
    }
}
