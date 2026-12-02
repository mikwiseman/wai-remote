import CoreVideo
import WebRTC
import XCTest
@testable import WAIRemote

/// Generated pixels only, through the real hardware encoder and WebRTC's decoder.
final class LowLatencyH264EncoderTests: XCTestCase {
    private func settings(_ kbps: UInt32, width: Int = SyntheticDesktop.width, height: Int = SyntheticDesktop.height) -> RTCVideoEncoderSettings {
        let settings = RTCVideoEncoderSettings()
        settings.name = "H264"; settings.width = UInt16(width); settings.height = UInt16(height)
        settings.startBitrate = kbps; settings.maxBitrate = 32000; settings.maxFramerate = 60; settings.mode = .screensharing
        return settings
    }
    private func codec(_ profile: String = "640c34") -> RTCVideoCodecInfo {
        RTCVideoCodecInfo(name: "H264", parameters: ["profile-level-id": profile, "level-asymmetry-allowed": "1", "packetization-mode": "1"])
    }
    private func frame(_ buffer: CVPixelBuffer, seconds: Double) -> RTCVideoFrame {
        let frame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0, timeStampNs: Int64(seconds * 1e9))
        frame.timeStamp = Int32(bitPattern: UInt32(truncatingIfNeeded: Int(seconds * 90000)))
        return frame
    }
    /// Collects outputs until `count` arrive or the timeout passes; dropped frames have none.
    private func encode(_ encoder: RTCVideoEncoder, _ frames: [(RTCVideoFrame, key: Bool)], spacing: Double = 1.0 / 30,
                        expecting count: Int) -> [(image: RTCEncodedImage, info: RTCCodecSpecificInfo)] {
        let lock = NSLock(), done = expectation(description: "\(count) encoded frames")
        var outputs: [(image: RTCEncodedImage, info: RTCCodecSpecificInfo)] = []
        encoder.setCallback { image, info in
            lock.lock(); outputs.append((image, info)); if outputs.count == count { done.fulfill() }; lock.unlock(); return true
        }
        for (frame, key) in frames {
            XCTAssertEqual(encoder.encode(frame, codecSpecificInfo: nil, frameTypes: [NSNumber(value: key ? 3 : 4)]), 0)
            Thread.sleep(forTimeInterval: spacing)
        }
        _ = XCTWaiter.wait(for: [done], timeout: 5)
        lock.lock(); defer { lock.unlock() }; return outputs
    }
    private func units(_ annexB: Data) -> [Data] {
        let bytes = [UInt8](annexB)
        var starts: [Int] = [], index = 0
        while index + 4 <= bytes.count {
            if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 0, bytes[index + 3] == 1 { starts.append(index + 4); index += 4 } else { index += 1 }
        }
        return starts.enumerated().map { number, start in Data(bytes[start..<(number + 1 < starts.count ? starts[number + 1] - 4 : bytes.count)]) }
    }

    func testScreenFactoryUsesLowLatencyHardwareH264() throws {
        let factory = ScreenVideoEncoderFactory()
        let encoder = try XCTUnwrap(factory.createEncoder(try XCTUnwrap(factory.supportedCodecs().first { $0.name == "H264" })) as? LowLatencyH264Encoder)
        defer { _ = encoder.release() }
        XCTAssertEqual(encoder.startEncode(with: settings(4000), numberOfCores: 8), 0)
        XCTAssertTrue(encoder.isLowLatency)
    }

    func testKeyframesComeOnlyOnRequestNeverOnATimer() throws {
        let desktop = SyntheticDesktop(), pool = SyntheticDesktop.pool()
        let times = [0.0, 1, 250, 500, 501]
        for stock in [true, false] {
            let encoder: RTCVideoEncoder = stock ? RTCVideoEncoderH264(codecInfo: codec()) : LowLatencyH264Encoder(codec: codec())
            defer { _ = encoder.release() }
            XCTAssertEqual(encoder.startEncode(with: settings(4000), numberOfCores: 8), 0)
            let frames = try times.enumerated().map { number, time in
                (frame(try XCTUnwrap(desktop.frame(SyntheticDesktop.State(), index: number, pool: pool)), seconds: time), key: number == 0 || number == 4)
            }
            let types = encode(encoder, frames, expecting: times.count).map { $0.image.frameType }
            // Control: WebRTC's encoder forces an IDR once 240 s of presentation time have passed.
            XCTAssertEqual(types, stock ? [.videoFrameKey, .videoFrameDelta, .videoFrameKey, .videoFrameKey, .videoFrameKey]
                                        : [.videoFrameKey, .videoFrameDelta, .videoFrameDelta, .videoFrameDelta, .videoFrameKey], stock ? "stock" : "low latency")
        }
    }

    func testOutputIsAnnexBExactlyAsWebRTCsEncoderWritesIt() throws {
        for (profile, profileIDC) in [("640c34", 100), ("42e01f", 66)] {
            let encoder = LowLatencyH264Encoder(codec: codec(profile))
            defer { _ = encoder.release() }
            XCTAssertEqual(encoder.startEncode(with: settings(8000), numberOfCores: 8), 0)
            let desktop = SyntheticDesktop(), pool = SyntheticDesktop.pool()
            let frames = try (0..<3).map { number in
                (frame(try XCTUnwrap(desktop.frame(SyntheticDesktop.State(window: 0, offsets: [number * 40, 0], typed: number), index: number, pool: pool)),
                       seconds: 10 + Double(number) / 30), key: number == 0)
            }
            let outputs = encode(encoder, frames, expecting: 3)
            XCTAssertEqual(outputs.count, 3, profile)
            for (number, output) in outputs.enumerated() {
                let image = output.image, nals = units(image.buffer).map { Int($0[0] & 0x1F) }
                // Parameter sets lead every keyframe and only keyframes, each unit behind a 4-byte start code.
                let vclAndSets = nals.filter { $0 != 6 } // Ignore optional SEI NAL units emitted by VideoToolbox.
                XCTAssertEqual(Array(vclAndSets.prefix(number == 0 ? 3 : 1)), number == 0 ? [7, 8, 5] : [1], profile)
                XCTAssertEqual(image.frameType, number == 0 ? .videoFrameKey : .videoFrameDelta)
                XCTAssertEqual(image.timeStamp, UInt32(bitPattern: frames[number].0.timeStamp))
                XCTAssertEqual(image.captureTimeMs, frames[number].0.timeStampNs / 1_000_000)
                XCTAssertEqual(image.encodedWidth, Int32(SyntheticDesktop.width)); XCTAssertEqual(image.encodedHeight, Int32(SyntheticDesktop.height))
                XCTAssertEqual(image.contentType, .screenshare); XCTAssertEqual(image.flags, 0xFF); XCTAssertEqual(image.rotation, ._0)
                XCTAssertTrue((1...LowLatencyH264Encoder.maxQP).contains(image.qp.intValue), "QP \(image.qp)")
                let info = try XCTUnwrap(output.info as? RTCCodecSpecificInfoH264)
                XCTAssertEqual(info.packetizationMode, .nonInterleaved)
                if number == 0 {
                    let sps = units(image.buffer)[0]
                    XCTAssertEqual(Int(sps[1]), profileIDC, profile); XCTAssertEqual(sps[3], 52, "Level 5.2 for a 4K desktop at 60 fps")
                }
            }
        }
    }

    func testSliceQPMatchesWebRTCsOwnParser() throws {
        let desktop = SyntheticDesktop(), pool = SyntheticDesktop.pool()
        for kbps: UInt32 in [150, 3000, 20000] {
            let encoder = RTCVideoEncoderH264(codecInfo: codec())
            defer { _ = encoder.release() }
            XCTAssertEqual(encoder.startEncode(with: settings(kbps), numberOfCores: 8), 0)
            let frames = try (0..<6).map { number in
                (frame(try XCTUnwrap(desktop.frame(SyntheticDesktop.State(window: number / 3, offsets: [number * 20, 0], typed: number * 3),
                                                   index: number, pool: pool)), seconds: Double(number) / 30), key: number == 0)
            }
            var parameterSets: [Data] = []
            let outputs = encode(encoder, frames, expecting: 6)
            XCTAssertEqual(outputs.count, 6)
            for output in outputs {
                let nals = units(output.image.buffer)
                parameterSets = nals.filter { [7, 8].contains($0[0] & 0x1F) }.isEmpty ? parameterSets : nals.filter { [7, 8].contains($0[0] & 0x1F) }
                let slice = try XCTUnwrap(nals.last { [1, 5].contains($0[0] & 0x1F) })
                XCTAssertEqual(H264.sliceQP(parameterSets: parameterSets, slice: slice), output.image.qp.intValue, "\(kbps) kbps")
            }
        }
    }

    func testQPCapHoldsOnAStarvedLink() throws {
        let encoder = LowLatencyH264Encoder(codec: codec())
        defer { _ = encoder.release() }
        XCTAssertEqual(encoder.startEncode(with: settings(150), numberOfCores: 8), 0)
        let desktop = SyntheticDesktop(), pool = SyntheticDesktop.pool()
        let frames = try (0..<12).map { number in
            (frame(try XCTUnwrap(desktop.frame(SyntheticDesktop.State(window: 0, offsets: [number * 20, 0], typed: 0), index: number, pool: pool)),
                   seconds: Double(number) / 30), key: number == 0)
        }
        let outputs = encode(encoder, frames, expecting: frames.count)
        XCTAssertEqual(outputs.count, frames.count, "Real-time rate control with QP ceiling must not drop frames during scrolling")
        XCTAssertEqual(outputs.first?.image.frameType, .videoFrameKey, "The first picture is never dropped")
        XCTAssertTrue(outputs.allSatisfy { $0.image.qp.intValue <= LowLatencyH264Encoder.maxQP }, "\(outputs.map { $0.image.qp })")
    }

    func testRefinementDeliversTheFinalFrameOfABurstSharply() throws {
        let encoder = LowLatencyH264Encoder(codec: codec()), decoder = RTCVideoDecoderH264()
        defer { _ = encoder.release(); _ = decoder.release() }
        XCTAssertEqual(encoder.startEncode(with: settings(1000), numberOfCores: 8), 0)
        XCTAssertEqual(decoder.startDecode(withNumberOfCores: 8), 0)
        let lock = NSLock()
        var shown: [Int] = [], encoded = 0, lastQP = 51
        decoder.setCallback { frame in let index = SyntheticDesktop.index(in: frame.buffer) ?? -1; lock.lock(); shown.append(index); lock.unlock() }
        encoder.setCallback { image, info in
            lock.lock(); encoded += 1; lastQP = image.qp.intValue; lock.unlock()
            _ = decoder.decode(image, missingFrames: false, codecSpecificInfo: info, renderTimeMs: 0); return true
        }
        let queue = DispatchQueue(label: "is.wai.remote.test.capture")
        var sent = 0
        let refinement = StaticRefinement(queue: queue) { [unowned self] buffer, time in
            _ = encoder.encode(frame(buffer, seconds: time), codecSpecificInfo: nil, frameTypes: [NSNumber(value: sent == 0 ? 3 : 4)]); sent += 1
        }
        // A 60 fps scroll burst, like ScreenCaptureKit during motion, then silence.
        let desktop = SyntheticDesktop(), pool = SyntheticDesktop.pool(), burst = 20
        for number in 0..<burst {
            let buffer = try XCTUnwrap(desktop.frame(SyntheticDesktop.State(window: 0, offsets: [number * 24, 0], typed: number), index: number, pool: pool))
            queue.sync { refinement.frame(buffer, at: ProcessInfo.processInfo.systemUptime) }
            Thread.sleep(forTimeInterval: 1.0 / 60)
        }
        Thread.sleep(forTimeInterval: StaticRefinement.window + 0.5)
        queue.sync { refinement.stop() }
        lock.lock(); defer { lock.unlock() }
        XCTAssertEqual(shown.last, burst - 1, "The viewer ends on the final frame, not a stale one: \(shown)")
        XCTAssertLessThanOrEqual(lastQP, LowLatencyH264Encoder.maxQP)
        XCTAssertGreaterThan(encoded, burst)
    }

    func testFallsBackToWebRTCsEncoderWithoutLowLatencyRateControl() throws {
        let encoder = LowLatencyH264Encoder(codec: codec(), lowLatency: false), decoder = RTCVideoDecoderH264()
        defer { _ = encoder.release(); _ = decoder.release() }
        XCTAssertEqual(encoder.startEncode(with: settings(4000), numberOfCores: 8), 0)
        XCTAssertFalse(encoder.isLowLatency)
        XCTAssertEqual(decoder.startDecode(withNumberOfCores: 8), 0)
        let decoded = expectation(description: "Decoded fallback frame")
        decoder.setCallback { frame in XCTAssertEqual(frame.width, Int32(SyntheticDesktop.width)); decoded.fulfill() }
        let desktop = SyntheticDesktop()
        let outputs = encode(encoder, [(frame(try XCTUnwrap(desktop.frame(SyntheticDesktop.State(), index: 0)), seconds: 1), key: true)], expecting: 1)
        XCTAssertEqual(decoder.decode(try XCTUnwrap(outputs.first).image, missingFrames: false, codecSpecificInfo: outputs.first?.info, renderTimeMs: 0), 0)
        wait(for: [decoded], timeout: 3)
    }

    func testNonNativeFramesAreCopiedForTheHardwareEncoder() throws {
        let encoder = LowLatencyH264Encoder(codec: codec())
        defer { _ = encoder.release() }
        XCTAssertEqual(encoder.startEncode(with: settings(4000, width: 1280, height: 720), numberOfCores: 8), 0)
        let planar = RTCI420Buffer(width: 1280, height: 720)
        let frame = RTCVideoFrame(buffer: planar, rotation: ._0, timeStampNs: 1_000_000_000)
        let outputs = encode(encoder, [(frame, key: true)], expecting: 1)
        XCTAssertEqual(outputs.first?.image.encodedWidth, 1280)
        XCTAssertEqual(outputs.first?.image.frameType, .videoFrameKey)
    }
}
