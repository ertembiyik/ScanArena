import ARKit
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanSight

struct ScanSight {
    typealias Lens = ScanLens

    struct Depth {
        let map: CVPixelBuffer
        let confidence: CVPixelBuffer

        func withSamples(_ body: (UnsafeRawPointer, UnsafeRawPointer) -> Void) {
            guard CVPixelBufferGetWidth(map) == CVPixelBufferGetWidth(confidence),
                  CVPixelBufferGetHeight(map) == CVPixelBufferGetHeight(confidence),
                  CVPixelBufferLockBaseAddress(map, .readOnly) == kCVReturnSuccess else {
                return
            }
            defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
            guard CVPixelBufferLockBaseAddress(confidence, .readOnly) == kCVReturnSuccess else {
                return
            }
            defer { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) }
            guard let distances = CVPixelBufferGetBaseAddress(map),
                  let scores = CVPixelBufferGetBaseAddress(confidence) else {
                return
            }
            body(distances, scores)
        }
    }

    var fraction: Float {
        Float(mapped) / Float(max(1, total))
    }

    var hasSignal: Bool {
        total > 0 && returnsInRange * 12 > total
    }

    var secondLook: String {
        let gold = sampled - mapped
        guard gold > total / 8 else {
            return "Sweep slowly across this area"
        }
        if leftGold * 4 > gold * 3 {
            return "View the left side from another angle"
        }
        if leftGold * 4 < gold {
            return "View the right side from another angle"
        }
        return "Show the gold areas from the side"
    }

    var eye = SIMD2<Float>.zero
    var tiles = [ScanCoverage.Cell: Bool]()
    private(set) var sampled = 0
    private(set) var mapped = 0
    private(set) var total = 0

    private var returnsInRange = 0
    private var leftGold = 0

    mutating func read(_ buffers: Depth,
                       lens: Lens,
                       coverage: ScanCoverage.Snapshot,
                       pixels: inout [SIMD2<Float16>],
                       width: Int) {
        buffers.withSamples { distances, levels in
            let widthMap = CVPixelBufferGetWidth(buffers.map)
            let heightMap = CVPixelBufferGetHeight(buffers.map)
            eye = SIMD2(lens.pose.columns.3.x, lens.pose.columns.3.z)
            let depthStride = CVPixelBufferGetBytesPerRow(buffers.map)
            let levelStride = CVPixelBufferGetBytesPerRow(buffers.confidence)
            let height = pixels.count / width
            let visible = CGRect(x: 0, y: 0, width: 1, height: 1).applying(lens.display.inverted())
            let minColumn = Float(visible.minX)
            let maxColumn = Float(visible.maxX)
            let minRow = Float(visible.minY)
            let maxRow = Float(visible.maxY)
            let high = UInt8(ARConfidenceLevel.high.rawValue)
            for row in 0..<height {
                let localY = (2 * row + 1) * heightMap / (height * 2)
                let imageY = (Float(localY) + 0.5) / Float(heightMap)
                guard imageY >= minRow, imageY <= maxRow else {
                    continue
                }
                let offset = Float(lens.display.c) * imageY + Float(lens.display.tx)
                let depths = (distances + localY * depthStride).assumingMemoryBound(to: Float.self)
                let scores = (levels + localY * levelStride).assumingMemoryBound(to: UInt8.self)
                for column in 0..<width {
                    let localX = (2 * column + 1) * widthMap / (width * 2)
                    let depth = depths[localX]
                    let imageX = (Float(localX) + 0.5) / Float(widthMap)
                    guard imageX >= minColumn, imageX <= maxColumn else {
                        continue
                    }
                    total += 1
                    guard scores[localX] == high, depth >= 0.2, depth <= 5 else {
                        continue
                    }
                    returnsInRange += 1
                    let world = lens.position(imageX: imageX, imageY: imageY, depth: depth)
                    let left = Float(lens.display.a) * imageX + offset < 0.5
                    let state = sample(world, left: left, in: coverage)
                    pixels[row * width + column] = SIMD2(Float16(depth), state)
                }
            }
        }
    }

    /// Only the nearest high-confidence return in this frame can paint a surface.
    private mutating func sample(_ point: SIMD3<Float>, left: Bool, in coverage: ScanCoverage.Snapshot) -> Float16 {
        let patch = ScanCoverage.patch(at: point)
        guard let confirmed = coverage.patches[patch] else {
            return 0
        }
        sampled += 1
        if confirmed {
            mapped += 1
        } else if left {
            leftGold += 1
        }
        let cell = ScanCoverage.Cell(patch.x, patch.z)
        let existing = tiles[cell]
        if existing == nil || confirmed && existing == false {
            tiles[cell] = confirmed
        }
        return confirmed ? 1 : 0.5
    }

}
