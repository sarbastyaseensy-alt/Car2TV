import Foundation

enum Car2TVConstants {
    static let appGroupIdentifier: String = {
        (Bundle.main.object(forInfoDictionaryKey: "Car2TVAppGroupIdentifier") as? String)
            ?? "group.com.example.car2tv"
    }()

    static let broadcastExtensionBundleID: String = {
        (Bundle.main.object(forInfoDictionaryKey: "Car2TVBroadcastExtensionBundleID") as? String)
            ?? "com.example.car2tv.app.BroadcastExtension"
    }()

    enum SharedKeys {
        static let mirrorStatus = "mirror.status"
        static let mirrorEndpoint = "mirror.endpoint"
        static let mirrorStartedAt = "mirror.startedAt"
        static let mirrorLastFrameAt = "mirror.lastFrameAt"
        static let mirrorFrameCount = "mirror.frameCount"
        static let mirrorLastError = "mirror.lastError"
        static let mirrorResolution = "mirror.resolution"
        static let mirrorPreviewJPEG = "mirror_preview.jpg"
        static let playlistsFile = "playlists.json"
        static let shortcutsFile = "shortcuts.json"
        static let favoritesFile = "favorites.json"
        static let recentsFile = "recents.json"
        static let progressFile = "progress.json"
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }
}
