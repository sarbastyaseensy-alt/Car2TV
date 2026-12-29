import SwiftUI
import AVKit

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: PlaybackController
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ZStack {
                    if playback.isAudioOnlyFallback {
                        audioOnlySurface
                    } else {
                        AVPlayerContainer(player: playback.player)
                            .ignoresSafeArea(edges: .horizontal)
                    }

                    if playback.isBuffering {
                        ProgressView("Buffering stream…")
                            .padding(16)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .tint(.white)
                            .foregroundStyle(.white)
                    }

                    if let error = playback.playbackError {
                        errorOverlay(error)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomControls
            }
        }
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.85))
            }

            if let channel = playback.currentChannel {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(channel.name)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        LiveBadge(isLive: channel.isLive)
                    }
                    Text(playback.isExternalPlaybackActive ? "AirPlay Video Active" : channel.groupTitle)
                        .font(.caption)
                        .foregroundStyle(playback.isExternalPlaybackActive ? CarTheme.success : CarTheme.textSecondary)
                }
            }

            Spacer()

            if let channel = playback.currentChannel {
                Button {
                    library.toggleFavorite(channel)
                } label: {
                    Image(systemName: library.isFavorite(channel) ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundStyle(library.isFavorite(channel) ? CarTheme.liveRed : .white)
                        .frame(width: 40, height: 40)
                }
            }

            AirPlayPickerButton()
                .frame(width: 32, height: 32)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.85))
    }

    private var audioOnlySurface: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(CarTheme.accent)
            Text("Audio-Only Fallback")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("Video is paused while driving or when the connected display does not allow video playback.")
                .font(.subheadline)
                .foregroundStyle(CarTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Button {
                playback.setVideoPlaybackAllowed(true)
            } label: {
                Text("Show Video (Parked Only)")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(CarTheme.surfaceElevated)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
        .padding()
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(CarTheme.warning)
            Text("Playback Error")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.caption)
                .foregroundStyle(CarTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if let channel = playback.currentChannel {
                Button("Retry") {
                    playback.play(channel, videoAllowed: !playback.isAudioOnlyFallback)
                }
                .buttonStyle(.borderedProminent)
                .tint(CarTheme.accent)
            }
        }
        .padding(24)
        .background(CarTheme.surface.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var bottomControls: some View {
        HStack(spacing: 28) {
            Button { playback.playPrevious() } label: {
                Image(systemName: "backward.end.fill").font(.title2)
            }

            Button { playback.seek(by: -15) } label: {
                Image(systemName: "gobackward.15").font(.title2)
            }
            .disabled(playback.duration <= 0)
            .opacity(playback.duration > 0 ? 1 : 0.35)

            Button { playback.togglePlayPause() } label: {
                Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(CarTheme.accent)
            }

            Button { playback.seek(by: 15) } label: {
                Image(systemName: "goforward.15").font(.title2)
            }
            .disabled(playback.duration <= 0)
            .opacity(playback.duration > 0 ? 1 : 0.35)

            Button { playback.playNext() } label: {
                Image(systemName: "forward.end.fill").font(.title2)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.9))
    }
}

private struct AVPlayerContainer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}
