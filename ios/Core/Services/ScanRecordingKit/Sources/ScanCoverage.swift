import simd

public struct ScanCoverage: Sendable {
    public typealias Cell = SIMD2<Int32>
    public typealias Patch = SIMD3<Int32>

    public struct Snapshot: Sendable {
        public fileprivate(set) var eye = SIMD2<Float>.zero
        public fileprivate(set) var patches = [Patch: Bool]()
        public fileprivate(set) var confirmed = 0
        public fileprivate(set) var fresh = Set<Cell>()

        public init() { }

        public func saw(_ target: SIMD2<Float>) -> Bool {
            fresh.contains { cell in
                let center = (SIMD2<Float>(cell) + 0.5) * ScanCoverage.spacing
                return simd_distance_squared(center, target) < 0.16
            }
        }
    }

    public static let spacing: Float = 0.2

    private(set) var snapshot = Snapshot()

    private var origins = [Patch: SIMD2<Float>]()
    private var hits = [Patch: Int]()

    public static func patch(at point: SIMD3<Float>) -> Patch {
        Patch((point / spacing).rounded(.down))
    }

    public static func isNewAngle(from first: SIMD2<Float>, to eye: SIMD2<Float>, around center: SIMD2<Float>) -> Bool {
        let firstRay = first - center
        let nextRay = eye - center
        // Require at least 30 cm of travel and 10 degrees of parallax.
        return simd_distance(first, eye) >= 0.3 && simd_dot(firstRay, nextRay) < 0.98481 * simd_length(firstRay) *
            simd_length(nextRay)
    }

    mutating func beginView(at eye: SIMD2<Float>) {
        snapshot.eye = eye
        snapshot.fresh.removeAll(keepingCapacity: true)
        hits.removeAll(keepingCapacity: true)
    }

    mutating func observe(_ point: SIMD3<Float>) {
        let voxel = Self.patch(at: point)
        hits[voxel, default: 0] += 1
        guard hits[voxel] == 3 else {
            return
        }
        let cell = Cell(voxel.x, voxel.z)
        snapshot.fresh.insert(cell)
        guard snapshot.patches[voxel] != true else {
            return
        }
        guard let first = origins[voxel] else {
            origins[voxel] = snapshot.eye
            snapshot.patches[voxel] = false
            return
        }
        let center = (SIMD2<Float>(cell) + 0.5) * Self.spacing
        if Self.isNewAngle(from: first, to: snapshot.eye, around: center) {
            snapshot.patches[voxel] = true
            snapshot.confirmed += 1
            origins[voxel] = nil
        }
    }
}
