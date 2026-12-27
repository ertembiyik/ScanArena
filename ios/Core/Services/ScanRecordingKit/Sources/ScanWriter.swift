public import ARKit
import CoreImage
public import Foundation
import ImageIO
import simd

// MARK: - ScanWriter

/// Point and photo state stays on `queue`. Video owns a separate bounded queue.
public final class ScanWriter: @unchecked Sendable {

    // MARK: Types

    public struct Counts: Sendable {
        public var keyframes = 0
        public var points = 0
        public fileprivate(set) var coverage = ScanCoverage.Snapshot()

        public init() { }
    }

    public struct Summary: Sendable {
        public let directory: URL
        public let keyframes: Int
        public let points: Int
        public let triangles: Int
    }

    /// ARKit buffers are immutable once delivered and only read on the writer queue.
    private struct Sample: @unchecked Sendable {
        let image: CVPixelBuffer
        let depthMap: CVPixelBuffer?
        let confidenceMap: CVPixelBuffer?
        let transform: simd_float4x4
        let intrinsics: simd_float3x3
    }

    private enum Tuning {
        static let imageScale: CGFloat = 0.5
        static let jpegQuality = 0.8
        static let depthStride = 4
        static let depthRange: ClosedRange<Float> = 0.2...5
        static let voxelSize: Float = 0.04
        static let maxInFlight = 3
    }

    // MARK: Properties

    public let directory: URL

    private let isMap: Bool
    private let video: ScanVideo?
    private let onCounts: @Sendable (Counts) -> Void
    private let queue = DispatchQueue(label: "com.ertembiyik.scanarena.scan-writer", qos: .userInitiated)
    private let inFlight = DispatchSemaphore(value: Tuning.maxInFlight)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var nextIndex = 0
    private var frames = [Frame]()
    private var points = Data()
    private var coverage = ScanCoverage()
    private var voxels = Set<SIMD3<Int32>>()

    // MARK: Lifecycle

    public init(mapDirectory: URL? = nil, onCounts: @escaping @Sendable (Counts) -> Void) throws {
        self.onCounts = onCounts
        isMap = mapDirectory != nil
        video = mapDirectory.map(ScanVideo.init(directory:))
        if let mapDirectory {
            directory = mapDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        directory = URL.documentsDirectory
            .appending(path: "scans")
            .appending(path: formatter.string(from: .now))
        let images = directory.appending(path: "images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    }

    // MARK: Functions

    public func discardMap() {
        guard isMap else {
            return
        }
        queue.async { [directory, video] in
            video?.cancel()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Returns false when the writer is saturated and the frame was dropped.
    public func add(_ frame: ARFrame) -> Bool {
        guard inFlight.wait(timeout: .now()) == .success else {
            return false
        }
        let sample = Sample(
            image: frame.capturedImage,
            depthMap: frame.sceneDepth?.depthMap,
            confidenceMap: frame.sceneDepth?.confidenceMap,
            transform: frame.camera.transform,
            intrinsics: frame.camera.intrinsics,
        )
        queue.async { [self] in
            defer { inFlight.signal() }
            write(sample)
        }
        return true
    }

    public func finish(mesh: ScanMesh) async throws -> Summary {
        await video?.finish()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try writeOutputs(mesh: mesh) })
            }
        }
    }

    private func write(_ sample: Sample) {
        let source = CIImage(cvPixelBuffer: sample.image)
        if isMap {
            if nextIndex == 0 {
                let scale = 640 / source.extent.width
                let cover = source.oriented(.down).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                try? context.writeJPEGRepresentation(
                    of: cover,
                    to: directory.appending(path: "cover.jpg"),
                    colorSpace: colorSpace,
                )
            }
            if nextIndex.isMultiple(of: 5), frames.count < 48 {
                record(sample, source: source, scale: 640 / source.extent.width)
            }
            nextIndex += 1
            collectPoints(sample, source: source)
            return
        }
        let count = frames.count
        record(sample, source: source, scale: Tuning.imageScale)
        if frames.count > count {
            nextIndex += 1
            collectPoints(sample, source: source)
        }
    }

    private func record(_ sample: Sample, source: CIImage, scale: CGFloat) {
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let name = String(format: isMap ? "view-%03d.jpg" : "images/%05d.jpg", frames.count)
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        let options: [CIImageRepresentationOption: Any] = [quality: Tuning.jpegQuality]
        guard let jpeg = context.jpegRepresentation(of: scaled, colorSpace: colorSpace, options: options),
              (try? jpeg.write(to: directory.appending(path: name))) != nil else {
            return
        }
        let imageScale = Float(scale)
        let transform = sample.transform
        let intrinsics = sample.intrinsics
        frames.append(
            Frame(
                filePath: name,
                transformMatrix: (0..<4).map { row in (0..<4).map { transform[$0][row] } },
                focalX: intrinsics[0][0] * imageScale,
                focalY: intrinsics[1][1] * imageScale,
                centerX: intrinsics[2][0] * imageScale,
                centerY: intrinsics[2][1] * imageScale,
                width: Int(scaled.extent.width),
                height: Int(scaled.extent.height),
            )
        )
    }

    private func collectPoints(_ sample: Sample, source: CIImage) {
        let eye = sample.transform.columns.3
        if isMap {
            coverage.beginView(at: SIMD2(eye.x, eye.z))
        }
        if let depthMap = sample.depthMap, let confidenceMap = sample.confidenceMap {
            appendPoints(
                depthMap: depthMap,
                confidenceMap: confidenceMap,
                color: source,
                transform: sample.transform,
                intrinsics: sample.intrinsics,
            )
        }

        var counts = Counts()
        counts.keyframes = nextIndex
        counts.points = voxels.count
        counts.coverage = coverage.snapshot
        onCounts(counts)
    }

    private func appendPoints(depthMap: CVPixelBuffer,
                              confidenceMap: CVPixelBuffer,
                              color: CIImage,
                              transform: simd_float4x4,
                              intrinsics: simd_float3x3) {
        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let depthScale = Float(width) / Float(color.extent.width)

        let rgba = pixels(color, width: width, height: height, depthScale: depthScale)
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        CVPixelBufferLockBaseAddress(confidenceMap, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(depthMap, .readOnly)
            CVPixelBufferUnlockBaseAddress(confidenceMap, .readOnly)
        }
        guard let depthBase = CVPixelBufferGetBaseAddress(depthMap),
              let confidenceBase = CVPixelBufferGetBaseAddress(confidenceMap) else {
            return
        }
        let depthRow = CVPixelBufferGetBytesPerRow(depthMap)
        let confidenceRow = CVPixelBufferGetBytesPerRow(confidenceMap)
        let focalX = intrinsics[0][0] * depthScale
        let focalY = intrinsics[1][1] * depthScale
        let centerX = intrinsics[2][0] * depthScale
        let centerY = intrinsics[2][1] * depthScale
        let highConfidence = UInt8(ARConfidenceLevel.high.rawValue)

        for row in stride(from: 0, to: height, by: Tuning.depthStride) {
            let depths = (depthBase + row * depthRow).assumingMemoryBound(to: Float32.self)
            let confidences = (confidenceBase + row * confidenceRow).assumingMemoryBound(to: UInt8.self)
            for column in stride(from: 0, to: width, by: Tuning.depthStride) {
                let depth = depths[column]
                guard confidences[column] == highConfidence, Tuning.depthRange.contains(depth) else {
                    continue
                }
                // ARKit camera space: +x right, +y up, -z forward; image rows grow downward.
                let local = SIMD4<Float>(
                    (Float(column) + 0.5 - centerX) * depth / focalX,
                    -(Float(row) + 0.5 - centerY) * depth / focalY,
                    -depth,
                    1,
                )
                let world = transform * local
                let position = SIMD3<Float>(world.x, world.y, world.z)
                if isMap {
                    coverage.observe(position)
                }
                let cell = SIMD3<Int32>((position / Tuning.voxelSize).rounded(.down))
                guard voxels.insert(cell).inserted else {
                    continue
                }
                withUnsafeBytes(of: (position.x, position.y, position.z)) { points.append(contentsOf: $0) }
                let pixel = (row * width + column) * 4
                points.append(contentsOf: rgba[pixel..<pixel + 3])
            }
        }
    }

    private func writeOutputs(mesh: ScanMesh) throws -> Summary {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(Transforms(frames: frames)).write(to: directory.appending(path: "transforms.json"))
        if isMap {
            try mesh.classes.write(to: directory.appending(path: "classes.bin"))
        }

        let header = """
            ply
            format binary_little_endian 1.0
            element vertex \(voxels.count)
            property float x
            property float y
            property float z
            property uchar red
            property uchar green
            property uchar blue
            end_header

            """
        try (Data(header.utf8) + points).write(to: directory.appending(path: "points3D.ply"))
        try mesh.fileData.write(to: directory.appending(path: "mesh.bin"))

        return Summary(directory: directory, keyframes: nextIndex, points: voxels.count, triangles: mesh.triangleCount)
    }
}

extension ScanWriter {
    private func pixels(_ color: CIImage, width: Int, height: Int, depthScale: Float) -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        context.render(
            color.transformed(by: CGAffineTransform(scaleX: CGFloat(depthScale), y: CGFloat(depthScale))),
            toBitmap: &rgba,
            rowBytes: width * 4,
            bounds: CGRect(x: 0, y: 0, width: width, height: height),
            format: .RGBA8,
            colorSpace: colorSpace,
        )

        return rgba
    }

    public func recordVideo(_ frame: ARFrame, tracking: Bool) {
        video?.add(
            ScanVideo.Frame(
                image: CIImage(cvPixelBuffer: frame.capturedImage),
                timestamp: frame.timestamp,
                transform: frame.camera.transform,
                intrinsics: frame.camera.intrinsics,
                tracking: tracking,
            )
        )
    }
}

// MARK: - Frame

private struct Frame: Encodable {
    enum CodingKeys: String, CodingKey {
        case filePath = "file_path"
        case transformMatrix = "transform_matrix"
        case focalX = "fl_x"
        case focalY = "fl_y"
        case centerX = "cx"
        case centerY = "cy"
        case width = "w"
        case height = "h"
    }

    let filePath: String
    let transformMatrix: [[Float]]
    let focalX: Float
    let focalY: Float
    let centerX: Float
    let centerY: Float
    let width: Int
    let height: Int
}

// MARK: - Transforms

private struct Transforms: Encodable {
    enum CodingKeys: String, CodingKey {
        case cameraModel = "camera_model"
        case plyFilePath = "ply_file_path"
        case frames
    }

    var cameraModel = "OPENCV"
    var plyFilePath = "points3D.ply"
    let frames: [Frame]
}
