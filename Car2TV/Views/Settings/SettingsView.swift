import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var showImportSheet = false

    var body: some View {
        NavigationStack {
            List {
                Section("Playlists") {
                    ForEach(library.playlists) { playlist in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(playlist.name)
                                        .font(.headline)
                                    if playlist.isBuiltIn {
                                        Text("DEMO")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(CarTheme.accent.opacity(0.2))
                                            .foregroundStyle(CarTheme.accent)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(playlist.channels.count) streams • Updated \(playlist.lastUpdated.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if playlist.sourceURL != nil {
                                Button {
                                    Task { await library.refreshPlaylist(playlist) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            library.deletePlaylist(library.playlists[index])
                        }
                    }

                    Button {
                        showImportSheet = true
                    } label: {
                        Label("Import M3U Playlist or Stream", systemImage: "plus.circle.fill")
                    }

                    Button {
                        library.restoreDemoPlaylist()
                    } label: {
                        Label("Restore Demo Test Streams", systemImage: "arrow.counterclockwise")
                    }
                }

                if let err = library.lastErrorMessage {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(CarTheme.liveRed)
                    }
                } else if let ok = library.lastSuccessMessage {
                    Section {
                        Label(ok, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CarTheme.success)
                    }
                }

                Section("CarPlay Entitlement Checklist") {
                    checklistRow(
                        title: "com.apple.developer.carplay-video",
                        detail: "Request from developer.apple.com/carplay (iOS 27+ parked video)"
                    )
                    checklistRow(
                        title: "com.apple.developer.carplay-audio",
                        detail: "Fallback so app works on standard CarPlay head units"
                    )
                    checklistRow(
                        title: "App Group ID",
                        detail: Car2TVConstants.appGroupIdentifier
                    )
                    checklistRow(
                        title: "Broadcast Extension",
                        detail: Car2TVConstants.broadcastExtensionBundleID
                    )
                }

                Section("Legal & Safety") {
                    Text("Car2TV is a media player scaffold only. It does not host or sell TV channels or IPTV subscriptions. Video playback on vehicle displays is strictly for parked viewing where supported by the vehicle and local law.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Playlists")
            .sheet(isPresented: $showImportSheet) {
                ImportPlaylistSheet()
                    .environmentObject(library)
            }
        }
    }

    private func checklistRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.monospaced().weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
