public import ARKit
import Foundation
import simd

/// The LiDAR reconstruction flattened into one world-space triangle list.
public struct ScanMesh: Sendable {
    public var triangleCount: Int {
        Int(indexCount / 3)
    }

    /// `mesh.bin`: uint32 vertexCount, uint32 indexCount, float32 xyz per vertex, uint32 indices.
    var fileData: Data {
        var header = Data()
        withUnsafeBytes(of: vertexCount) { header.append(contentsOf: $0) }
        withUnsafeBytes(of: indexCount) { header.append(contentsOf: $0) }
        return header + positions + indices
    }

    public private(set) var vertexCount: UInt32 = 0
    public private(set) var indexCount: UInt32 = 0

    private(set) var classes = Data()

    private var positions = Data()
    private var indices = Data()

    public init(anchors: [ARMeshAnchor]) {
        for anchor in anchors {
            let vertices = anchor.geometry.vertices
            let faces = anchor.geometry.faces
            guard vertices.format == .float3, faces.bytesPerIndex == 4, faces.indexCountPerPrimitive == 3 else {
                continue
            }

            let vertexBase = vertices.buffer.contents() + vertices.offset
            for index in 0..<vertices.count {
                let address = vertexBase + index * vertices.stride
                let point = address.assumingMemoryBound(to: (Float, Float, Float).self).pointee
                let world = anchor.transform * SIMD4<Float>(point.0, point.1, point.2, 1)
                withUnsafeBytes(of: (world.x, world.y, world.z)) { positions.append(contentsOf: $0) }
            }

            appendLabels(anchor.geometry.classification, count: faces.count)
            let count = faces.count * 3
            let faceBase = faces.buffer.contents().assumingMemoryBound(to: UInt32.self)
            for index in 0..<count {
                withUnsafeBytes(of: faceBase[index] + vertexCount) { indices.append(contentsOf: $0) }
            }
            vertexCount += UInt32(vertices.count)
            indexCount += UInt32(count)
        }
    }

    private mutating func appendLabels(_ source: ARGeometrySource?, count: Int) {
        guard let source, source.count == count else {
            classes.append(Data(count: count))
            return
        }
        let base = source.buffer.contents() + source.offset
        if source.stride == 1 {
            classes.append(base.assumingMemoryBound(to: UInt8.self), count: count)
        } else {
            for index in 0..<count {
                classes.append(base.load(fromByteOffset: index * source.stride, as: UInt8.self))
            }
        }
    }
}
