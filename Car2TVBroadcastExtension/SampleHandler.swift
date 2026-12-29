import ReplayKit
import CoreImage
import UIKit

/// ReplayKit Broadcast Upload Extension sample handler.
///
/// Captures screen sample buffers when the user taps the Broadcast Picker in `MirrorView`,
/// updates shared status + a downscaled preview thumbnail in the App Group, and optionally
/// forwards JPEG frames over HTTP POST to a user-configured LAN receiver endpoint.
final class SampleHandler: RPBroadcastSampleHandler {
    private let appGroupID = "group.com.example.car2tv"
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let uploadQueue = DispatchQueue(label: "com.example.car2tv.broadcast.upload")

    private var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    private var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    private var frameCount = 0
    private var lastFrameUploadedAt = Date.distantPast
    private var lastPreviewWrittenAt = Date.distantPast
    private let targetUploadInterval: TimeInterval = 0.25 // ~4 fps conservative default for extension memory limits
    private let targetPreviewInterval: TimeInterval = 1.0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        frameCount = 0
        defaults?.set("broadcasting", forKey: "mirror.status")
        defaults?.set(Date(), forKey: "mirror.startedAt")
        defaults?.set(0, forKey: "mirror.frameCount")
        defaults?.removeObject(forKey: "mirror.lastError")
    }

    override func broadcastPaused() {
        defaults?.set("paused", forKey: "mirror.status")
    }

    override func broadcastResumed() {
        defaults?.set("broadcasting", forKey: "mirror.status")
    }

    override func broadcastFinished() {
        defaults?.set("idle", forKey: "mirror.status")
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        frameCount += 1
        let now = Date()
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        if now.timeIntervalSince(lastPreviewWrittenAt) >= targetPreviewInterval {
            lastPreviewWrittenAt = now
            defaults?.set(frameCount, forKey: "mirror.frameCount")
            defaults?.set(now, forKey: "mirror.lastFrameAt")
            defaults?.set("\(width)x\(height)", forKey: "mirror.resolution")

            if let jpegData = makeJPEG(from: pixelBuffer, maxDimension: 640, quality: 0.45),
               let previewURL = containerURL?.appendingPathComponent("mirror_preview.jpg") {
                try? jpegData.write(to: previewURL, options: .atomic)
            }
        }

        guard let endpointString = defaults?.string(forKey: "mirror.endpoint"),
              !endpointString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let endpointURL = URL(string: endpointString),
              let scheme = endpointURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              now.timeIntervalSince(lastFrameUploadedAt) >= targetUploadInterval else {
            return
        }

        lastFrameUploadedAt = now
        guard let frameData = makeJPEG(from: pixelBuffer, maxDimension: 960, quality: 0.55) else {
            return
        }

        uploadQueue.async { [weak self] in
            var request = URLRequest(url: endpointURL, timeoutInterval: 3)
            request.httpMethod = "POST"
            request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
            request.httpBody = frameData

            URLSession.shared.dataTask(with: request) { _, _, error in
                if let error {
                    self?.defaults?.set(error.localizedDescription, forKey: "mirror.lastError")
                }
            }.resume()
        }
    }

    private func makeJPEG(from pixelBuffer: CVPixelBuffer, maxDimension: CGFloat, quality: CGFloat) -> Data? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        let largest = max(extent.width, extent.height)
        guard largest > 0 else { return nil }

        let scale = min(1.0, maxDimension / largest)
        let scaled = scale < 1.0
            ? ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : ciImage

        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
    }
}
