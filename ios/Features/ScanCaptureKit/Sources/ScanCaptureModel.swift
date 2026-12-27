import ARKit
import AVFoundation
import CoreImage
import Observation
import simd
import UIKit
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanCaptureModel

@MainActor
@Observable
final class ScanCaptureModel: NSObject, @preconcurrency ARSessionDelegate {

    // MARK: Types

    enum Phase {
        case idle
        case recording(ScanWriter)
        case saving
        case review(ScanWriter)
        case saved(ScanWriter.Summary)
        case failed(String)
    }

    private enum Tuning {
        static let keyframeDistance: Float = 0.2
        static let keyframeAngle: Float = 12 * .pi / 180
    }

    // MARK: Computed Properties

    var isSupported: Bool {
        ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
            && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    var isBusy: Bool {
        if case .saving = phase {
            true
        } else {
            false
        }
    }

    var actionTitle: String {
        if case .recording = phase {
            "Finish"
        } else {
            "Start scan"
        }
    }

    var statusText: String {
        switch phase {
        case .idle:
            "Ready"

        case .recording:
            "\(counts.keyframes) frames · \(counts.points) points" + (isTracking ? "" : " · tracking lost, slow down")

        case .saving, .review:
            mapDirectory == nil ? "Saving…" : "Checking your map…"

        case .saved(let summary):
            "Saved \(summary.directory.lastPathComponent): \(summary.keyframes) frames, "
                + "\(summary.points) points, \(summary.triangles) triangles"

        case .failed(let message):
            message
        }
    }

    // MARK: Properties

    let session = ARSession()
    let mapDirectory: URL?

    @ObservationIgnored weak var canvas: ScanCanvas?
    private(set) var sight = ScanSight()
    private(set) var focus: ScanObjects.Focus?
    private(set) var goodAngle = false
    private(set) var guide = "Aim at the floor"
    private(set) var heading: CGFloat = 0
    var target: SIMD2<Float>?
    private(set) var phase = Phase.idle
    private(set) var counts = ScanWriter.Counts()
    private(set) var isTracking = false

    @ObservationIgnored private var lastHint = -Double.infinity
    @ObservationIgnored private var firstView: SIMD2<Float>?
    @ObservationIgnored private var recordingID: UUID?
    @ObservationIgnored private var passStart = 0
    @ObservationIgnored private var lastHeading = -Double.infinity

    @ObservationIgnored private var lastKeyframe: simd_float4x4?
    @ObservationIgnored private var objects = ScanObjects()
    @ObservationIgnored private var surface: ScanSurface?
    @ObservationIgnored private var recognition: Task<Void, Never>?
    @ObservationIgnored private var lastRecognition = -Double.infinity

    // MARK: Lifecycle

    init(mapDirectory: URL? = nil) {
        self.mapDirectory = mapDirectory
        super.init()
    }

    // MARK: Functions

    func cancelMap() {
        guard mapDirectory != nil, !isBusy else {
            return
        }
        if case .recording(let writer) = phase {
            stopRecognition()
            writer.discardMap()
        }
        phase = .idle
    }

    func session(_: ARSession, didFailWithError error: Error) {
        guard mapDirectory != nil, !isBusy else {
            return
        }
        if case .recording = phase {
            cancelMap()
            phase = .failed(error.localizedDescription)
        }
    }

    func run() {
        guard isSupported else {
            phase = .failed("This iPhone has no LiDAR scanner.")
            return
        }
        session.delegate = self
        if case .review(let writer) = phase {
            passStart = counts.keyframes
            lastKeyframe = nil
            firstView = nil
            sight = ScanSight()
            goodAngle = false
            lastHint = -.infinity
            guide = "Look back at the room"
            isTracking = false
            phase = .recording(writer)
            session.run(makeConfiguration())
        } else if mapDirectory != nil {
            start()
        } else {
            session.run(makeConfiguration())
        }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// Leaving the screen ends a recording in progress so its keyframes are not lost.
    func pause() {
        if case .recording(let writer) = phase {
            finish(writer)
        }
        session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func performAction() {
        switch phase {
        case .recording(let writer):
            finish(writer)
        case .idle, .saved, .failed:
            start()
        case .saving, .review:
            break
        }
    }

    func session(_: ARSession, didUpdate frame: ARFrame) {
        let tracking =
            if case .normal = frame.camera.trackingState {
                true
            } else {
                false
            }
        if tracking != isTracking {
            isTracking = tracking
            if !tracking {
                stopRecognition()
                sight = ScanSight()
                goodAngle = false
            }
        }
        guard case .recording(let writer) = phase else {
            return
        }
        writer.recordVideo(frame, tracking: tracking)
        if let canvas {
            updateView(canvas, frame: frame, tracking: tracking)
        }
        guard tracking else {
            return
        }
        let transform = frame.camera.transform
        if mapDirectory != nil, frame.timestamp - lastHint > 0.45 {
            lastHint = frame.timestamp
            guide = guidance(transform)
        }
        if let last = lastKeyframe {
            let moved = simd_distance(transform.columns.3, last.columns.3)
            let cosine = simd_dot(simd_normalize(transform.columns.2), simd_normalize(last.columns.2))
            let turned = acos(min(max(cosine, -1), 1))
            guard moved > Tuning.keyframeDistance || turned > Tuning.keyframeAngle else {
                return
            }
        }
        if writer.add(frame) {
            lastKeyframe = transform
        }
    }

    /// Exposure and white balance drifting between keyframes is the largest quality loss in phone scans.
    private func setCameraLocked(_ locked: Bool) {
        guard let device = ARWorldTrackingConfiguration.configurableCaptureDeviceForPrimaryCamera,
              (try? device.lockForConfiguration()) != nil else {
            return
        }
        defer { device.unlockForConfiguration() }
        let exposure = locked ? AVCaptureDevice.ExposureMode.locked : .continuousAutoExposure
        if device.isExposureModeSupported(exposure) {
            device.exposureMode = exposure
        }
        let whiteBalance = locked ? AVCaptureDevice.WhiteBalanceMode.locked : .continuousAutoWhiteBalance
        if device.isWhiteBalanceModeSupported(whiteBalance) {
            device.whiteBalanceMode = whiteBalance
        }
    }

    private func start() {
        stopRecognition()
        objects = ScanObjects()
        target = nil
        passStart = 0
        firstView = nil
        sight = ScanSight()
        goodAngle = false
        lastHint = -.infinity
        guide = "Aim at the floor"
        do {
            let id = UUID()
            recordingID = id
            let destination = mapDirectory?.appending(path: id.uuidString)
            let writer = try ScanWriter(mapDirectory: destination) { [weak self] counts in
                Task { @MainActor in
                    guard let self, self.recordingID == id, case .recording = self.phase else {
                        return
                    }
                    self.counts = counts
                }
            }
            // A fresh world origin per scan keeps the mesh and keyframes in one frame of reference.
            let reset: ARSession.RunOptions = [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction]
            session.run(makeConfiguration(), options: reset)
            if mapDirectory == nil {
                setCameraLocked(true)
            }
            counts = ScanWriter.Counts()
            lastKeyframe = nil
            isTracking = false
            phase = .recording(writer)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func finish(_ writer: ScanWriter) {
        let mesh = ScanMesh(anchors: session.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? [])
        if mapDirectory != nil, mesh.triangleCount == 0 {
            guide = "Look down and sweep the floor slowly"
            lastHint = (session.currentFrame?.timestamp ?? 0) + 3
            return
        }
        stopRecognition()
        phase = .saving
        if mapDirectory == nil {
            setCameraLocked(false)
        } else {
            session.pause()
        }
        Task {
            do {
                let summary = try await writer.finish(mesh: mesh)
                if mapDirectory != nil {
                    do {
                        try await objects.save(in: summary.directory)
                    } catch {
                        NSLog("Scan kept without live object labels. %@", error.localizedDescription)
                    }
                }
                phase = mapDirectory == nil ? .saved(summary) : .review(writer)
            } catch {
                writer.discardMap()
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

extension ScanCaptureModel {
    private func makeConfiguration() -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        if mapDirectory != nil, ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            configuration.sceneReconstruction = .meshWithClassification
        } else {
            configuration.sceneReconstruction = .mesh
        }
        configuration.frameSemantics = [.sceneDepth]
        configuration.environmentTexturing = .none
        return configuration
    }

    private func updateView(_ canvas: ScanCanvas, frame: ARFrame, tracking: Bool) {
        guard let view = canvas.show(frame, coverage: counts.coverage, tracking: tracking),
              frame.timestamp - lastHeading > 0.08 else {
            return
        }
        lastHeading = frame.timestamp
        sight = view
        if tracking, let depth = canvas.objectFrame {
            recognize(frame, depth: depth)
        } else {
            focus = nil
        }
        goodAngle = view.fraction > (goodAngle ? 0.5 : 0.65)
        let axis = frame.camera.transform.columns.2
        if axis.x * axis.x + axis.z * axis.z > 0.04 {
            heading = CGFloat(atan2(-axis.x, axis.z))
        }
    }

    private func stopRecognition() {
        recognition?.cancel()
        recognition = nil
        lastRecognition = -.infinity
        focus = nil
        surface = nil
    }

    private func recognize(_ frame: ARFrame, depth: ScanObjects.Frame) {
        let time = frame.timestamp
        let object = objects.focus(in: depth, at: time)
        if time - lastRecognition > 1.8 || object != nil {
            surface = nil
        }
        focus = target == nil ? object ?? surface?.focus(in: depth, coverage: counts.coverage) : nil
        guard recognition == nil,
              time - lastRecognition >= 0.65,
              abs(frame.camera.transform.columns.2.y) < 0.8,
              ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
            return
        }
        lastRecognition = time
        let image = CIImage(cvPixelBuffer: frame.capturedImage)
        let aim = object == nil ? depth.aim : nil
        let anchors = aim != nil ? frame.anchors.compactMap { $0 as? ARMeshAnchor } : []
        recognition = Task(priority: .utility) { [weak self] in
            let samples = await depth.recognize(image)
            var next: ScanSurface?
            if !Task.isCancelled, let aim {
                next = await ScanSurface.identify(near: aim, anchors: anchors)
            }
            guard !Task.isCancelled, let self else {
                return
            }
            recognition = nil
            objects.observe(samples, at: time)
            if let previous = surface,
               let next,
               previous.name == next.name,
               simd_distance(previous.point, next.point) < 0.35,
               depth.project(previous.point) != nil {
                return
            }
            surface = next
        }
    }

    private func guidance(_ pose: simd_float4x4) -> String {
        let axis = pose.columns.2
        if let target {
            let position = pose.columns.3
            let offset = target - SIMD2(position.x, position.z)
            let distance = simd_length(offset)
            let forward = SIMD2(-axis.x, -axis.z)
            let cross = forward.x * offset.y - forward.y * offset.x
            let angle = atan2(cross, simd_dot(forward, offset))
            if distance > 0.55, abs(angle) > 0.42 {
                return angle > 0 ? "Turn right to find the spot" : "Turn left to find the spot"
            }
            if distance > 2.6 {
                return "Spot ahead · Move closer if the way is clear"
            }
            if axis.y < 0.2 {
                return "Point down at the spot"
            }
            guard counts.keyframes > passStart, counts.coverage.saw(target) else {
                return "Sweep across the yellow spot"
            }
            let here = counts.coverage.eye
            guard let firstView else {
                firstView = here
                return "Sweep the spot slowly from side to side"
            }
            if !ScanCoverage.isNewAngle(from: firstView, to: here, around: target) {
                return "Show the spot from another side"
            }
            lastHint += 2
            self.target = nil
            return "Tap Next to check this spot"
        }
        return overview(pitch: axis.y)
    }

    private func overview(pitch: Float) -> String {
        guard counts.keyframes > 1 else {
            return "Start with a slow sweep of the floor"
        }
        guard canvas != nil else {
            return "Sweep the room from both sides"
        }
        guard sight.hasSignal else {
            return "Aim at a nearby wall or floor"
        }
        if pitch > 0.78 {
            return "Tilt up to catch the walls"
        }
        if let focus, !focus.confirmed {
            return "View the \(focus.name) from the side"
        }
        if goodAngle {
            return "Find a new corner or tap Next"
        }
        if sight.sampled * 2 < sight.total {
            return "Sweep slowly across this area"
        }
        return sight.secondLook
    }
}
