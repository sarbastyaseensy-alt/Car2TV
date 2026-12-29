import SwiftUI
import AVKit

enum CarTheme {
    static let background = Color(hex: "0A0D12")
    static let surface = Color(hex: "141A24")
    static let surfaceElevated = Color(hex: "1D2635")
    static let border = Color.white.opacity(0.08)
    static let accent = Color(hex: "2E9EFA")
    static let liveRed = Color(hex: "FF453A")
    static let success = Color(hex: "30D158")
    static let warning = Color(hex: "FFD60A")
    static let textSecondary = Color.white.opacity(0.65)
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        } else {
            r = 0.18; g = 0.62; b = 0.98
        }
        self.init(red: r, green: g, blue: b)
    }
}

/// Native AirPlay route picker for sending video to a supported TV or CarPlay video-in-car head unit.
struct AirPlayPickerButton: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = UIColor(red: 0.18, green: 0.62, blue: 0.98, alpha: 1.0)
    var prioritizesVideoDevices: Bool = true

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = prioritizesVideoDevices
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
        uiView.prioritizesVideoDevices = prioritizesVideoDevices
    }
}

struct LiveBadge: View {
    let isLive: Bool

    var body: some View {
        Text(isLive ? "LIVE" : "VOD")
            .font(.caption2.weight(.bold))
            .tracking(0.6)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(isLive ? CarTheme.liveRed.opacity(0.9) : CarTheme.accent.opacity(0.25))
            .foregroundStyle(isLive ? .white : CarTheme.accent)
            .clipShape(Capsule())
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject private var playback: PlaybackController
    let channel: Channel
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(CarTheme.surfaceElevated)
                    .frame(width: 44, height: 32)
                    .overlay(
                        Image(systemName: channel.isLive ? "dot.radiowaves.left.and.right" : "play.rectangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(channel.isLive ? CarTheme.liveRed : CarTheme.accent)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(playback.isAudioOnlyFallback ? "Audio-only mode • \(channel.groupTitle)" : channel.groupTitle)
                        .font(.caption2)
                        .foregroundStyle(CarTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    playback.togglePlayPause()
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)

                Button {
                    playback.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CarTheme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .background(CarTheme.surface.opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(CarTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
    }
}

struct ParkedSafetyBanner: View {
    @Binding var isParkedConfirmed: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isParkedConfirmed ? "checkmark.shield.fill" : "parkingsign.circle.fill")
                .font(.title2)
                .foregroundStyle(isParkedConfirmed ? CarTheme.success : CarTheme.warning)

            VStack(alignment: .leading, spacing: 2) {
                Text(isParkedConfirmed ? "Parked Mode Active" : "Parked Viewing Only")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Never watch video while driving. Confirm you are safely parked before playing video.")
                    .font(.caption)
                    .foregroundStyle(CarTheme.textSecondary)
            }

            Spacer()

            Button(isParkedConfirmed ? "Reset" : "I'm Parked") {
                withAnimation(.spring(duration: 0.25)) {
                    isParkedConfirmed.toggle()
                }
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isParkedConfirmed ? CarTheme.surfaceElevated : CarTheme.warning)
            .foregroundStyle(isParkedConfirmed ? .white : .black)
            .clipShape(Capsule())
        }
        .padding(14)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isParkedConfirmed ? CarTheme.success.opacity(0.4) : CarTheme.warning.opacity(0.4), lineWidth: 1)
        )
    }
}
