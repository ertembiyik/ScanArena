public import UIKit

public final class ArenaPlayViewController: UIViewController {

    // MARK: Properties

    private let inputView_ = PlayInputView()
    private let statusLabel = UILabel()
    private var arena: ArenaScene?
    private lazy var meshButton = UIButton(
        configuration: .gray(),
        primaryAction: UIAction(title: "Mesh") { [unowned self] _ in arena?.isMeshVisible.toggle() },
    )
    private var loadedScan: URL??

    // MARK: Lifecycle

    override public func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        statusLabel.textColor = .white
        view.addSubview(inputView_)
        view.addSubview(statusLabel)
        view.addSubview(meshButton)
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        // Reload when a newer scan has been saved since the last visit.
        let scan = ArenaGeometry.newestScan()
        guard loadedScan != .some(scan) else {
            return
        }
        loadedScan = .some(scan)
        Task { await load(scan: scan) }
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        arena?.view.frame = view.bounds
        inputView_.frame = view.bounds
        let safe = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 16, dy: 8)
        let size = statusLabel.sizeThatFits(safe.size)
        statusLabel.frame = CGRect(x: safe.minX, y: safe.minY, width: min(size.width, safe.width), height: size.height)
        let buttonSize = meshButton.sizeThatFits(safe.size)
        meshButton.frame = CGRect(
            x: safe.maxX - buttonSize.width,
            y: safe.minY,
            width: buttonSize.width,
            height: buttonSize.height,
        )
    }

    // MARK: Functions

    private func load(scan: URL?) async {
        arena?.view.removeFromSuperview()
        arena = nil
        do {
            let geometry = try scan.map(ArenaGeometry.load(scan:)) ?? .testRoom()
            let splat = scan.flatMap(ArenaGeometry.splat(forScan:))
            let arena = try await ArenaScene(geometry: geometry, splat: splat, input: inputView_)
            view.insertSubview(arena.view, at: 0)
            self.arena = arena
            let splatText = splat == nil ? "no splat" : "splat in \(arena.splatChunkCount) chunks"
            statusLabel.text = "\(scan?.lastPathComponent ?? "Test room") · \(geometry.indices.count / 3) triangles · \(splatText)"
        } catch {
            statusLabel.text = "Could not load map: \(error.localizedDescription)"
        }
        view.setNeedsLayout()
    }
}
