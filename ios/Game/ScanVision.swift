import AVFoundation
import Vision

// MARK: - ScanVision

nonisolated enum ScanVision {

    // MARK: Types

    private struct Pose: Decodable {
        let tick: Int64
        let tracking: Bool
        let transform: [[Double]]
        let intrinsics: [[Double]]?
    }

    private typealias Observation = ScanRecognition.Observation
    private typealias Segmentation = ScanRecognition.Segmentation

    // MARK: Static Functions

    @concurrent
    static func analyze(_ directory: URL, marker: URL? = nil) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for clip in files.sorted(by: { $0.path < $1.path })
            where clip.lastPathComponent.wholeMatch(of: /camera-[0-9]{3,}\.mov/) != nil {
            let base = clip.deletingPathExtension()
            let output = base.appendingPathExtension("objects.json")
            try Task.checkCancellation()
            guard !FileManager.default.fileExists(atPath: output.path) else {
                continue
            }
            do {
                let poses = try samples(base.appendingPathExtension("jsonl"))
                guard !poses.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let frames = AVAssetImageGenerator(asset: AVURLAsset(url: clip))
                frames.maximumSize = CGSize(width: 640, height: 360)
                frames.requestedTimeToleranceBefore = .zero
                frames.requestedTimeToleranceAfter = .zero
                let times = poses.keys.sorted().map { CMTime(value: $0, timescale: 30) }
                var observations = [Observation]()
                for await frame in frames.images(for: times) {
                    try Task.checkCancellation()
                    if let marker, !FileManager.default.fileExists(atPath: marker.path) {
                        throw CancellationError()
                    }
                    guard case .success(let requested, let image, _) = frame,
                          let pose = poses[requested.convertScale(30, method: .default).value] else {
                        continue
                    }
                    let scores = try autoreleasepool { try classify(image, pose: pose) }
                    let segmentation = marker == nil || ContinuousClock.now < deadline
                        ? autoreleasepool { segment(image, pose: pose) }
                        : nil
                    let rows = pose.transform.prefix(3)
                    observations.append(Observation(
                        eye: rows.map { $0[3] },
                        forward: rows.map { -$0[2] },
                        scores: scores,
                        segmentation: segmentation,
                    ))
                }
                guard !observations.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try JSONEncoder().encode(observations).write(to: output, options: .atomic)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Skipping scene recognition for %@. %@", clip.lastPathComponent, error.localizedDescription)
            }
        }
    }

    private static func samples(_ file: URL) throws -> [Int64: Pose] {
        let decoder = JSONDecoder()
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        let lines = bytes.split(separator: 10)
        var result = [Int64: Pose]()
        var next: Int64 = 0
        let last = lines.reversed().lazy.compactMap { try? decoder.decode(Pose.self, from: $0) }.first
        let interval = max(15, (last?.tick ?? 0) / 179)
        for line in lines {
            guard let pose = try? decoder.decode(Pose.self, from: line),
                  pose.tracking,
                  pose.tick >= next,
                  pose.tick < Int64.max - interval,
                  pose.transform.count == 4,
                  pose.transform.allSatisfy({ $0.count == 4 }) else {
                continue
            }
            result[pose.tick] = pose
            if result.count == 180 {
                break
            }
            next = pose.tick + interval
        }
        return result
    }

    private static func orientation(_ pose: Pose) -> CGImagePropertyOrientation {
        ScanRecognition.orientation(rightY: pose.transform[1][0], upY: pose.transform[1][1])
    }

    private static func classify(_ image: CGImage, pose: Pose) throws -> [String: Float] {
        let orientation = orientation(pose)
        let request = VNClassifyImageRequest()
        // The recorder centers the 4:3 sensor image in a 16:9 stream.
        request.regionOfInterest = orientation == .up || orientation == .down
            ? CGRect(x: 0.125, y: 0, width: 0.75, height: 1)
            : CGRect(x: 0, y: 0.125, width: 1, height: 0.75)
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return ScanRecognition.scores(request)
    }

    private static func segment(_ image: CGImage, pose: Pose) -> Segmentation? {
        guard let matrix = pose.intrinsics,
              matrix.count == 3,
              matrix.allSatisfy({ $0.count == 3 }),
              matrix[0][0] > 0,
              matrix[1][1] > 0 else {
            return nil
        }
        let width = image.width * 3 / 4
        let rect = CGRect(x: (image.width - width) / 2, y: 0, width: width, height: image.height)
        guard let crop = image.cropping(to: rect) else {
            return nil
        }
        do {
            guard let result = try ScanRecognition.segment(crop, direction: orientation(pose), mode: .recording) else {
                return nil
            }
            // Intrinsics refer to the original padded 1920 × 1080 recording.
            return Segmentation(
                right: pose.transform.prefix(3).map { $0[0] },
                lens: [matrix[0][0], matrix[1][1], matrix[0][2] - 240, matrix[1][2]].map { $0 / 22.5 },
                mask: result.mask,
                labels: result.labels,
            )
        } catch {
            NSLog("Skipping foreground mask at %@. %@", String(pose.tick), error.localizedDescription)
            return nil
        }
    }
}

#if os(macOS)

@main
struct AnalyzeScan {
    static func main() async throws {
        guard CommandLine.arguments.count == 2 else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        try await ScanVision.analyze(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
    }
}
#endif
