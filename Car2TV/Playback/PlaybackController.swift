import Foundation
import AVFoundation
import MediaPlayer
import Combine

/// Unified media playback controller shared by SwiftUI and CarPlay.
/// Configures `.moviePlayback` audio session and external AirPlay video routing
/// required by Apple's official CarPlay video framework.
@MainActor
final class PlaybackController: ObservableObject {
    static let shared = PlaybackController()

    @Published private(set) var currentChannel: Channel?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var isAudioOnlyFallback: Bool = false
    @Published private(set) var isExternalPlaybackActive: Bool = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playbackError: String?
    @Published var isParkedConfirmed: Bool = false

    let player: AVPlayer = {
        let p = AVPlayer()
        p.allowsExternalPlayback = true
        p.usesExternalPlaybackWhileExternalScreenIsActive = true
        p.automaticallyWaitsToMinimizeStalling = true
        return p
    }()

    /// Queue used for next/previous hardware buttons on the steering wheel and CarPlay Now Playing.
    private var queue: [Channel] = []
    private var timeObserverToken: Any?
    private var cancellables = Set<AnyCancellable>()
    private var lastProgressSaveTime: Date = .distantPast

    init() {
        configureAudioSession()
        configureRemoteCommands()
        observePlayerState()
    }

    // MARK: - Public Controls

    func play(_ channel: Channel, in queue: [Channel]? = nil, videoAllowed: Bool = true) {
        if let queue, !queue.isEmpty {
            self.queue = queue
        } else if self.queue.isEmpty {
            self.queue = LibraryStore.shared.allChannels
        }

        configureAudioSession()
        playbackError = nil
        currentChannel = channel
        isAudioOnlyFallback = !videoAllowed
        isBuffering = true

        // Pass optional custom HTTP headers from `#EXTVLCOPT` lines when present.
        var headers: [String: String] = [:]
        if let userAgent = channel.userAgent, !userAgent.isEmpty {
            headers["User-Agent"] = userAgent
        }
        if let referrer = channel.referrer, !referrer.isEmpty {
            headers["Referer"] = referrer
        }

        let assetOptions: [String: Any]? = headers.isEmpty
            ? nil
            : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: channel.streamURL, options: assetOptions)
        let item = AVPlayerItem(asset: asset)

        // Observe item status / failure.
        cancellables.removeAll()
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.playbackError = nil
                    let secs = item.duration.seconds
                    self.duration = (secs.isFinite && secs > 0) ? secs : 0
                    self.updateNowPlayingInfo()
                case .failed:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.playbackError = item.error?.localizedDescription ?? "Stream failed to load."
                default:
                    break
                }
            }
            .store(in: &cancellables)

        player.replaceCurrentItem(with: item)
        attachTimeObserver()

        // Resume saved progress for non-live VOD content.
        if !channel.isLive, let saved = LibraryStore.shared.progress(for: channel.id), saved.positionSeconds > 5 {
            let resumeTime = CMTime(seconds: saved.positionSeconds, preferredTimescale: 600)
            let toleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
            player.seek(to: resumeTime, toleranceBefore: .zero, toleranceAfter: toleranceAfter)
        }

        player.play()
        isPlaying = true
        LibraryStore.shared.recordPlayed(channel)
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        configureAudioSession()
        if player.currentItem == nil, let currentChannel {
            play(currentChannel)
            return
        }
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = false
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(by seconds: Double) {
        guard duration > 0 else { return }
        let target = max(0, min(currentTime + seconds, duration))
        let cmTime = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: cmTime)
        currentTime = target
        updateNowPlayingInfo()
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        guard let currentChannel, let idx = queue.firstIndex(of: currentChannel) else {
            play(queue[0], in: queue, videoAllowed: !isAudioOnlyFallback)
            return
        }
        let next = queue[(idx + 1) % queue.count]
        play(next, in: queue, videoAllowed: !isAudioOnlyFallback)
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        guard let currentChannel, let idx = queue.firstIndex(of: currentChannel) else {
            play(queue[0], in: queue, videoAllowed: !isAudioOnlyFallback)
            return
        }
        let prev = queue[(idx - 1 + queue.count) % queue.count]
        play(prev, in: queue, videoAllowed: !isAudioOnlyFallback)
    }

    /// Called by CarPlay when the vehicle withdraws or restores parked video permission.
    /// Keeps audio playing seamlessly instead of stopping playback.
    func setVideoPlaybackAllowed(_ allowed: Bool) {
        isAudioOnlyFallback = !allowed
        updateNowPlayingInfo()
    }

    // MARK: - Audio Session & Observations

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // `.moviePlayback` is required so AirPlay video routing is permitted on CarPlay.
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            // Non-fatal in simulator or restricted environments.
        }
    }

    private func observePlayerState() {
        player.publisher(for: \.isExternalPlaybackActive)
            .receive(on: DispatchQueue.main)
            .assign(to: &$isExternalPlaybackActive)

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.updateNowPlayingInfo()
            }
            .store(in: &cancellables)
    }

    private func attachTimeObserver() {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }

        let interval = CMTime(seconds: 1, preferredTimescale: 2)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                self.currentTime = max(0, seconds)

                if let channel = self.currentChannel,
                   !channel.isLive,
                   self.duration > 10,
                   Date().timeIntervalSince(self.lastProgressSaveTime) > 5 {
                    self.lastProgressSaveTime = Date()
                    LibraryStore.shared.saveProgress(
                        for: channel.id,
                        position: self.currentTime,
                        duration: self.duration
                    )
                }
            }
        }
    }

    // MARK: - Now Playing & Hardware Controls

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(by: 15) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(by: -15) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let channel = currentChannel else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: channel.name,
            MPMediaItemPropertyArtist: isAudioOnlyFallback ? "\(channel.groupTitle) • Audio Only" : channel.groupTitle,
            MPNowPlayingInfoPropertyIsLiveStream: channel.isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime
        ]

        if duration > 0 && !channel.isLive {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
