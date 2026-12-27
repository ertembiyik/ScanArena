import ARKit
import Metal
import UIKit
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanCanvas

final class ScanCanvas: UIView {

    // MARK: Types

    private struct Uniforms {
        let uAxis: SIMD4<Float>
        let vAxis: SIMD4<Float>
        let calibration: SIMD4<Float>
        let pose: simd_float4x4
        let effects: SIMD4<Float>
    }

    /// Core Video's immutable texture wrappers must live until the GPU finishes reading the planes.
    private final class FrameTextures: @unchecked Sendable {

        // MARK: Properties

        let luma: CVMetalTexture
        let chroma: CVMetalTexture

        // MARK: Lifecycle

        init?(image: CVPixelBuffer, cache: CVMetalTextureCache) {
            func plane(_ index: Int, _ format: MTLPixelFormat) -> CVMetalTexture? {
                var result: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(
                    nil,
                    cache,
                    image,
                    nil,
                    format,
                    CVPixelBufferGetWidthOfPlane(image, index),
                    CVPixelBufferGetHeightOfPlane(
                        image,
                        index,
                    ),
                    index,
                    &result,
                )
                return result
            }
            guard CVPixelBufferGetPlaneCount(image) == 2,
                  let luma = plane(0, .r8Unorm),
                  let chroma = plane(1, .rg8Unorm) else {
                return nil
            }
            self.luma = luma
            self.chroma = chroma
        }
    }

    // MARK: Overridden Properties

    override static var layerClass: AnyClass {
        CAMetalLayer.self
    }

    // MARK: Properties

    private(set) var objectFrame: ScanObjects.Frame?

    private lazy var reward = UINotificationFeedbackGenerator(view: self)
    private var lastCount = 0
    private var rewardedCount = 0
    private var rewardTime = -Double.infinity
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let cache: CVMetalTextureCache
    private let masks: [MTLTexture]
    private var nextMask = 0
    private let slots = DispatchSemaphore(value: 2)
    private var lastTime = -Double.infinity

    // MARK: Lifecycle

    init?(device: MTLDevice?) {
        guard let device,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else {
            return nil
        }
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "scanVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "scanPaint")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let state = try? device.makeRenderPipelineState(descriptor: descriptor), let cache else {
            return nil
        }
        let format = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg16Float,
            width: 128,
            height: 96,
            mipmapped: false,
        )
        format.storageMode = .shared
        guard let first = device.makeTexture(descriptor: format),
              let last = device.makeTexture(descriptor: format) else {
            return nil
        }
        masks = [first, last]
        self.queue = queue
        self.cache = cache
        pipeline = state
        super.init(frame: .zero)
        guard let surface = layer as? CAMetalLayer else {
            return nil
        }
        surface.device = device
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let surface = layer as? CAMetalLayer else {
            return
        }
        surface.drawableSize = CGSize(width: bounds.width * 2, height: bounds.height * 2)
    }

    // MARK: Functions

    func show(_ frame: ARFrame, coverage: ScanCoverage.Snapshot, tracking: Bool) -> ScanSight? {
        guard frame.timestamp - lastTime >= 0.029, let scene = window?.windowScene, !bounds.isEmpty else {
            return nil
        }
        lastTime = frame.timestamp
        let orientation = scene.effectiveGeometry.interfaceOrientation
        let display: CGAffineTransform
        if #available(iOS 27.0, *) {
            let angle: CGFloat =
                switch orientation {
                case .landscapeLeft: 180
                case .portrait: 90
                case .portraitUpsideDown: 270
                default: 0
                }
            display = frame.displayTransform(viewRotationAngle: angle, viewportSize: bounds.size)
        } else {
            display = frame.displayTransform(for: orientation, viewportSize: bounds.size)
        }
        let matrix = frame.camera.intrinsics
        let size = frame.camera.imageResolution
        let calibration = SIMD4(matrix[0].x, matrix[1].y, matrix[2].x, matrix[2].y)
            / SIMD4(Float(size.width), Float(size.height), Float(size.width), Float(size.height))
        let lens = ScanSight.Lens(pose: frame.camera.transform, calibration: calibration, display: display)
        var buffers: ScanSight.Depth?
        if tracking, let depth = frame.sceneDepth, let confidence = depth.confidenceMap {
            buffers = ScanSight.Depth(map: depth.depthMap, confidence: confidence)
        }
        return render(
            frame.capturedImage,
            depth: buffers,
            lens: lens,
            coverage: coverage,
            time: frame.timestamp,
        )
    }

    func render(_ image: CVPixelBuffer,
                depth: ScanSight.Depth?,
                lens: ScanSight.Lens,
                coverage: ScanCoverage.Snapshot,
                time: TimeInterval) -> ScanSight? {
        guard slots.wait(timeout: .now()) == .success else {
            return nil
        }
        guard let textures = FrameTextures(image: image, cache: cache),
              let surface = layer as? CAMetalLayer,
              let command = queue.makeCommandBuffer(),
              let drawable = surface.nextDrawable() else {
            slots.signal()
            return nil
        }
        let mask = masks[nextMask]
        let sight = fill(mask, depth: depth, lens: lens, coverage: coverage)
        celebrate(coverage.confirmed, sight: sight, time: time)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            slots.signal()
            return nil
        }
        encode(encoder, textures: textures, mask: mask, lens: lens, time: time)
        command.present(drawable)
        command.addCompletedHandler { [textures, slots] _ in
            _ = withExtendedLifetime(textures) { slots.signal() }
        }
        nextMask = (nextMask + 1) % masks.count
        command.commit()
        return sight
    }

    private func fill(_ mask: MTLTexture,
                      depth: ScanSight.Depth?,
                      lens: ScanSight.Lens,
                      coverage: ScanCoverage.Snapshot) -> ScanSight {
        var pixels = [SIMD2<Float16>](repeating: .zero, count: mask.width * mask.height)
        var sight = ScanSight()
        if let depth {
            sight.read(depth, lens: lens, coverage: coverage, pixels: &pixels, width: mask.width)
        }
        objectFrame = sight.hasSignal ? ScanObjects.Frame(lens: lens, pixels: pixels, width: mask.width) : nil
        pixels.withUnsafeBytes {
            guard let start = $0.baseAddress else {
                return
            }
            mask.replace(
                region: MTLRegionMake2D(0, 0, mask.width, mask.height),
                mipmapLevel: 0,
                withBytes: start,
                bytesPerRow: mask.width * MemoryLayout<SIMD2<Float16>>.stride,
            )
        }
        return sight
    }

    private func celebrate(_ count: Int, sight: ScanSight, time: TimeInterval) {
        guard count != lastCount else {
            return
        }
        if count < lastCount {
            rewardedCount = 0
            rewardTime = -.infinity
        }
        lastCount = count
        // Revisiting the same surfaces must never earn another pulse.
        guard count - rewardedCount >= 25, sight.fraction > 0.45, time - rewardTime >= 2.5 else {
            return
        }
        rewardTime = time
        rewardedCount = count
        reward.notificationOccurred(.success)
    }

    private func encode(_ encoder: MTLRenderCommandEncoder,
                        textures: FrameTextures,
                        mask: MTLTexture,
                        lens: ScanSight.Lens,
                        time: TimeInterval) {
        let inverse = lens.display.inverted()
        let sweep = Float(min(1, (time - rewardTime) / 0.8)) * 1.5 - 0.25
        let width = max(1, bounds.width * 2)
        var uniforms = Uniforms(
            uAxis: SIMD4(Float(inverse.a), Float(inverse.c), Float(inverse.tx), 0),
            vAxis: SIMD4(Float(inverse.b), Float(inverse.d), Float(inverse.ty), 0),
            calibration: lens.calibration,
            pose: lens.pose,
            effects: SIMD4(sweep, 1 / Float(width), UIAccessibility.isReduceMotionEnabled ? 0 : 1, 0),
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(CVMetalTextureGetTexture(textures.luma), index: 0)
        encoder.setFragmentTexture(CVMetalTextureGetTexture(textures.chroma), index: 1)
        encoder.setFragmentTexture(mask, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
