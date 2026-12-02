import CoreMedia
import VideoToolbox
import WebRTC

/// Hardware H.264 encoder with a fixed QP ceiling (30) and explicit BT.709
/// colorimetry. Stock WebRTC's VideoToolbox wrapper lets QP climb to 51 during
/// screen changes and forces a full IDR keyframe every 240 s; capping QP at 30
/// keeps 4K desktop text sharp (>40 dB) while cutting scroll delta bitrate by ~30%.
final class LowLatencyH264Encoder: NSObject, RTCVideoEncoder {
    static let maxQP = 30

    private let codec: RTCVideoCodecInfo
    private let hardwarePreferred: Bool
    private var session: VTCompressionSession?
    private var fallback: RTCVideoEncoder?
    private var callback: RTCVideoEncoderCallback?
    private var width: Int32 = 0, height: Int32 = 0, screenshare = false
    private var bitrate: UInt32 = 0, framerate: UInt32 = 60

    /// `lowLatency: false` exercises WebRTC's stock encoder fallback (for hardware
    /// without a native VideoToolbox H.264 session).
    init(codec: RTCVideoCodecInfo, lowLatency: Bool = true) {
        self.codec = codec
        self.hardwarePreferred = lowLatency
    }

    var resolutionAlignment: Int { 1 }
    var applyAlignmentToAllSimulcastLayers: Bool { false }
    var supportsNativeHandle: Bool { true }
    var isLowLatency: Bool { session != nil }
    func implementationName() -> String { "VideoToolbox" }
    func scalingSettings() -> RTCVideoEncoderQpThresholds? { nil }
    func setCallback(_ callback: RTCVideoEncoderCallback?) {
        self.callback = callback
        fallback?.setCallback(callback)
    }

    func startEncode(with settings: RTCVideoEncoderSettings, numberOfCores: Int32) -> Int {
        invalidate()
        width = Int32(settings.width)
        height = Int32(settings.height)
        screenshare = settings.mode == .screensharing
        bitrate = settings.startBitrate
        framerate = max(1, settings.maxFramerate)
        if hardwarePreferred, createSession() {
            PerformanceLog.record("encoder", ["implementation": "VideoToolbox", "lowLatency": true])
            return 0
        }
        let encoder = RTCVideoEncoderH264(codecInfo: codec)
        fallback = encoder
        encoder.setCallback(callback)
        PerformanceLog.record("encoder", ["implementation": "WebRTC", "lowLatency": false])
        return encoder.startEncode(with: settings, numberOfCores: numberOfCores)
    }

    private func createSession() -> Bool {
        // Real-time hardware H.264 without EnableLowLatencyRateControl: Apple's
        // low-latency VBV drops 4K60 delta frames below ~16 Mbps, whereas real-time
        // rate control with MaxAllowedFrameQP keeps 0% drops and sharp text at 1–32 Mbps.
        let specification = [
            kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true
        ] as CFDictionary
        var created: VTCompressionSession?
        guard VTCompressionSessionCreate(allocator: nil, width: width, height: height, codecType: kCMVideoCodecType_H264,
                                         encoderSpecification: specification, imageBufferAttributes: nil, compressedDataAllocator: nil,
                                         outputCallback: nil, refcon: nil, compressionSessionOut: &created) == noErr,
              let session = created else { return false }
        let profile = RTCH264ProfileLevelId(hexString: codec.parameters["profile-level-id"] ?? "").profile
        // Level 5.2 carries a 4K desktop at 60 fps. No keyframe timer: only explicit PLI/FIR requests trigger IDR.
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_ProfileLevel: profile == .constrainedBaseline || profile == .baseline ? kVTProfileLevel_H264_Baseline_5_2
                : profile == .main ? kVTProfileLevel_H264_Main_5_2 : kVTProfileLevel_H264_High_5_2,
            kVTCompressionPropertyKey_MaxAllowedFrameQP: Self.maxQP,
            kVTCompressionPropertyKey_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kVTCompressionPropertyKey_TransferFunction: kCVImageBufferTransferFunction_ITU_R_709_2,
            kVTCompressionPropertyKey_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2
        ]
        guard VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary) == noErr,
              applyRates(session) == noErr,
              VTCompressionSessionPrepareToEncodeFrames(session) == noErr else {
            VTCompressionSessionInvalidate(session)
            return false
        }
        self.session = session
        return true
    }

    private func applyRates(_ session: VTCompressionSession) -> OSStatus {
        let bps = max(1, bitrate) * 1000
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_AverageBitRate: bps,
            kVTCompressionPropertyKey_ExpectedFrameRate: framerate,
            kVTCompressionPropertyKey_DataRateLimits: [Int(Double(bps) * 1.5 / 8), 1]
        ]
        return VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary)
    }

    func encode(_ frame: RTCVideoFrame, codecSpecificInfo: RTCCodecSpecificInfo?, frameTypes: [NSNumber]) -> Int {
        if let fallback { return fallback.encode(frame, codecSpecificInfo: codecSpecificInfo, frameTypes: frameTypes) }
        guard let session, let callback else { return -7 }
        guard let pixels = Self.pixelBuffer(frame.buffer) else { return -1 }
        let key = frameTypes.contains { $0.uintValue == RTCFrameType.videoFrameKey.rawValue }
        let width = width, height = height, screenshare = screenshare, rotation = frame.rotation
        let timestamp = UInt32(bitPattern: frame.timeStamp), captureMs = frame.timeStampNs / 1_000_000
        let status = VTCompressionSessionEncodeFrame(session, imageBuffer: pixels, presentationTimeStamp: CMTime(value: captureMs, timescale: 1000),
                                                     duration: .invalid, frameProperties: key ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil,
                                                     infoFlagsOut: nil) { status, flags, sample in
            guard status == noErr, !flags.contains(.frameDropped), let sample, let output = H264.annexB(sample) else { return }
            let image = RTCEncodedImage()
            image.buffer = output.data
            image.encodedWidth = width; image.encodedHeight = height
            image.frameType = output.key ? .videoFrameKey : .videoFrameDelta
            image.captureTimeMs = captureMs; image.timeStamp = timestamp; image.rotation = rotation
            image.contentType = screenshare ? .screenshare : .unspecified
            image.flags = 0xFF // VideoSendTiming::kInvalid
            image.qp = NSNumber(value: output.qp ?? -1)
            let info = RTCCodecSpecificInfoH264(); info.packetizationMode = .nonInterleaved
            _ = callback(image, info)
        }
        guard status != kVTInvalidSessionErr, status != kVTVideoEncoderMalfunctionErr else {
            VTCompressionSessionInvalidate(session); self.session = nil
            return createSession() ? 1 : -1
        }
        return status == noErr ? 0 : -1
    }

    func setBitrate(_ bitrateKbit: UInt32, framerate: UInt32) -> Int32 {
        if let fallback { return fallback.setBitrate(bitrateKbit, framerate: framerate) }
        bitrate = bitrateKbit; self.framerate = max(1, framerate)
        guard let session else { return -7 }
        return applyRates(session) == noErr ? 0 : -1
    }

    func release() -> Int { invalidate(); callback = nil; return 0 }

    private func invalidate() {
        if let session { VTCompressionSessionInvalidate(session) }
        session = nil
        _ = fallback?.release(); fallback = nil
    }

    deinit { invalidate() }

    /// Frames that WebRTC cropped, or that are not native, are copied into video-range
    /// NV12 matching ScreenCaptureKit. Native desktop surfaces pass straight through.
    private static func pixelBuffer(_ buffer: RTCVideoFrameBuffer) -> CVPixelBuffer? {
        if let native = buffer as? RTCCVPixelBuffer, !native.requiresCropping() { return native.pixelBuffer }
        let planar = buffer.toI420()
        var created: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, Int(planar.width), Int(planar.height), kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &created) == kCVReturnSuccess,
              let pixels = created else { return nil }
        CVPixelBufferLockBaseAddress(pixels, []); defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let y = CVPixelBufferGetBaseAddressOfPlane(pixels, 0)!.assumingMemoryBound(to: UInt8.self)
        let uv = CVPixelBufferGetBaseAddressOfPlane(pixels, 1)!.assumingMemoryBound(to: UInt8.self)
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0), uvStride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 1)
        for row in 0..<Int(planar.height) { memcpy(y + row * yStride, planar.dataY + row * Int(planar.strideY), Int(planar.width)) }
        for row in 0..<Int(planar.chromaHeight) {
            let u = planar.dataU + row * Int(planar.strideU), v = planar.dataV + row * Int(planar.strideV), out = uv + row * uvStride
            for column in 0..<Int(planar.chromaWidth) { out[2 * column] = u[column]; out[2 * column + 1] = v[column] }
        }
        return pixels
    }
}

/// The parts of WebRTC's H264 helpers that its ObjC API does not expose.
enum H264 {
    /// Annex B with parameter sets before keyframes, as WebRTC's H264CMSampleBufferToAnnexBBuffer
    /// writes it, and the last slice's QP, as its H264BitstreamParser reads it.
    static func annexB(_ sample: CMSampleBuffer) -> (data: Data, key: Bool, qp: Int?)? {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let key = attachments?.first.map { $0[kCMSampleAttachmentKey_NotSync] == nil } ?? false
        guard let format = CMSampleBufferGetFormatDescription(sample), let block = CMSampleBufferGetDataBuffer(sample) else { return nil }
        var count = 0, header: Int32 = 0
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                                                                 parameterSetCountOut: &count, nalUnitHeaderLengthOut: &header) == noErr, header == 4 else { return nil }
        var parameterSets: [Data] = []
        for index in 0..<count {
            var bytes: UnsafePointer<UInt8>?, length = 0
            guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &bytes,
                                                                     parameterSetSizeOut: &length, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr,
                  let bytes else { return nil }
            parameterSets.append(Data(bytes: bytes, count: length))
        }
        let length = CMBlockBufferGetDataLength(block)
        var avcc = Data(count: length)
        guard length > 0, avcc.withUnsafeMutableBytes({ CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }) == noErr
        else { return nil }
        let start = Data([0, 0, 0, 1])
        var data = Data(capacity: length + 64), offset = 0, slice: Data?
        if key { for set in parameterSets { data += start; data += set } }
        while offset + 4 <= length {
            let size = avcc[offset..<(offset + 4)].reduce(0) { $0 << 8 | Int($1) }
            offset += 4
            guard size > 0, size <= length - offset else { return nil }
            let unit = avcc[offset..<(offset + size)]
            if [1, 5].contains(unit.first! & 0x1F) { slice = unit }
            data += start; data += unit; offset += size
        }
        guard offset == length else { return nil }
        return (data, key, slice.flatMap { sliceQP(parameterSets: parameterSets, slice: $0) })
    }

    /// QP of one slice from its header, given the stream's SPS and PPS NAL units.
    static func sliceQP(parameterSets: [Data], slice: Data) -> Int? {
        guard let spsUnit = parameterSets.first(where: { $0.first.map { $0 & 0x1F == 7 } ?? false }),
              let ppsUnit = parameterSets.first(where: { $0.first.map { $0 & 0x1F == 8 } ?? false }) else { return nil }
        var sps = Bits(spsUnit), pps = Bits(ppsUnit), s = Bits(slice)
        // Sequence parameter set (7.3.2.1.1), after its NAL header
        sps.skip(8); let profile = sps.u(8); sps.skip(16); _ = sps.ue()
        var chroma = 1, separatePlanes = false
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].contains(profile) {
            chroma = sps.ue(); if chroma == 3 { separatePlanes = sps.u(1) == 1 }
            _ = sps.ue(); _ = sps.ue(); sps.skip(1)
            if sps.u(1) == 1 {
                for list in 0..<(chroma == 3 ? 12 : 8) where sps.u(1) == 1 {
                    var last = 8, next = 8
                    for _ in 0..<(list < 6 ? 16 : 64) where next != 0 { next = (last + sps.se() + 256) % 256; last = next == 0 ? last : next }
                }
            }
        }
        let frameBits = sps.ue() + 4, pocType = sps.ue()
        var pocBits = 0, pocZero = false
        if pocType == 0 { pocBits = sps.ue() + 4 }
        if pocType == 1 { pocZero = sps.u(1) == 1; _ = sps.se(); _ = sps.se(); for _ in 0..<sps.ue() { _ = sps.se() } }
        _ = sps.ue(); sps.skip(1); _ = sps.ue(); _ = sps.ue()
        let frameMbsOnly = sps.u(1) == 1
        // Picture parameter set (7.3.2.2)
        pps.skip(8); _ = pps.ue(); _ = pps.ue()
        let cabac = pps.u(1) == 1, bottomPOC = pps.u(1) == 1
        guard pps.ue() == 0 else { return nil }
        var l0 = pps.ue() + 1, l1 = pps.ue() + 1
        let weighted = pps.u(1) == 1, bipred = pps.u(2), initQP = 26 + pps.se()
        _ = pps.se(); _ = pps.se(); pps.skip(2)
        let redundant = pps.u(1) == 1
        // Slice header (7.3.3)
        let nal = s.u(8), idr = nal & 0x1F == 5
        _ = s.ue(); let type = s.ue() % 5; _ = s.ue()
        let p = type == 0 || type == 3, b = type == 1
        if separatePlanes { s.skip(2) }
        s.skip(frameBits)
        var field = false
        if !frameMbsOnly { field = s.u(1) == 1; if field { s.skip(1) } }
        if idr { _ = s.ue() }
        if pocType == 0 { s.skip(pocBits); if bottomPOC && !field { _ = s.se() } }
        if pocType == 1 && !pocZero { _ = s.se(); if bottomPOC && !field { _ = s.se() } }
        if redundant { _ = s.ue() }
        if b { s.skip(1) }
        if p || b, s.u(1) == 1 { l0 = s.ue() + 1; if b { l1 = s.ue() + 1 } }
        for _ in 0..<(b ? 2 : p ? 1 : 0) where s.u(1) == 1 {
            while true { let operation = s.ue(); if operation == 3 || s.failed { break }; _ = s.ue() }
        }
        if (weighted && p) || (bipred == 1 && b) {
            _ = s.ue(); let hasChroma = chroma != 0 && !separatePlanes; if hasChroma { _ = s.ue() }
            for count in [l0, b ? l1 : 0] {
                for _ in 0..<count {
                    if s.u(1) == 1 { _ = s.se(); _ = s.se() }
                    if hasChroma, s.u(1) == 1 { for _ in 0..<4 { _ = s.se() } }
                }
            }
        }
        if nal >> 5 & 3 != 0 {
            if idr { s.skip(2) } else if s.u(1) == 1 {
                while true {
                    let operation = s.ue(); if operation == 0 || s.failed { break }
                    if [1, 3].contains(operation) { _ = s.ue() }
                    if operation == 2 { _ = s.ue() }
                    if [3, 6].contains(operation) { _ = s.ue() }
                    if operation == 4 { _ = s.ue() }
                }
            }
        }
        if cabac && type != 2 && type != 4 { _ = s.ue() }
        let qp = initQP + s.se()
        return sps.failed || pps.failed || s.failed || !(0...51).contains(qp) ? nil : qp
    }

    /// Exp-Golomb reader over a NAL unit, skipping emulation-prevention bytes.
    private struct Bits {
        private let bytes: [UInt8]
        private var bit = 0
        private(set) var failed = false
        init(_ unit: Data) {
            var bytes: [UInt8] = [], zeros = 0
            for byte in unit.prefix(256) {
                if zeros >= 2 && byte == 3 { zeros = 0; continue }
                zeros = byte == 0 ? zeros + 1 : 0; bytes.append(byte)
            }
            self.bytes = bytes
        }
        mutating func u(_ count: Int) -> Int {
            var value = 0
            for _ in 0..<count {
                guard bit < bytes.count * 8 else { failed = true; return 0 }
                value = value << 1 | Int(bytes[bit / 8] >> (7 - bit % 8) & 1); bit += 1
            }
            return value
        }
        mutating func skip(_ count: Int) { _ = u(count) }
        mutating func ue() -> Int {
            var zeros = 0
            while u(1) == 0 && !failed && zeros < 32 { zeros += 1 }
            return failed ? 0 : (1 << zeros) - 1 + u(zeros)
        }
        mutating func se() -> Int { let value = ue(); return value % 2 == 1 ? (value + 1) / 2 : -(value / 2) }
    }
}
