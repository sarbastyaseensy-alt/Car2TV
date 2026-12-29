import Foundation

/// A single playable channel or stream entry imported from an M3U/M3U8 playlist or added directly.
struct Channel: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var streamURL: URL
    var logoURL: URL?
    var groupTitle: String
    var tvgID: String?
    var tvgName: String?
    var userAgent: String?
    var referrer: String?
    var isLive: Bool
    var playlistID: UUID?

    init(
        id: String? = nil,
        name: String,
        streamURL: URL,
        logoURL: URL? = nil,
        groupTitle: String = "General",
        tvgID: String? = nil,
        tvgName: String? = nil,
        userAgent: String? = nil,
        referrer: String? = nil,
        isLive: Bool = true,
        playlistID: UUID? = nil
    ) {
        self.id = id ?? Self.stableID(for: streamURL, tvgID: tvgID, name: name)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.streamURL = streamURL
        self.logoURL = logoURL
        let trimmedGroup = groupTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.groupTitle = trimmedGroup.isEmpty ? "General" : trimmedGroup
        self.tvgID = tvgID
        self.tvgName = tvgName
        self.userAgent = userAgent
        self.referrer = referrer
        self.isLive = isLive
        self.playlistID = playlistID
    }

    static func stableID(for url: URL, tvgID: String?, name: String) -> String {
        if let tvgID, !tvgID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(tvgID.lowercased())::\(url.absoluteString)"
        }
        return "\(name.lowercased())::\(url.absoluteString)"
    }
}

/// Metadata + parsed channels for an imported IPTV/M3U playlist.
struct Playlist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var sourceURL: URL?
    var isBuiltIn: Bool
    var lastUpdated: Date
    var channels: [Channel]

    init(
        id: UUID = UUID(),
        name: String,
        sourceURL: URL? = nil,
        isBuiltIn: Bool = false,
        lastUpdated: Date = Date(),
        channels: [Channel] = []
    ) {
        self.id = id
        self.name = name
        self.sourceURL = sourceURL
        self.isBuiltIn = isBuiltIn
        self.lastUpdated = lastUpdated
        self.channels = channels
    }
}

/// A web/video shortcut displayed in the Shortcuts browser tab.
struct WebShortcut: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var subtitle: String
    var url: URL
    var systemImage: String
    var accentHex: String
    var isBuiltIn: Bool

    init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        url: URL,
        systemImage: String = "globe",
        accentHex: String = "2E9EFA",
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.systemImage = systemImage
        self.accentHex = accentHex
        self.isBuiltIn = isBuiltIn
    }

    static let defaults: [WebShortcut] = [
        WebShortcut(
            title: "YouTube",
            subtitle: "Watch videos & live streams",
            url: URL(string: "https://m.youtube.com")!,
            systemImage: "play.rectangle.fill",
            accentHex: "FF3B30",
            isBuiltIn: true
        ),
        WebShortcut(
            title: "Twitch",
            subtitle: "Live gaming & talk streams",
            url: URL(string: "https://m.twitch.tv")!,
            systemImage: "dot.radiowaves.left.and.right",
            accentHex: "9146FF",
            isBuiltIn: true
        ),
        WebShortcut(
            title: "Pluto TV",
            subtitle: "Free ad-supported live TV",
            url: URL(string: "https://pluto.tv")!,
            systemImage: "tv.fill",
            accentHex: "FFD60A",
            isBuiltIn: true
        ),
        WebShortcut(
            title: "PBS Video",
            subtitle: "Documentaries & live news",
            url: URL(string: "https://www.pbs.org/video/")!,
            systemImage: "film.fill",
            accentHex: "0A84FF",
            isBuiltIn: true
        ),
        WebShortcut(
            title: "Vimeo",
            subtitle: "Curated HD short films",
            url: URL(string: "https://vimeo.com/watch")!,
            systemImage: "video.fill",
            accentHex: "30B0C7",
            isBuiltIn: true
        )
    ]
}

/// Persisted playback position for VOD/on-demand streams.
struct PlaybackProgress: Codable, Hashable, Sendable {
    var positionSeconds: Double
    var durationSeconds: Double
    var updatedAt: Date

    var fraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }
}

/// Shared status reported by the ReplayKit Broadcast Upload Extension via App Group.
struct MirrorSessionState: Equatable, Sendable {
    enum Phase: String, Sendable {
        case idle
        case starting
        case broadcasting
        case paused
        case failed
    }

    var phase: Phase = .idle
    var endpoint: String = ""
    var startedAt: Date?
    var lastFrameAt: Date?
    var frameCount: Int = 0
    var resolution: String = ""
    var lastError: String?

    var isActive: Bool {
        phase == .broadcasting || phase == .starting
    }
}
