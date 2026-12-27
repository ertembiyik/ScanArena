import ARKit
import Metal
import RealityKit
public import UIKit
#if canImport(ScanRecordingKit)
import ScanRecordingKit
#endif

// MARK: - ScanCaptureViewController

public final class ScanCaptureViewController: UIViewController {

    // MARK: Properties

    private let model: ScanCaptureModel
    private let onFinish: ((URL?) -> Void)?
    private lazy var sceneView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    private let hud = ScanHUD()
    private let statusLabel = UILabel()
    private let statusBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let activityIndicator = UIActivityIndicatorView(style: .large)
    private lazy var actionButton = UIButton(
        configuration: .borderedProminent(),
        primaryAction: UIAction { [unowned self] _ in model.performAction() },
    )

    // MARK: Lifecycle

    public init(mapDirectory: URL? = nil, onFinish: ((URL?) -> Void)? = nil) {
        model = ScanCaptureModel(mapDirectory: mapDirectory)
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        if model.mapDirectory != nil, let canvas = ScanCanvas(device: MTLCreateSystemDefaultDevice()) {
            view.addSubview(canvas)
            model.canvas = canvas
        } else {
            sceneView.session = model.session
            view.addSubview(sceneView)
        }
        if model.mapDirectory != nil {
            view.backgroundColor = ScanStyle.ink
            hud.cancel.addAction(UIAction { [weak self] _ in self?.confirmDiscard() }, for: .touchUpInside)
            hud.nextButton.addAction(UIAction { [weak self] _ in self?.model.performAction() }, for: .touchUpInside)
            view.addSubview(hud)
        } else {
            sceneView.debugOptions = [.showSceneUnderstanding]
            statusLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
            statusLabel.textAlignment = .center
            statusBackground.clipsToBounds = true
            statusBackground.contentView.addSubview(statusLabel)
            view.addSubview(statusBackground)
            view.addSubview(actionButton)
        }
        view.addSubview(activityIndicator)
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        model.run()
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        model.pause()
    }

    override public func updateProperties() {
        super.updateProperties()

        if model.mapDirectory != nil {
            updateGame()
        } else {
            statusLabel.text = model.statusText
            actionButton.configuration?.title = model.actionTitle
            actionButton.isEnabled = model.isSupported
            actionButton.isHidden = model.isBusy
        }
        if model.isBusy {
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
        }
        view.setNeedsLayout()
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let canvas = model.canvas {
            canvas.frame = view.bounds
        } else {
            sceneView.frame = view.bounds
        }
        if model.mapDirectory != nil {
            hud.frame = view.bounds
            activityIndicator.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            return
        }

        let safe = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 16, dy: 16)
        let labelWidth = safe.width
        let labelSize = statusLabel.sizeThatFits(CGSize(width: labelWidth - 24, height: .greatestFiniteMagnitude))
        let statusSize = CGSize(width: min(labelSize.width + 24, labelWidth), height: labelSize.height + 16)
        statusBackground.frame = CGRect(
            x: safe.midX - statusSize.width / 2,
            y: safe.minY,
            width: statusSize.width,
            height: statusSize.height,
        )
        statusBackground.layer.cornerRadius = statusSize.height / 2
        statusLabel.frame = statusBackground.bounds.insetBy(dx: 12, dy: 8)

        let buttonSize = actionButton.sizeThatFits(safe.size)
        actionButton.frame = CGRect(
            x: safe.midX - buttonSize.width / 2,
            y: safe.maxY - buttonSize.height,
            width: buttonSize.width,
            height: buttonSize.height,
        )
        activityIndicator.center = actionButton.center
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    // MARK: Functions

    func aim(at target: SIMD2<Float>?) {
        model.target = target
    }

    private func updateGame() {
        let focus = model.focus
        hud.focus(on: focus?.name, at: focus?.point ?? .zero, confirmed: focus?.confirmed ?? false)
        switch model.phase {
        case .review(let writer):
            close(with: writer.directory)

        case .recording:
            let tracking = model.isTracking
            let ready = focus?.confirmed ?? model.goodAngle
            let title: ScanHUD.Mission = model.target == nil ? (ready ? .goodAngle : .scan) : .repair
            let tip = model.counts.keyframes == 0 ? "Hold still to get started" : "Look back at a spot you scanned"
            hud.radar.heading = model.heading
            hud.radar.target = model.target
            hud.display(
                tracking ? title : .tracking,
                hint: tracking ? model.guide : tip,
                sight: tracking && model.canvas != nil ? model.sight : nil,
                action: "NEXT",
                enabled: model.counts.keyframes > 0 && tracking,
            )

        case .failed:
            hud.display(
                .failed,
                hint: model.statusText,
                sight: nil,
                action: "TRY AGAIN",
                enabled: model.isSupported,
            )

        case .saving, .saved, .idle:
            hud.display(.scan, hint: model.statusText, sight: nil, action: nil, enabled: false)
        }
    }

    private func confirmDiscard() {
        let alert = UIAlertController(title: "Discard this scan?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep scanning", style: .cancel))
        alert.addAction(UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in
            self?.model.cancelMap()
            self?.close(with: nil)
        })
        present(alert, animated: true)
    }

    private func close(with directory: URL?) {
        guard let onFinish, !isBeingDismissed else {
            return
        }
        dismiss(animated: true) { onFinish(directory) }
    }

}
