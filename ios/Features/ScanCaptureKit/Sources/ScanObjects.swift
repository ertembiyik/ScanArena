import CoreImage
import Foundation
import simd
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanLens

nonisolated struct ScanLens: Sendable {
    let pose: simd_float4x4
    let calibration: SIMD4<Float>
    let display: CGAffineTransform

    func position(imageX: Float, imageY: Float, depth: Float) -> SIMD3<Float> {
        let localX = (imageX - calibration.z) / calibration.x
        let localY = (imageY - calibration.w) / calibration.y
        let world = pose * SIMD4(localX * depth, -localY * depth, -depth, 1)
        return SIMD3(world.x, world.y, world.z)
    }
}

// MARK: - ScanObjects

nonisolated struct ScanObjects: Sendable {
    struct Focus: Equatable {
        let name: String
        let point: CGPoint
        let confirmed: Bool
    }

    struct Frame: Sendable {
        var aim: SIMD3<Float>? {
            let p = CGPoint(x: 0.5, y: 0.56).applying(lens.display.inverted())
            let x = Float(p.x)
            let y = Float(p.y)
            let z = depth(x, y)
            guard z > 0, z <= 3.8 else {
                return nil
            }
            return lens.position(imageX: x, imageY: y, depth: z)
        }

        let lens: ScanLens
        let pixels: [SIMD2<Float16>]
        let width: Int

        func project(_ point: SIMD3<Float>) -> CGPoint? {
            let local = lens.pose.inverse * SIMD4(point, 1)
            guard local.z < -0.2 else {
                return nil
            }
            let c = lens.calibration
            let x = c.z - c.x * local.x / local.z
            let y = c.w + c.y * local.y / local.z
            let z = depth(x, y)
            guard z > 0, abs(z + local.z) < 0.19 else {
                return nil
            }
            let p = CGPoint(x: CGFloat(x), y: CGFloat(y)).applying(lens.display)
            return CGRect(x: 0.06, y: 0.16, width: 0.88, height: 0.68).contains(p) ? p : nil
        }

        @concurrent
        func recognize(_ source: CIImage) async -> [Sample] {
            let image = source.transformed(by: CGAffineTransform(
                scaleX: 480 / source.extent.width,
                y: 360 / source.extent.height,
            ))
            guard !Task.isCancelled,
                  let cg = context.createCGImage(image, from: image.extent),
                  let result = ScanRecognition.detect(cg, rightY: lens.pose.columns.0.y, upY: lens.pose.columns.1.y),
                  !Task.isCancelled else {
                return []
            }
            return samples(result)
        }

        func samples(_ result: ScanRecognition.Result) -> [Sample] {
            guard result.mask.count == 64 * 48 else {
                return []
            }
            return result.labels.compactMap { key, labels in
                let ranked = labels.sorted { $0.value > $1.value }
                guard let id = UInt8(key),
                      id != 0,
                      let (name, score) = ranked.first,
                      score >= 0.25,
                      score >= (ranked.dropFirst().first?.value ?? 0) + 0.06 else {
                    return nil
                }
                let indices = result.mask.indices.filter { result.mask[$0] == id }
                var hits = [(index: Int, point: SIMD3<Float>, z: Float)]()
                for index in indices {
                    let u = (Float(index % 64) + 0.5) / 64
                    let v = (Float(index / 64) + 0.5) / 48
                    let z = depth(u, v)
                    if z >= 0.2, z <= 3.8 {
                        hits.append((index, lens.position(imageX: u, imageY: v, depth: z), z))
                    }
                }
                guard hits.count >= 24, hits.count * 3 >= indices.count else {
                    return nil
                }
                let wide = ["bed", "sofa", "stairs", "table", "kitchen"].contains(name)
                let middle = hits.map(\.z).sorted()[hits.count / 2]
                let total = hits.count
                hits.removeAll { abs($0.z - middle) > (wide ? 0.85 : 0.48) }
                guard hits.count >= 20, hits.count * 3 >= total * 2 else {
                    return nil
                }
                var center = SIMD3<Float>.zero
                for axis in 0..<3 {
                    let values = hits.map { $0.point[axis] }.sorted()
                    center[axis] = values[values.count / 2]
                }
                guard let anchor = hits.min(by: {
                    simd_distance_squared($0.point, center) < simd_distance_squared($1.point, center)
                }), simd_distance(anchor.point, center) < 0.36 else {
                    return nil
                }
                var mask = Data(count: 64 * 48)
                for hit in hits { mask[hit.index] = id }
                let c = lens.calibration * SIMD4(64, 48, 64, 48)
                let pose = lens.pose.columns
                func xyz(_ v: SIMD4<Float>) -> [Double] {
                    [Double(v.x), Double(v.y), Double(v.z)]
                }
                let segment = ScanRecognition.Segmentation(
                    right: xyz(pose.0),
                    lens: [Double(c.x), Double(c.y), Double(c.z), Double(c.w)],
                    mask: mask,
                    labels: [key: [name: score]],
                )
                let observation = ScanRecognition.Observation(
                    eye: xyz(pose.3),
                    forward: xyz(-pose.2),
                    scores: [:],
                    segmentation: segment,
                )
                return Sample(
                    name: name,
                    point: anchor.point,
                    eye: SIMD2(pose.3.x, pose.3.z),
                    score: score,
                    patches: Set(hits.map { ScanCoverage.patch(at: $0.point) }),
                    observation: observation,
                )
            }
        }

        private func depth(_ x: Float, _ y: Float) -> Float {
            guard x >= 0, x < 1, y >= 0, y < 1 else {
                return 0
            }
            let row = Int(y * Float(pixels.count / width))
            return Float(pixels[row * width + Int(x * Float(width))].x)
        }

    }

    struct Sample: Sendable {
        let name: String
        let point: SIMD3<Float>
        let eye: SIMD2<Float>
        let score: Float
        let patches: Set<ScanCoverage.Patch>
        let observation: ScanRecognition.Observation
    }

    private struct Track: Sendable {
        let first: Sample
        var second: Sample?
        var lastSeen: TimeInterval
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    private var tracks = [Track]()

    mutating func observe(_ samples: [Sample], at time: TimeInterval) {
        tracks.removeAll { $0.second == nil && time - $0.lastSeen > 18 }
        for sample in samples {
            var best: Int?
            var overlap = 0.12
            for i in tracks.indices {
                let prior = tracks[i].first
                guard prior.name == sample.name else {
                    continue
                }
                let count = prior.patches.intersection(sample.patches).count
                let ratio = Double(count) / Double(min(prior.patches.count, sample.patches.count))
                if count >= 3, ratio > overlap {
                    best = i
                    overlap = ratio
                }
            }
            guard let i = best else {
                if sample.score >= 0.35, tracks.count < 48 {
                    tracks.append(Track(first: sample, lastSeen: time))
                }
                continue
            }
            tracks[i].lastSeen = time
            let first = tracks[i].first
            let center = SIMD2(first.point.x, first.point.z)
            if tracks[i].second == nil, ScanCoverage.isNewAngle(from: first.eye, to: sample.eye, around: center) {
                tracks[i].second = sample
            }
        }
    }

    func focus(in frame: Frame, at time: TimeInterval) -> Focus? {
        var best: Focus?
        var distance = CGFloat.infinity
        for track in tracks where track.second != nil || time - track.lastSeen < 3.5 {
            guard let point = frame.project(track.first.point) ?? track.second.flatMap({ frame.project($0.point) }) else {
                continue
            }
            let d = hypot(point.x - 0.5, point.y - 0.5)
            if d < distance {
                let name = track.first.name == "laundry" ? "washer" : track.first.name
                best = Focus(name: name, point: point, confirmed: track.second != nil)
                distance = d
            }
        }
        return best
    }

    @concurrent
    func save(in directory: URL) async throws {
        let observations = tracks.flatMap { track -> [ScanRecognition.Observation] in
            guard let second = track.second else {
                return []
            }
            return [track.first.observation, second.observation]
        }
        guard !observations.isEmpty else {
            return
        }
        let url = directory.appending(path: "camera-live.objects.json")
        try JSONEncoder().encode(observations).write(to: url, options: .atomic)
    }
}
