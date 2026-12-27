import ARKit
import Metal
import simd
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanSurface

nonisolated struct ScanSurface: Sendable {
    let name: String
    let point: SIMD3<Float>

    @concurrent
    static func identify(near point: SIMD3<Float>, anchors: [ARMeshAnchor]) async -> ScanSurface? {
        var votes = [UInt8: Int]()
        for anchor in anchors {
            if Task.isCancelled {
                return nil
            }
            let geometry = anchor.geometry
            let faces = geometry.faces
            let vertices = geometry.vertices
            guard let labels = geometry.classification,
                  labels.count == faces.count,
                  faces.bytesPerIndex == 4,
                  faces.indexCountPerPrimitive == 3,
                  vertices.format == .float3 else {
                continue
            }
            let local = anchor.transform.inverse * SIMD4(point, 1)
            let center = SIMD3(local.x, local.y, local.z)
            let indices = faces.buffer.contents().assumingMemoryBound(to: UInt32.self)
            let positions = vertices.buffer.contents() + vertices.offset
            let types = labels.buffer.contents() + labels.offset
            // Sample nearby triangles in anchor space without copying the room mesh.
            for face in stride(from: 0, to: faces.count, by: 5) {
                let label = types.load(fromByteOffset: face * labels.stride, as: UInt8.self)
                guard label != 0 else {
                    continue
                }
                let address = positions + Int(indices[3 * face]) * vertices.stride
                let xyz = address.loadUnaligned(as: (Float, Float, Float).self)
                if simd_distance_squared(center, SIMD3(xyz.0, xyz.1, xyz.2)) < 0.0324 {
                    votes[label, default: 0] += 1
                }
            }
        }
        guard let (id, count) = votes.max(by: { $0.value < $1.value }),
              count >= 4,
              count * 3 >= votes.values.reduce(0, +) * 2 else {
            return nil
        }
        let name: String
        switch ARMeshClassification(rawValue: Int(id)) {
        case .seat: name = "seat"
        case .table: name = "table"
        case .door: name = "door"
        case .window: name = "window"
        default: return nil
        }
        return ScanSurface(name: name, point: point)
    }

    func focus(in frame: ScanObjects.Frame, coverage: ScanCoverage.Snapshot) -> ScanObjects.Focus? {
        guard let confirmed = coverage.patches[ScanCoverage.patch(at: point)],
              let screen = frame.project(point) else {
            return nil
        }
        return ScanObjects.Focus(name: name, point: screen, confirmed: confirmed)
    }

}
