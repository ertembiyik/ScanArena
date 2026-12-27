import ARKit
import AVFoundation
import UIKit

@_cdecl("scan_arena_initialize")
func scanArenaInitialize() {
    DispatchQueue.main.async {
        ScanBridge.start()
    }
}

// MARK: - ScanBridge

@MainActor
private final class ScanBridge {

    // MARK: Static Properties

    private static var current: ScanBridge?

    // MARK: Properties

    private let inbox = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var listener: DispatchSourceFileSystemObject?
    private var checkpoint: (folder: URL, scanner: ScanCaptureViewController)?
    private var request: Task<Void, Never>?

    // MARK: Static Functions

    static func start() {
        guard current == nil else {
            return
        }
        let bridge = ScanBridge()
        do {
            try bridge.listen()
            current = bridge
        } catch {
            NSLog("Scan setup failed: %@", error.localizedDescription)
        }
    }

    // MARK: Functions

    private func listen() throws {
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let descriptor = open(inbox.path(), O_EVTONLY)
        guard descriptor >= 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: .write,
            queue: .main,
        )
        source.setEventHandler { [weak self] in self?.receive() }
        source.setCancelHandler { close(descriptor) }
        source.activate()
        listener = source
        publishThermalState()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(thermalStateChanged(_:)),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
        )
        setenv("SCANARENA_INBOX", inbox.path(percentEncoded: false), 1)
    }

    @objc
    private nonisolated func thermalStateChanged(_: Notification) {
        publishThermalState()
    }

    private nonisolated func publishThermalState() {
        let state =
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: "nominal"
            case .fair: "fair"
            case .serious: "serious"
            case .critical: "critical"
            @unknown default: "unknown"
            }
        do {
            try state.write(to: inbox.appending(path: "thermal"), atomically: true, encoding: .utf8)
        } catch {
            NSLog("Could not publish thermal state: %@", error.localizedDescription)
        }
    }

    private func receive() {
        let manager = FileManager.default
        guard request == nil,
              let entries = try? manager.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil) else {
            return
        }
        if let job = entries.first(where: { $0.pathExtension == "vision" }) {
            request = Task { await analyze(job) }
            return
        }
        if let checkpoint {
            let marker = checkpoint.folder.deletingPathExtension().appendingPathExtension("resume")
            if FileManager.default.fileExists(atPath: marker.path()) {
                self.checkpoint = nil
                try? FileManager.default.removeItem(at: marker)
                let file = checkpoint.folder.appending(path: "aim")
                let aim = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                try? FileManager.default.removeItem(at: file)
                let coords = aim.split(separator: ",").compactMap { Float($0) }
                checkpoint.scanner.aim(at: coords.count == 2 ? SIMD2(coords[0], coords[1]) : nil)
                present(checkpoint.scanner, in: checkpoint.folder)
                return
            }
            if !FileManager.default.fileExists(atPath: checkpoint.folder.path()) {
                self.checkpoint = nil
            }
        }
        guard let folder = entries.first(where: { $0.pathExtension == "request" }) else {
            return
        }
        let active = folder.deletingPathExtension().appendingPathExtension("active")
        guard rename(folder.path(), active.path()) == 0 else {
            return
        }
        request = Task { await openScanner(in: active) }
    }

    private func analyze(_ job: URL) async {
        let manager = FileManager.default
        defer {
            request = nil
            if manager.fileExists(atPath: job.path) {
                try? manager.removeItem(at: job)
            } else {
                receive()
            }
        }
        do {
            let path = try String(contentsOf: job, encoding: .utf8)
            let folder = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let roots = [inbox, URL.documentsDirectory.appending(path: "maps")]
            guard roots.contains(where: {
                folder.path.hasPrefix($0.resolvingSymlinksInPath().path + "/")
            }) else {
                return
            }
            try await ScanVision.analyze(folder, marker: job)
        } catch {
            NSLog("Cannot analyze scan. %@", error.localizedDescription)
        }
    }

    private func openScanner(in folder: URL) async {
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh),
              ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) else {
            finish("unsupported", in: folder)
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            finish("denied", in: folder)
            return
        }
        let scanner = ScanCaptureViewController(mapDirectory: folder) { [weak self] url in
            self?.finish(url?.lastPathComponent ?? "cancelled", in: folder)
        }
        present(scanner, in: folder)
    }

    private func present(_ scanner: ScanCaptureViewController, in folder: URL) {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = windows.compactMap(\.keyWindow).first?.rootViewController,
              root.presentedViewController == nil else {
            finish("unavailable", in: folder)
            return
        }
        checkpoint = (folder, scanner)
        scanner.modalPresentationStyle = .fullScreen
        root.present(scanner, animated: true)
    }

    private func finish(_ result: String, in folder: URL) {
        request = nil
        if UUID(uuidString: result) == nil {
            checkpoint = nil
        }
        do {
            try result.write(to: folder.appending(path: "result"), atomically: true, encoding: .utf8)
        } catch {
            NSLog("Cannot return scan: %@", error.localizedDescription)
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
