import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Vision

nonisolated enum ScanRecognition {

    // MARK: Types

    struct Observation: Encodable, Sendable {
        let eye: [Double]
        let forward: [Double]
        let scores: [String: Float]
        let segmentation: Segmentation?
    }

    struct Segmentation: Encodable, Sendable {
        let right: [Double]
        let lens: [Double]
        let mask: Data
        let labels: [String: [String: Float]]
    }

    struct Result: Sendable {
        let mask: Data
        let labels: [String: [String: Float]]
    }

    enum Mode {
        case live
        case recording
    }

    private struct Footprint {
        var area = 0
        var bounds = CGRect.null

        mutating func include(_ index: Int) {
            area += 1
            bounds = bounds.union(CGRect(x: index % 64, y: index / 64, width: 1, height: 1))
        }
    }

    // MARK: Static Properties

    private static let categories = [
        "bed": ["bed", "bedding"],
        "sofa": ["sofa", "armchair"],
        "kitchen": ["kitchen", "kitchen_countertop", "kitchen_oven", "stove"],
        "screen": ["television"],
        "laundry": ["laundry_machine"],
        "stairs": ["stairs"],
        "cabinet": ["cabinet"],
        "oven": ["kitchen_oven", "oven"],
        "plant": ["decorative_plant", "plant"],
        "curtain": ["curtain"],
        "chair": ["chair", "stool"],
        "table": ["table", "desk"],
    ]

    // MARK: Static Functions

    static func detect(_ image: CGImage, rightY: Float, upY: Float) -> Result? {
        autoreleasepool {
            let direction = orientation(rightY: rightY, upY: upY)
            return try? segment(image, direction: direction, mode: .live)
        }
    }

    static func orientation<T: BinaryFloatingPoint>(rightY: T, upY: T) -> CGImagePropertyOrientation {
        abs(upY) >= abs(rightY)
            ? (upY >= 0 ? .up : .down)
            : (rightY >= 0 ? .left : .right)
    }

    static func segment(_ image: CGImage, direction: CGImagePropertyOrientation, mode: Mode) throws -> Result? {
        let handler = VNImageRequestHandler(cgImage: image, orientation: direction)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let result = request.results?.first,
              let mask = sample(result.instanceMask, direction: direction) else {
            return nil
        }
        var footprints = [Int: Footprint]()
        for (index, pixel) in mask.enumerated() where pixel != 0 {
            footprints[Int(pixel), default: Footprint()].include(index)
        }
        let candidates: [Int] =
            switch mode {
            case .live:
                Array(result.allInstances.sorted {
                    (footprints[$0]?.area ?? 0) > (footprints[$1]?.area ?? 0)
                }.prefix(2))

            case .recording:
                Array(result.allInstances.prefix(5))
            }

        var labels = [String: [String: Float]]()
        for id in candidates {
            guard let footprint = footprints[id], footprint.area >= 28 else {
                continue
            }
            labels[String(id)] = [:]
            guard let subject = try? result.generateMaskedImage(
                ofInstances: [id],
                from: handler,
                croppedToInstancesExtent: true,
            ) else {
                continue
            }
            let classify = VNClassifyImageRequest()
            try VNImageRequestHandler(cvPixelBuffer: subject).perform([classify])
            let isolated = scores(classify)
            if mode == .recording {
                labels[String(id)] = isolated
                continue
            }
            // Require agreement on the isolated subject and a tight crop before naming it live.
            let bounds = footprint.bounds
            guard !isolated.isEmpty, bounds.width * bounds.height < 0.85 * 64 * 48 else {
                continue
            }
            let scale = CGAffineTransform(scaleX: CGFloat(image.width) / 64, y: CGFloat(image.height) / 48)
            guard let crop = image.cropping(to: bounds.applying(scale)) else {
                continue
            }
            let context = VNClassifyImageRequest()
            try VNImageRequestHandler(cgImage: crop, orientation: direction).perform([context])
            guard let best = scores(context).max(by: { $0.value < $1.value }),
                  let evidence = isolated[best.key] else {
                continue
            }
            labels[String(id)] = [best.key: (evidence + best.value) / 2]
        }
        return labels.isEmpty ? nil : Result(mask: mask, labels: labels)
    }

    static func scores(_ request: VNClassifyImageRequest) -> [String: Float] {
        let labels = Dictionary(uniqueKeysWithValues: (request.results ?? []).map { ($0.identifier, $0.confidence) })
        return categories.compactMapValues { identifiers in
            let best = identifiers.compactMap { labels[$0] }.max() ?? 0
            return best >= 0.18 ? best : nil
        }
    }

    private static func sample(_ buffer: CVPixelBuffer, direction: CGImagePropertyOrientation) -> Data? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            return nil
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else {
            return nil
        }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        var pixels = Data(capacity: 64 * 48)
        // Undo EXIF orientation so every mask uses the recorded sensor axes.
        for row in 0..<48 {
            for column in 0..<64 {
                let horizontal = (Double(column) + 0.5) / 64
                let vertical = (Double(row) + 0.5) / 48
                let point =
                    switch direction {
                    case .down: (1 - horizontal, 1 - vertical)
                    case .left: (vertical, 1 - horizontal)
                    case .right: (1 - vertical, horizontal)
                    default: (horizontal, vertical)
                    }
                let index = Int(point.1 * Double(height)) * stride + Int(point.0 * Double(width))
                pixels.append(base.load(fromByteOffset: index, as: UInt8.self))
            }
        }
        return pixels
    }
}
