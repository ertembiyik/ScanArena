import simd
import UIKit

/// Left half: a floating move stick. Right half: drag to look.
final class PlayInputView: UIView {

    // MARK: Types

    private enum Tuning {
        static let stickRadius: CGFloat = 60
    }

    // MARK: Properties

    /// x strafes right, y moves forward; each in -1...1.
    private(set) var move = SIMD2<Float>.zero

    private var moveTouch: UITouch?
    private var moveOrigin = CGPoint.zero
    private var lookTouch: UITouch?
    private var pendingLook = SIMD2<Float>.zero

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Overrides

    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        for touch in touches {
            let location = touch.location(in: self)
            if location.x < bounds.midX, moveTouch == nil {
                moveTouch = touch
                moveOrigin = location
            } else if location.x >= bounds.midX, lookTouch == nil {
                lookTouch = touch
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        for touch in touches {
            let location = touch.location(in: self)
            if touch === moveTouch {
                let offset = CGPoint(x: location.x - moveOrigin.x, y: location.y - moveOrigin.y)
                let scale = 1 / max(Tuning.stickRadius, hypot(offset.x, offset.y))
                move = SIMD2(Float(offset.x * scale), Float(-offset.y * scale))
            } else if touch === lookTouch {
                let previous = touch.previousLocation(in: self)
                pendingLook += SIMD2(Float(location.x - previous.x), Float(location.y - previous.y))
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) {
        release(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with _: UIEvent?) {
        release(touches)
    }

    // MARK: Functions

    /// Points dragged since the last call.
    func consumeLook() -> SIMD2<Float> {
        defer { pendingLook = .zero }
        return pendingLook
    }

    private func release(_ touches: Set<UITouch>) {
        for touch in touches {
            if touch === moveTouch {
                moveTouch = nil
                move = .zero
            } else if touch === lookTouch {
                lookTouch = nil
            }
        }
    }
}
