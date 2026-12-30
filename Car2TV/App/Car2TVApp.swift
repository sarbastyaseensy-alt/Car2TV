import SwiftUI
import UIKit
import CarPlay

@main
struct Car2TVApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryStore.shared
    @StateObject private var playback = PlaybackController.shared
    @StateObject private var mirror = MirrorStatusMonitor.shared
    @State private var importAlertMessage: String?
    @State private var importAlertTitle = "Playlist Import"

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(library)
                .environmentObject(playback)
                .environmentObject(mirror)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    Task { @MainActor in
                        let ok = await library.importPlaylist(fileURL: url)
                        if ok {
                            importAlertTitle = "Playlist Imported"
                            importAlertMessage = library.lastSuccessMessage ?? "Your M3U playlist has been added to Channels."
                        } else {
                            importAlertTitle = "Import Failed"
                            importAlertMessage = library.lastErrorMessage ?? "Could not import the selected file."
                        }
                    }
                }
                .alert(importAlertTitle, isPresented: Binding(
                    get: { importAlertMessage != nil },
                    set: { if !$0 { importAlertMessage = nil } }
                )) {
                    Button("OK", role: .cancel) { importAlertMessage = nil }
                } message: {
                    Text(importAlertMessage ?? "")
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(
                name: "CarPlay Configuration",
                sessionRole: connectingSceneSession.role
            )
            config.sceneClass = CPTemplateApplicationScene.self
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }

        let config = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        return config
    }
}

private struct MainTabView: View {
    @EnvironmentObject private var playback: PlaybackController
    @State private var selectedTab: Tab = .channels
    @State private var showFullPlayer = false

    enum Tab: Hashable {
        case channels
        case shortcuts
        case mirror
        case settings
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                ChannelsView {
                    showFullPlayer = true
                }
                .tabItem {
                    Label("Channels", systemImage: "tv.fill")
                }
                .tag(Tab.channels)

                ShortcutsView()
                    .tabItem {
                        Label("Shortcuts", systemImage: "globe")
                    }
                    .tag(Tab.shortcuts)

                MirrorView()
                    .tabItem {
                        Label("Mirror", systemImage: "rectangle.on.rectangle.angled")
                    }
                    .tag(Tab.mirror)

                SettingsView()
                    .tabItem {
                        Label("Playlists", systemImage: "slider.horizontal.3")
                    }
                    .tag(Tab.settings)
            }
            .tint(CarTheme.accent)

            if let channel = playback.currentChannel, !showFullPlayer {
                MiniPlayerBar(channel: channel) {
                    showFullPlayer = true
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 58)
            }
        }
        .fullScreenCover(isPresented: $showFullPlayer) {
            PlayerView()
                .environmentObject(playback)
                .environmentObject(LibraryStore.shared)
        }
    }
}
