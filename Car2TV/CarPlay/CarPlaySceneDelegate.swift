import CarPlay
import Combine
import UIKit

/// Official CarPlay template scene delegate.
///
/// Entitlement requirements:
/// - `com.apple.developer.carplay-video` (iOS 27+): Enables video browsing UI and
///   AirPlay video playback while parked on vehicles supporting video-in-car.
/// - `com.apple.developer.carplay-audio`: Allows the app to appear on standard
///   CarPlay head units and gracefully degrade to audio-only playback.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var sessionConfiguration: CPSessionConfiguration?
    private var cancellables = Set<AnyCancellable>()
    private var supportsVideoPlayback: Bool = false
    private var tabBarTemplate: CPTabBarTemplate?

    // MARK: - CPTemplateApplicationSceneDelegate

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController

        let config = CPSessionConfiguration(delegate: self)
        self.sessionConfiguration = config
        self.supportsVideoPlayback = Self.checkVideoSupport(config)

        Task { @MainActor in
            PlaybackController.shared.setVideoPlaybackAllowed(self.supportsVideoPlayback)
            self.configureNowPlayingTemplate()
            self.installRootTemplate()
            self.observeLibraryChanges()
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        cancellables.removeAll()
        CPNowPlayingTemplate.shared.remove(self)
        self.interfaceController = nil
        self.sessionConfiguration = nil
        self.tabBarTemplate = nil
    }

    // MARK: - Root Template & Tabs

    @MainActor
    private func installRootTemplate() {
        guard let interfaceController else { return }
        let tabs = buildTabs()
        guard !tabs.isEmpty else { return } // CPTabBarTemplate crashes/bounces if empty.

        let root = CPTabBarTemplate(templates: tabs)
        self.tabBarTemplate = root
        interfaceController.setRootTemplate(root, animated: true, completion: nil)
    }

    @MainActor
    private func refreshTabContents() {
        // IMPORTANT: Do NOT call `setRootTemplate` while video may be playing —
        // resetting the root template dismisses iOS's system CarPlay video player.
        guard let tabBarTemplate else {
            installRootTemplate()
            return
        }
        tabBarTemplate.updateTemplates(buildTabs())
    }

    @MainActor
    private func buildTabs() -> [CPTemplate] {
        let store = LibraryStore.shared
        var tabs: [CPTemplate] = []

        let channelsTab = makeChannelListTemplate(
            title: supportsVideoPlayback ? "Channels" : "Streams",
            systemImage: supportsVideoPlayback ? "tv" : "antenna.radiowaves.left.and.right",
            channels: store.allChannels
        )
        tabs.append(channelsTab)

        let favoritesTab = makeChannelListTemplate(
            title: "Favorites",
            systemImage: "heart.fill",
            channels: store.favoriteChannels
        )
        tabs.append(favoritesTab)

        let categoriesTab = makeCategoriesTemplate(store: store)
        tabs.append(categoriesTab)

        if !store.recentChannels.isEmpty {
            let recentsTab = makeChannelListTemplate(
                title: "Recents",
                systemImage: "clock.fill",
                channels: store.recentChannels
            )
            tabs.append(recentsTab)
        }

        // CarPlay caps tab bars at 5 tabs (4 on some vehicles/layouts); keep safe max of 4.
        return Array(tabs.prefix(4))
    }

    @MainActor
    private func makeChannelListTemplate(
        title: String,
        systemImage: String,
        channels: [Channel]
    ) -> CPListTemplate {
        let maxItems = min(channels.count, CPListTemplate.maximumItemCount)
        let limitedChannels = Array(channels.prefix(maxItems))

        let items: [CPListItem] = limitedChannels.map { channel in
            let statusSuffix = channel.isLive ? "LIVE" : "VOD"
            let modeSuffix = supportsVideoPlayback ? "" : " • Audio"
            let item = CPListItem(
                text: channel.name,
                detailText: "\(channel.groupTitle) • \(statusSuffix)\(modeSuffix)"
            )
            item.accessoryType = .none
            item.isExplicitContent = false

            if let icon = UIImage(systemName: channel.isLive ? "dot.radiowaves.left.and.right" : "play.rectangle.fill") {
                item.setImage(icon)
            }

            if PlaybackController.shared.currentChannel?.id == channel.id {
                item.isPlaying = PlaybackController.shared.isPlaying
            }

            // Optional iOS 27+ CarPlay video configuration when compiled with Xcode 27 / iOS 27 SDK.
            // Uncomment after enabling `com.apple.developer.carplay-video` with the iOS 27 SDK:
            //
            // if #available(iOS 27.0, *) {
            //     let playbackConfig = CPPlaybackConfiguration()
            //     playbackConfig.preferredPresentation = supportsVideoPlayback ? .video : .audio
            //     item.playbackConfiguration = playbackConfig
            // }

            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else {
                        completion()
                        return
                    }
                    PlaybackController.shared.play(
                        channel,
                        in: limitedChannels,
                        videoAllowed: self.supportsVideoPlayback
                    )
                    self.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            return item
        }

        let section = CPListSection(
            items: items,
            header: channels.isEmpty ? "No Channels Yet" : "\(channels.count) Items",
            sectionIndexTitle: nil
        )

        let template = CPListTemplate(title: title, sections: [section])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: systemImage)
        template.emptyViewTitleVariants = [title == "Favorites" ? "No Favorites" : "No Channels"]
        template.emptyViewSubtitleVariants = ["Import an M3U playlist when parked."]
        return template
    }

    @MainActor
    private func makeCategoriesTemplate(store: LibraryStore) -> CPListTemplate {
        let categories = store.categories.prefix(CPListTemplate.maximumItemCount)

        let items: [CPListItem] = categories.map { category in
            let categoryChannels = store.channels(inCategory: category)
            let item = CPListItem(
                text: category,
                detailText: "\(categoryChannels.count) \(categoryChannels.count == 1 ? "stream" : "streams")"
            )
            item.accessoryType = .disclosureIndicator
            item.setImage(UIImage(systemName: "folder.fill"))
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self, let interfaceController = self.interfaceController else {
                        completion()
                        return
                    }
                    let detailList = self.makeChannelListTemplate(
                        title: category,
                        systemImage: "list.bullet",
                        channels: categoryChannels
                    )
                    interfaceController.pushTemplate(detailList, animated: true, completion: nil)
                    completion()
                }
            }
            return item
        }

        let template = CPListTemplate(
            title: "Categories",
            sections: [CPListSection(items: items)]
        )
        template.tabTitle = "Categories"
        template.tabImage = UIImage(systemName: "square.grid.2x2.fill")
        template.emptyViewTitleVariants = ["No Categories"]
        template.emptyViewSubtitleVariants = ["Add a playlist to group channels automatically."]
        return template
    }

    // MARK: - Now Playing

    @MainActor
    private func configureNowPlayingTemplate() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.isAlbumArtistButtonEnabled = false
        nowPlaying.add(self)
    }

    @MainActor
    private func pushNowPlayingIfNeeded() {
        guard let interfaceController else { return }
        if interfaceController.topTemplate === CPNowPlayingTemplate.shared {
            return
        }
        interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    // MARK: - Reactive Updates

    @MainActor
    private func observeLibraryChanges() {
        LibraryStore.shared.$playlists
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTabContents()
            }
            .store(in: &cancellables)

        LibraryStore.shared.$favoriteIDs
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshTabContents()
            }
            .store(in: &cancellables)
    }

    // MARK: - Capability Detection

    private static func checkVideoSupport(_ config: CPSessionConfiguration) -> Bool {
        // iOS 27 exposes video-in-car support via CPSessionConfiguration.
        // We check defensively with KVC so this file compiles cleanly on Xcode 16 / iOS 17–26 SDKs too.
        if #available(iOS 27.0, *) {
            let selector = NSSelectorFromString("supportsVideoPlayback")
            if config.responds(to: selector),
               let value = config.value(forKey: "supportsVideoPlayback") as? Bool {
                return value
            }
        }
        return false
    }
}

// MARK: - CPSessionConfigurationDelegate

extension CarPlaySceneDelegate: CPSessionConfigurationDelegate {
    func sessionConfiguration(
        _ sessionConfiguration: CPSessionConfiguration,
        limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface
    ) {
        // Re-evaluate whether the connected vehicle currently allows video.
        let allowed = Self.checkVideoSupport(sessionConfiguration)
        if allowed != supportsVideoPlayback {
            supportsVideoPlayback = allowed
            Task { @MainActor in
                PlaybackController.shared.setVideoPlaybackAllowed(allowed)
                self.refreshTabContents()
            }
        }
    }
}

// MARK: - CPNowPlayingTemplateObserver

extension CarPlaySceneDelegate: CPNowPlayingTemplateObserver {
    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor in
            guard let interfaceController else { return }
            let upNext = makeChannelListTemplate(
                title: "Up Next",
                systemImage: "list.bullet",
                channels: LibraryStore.shared.allChannels
            )
            interfaceController.pushTemplate(upNext, animated: true, completion: nil)
        }
    }
}
