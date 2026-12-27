import UIKit
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanRadar

final class ScanRadar: UIView {

    // MARK: Properties

    var coverage = ScanSight() {
        didSet { setNeedsDisplay() }
    }

    var target: SIMD2<Float>? {
        didSet { setNeedsDisplay() }
    }

    var heading: CGFloat = 0 {
        didSet { setNeedsDisplay() }
    }

    private let mint = ScanStyle.mint
    private let mango = ScanStyle.gold

    // MARK: Overrides

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else {
            return
        }
        let radius = bounds.width / 2
        let scale = radius / 4.5
        context.translateBy(x: radius, y: radius)
        let rim = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius).insetBy(dx: 1, dy: 1)
        context.setFillColor(UIColor(red: 0.02, green: 0.09, blue: 0.19, alpha: 0.88).cgColor)
        context.fillEllipse(in: rim)
        context.setStrokeColor(mint.withAlphaComponent(0.6).cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: rim)
        context.addEllipse(in: rim.insetBy(dx: 2, dy: 2))
        context.clip()
        context.setStrokeColor(mint.withAlphaComponent(0.18).cgColor)
        context.setLineWidth(1)
        for ring in 1...3 {
            let size = CGFloat(ring) * scale
            context.strokeEllipse(in: CGRect(x: -size, y: -size, width: size * 2, height: size * 2))
        }
        context.saveGState()
        context.rotate(by: -heading)
        drawTiles(in: context, scale: scale)
        if let target {
            let delta = target - coverage.eye
            let distance = CGFloat((delta.x * delta.x + delta.y * delta.y).squareRoot())
            let factor = min(scale, (radius - 10) / max(0.01, distance))
            let spot = CGRect(x: CGFloat(delta.x) * factor - 6, y: CGFloat(delta.y) * factor - 6, width: 12, height: 12)
            context.setFillColor(mango.cgColor)
            context.fillEllipse(in: spot)
            context.setStrokeColor(UIColor.white.cgColor)
            context.strokeEllipse(in: spot.insetBy(dx: -2, dy: -2))
        }
        context.restoreGState()
        context.move(to: .zero)
        context.addArc(center: .zero, radius: radius, startAngle: -.pi * 0.7, endAngle: -.pi * 0.3, clockwise: false)
        context.setFillColor(UIColor.white.withAlphaComponent(0.16).cgColor)
        context.fillPath()
        context.move(to: CGPoint(x: 0, y: -10))
        context.addLine(to: CGPoint(x: 7, y: 7))
        context.addLine(to: CGPoint(x: 0, y: 4))
        context.addLine(to: CGPoint(x: -7, y: 7))
        context.closePath()
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(2)
        context.setFillColor(UIColor.white.cgColor)
        context.drawPath(using: .fillStroke)
    }

    // MARK: Functions

    private func drawTiles(in context: CGContext, scale: CGFloat) {
        let faint = ScanStyle.gold
        let tile = scale * CGFloat(ScanCoverage.spacing)
        for (cell, confirmed) in coverage.tiles {
            let offset = SIMD2<Float>(cell) * ScanCoverage.spacing - coverage.eye
            guard offset.x * offset.x + offset.y * offset.y < 23 else {
                continue
            }
            context.setFillColor((confirmed ? mint : faint).cgColor)
            context.fill(CGRect(
                x: CGFloat(offset.x) * scale,
                y: CGFloat(offset.y) * scale,
                width: tile - 0.28,
                height: tile - 0.28,
            ))
        }
    }
}
