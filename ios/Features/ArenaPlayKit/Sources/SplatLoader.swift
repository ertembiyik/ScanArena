import Foundation
import Metal
import RealityKit
import simd

/// Loads a 3DGS `.ply` (the layout msplat exports) into RealityKit splat entities.
enum SplatLoader {

    // MARK: Types

    enum LoadError: Error {
        case unsupportedLayout
        case empty
    }

    /// x y z, normal, f_dc, opacity (logit), scale (log), rotation (w x y z): 17 floats per splat.
    private enum Layout {
        static let properties = [
            "x",
            "y",
            "z",
            "nx",
            "ny",
            "nz",
            "f_dc_0",
            "f_dc_1",
            "f_dc_2",
            "opacity",
            "scale_0",
            "scale_1",
            "scale_2",
            "rot_0",
            "rot_1",
            "rot_2",
            "rot_3",
        ]
        static let floats = properties.count
        static let stride = floats * MemoryLayout<Float>.size
        static let position = 0
        static let color = 6
        static let opacity = 9
        static let scale = 10
        static let rotation = 13
    }

    // MARK: Static Properties

    /// RealityKit caps splats per resource without documenting the number; below this, a failure is a real error.
    private static let smallestChunk = 20000

    // MARK: Static Functions

    static func entities(contentsOf url: URL) throws -> [Entity] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let terminator = Data("end_header\n".utf8)
        guard let headerEnd = data.range(of: terminator)?.upperBound,
              let header = String(data: data[..<headerEnd], encoding: .ascii),
              header.contains("format binary_little_endian") else {
            throw LoadError.unsupportedLayout
        }

        let lines = header.split(separator: "\n")
        let properties = lines.filter { $0.hasPrefix("property float ") }.map { String($0.dropFirst("property float ".count)) }
        guard properties == Layout.properties, lines.count(where: { $0.hasPrefix("property ") }) == Layout.floats else {
            throw LoadError.unsupportedLayout
        }

        let count = (data.count - headerEnd) / Layout.stride
        var splats = [Float](repeating: 0, count: count * Layout.floats)
        splats.withUnsafeMutableBytes { $0.copyBytes(from: data[headerEnd..<headerEnd + count * Layout.stride]) }

        // RealityKit rejects a buffer that holds any NaN or infinity.
        let finite = (0..<count).filter { row in
            splats[row * Layout.floats..<(row + 1) * Layout.floats].allSatisfy(\.isFinite)
        }
        guard !finite.isEmpty else {
            throw LoadError.empty
        }
        return try chunks(rows: finite, of: splats)
    }

    private static func chunks(rows: [Int], of splats: [Float]) throws -> [Entity] {
        do {
            return try [entity(rows: rows, of: splats)]
        } catch {
            guard rows.count > smallestChunk else {
                throw error
            }
            // Halve along the longest axis so chunks stay spatially compact.
            func position(_ row: Int) -> SIMD3<Float> {
                SIMD3(splats[row * Layout.floats], splats[row * Layout.floats + 1], splats[row * Layout.floats + 2])
            }
            var low = position(rows[0])
            var high = low
            for row in rows {
                low = simd_min(low, position(row))
                high = simd_max(high, position(row))
            }
            let extent = high - low
            let axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : (extent.y >= extent.z ? 1 : 2)
            let sorted = rows.sorted { splats[$0 * Layout.floats + axis] < splats[$1 * Layout.floats + axis] }
            let middle = sorted.count / 2
            return try chunks(rows: Array(sorted[..<middle]), of: splats) + chunks(rows: Array(sorted[middle...]), of: splats)
        }
    }

    private static func entity(rows: [Int], of splats: [Float]) throws -> Entity {
        let byteCount = rows.count * Layout.stride
        let buffer = try LowLevelBuffer(descriptor: .init(capacity: (byteCount + 15) & ~0xF, sizeMultiple: 16))
        buffer.withUnsafeMutableBytes { destination in
            let floats = destination.bindMemory(to: Float.self)
            for (index, row) in rows.enumerated() {
                for field in 0..<Layout.floats {
                    floats[index * Layout.floats + field] = splats[row * Layout.floats + field]
                }
            }
        }

        func descriptor(_ format: MTLAttributeFormat, _ field: Int) -> GaussianSplatResource.BufferDescriptor {
            .init(buffer: buffer, format: format, stride: Layout.stride, offset: field * MemoryLayout<Float>.size)
        }
        let bufferResource = try GaussianSplatResource.BufferResource(
            count: rows.count,
            position: descriptor(.float3, Layout.position),
            scale: descriptor(.float3, Layout.scale),
            rotation: descriptor(.float4, Layout.rotation),
            opacity: descriptor(.float, Layout.opacity),
            sphericalHarmonics: (descriptor(.float3, Layout.color), .zero),
        )
        let resource = GaussianSplatResource(bufferResource)
        resource.scaleActivation = .exponential
        resource.opacityActivation = .sigmoid
        // The player stands inside the splat, where per-splat distance orders more stably than view depth.
        resource.sortingMode = .distance

        let entity = Entity()
        entity.components.set(GaussianSplatComponent(resource))
        return entity
    }
}
