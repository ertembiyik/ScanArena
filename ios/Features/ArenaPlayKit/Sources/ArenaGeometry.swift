import Foundation
import simd

/// A playable map: one world-space triangle list (metres, +y up) and where the player starts.
struct ArenaGeometry {
    enum LoadError: Error {
        case malformedMesh
        case missingSpawn
    }

    private struct Transforms: Decodable {
        struct Frame: Decodable {
            let transform_matrix: [[Float]]
        }

        let frames: [Frame]
    }

    /// Area-weighted vertex normals; scans carry none.
    var normals: [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for triangle in stride(from: 0, to: indices.count - 2, by: 3) {
            let a = Int(indices[triangle])
            let b = Int(indices[triangle + 1])
            let c = Int(indices[triangle + 2])
            let normal = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += normal
            normals[b] += normal
            normals[c] += normal
        }
        return normals.map { simd_length_squared($0) > 0 ? simd_normalize($0) : SIMD3(0, 1, 0) }
    }

    var positions: [SIMD3<Float>]
    var indices: [UInt32]
    /// Centre of the player's capsule at the start.
    var spawn: SIMD3<Float>

    /// The newest scan in Documents that has a mesh, if any.
    static func newestScan() -> URL? {
        let scans = URL.documentsDirectory.appending(path: "scans")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: scans.path())) ?? []
        return names.sorted().reversed().lazy
            .map { scans.appending(path: $0) }
            .first { FileManager.default.fileExists(atPath: $0.appending(path: "mesh.bin").path()) }
    }

    /// The trained splat pushed next to a scan's mesh, if there is one.
    static func splat(forScan directory: URL) -> URL? {
        let url = directory.appending(path: "splat.ply")
        return FileManager.default.fileExists(atPath: url.path()) ? url : nil
    }

    /// A 6 × 2.6 × 8 m room with a pillar and a low wall, for running without a scan.
    static func testRoom() -> ArenaGeometry {
        var geometry = ArenaGeometry(positions: [], indices: [], spawn: SIMD3(0, 1, 3))
        geometry.appendBox(min: SIMD3(-3, 0, -4), max: SIMD3(3, 2.6, 4))
        geometry.appendBox(min: SIMD3(-0.3, 0, -1.3), max: SIMD3(0.3, 2.6, -0.7))
        geometry.appendBox(min: SIMD3(-2.5, 0, 0.4), max: SIMD3(-0.5, 1, 0.6))
        geometry.appendBox(min: SIMD3(1, 0, -3), max: SIMD3(2.5, 0.25, -1.5))
        return geometry
    }

    /// Reads `mesh.bin` (uint32 vertexCount, uint32 indexCount, float32 xyz, uint32 indices) and spawns at the first keyframe.
    static func load(scan directory: URL) throws -> ArenaGeometry {
        let data = try Data(contentsOf: directory.appending(path: "mesh.bin"))
        guard data.count >= 8 else {
            throw LoadError.malformedMesh
        }
        let vertexCount = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self) })
        let indexCount = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard data.count == 8 + vertexCount * 12 + indexCount * 4 else {
            throw LoadError.malformedMesh
        }

        let positions = data.withUnsafeBytes { bytes in
            (0..<vertexCount).map { i in
                let offset = 8 + i * 12
                return SIMD3<Float>(
                    bytes.loadUnaligned(fromByteOffset: offset, as: Float.self),
                    bytes.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                    bytes.loadUnaligned(fromByteOffset: offset + 8, as: Float.self),
                )
            }
        }
        let indices = data.withUnsafeBytes { bytes in
            (0..<indexCount).map { bytes.loadUnaligned(fromByteOffset: 8 + vertexCount * 12 + $0 * 4, as: UInt32.self) }
        }

        let transforms = try JSONDecoder().decode(
            Transforms.self,
            from: Data(contentsOf: directory.appending(path: "transforms.json")),
        )
        guard let first = transforms.frames.first?.transform_matrix, first.count == 4, first.allSatisfy({ $0.count == 4 }) else {
            throw LoadError.missingSpawn
        }
        return ArenaGeometry(positions: positions, indices: indices, spawn: SIMD3(first[0][3], first[1][3], first[2][3]))
    }

    private mutating func appendBox(min: SIMD3<Float>, max: SIMD3<Float>) {
        let base = UInt32(positions.count)
        for corner in 0..<8 {
            positions.append(SIMD3(
                corner & 1 == 0 ? min.x : max.x,
                corner & 2 == 0 ? min.y : max.y,
                corner & 4 == 0
                    ? min.z
                    : max.z,
            ))
        }
        let quads: [[UInt32]] = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
        for quad in quads {
            indices += [quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]].map { base + $0 }
        }
    }
}
