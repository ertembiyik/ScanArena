import UIKit

// MARK: - ScanBadge

final class ScanBadge: UIView {

    // MARK: Static Properties

    static let pinInset: CGFloat = 12

    // MARK: Properties

    var pinOnRight = false {
        didSet {
            if oldValue != pinOnRight {
                setNeedsLayout()
                setNeedsDisplay()
            }
        }
    }

    private let title = UILabel()
    private var mapped = false

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        title.font = ScanStyle.font(16)
        title.textColor = ScanStyle.cream
        title.adjustsFontSizeToFitWidth = true
        addSubview(title)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = CGRect(x: pinOnRight ? 11 : 26, y: 0, width: bounds.width - 37, height: bounds.height)
    }

    override func draw(_: CGRect) {
        let tint = mapped ? ScanStyle.mint : ScanStyle.gold
        let capsule = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: bounds.midY - 1)
        ScanStyle.ink.withAlphaComponent(0.94).setFill()
        capsule.fill()
        tint.setStroke()
        capsule.lineWidth = 1.5
        capsule.stroke()
        let pin = CGPoint(x: pinOnRight ? bounds.width - Self.pinInset : Self.pinInset, y: bounds.midY)
        let ring = UIBezierPath(ovalIn: CGRect(x: pin.x - 6, y: pin.y - 6, width: 12, height: 12))
        ring.lineWidth = 2
        ring.stroke()
        guard mapped else {
            return
        }
        tint.setFill()
        ring.fill()
        let check = UIBezierPath()
        check.move(to: CGPoint(x: pin.x - 3.5, y: pin.y))
        check.addLine(to: CGPoint(x: pin.x - 1, y: pin.y + 2.5))
        check.addLine(to: CGPoint(x: pin.x + 3.5, y: pin.y - 2.5))
        check.lineWidth = 2
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        ScanStyle.ink.setStroke()
        check.stroke()
    }

    // MARK: Functions

    func configure(name: String, confirmed: Bool) {
        let text = name.uppercased()
        guard title.text != text || mapped != confirmed else {
            return
        }
        title.text = text
        mapped = confirmed
        accessibilityLabel = name + (confirmed ? ", mapped" : ", seen once")
        bounds.size = CGSize(width: min(165, ceil(title.intrinsicContentSize.width) + 37), height: 30)
        setNeedsDisplay()
    }
}
