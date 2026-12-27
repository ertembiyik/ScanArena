import CoreGraphics
import Foundation
import simd
import Testing
@testable import ScanCaptureKit

struct ScanObjectsTests {
    @Test
    func `confirm only with parallax`() {
        var objects = ScanObjects()
        let first = frame()
        let next = frame(eye: 0.6)
        let hits = first.samples(subject())
        objects.observe(hits, at: 0)
        objects.observe(hits, at: 1)
        #expect(objects.focus(in: first, at: 1)?.confirmed == false)
        #expect(objects.focus(in: first, at: 5) == nil)
        objects.observe(next.samples(subject(eye: 0.6)), at: 6)
        #expect(objects.focus(in: next, at: 6)?.confirmed == true)
        #expect(objects.focus(in: first, at: 80)?.confirmed == true)
    }

    @Test
    func `hide when occluded or missing`() {
        var objects = ScanObjects()
        let first = frame()
        objects.observe(first.samples(subject()), at: 0)
        #expect(objects.focus(in: first, at: 1)?.name == "sofa")
        for z: Float in [0, 1, 3] {
            #expect(objects.focus(in: frame(depth: z), at: 1) == nil)
        }
    }

    @Test
    func `reject unreliable evidence`() {
        var objects = ScanObjects()
        let first = frame()
        objects.observe(first.samples(subject(score: 0.28)), at: 0)
        #expect(objects.focus(in: first, at: 0) == nil)
        #expect(frame(depth: 0).samples(subject()).isEmpty)
        #expect(first.samples(.init(mask: Data(count: 40), labels: ["1": ["chair": 1]])).isEmpty)
    }

    @Test
    func `separate nearby objects`() {
        var objects = ScanObjects()
        let first = frame()
        let other = frame(eye: 1.2)
        objects.observe(first.samples(subject()), at: 0)
        objects.observe(other.samples(subject()), at: 1)
        #expect(objects.focus(in: other, at: 1)?.confirmed == false)
    }

    private func frame(eye: Float = 0, depth: Float = 2) -> ScanObjects.Frame {
        var pose = matrix_identity_float4x4
        pose.columns.3.x = eye
        let lens = ScanLens(pose: pose, calibration: SIMD4(0.8, 1, 0.5, 0.5), display: .identity)
        let pixels = Array(repeating: SIMD2<Float16>(Float16(depth), 0), count: 64 * 48)
        return ScanObjects.Frame(lens: lens, pixels: pixels, width: 64)
    }

    private func subject(eye: Float = 0, score: Float = 0.7) -> ScanRecognition.Result {
        var mask = Data(count: 64 * 48)
        let center = 32 - Int(eye * 64 * 0.8 / 2)
        for y in 18...30 {
            for x in (center - 9)...(center + 9) {
                mask[y * 64 + x] = 1
            }
        }
        return ScanRecognition.Result(mask: mask, labels: ["1": ["sofa": score]])
    }
}
