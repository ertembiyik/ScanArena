import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import simd

// MARK: - ScanVideo

/// The encoder and file handles are confined to queue, including completion callbacks.
final class ScanVideo: @unchecked Sendable {

    // MARK: Types

    struct Frame: Sendable {
        let image: CIImage
        let timestamp: Double
        let transform: simd_float4x4
        let intrinsics: simd_float3x3
        let tracking: Bool
    }

    private enum State {
        case waiting
        case writing(Clip)
        case stopped
    }

    // MARK: Computed Properties

    private var base: URL {
        directory.appending(path: String(format: "camera-%03d", pass))
    }

    // MARK: Properties

    private let directory: URL
    private let queue = DispatchQueue(label: "com.ertembiyik.scanarena.video", qos: .utility)
    private let slots = DispatchSemaphore(value: 2)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var state = State.waiting
    private var pass = 0

    // MARK: Lifecycle

    init(directory: URL) {
        self.directory = directory
    }

    // MARK: Functions

    func add(_ frame: Frame) {
        guard slots.wait(timeout: .now()) == .success else {
            return
        }
        queue.async { [self] in
            defer { slots.signal() }
            autoreleasepool {
                do {
                    try append(frame)
                } catch {
                    fail(error)
                }
            }
        }
    }

    func finish() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard case .writing(let clip) = state else {
                    nextPass()
                    continuation.resume()
                    return
                }
                do {
                    try clip.finish { [self] in
                        queue.async { [self] in
                            if case .writing(let finished) = state, finished.writer.status != .completed {
                                fail(finished.writer.error ?? CocoaError(.fileWriteUnknown))
                            }
                            nextPass()
                            continuation.resume()
                        }
                    }
                } catch {
                    fail(error)
                    nextPass()
                    continuation.resume()
                }
            }
        }
    }

    func cancel() {
        queue.sync {
            if case .writing(let clip) = state {
                clip.cancel()
            }
            state = .stopped
        }
    }

    private func nextPass() {
        pass += 1
        state = .waiting
    }

    private func append(_ frame: Frame) throws {
        if case .waiting = state {
            state = try .writing(Clip(base: base))
        }
        guard case .writing(let clip) = state else {
            return
        }
        try clip.append(frame, context: context)
    }

    private func fail(_ error: Error) {
        if case .writing(let clip) = state {
            clip.cancel()
        }
        state = .stopped
        let message = "Camera pass \(pass) failed. \(error.localizedDescription)"
        NSLog("%@", message)
        for ext in ["mov", "jsonl"] {
            try? FileManager.default.removeItem(at: base.appendingPathExtension(ext))
        }
        try? message.write(to: base.appendingPathExtension("error.txt"), atomically: true, encoding: .utf8)
    }
}

// MARK: - Clip

private final class Clip {

    // MARK: Types

    private struct Pose: Encodable {
        let tick: Int64
        let timestamp: Double
        let tracking: Bool
        let transform: [[Float]]
        let intrinsics: [[Float]]
    }

    // MARK: Static Properties

    private static let width = 1920
    private static let height = 1080
    private static let fps: Int32 = 30

    // MARK: Properties

    let writer: AVAssetWriter

    private let receiver: AVAssetWriterInput.PixelBufferReceiver
    private let poses: FileHandle
    private let encoder = JSONEncoder()
    private var start: Double?
    private var lastTick: Int64 = -1
    private var nextSpaceCheck: Int64 = 0

    // MARK: Lifecycle

    init(base: URL) throws {
        let path = base.appendingPathExtension("jsonl")
        try Data().write(to: path)
        poses = try FileHandle(forWritingTo: path)
        writer = try AVAssetWriter(outputURL: base.appendingPathExtension("mov"), fileType: .mov)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: 6_000_000]
        compression[AVVideoExpectedSourceFrameRateKey] = Self.fps
        compression[AVVideoAllowFrameReorderingKey] = false
        var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc]
        settings[AVVideoWidthKey] = Self.width
        settings[AVVideoHeightKey] = Self.height
        settings[AVVideoCompressionPropertiesKey] = compression
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw CocoaError(.featureUnsupported)
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        if #unavailable(iOS 27.0) {
            input.expectsMediaDataInRealTime = true
        }
        let attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA),
            size: .init(width: Self.width, height: Self.height),
            compatibility: [.metalTexture],
        )
        receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: attributes)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
    }

    // MARK: Functions

    func append(_ frame: ScanVideo.Frame, context: CIContext) throws {
        let elapsed = frame.timestamp - (start ?? frame.timestamp)
        let tick = Int64((elapsed * Double(Self.fps) + 0.001).rounded(.down))
        guard tick > lastTick else {
            return
        }
        if tick >= nextSpaceCheck {
            let folder = writer.outputURL.deletingLastPathComponent()
            let volume = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey])
            if let free = volume.volumeAvailableCapacity, free < 256 * 1024 * 1024 {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            nextSpaceCheck = tick + 90
        }
        guard let pool = receiver.pixelBufferPool else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
        let size = frame.image.extent.size
        let scale = min(CGFloat(Self.width) / size.width, CGFloat(Self.height) / size.height)
        let offsetX = (CGFloat(Self.width) - size.width * scale) / 2
        let offsetY = (CGFloat(Self.height) - size.height * scale) / 2
        let fit = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offsetX, ty: offsetY)
        let image = frame.image.transformed(by: fit)
        let pixels = try pool.makeMutablePixelBuffer()
        pixels.withUnsafeBuffer { buffer in
            context.render(image.composited(over: CIImage(color: .black)), to: buffer)
        }
        let time = CMTime(value: tick, timescale: Self.fps)
        guard try receiver.appendImmediately(CVReadOnlyPixelBuffer(pixels), with: time) else {
            return
        }
        if start == nil {
            start = frame.timestamp
        }
        lastTick = tick
        let calibration = simd_float3x3(
            SIMD3(Float(scale), 0, 0),
            SIMD3(0, Float(scale), 0),
            SIMD3(Float(offsetX), Float(offsetY), 1),
        ) * frame.intrinsics
        let pose = Pose(
            tick: tick,
            timestamp: frame.timestamp,
            tracking: frame.tracking,
            transform: (0..<4).map { row in (0..<4).map { frame.transform[$0][row] } },
            intrinsics: (0..<3).map { row in (0..<3).map { calibration[$0][row] } },
        )
        var line = try encoder.encode(pose)
        line.append(10)
        try poses.write(contentsOf: line)
    }

    func finish(_ completion: @escaping @Sendable () -> Void) throws {
        guard lastTick >= 0 else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
        try poses.close()
        writer.endSession(atSourceTime: CMTime(value: lastTick + 1, timescale: Self.fps))
        receiver.finish()
        writer.finishWriting(completionHandler: completion)
    }

    func cancel() {
        if writer.status == .writing {
            writer.cancelWriting()
        }
        try? poses.close()
    }
}
