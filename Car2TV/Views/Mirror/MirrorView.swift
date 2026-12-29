import SwiftUI
import ReplayKit

struct MirrorView: View {
    @EnvironmentObject private var mirror: MirrorStatusMonitor
    @EnvironmentObject private var playback: PlaybackController

    var body: some View {
        NavigationStack {
            ZStack {
                CarTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        ParkedSafetyBanner(isParkedConfirmed: $playback.isParkedConfirmed)

                        statusCard
                        receiverConfigCard
                        airPlayCard
                        carPlayNoticeCard
                    }
                    .padding(16)
                    .padding(.bottom, 100)
                }
            }
            .navigationTitle("Mirror Screen")
            .onAppear { mirror.startMonitoring() }
            .onDisappear { mirror.stopMonitoring() }
        }
    }

    private var statusCard: some View {
        VStack(spacing: 16) {
            HStack {
                Label(
                    mirror.state.isActive ? "Broadcast Active" : "Ready to Mirror",
                    systemImage: mirror.state.isActive ? "record.circle.fill" : "rectangle.on.rectangle.angled"
                )
                .font(.headline)
                .foregroundStyle(mirror.state.isActive ? CarTheme.liveRed : .white)

                Spacer()

                Text(mirror.state.phase.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(mirror.state.isActive ? CarTheme.liveRed.opacity(0.25) : CarTheme.surfaceElevated)
                    .foregroundStyle(mirror.state.isActive ? CarTheme.liveRed : CarTheme.textSecondary)
                    .clipShape(Capsule())
            }

            if let image = mirror.latestPreviewImage, mirror.state.isActive {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            HStack(spacing: 16) {
                statPill(title: "Frames", value: "\(mirror.state.frameCount)")
                statPill(title: "Resolution", value: mirror.state.resolution.isEmpty ? "—" : mirror.state.resolution)
            }

            if let err = mirror.state.lastError, !err.isEmpty {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(CarTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 10) {
                BroadcastPickerWrapper(preferredExtension: Car2TVConstants.broadcastExtensionBundleID)
                    .frame(width: 64, height: 64)
                    .background(mirror.state.isActive ? CarTheme.liveRed.opacity(0.2) : CarTheme.accent.opacity(0.2))
                    .clipShape(Circle())
                    .overlay(
                        Circle().stroke(mirror.state.isActive ? CarTheme.liveRed : CarTheme.accent, lineWidth: 2)
                    )

                Text(mirror.state.isActive
                     ? "Tap to stop ReplayKit screen broadcast"
                     : "Tap to start ReplayKit screen broadcast")
                    .font(.caption)
                    .foregroundStyle(CarTheme.textSecondary)
            }
            .padding(.top, 4)
        }
        .padding(18)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(CarTheme.border, lineWidth: 1))
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
            Text(title)
                .font(.caption2)
                .foregroundStyle(CarTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(CarTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var receiverConfigCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Optional LAN Receiver Endpoint")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Text("When set (e.g. http://192.168.1.50:8080/frame), the ReplayKit extension uploads throttled JPEG frames to your compatible receiver on the same Wi-Fi/hotspot.")
                .font(.caption)
                .foregroundStyle(CarTheme.textSecondary)
            TextField("http://receiver-ip:8080/frame", text: $mirror.receiverEndpoint)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(CarTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
        }
        .padding(16)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(CarTheme.border, lineWidth: 1))
    }

    private var airPlayCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "airplayvideo")
                .font(.title2)
                .foregroundStyle(CarTheme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("AirPlay Display Output")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Use AirPlay to stream compatible video to a TV or certified CarPlay video-in-car display.")
                    .font(.caption)
                    .foregroundStyle(CarTheme.textSecondary)
            }
            Spacer()
            AirPlayPickerButton()
                .frame(width: 34, height: 34)
        }
        .padding(16)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(CarTheme.border, lineWidth: 1))
    }

    private var carPlayNoticeCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundStyle(CarTheme.warning)
            Text("Important iOS Limitation: Full-screen mirroring over standard CarPlay is blocked by Apple (iOS 27.2+). Car2TV uses official ReplayKit broadcasting and AirPlay video only — it does not bypass Apple's CarPlay restrictions.")
                .font(.caption)
                .foregroundStyle(CarTheme.textSecondary)
        }
        .padding(14)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(CarTheme.warning.opacity(0.35), lineWidth: 1))
    }
}

private struct BroadcastPickerWrapper: UIViewRepresentable {
    let preferredExtension: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.imageView?.tintColor = .white
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
    }
}
