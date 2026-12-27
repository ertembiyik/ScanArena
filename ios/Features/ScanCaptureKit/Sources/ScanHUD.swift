import UIKit

// MARK: - ScanStyle

enum ScanStyle {
    static let ink = UIColor(red: 0.043, green: 0.141, blue: 0.247, alpha: 1)
    static let mint = UIColor(red: 0.396, green: 1, blue: 0.918, alpha: 1)
    static let gold = UIColor(red: 1, green: 0.808, blue: 0.216, alpha: 1)
    static let cream = UIColor(red: 1, green: 0.976, blue: 0.91, alpha: 1)

    static func font(_ size: CGFloat) -> UIFont {
        UIFont(name: "LilitaOne", size: size) ?? .systemFont(ofSize: size, weight: .heavy)
    }
}

// MARK: - ScanButton

final class ScanButton: UIButton {

    // MARK: Overridden Properties

    override var isHighlighted: Bool {
        didSet { setNeedsLayout() }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.65 }
    }

    // MARK: Properties

    private let face = UIView()
    private let shine = UIView()
    private let primary: Bool

    // MARK: Lifecycle

    init(primary: Bool) {
        self.primary = primary
        super.init(frame: .zero)
        backgroundColor = primary ? UIColor(red: 0.91, green: 0.48, blue: 0.067, alpha: 1) : ScanStyle.ink
        layer.borderColor = ScanStyle.ink.cgColor
        layer.borderWidth = 3
        layer.cornerRadius = 17
        face.isUserInteractionEnabled = false
        face.backgroundColor = primary ? ScanStyle.gold : ScanStyle.ink
        face.layer.cornerRadius = 14
        insertSubview(face, at: 0)
        shine.backgroundColor = UIColor(red: 1, green: 0.96, blue: 0.6, alpha: 1)
        shine.isHidden = !primary
        shine.layer.cornerRadius = 1
        face.addSubview(shine)
        titleLabel?.font = ScanStyle.font(primary ? 26 : 17)
        titleLabel?.adjustsFontSizeToFitWidth = true
        setTitleColor(primary ? ScanStyle.ink : ScanStyle.mint, for: .normal)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()
        let lift: CGFloat = primary && !isHighlighted ? 5 : 0
        face.frame = bounds.insetBy(dx: 3, dy: 3)
        face.frame.size.height -= lift
        shine.frame = CGRect(x: 15, y: 2, width: max(0, face.bounds.width - 30), height: 2)
        titleLabel?.frame = face.frame.insetBy(dx: 8, dy: 0)
        titleLabel?.textAlignment = .center
        face.alpha = isHighlighted ? 0.8 : 1
    }
}

// MARK: - ScanHUD

final class ScanHUD: UIView {

    // MARK: Types

    enum Mission: String {
        case scan = "ROOM SCAN"
        case goodAngle = "NICE ANGLE!"
        case repair = "RESCAN SPOT"
        case tracking = "FINDING POSITION"
        case failed = "SCAN PAUSED"
    }

    // MARK: Properties

    let cancel = ScanButton(primary: false)
    let nextButton = ScanButton(primary: true)
    let radar = ScanRadar()

    private let panel = UIView()
    private let mission = UILabel()
    private let instruction = UILabel()
    private let legend = UIView()
    private let key = UILabel()
    private let track = UIView()
    private let seen = UIView()
    private let mapped = UIView()
    private let badge = ScanBadge()
    private var focusPoint: CGPoint?
    private var sample: CGFloat = 0
    private var fraction: CGFloat = 0

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        for card in [panel, legend] {
            card.backgroundColor = ScanStyle.ink.withAlphaComponent(0.94)
            card.layer.cornerRadius = 18
            addSubview(card)
        }
        for label in [mission, instruction, key] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.72
            label.textColor = ScanStyle.mint
            label.font = ScanStyle.font(15)
        }
        instruction.textColor = ScanStyle.cream
        instruction.font = ScanStyle.font(23)
        instruction.numberOfLines = 2
        panel.addSubview(mission)
        panel.addSubview(instruction)
        let text = NSMutableAttributedString(string: "SEEN ONCE", attributes: [.foregroundColor: ScanStyle.gold])
        text.append(NSAttributedString(string: "    MAPPED", attributes: [.foregroundColor: ScanStyle.mint]))
        key.attributedText = text
        legend.addSubview(key)
        track.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        track.layer.cornerRadius = 4
        track.clipsToBounds = true
        legend.addSubview(track)
        seen.backgroundColor = ScanStyle.gold
        mapped.backgroundColor = ScanStyle.mint
        track.addSubview(seen)
        track.addSubview(mapped)
        radar.isOpaque = false
        radar.isUserInteractionEnabled = false
        addSubview(radar)
        cancel.setTitle("CANCEL", for: .normal)
        addSubview(cancel)
        addSubview(nextButton)
        addSubview(badge)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: safeAreaInsets).insetBy(dx: 12, dy: 12)
        let compact = safe.width < 635
        let exitWidth: CGFloat = compact ? 84 : 102
        cancel.frame = CGRect(x: safe.minX, y: safe.minY, width: exitWidth, height: 44)
        let cardWidth = min(380, safe.width - 2 * (exitWidth + 8))
        panel.frame = CGRect(x: safe.midX - cardWidth / 2, y: safe.minY, width: cardWidth, height: 72)
        mission.frame = CGRect(x: 10, y: 7, width: cardWidth - 20, height: 18)
        instruction.frame = CGRect(x: 10, y: 24, width: cardWidth - 20, height: 43)
        let diameter = min(118, safe.height * 0.34, safe.width * 0.19)
        radar.frame = CGRect(x: safe.minX, y: safe.maxY - diameter, width: diameter, height: diameter)
        let width: CGFloat = compact ? 128 : 160
        nextButton.frame = CGRect(x: safe.maxX - width, y: safe.maxY - 60, width: width, height: 60)
        let span = min(196, nextButton.frame.minX - radar.frame.maxX - 20)
        legend.frame = CGRect(x: radar.frame.maxX + 8, y: safe.maxY - 54, width: span, height: 54)
        key.frame = CGRect(x: 8, y: 7, width: span - 16, height: 20)
        track.frame = CGRect(x: 16, y: 33, width: span - 32, height: 8)
        seen.frame = track.bounds
        seen.frame.size.width *= sample
        mapped.frame = track.bounds
        mapped.frame.size.width *= fraction
        mapped.frame.origin.x = seen.frame.width - mapped.frame.width
        placeBadge()
    }

    // MARK: Functions

    func focus(on name: String?, at point: CGPoint, confirmed: Bool) {
        guard let name, !name.isEmpty, CGRect(x: 0, y: 0, width: 1, height: 1).contains(point) else {
            focusPoint = nil
            badge.isHidden = true
            return
        }
        focusPoint = point
        badge.configure(name: name, confirmed: confirmed)
        placeBadge()
    }

    func display(_ title: Mission, hint: String, sight: ScanSight?, action: String?, enabled: Bool) {
        mission.text = title.rawValue
        mission.textColor = title == .goodAngle ? ScanStyle.gold : ScanStyle.mint
        instruction.text = hint
        nextButton.setTitle(action, for: .normal)
        nextButton.isHidden = action == nil
        nextButton.isEnabled = enabled
        cancel.isEnabled = action != nil
        radar.isHidden = sight == nil
        legend.isHidden = sight == nil
        radar.coverage = sight ?? ScanSight()
        fraction = CGFloat(sight?.fraction ?? 0)
        sample = CGFloat(sight?.sampled ?? 0) / CGFloat(max(1, sight?.total ?? 0))
        legend.isAccessibilityElement = true
        let once = Int((sample - fraction) * 100)
        legend.accessibilityLabel = "In view, \(once) percent seen once, \(Int(fraction * 100)) percent mapped"
        setNeedsLayout()
    }

    private func placeBadge() {
        guard let focusPoint else {
            return
        }
        let pin = CGPoint(x: focusPoint.x * bounds.width, y: focusPoint.y * bounds.height)
        let area = bounds.inset(by: safeAreaInsets).insetBy(dx: 6, dy: 6)
        let obstacles = [panel, radar, legend, cancel, nextButton]
        for direction: CGFloat in [1, -1] {
            let center = CGPoint(x: pin.x + direction * (badge.bounds.width / 2 - ScanBadge.pinInset), y: pin.y)
            let frame = badge.bounds.offsetBy(
                dx: center.x - badge.bounds.midX,
                dy: center.y - badge.bounds.midY,
            )
            guard area.contains(frame),
                  !obstacles.contains(where: { !$0.isHidden && $0.frame.insetBy(dx: -8, dy: -8).intersects(frame) }) else {
                continue
            }
            badge.pinOnRight = direction < 0
            badge.center = center
            badge.isHidden = false
            return
        }
        badge.isHidden = true
    }

}
