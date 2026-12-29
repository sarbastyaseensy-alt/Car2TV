import Foundation
import Combine
import UIKit

/// Observes the ReplayKit Broadcast Upload Extension state via shared App Group defaults.
@MainActor
final class MirrorStatusMonitor: ObservableObject {
    static let shared = MirrorStatusMonitor()

    @Published private(set) var state = MirrorSessionState()
    @Published private(set) var latestPreviewImage: UIImage?
    @Published var receiverEndpoint: String {
        didSet {
            Car2TVConstants.sharedDefaults.set(receiverEndpoint, forKey: Car2TVConstants.SharedKeys.mirrorEndpoint)
        }
    }

    private var timer: Timer?

    init() {
        self.receiverEndpoint = Car2TVConstants.sharedDefaults.string(forKey: Car2TVConstants.SharedKeys.mirrorEndpoint) ?? ""
        refresh()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let defaults = Car2TVConstants.sharedDefaults
        let rawPhase = defaults.string(forKey: Car2TVConstants.SharedKeys.mirrorStatus) ?? MirrorSessionState.Phase.idle.rawValue
        let phase = MirrorSessionState.Phase(rawValue: rawPhase) ?? .idle
        let startedAt = defaults.object(forKey: Car2TVConstants.SharedKeys.mirrorStartedAt) as? Date
        let lastFrameAt = defaults.object(forKey: Car2TVConstants.SharedKeys.mirrorLastFrameAt) as? Date
        let frameCount = defaults.integer(forKey: Car2TVConstants.SharedKeys.mirrorFrameCount)
        let resolution = defaults.string(forKey: Car2TVConstants.SharedKeys.mirrorResolution) ?? ""
        let lastError = defaults.string(forKey: Car2TVConstants.SharedKeys.mirrorLastError)
        let endpoint = defaults.string(forKey: Car2TVConstants.SharedKeys.mirrorEndpoint) ?? receiverEndpoint

        state = MirrorSessionState(
            phase: phase,
            endpoint: endpoint,
            startedAt: startedAt,
            lastFrameAt: lastFrameAt,
            frameCount: frameCount,
            resolution: resolution,
            lastError: lastError
        )

        if let container = Car2TVConstants.sharedContainerURL {
            let previewURL = container.appendingPathComponent(Car2TVConstants.SharedKeys.mirrorPreviewJPEG)
            if let data = try? Data(contentsOf: previewURL), let image = UIImage(data: data) {
                latestPreviewImage = image
            }
        }
    }
}
