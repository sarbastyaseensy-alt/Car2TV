import Foundation
import Combine

/// Shared library state used by both the SwiftUI iPhone app and the CarPlay scene delegate.
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var recentIDs: [String] = []
    @Published private(set) var shortcuts: [WebShortcut] = []
    @Published private(set) var progressByChannelID: [String: PlaybackProgress] = [:]

    @Published var isImporting: Bool = false
    @Published var lastErrorMessage: String?

    private let maxRecents = 30
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private var storageDirectory: URL {
        let base = Car2TVConstants.sharedContainerURL
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Car2TVData", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    init() {
        loadAll()
        if playlists.isEmpty {
            playlists = [M3UParser.samplePlaylist()]
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
        }
        if shortcuts.isEmpty {
            shortcuts = WebShortcut.defaults
            save(shortcuts, to: Car2TVConstants.SharedKeys.shortcutsFile)
        }
    }

    // MARK: - Computed Collections

    var allChannels: [Channel] {
        var seen = Set<String>()
        var result: [Channel] = []
        for playlist in playlists {
            for channel in playlist.channels where seen.insert(channel.id).inserted {
                result.append(channel)
            }
        }
        return result
    }

    var categories: [String] {
        let unique = Set(allChannels.map(\.groupTitle))
        return unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var favoriteChannels: [Channel] {
        allChannels.filter { favoriteIDs.contains($0.id) }
    }

    var recentChannels: [Channel] {
        let byID = Dictionary(uniqueKeysWithValues: allChannels.map { ($0.id, $0) })
        return recentIDs.compactMap { byID[$0] }
    }

    func channels(inCategory category: String?, matching query: String = "") -> [Channel] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allChannels.filter { channel in
            let matchesCategory = (category == nil || category == "All" || channel.groupTitle == category)
            guard matchesCategory else { return false }
            guard !trimmed.isEmpty else { return true }
            return channel.name.lowercased().contains(trimmed)
                || channel.groupTitle.lowercased().contains(trimmed)
        }
    }

    // MARK: - Favorites & Recents

    func isFavorite(_ channel: Channel) -> Bool {
        favoriteIDs.contains(channel.id)
    }

    func toggleFavorite(_ channel: Channel) {
        if favoriteIDs.contains(channel.id) {
            favoriteIDs.remove(channel.id)
        } else {
            favoriteIDs.insert(channel.id)
        }
        save(Array(favoriteIDs), to: Car2TVConstants.SharedKeys.favoritesFile)
    }

    func recordPlayed(_ channel: Channel) {
        recentIDs.removeAll { $0 == channel.id }
        recentIDs.insert(channel.id, at: 0)
        if recentIDs.count > maxRecents {
            recentIDs = Array(recentIDs.prefix(maxRecents))
        }
        save(recentIDs, to: Car2TVConstants.SharedKeys.recentsFile)
    }

    func saveProgress(for channelID: String, position: Double, duration: Double) {
        guard duration.isFinite, duration > 10, position.isFinite, position >= 0 else { return }
        progressByChannelID[channelID] = PlaybackProgress(
            positionSeconds: position,
            durationSeconds: duration,
            updatedAt: Date()
        )
        save(progressByChannelID, to: Car2TVConstants.SharedKeys.progressFile)
    }

    func progress(for channelID: String) -> PlaybackProgress? {
        progressByChannelID[channelID]
    }

    // MARK: - Playlists

    func importPlaylist(fromURLString urlString: String, name: String? = nil) async -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = M3UParser.validatedStreamURL(from: trimmed) else {
            lastErrorMessage = M3UParserError.invalidURL.errorDescription
            return false
        }

        isImporting = true
        lastErrorMessage = nil
        defer { isImporting = false }

        do {
            let playlist = try await M3UParser.fetchPlaylist(from: url, name: name)
            playlists.insert(playlist, at: 0)
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func importPlaylist(rawText: String, name: String) -> Bool {
        lastErrorMessage = nil
        do {
            let id = UUID()
            let channels = try M3UParser.parse(rawText, playlistID: id)
            guard !channels.isEmpty else {
                lastErrorMessage = "No valid http/https stream entries were found in that playlist text."
                return false
            }
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let playlist = Playlist(
                id: id,
                name: title.isEmpty ? "Pasted Playlist" : title,
                sourceURL: nil,
                isBuiltIn: false,
                lastUpdated: Date(),
                channels: channels
            )
            playlists.insert(playlist, at: 0)
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    func importPlaylist(fileURL: URL) -> Bool {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer {
            if scoped { fileURL.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: fileURL)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                lastErrorMessage = M3UParserError.decodingFailure.errorDescription
                return false
            }
            let name = fileURL.deletingPathExtension().lastPathComponent
            return importPlaylist(rawText: text, name: name)
        } catch {
            lastErrorMessage = "Could not read file: \(error.localizedDescription)"
            return false
        }
    }

    func addDirectStream(name: String, urlString: String, category: String = "Direct Streams") -> Bool {
        guard let url = M3UParser.validatedStreamURL(from: urlString) else {
            lastErrorMessage = M3UParserError.invalidURL.errorDescription
            return false
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = url.pathExtension.lowercased()
        let isLive = !(ext == "mp4" || ext == "m4v" || ext == "mov" || ext == "mkv")
        let channel = Channel(
            name: cleanName.isEmpty ? url.lastPathComponent : cleanName,
            streamURL: url,
            groupTitle: category.isEmpty ? "Direct Streams" : category,
            isLive: isLive
        )

        if let existingIndex = playlists.firstIndex(where: { $0.name == "Saved Direct Links" && !$0.isBuiltIn }) {
            playlists[existingIndex].channels.insert(channel, at: 0)
            playlists[existingIndex].lastUpdated = Date()
        } else {
            let playlist = Playlist(name: "Saved Direct Links", channels: [channel])
            playlists.insert(playlist, at: 0)
        }
        save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
        return true
    }

    func refreshPlaylist(_ playlist: Playlist) async {
        guard let url = playlist.sourceURL,
              let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let updated = try await M3UParser.fetchPlaylist(from: url, name: playlist.name)
            playlists[index].channels = updated.channels
            playlists[index].lastUpdated = Date()
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
    }

    func restoreDemoPlaylist() {
        guard !playlists.contains(where: { $0.id == M3UParser.samplePlaylistID }) else { return }
        playlists.append(M3UParser.samplePlaylist())
        save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
    }

    // MARK: - Shortcuts

    func addShortcut(title: String, subtitle: String, urlString: String, systemImage: String = "globe") -> Bool {
        guard let url = M3UParser.validatedStreamURL(from: urlString) else {
            lastErrorMessage = "Shortcut URL must start with http:// or https://."
            return false
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            lastErrorMessage = "Please enter a shortcut name."
            return false
        }
        let shortcut = WebShortcut(
            title: cleanTitle,
            subtitle: subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (url.host ?? "Web Video")
                : subtitle,
            url: url,
            systemImage: systemImage,
            accentHex: "2E9EFA",
            isBuiltIn: false
        )
        shortcuts.append(shortcut)
        save(shortcuts, to: Car2TVConstants.SharedKeys.shortcutsFile)
        return true
    }

    func deleteShortcut(_ shortcut: WebShortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
        save(shortcuts, to: Car2TVConstants.SharedKeys.shortcutsFile)
    }

    // MARK: - Persistence

    private func loadAll() {
        playlists = load([Playlist].self, from: Car2TVConstants.SharedKeys.playlistsFile) ?? []
        let favs = load([String].self, from: Car2TVConstants.SharedKeys.favoritesFile) ?? []
        favoriteIDs = Set(favs)
        recentIDs = load([String].self, from: Car2TVConstants.SharedKeys.recentsFile) ?? []
        shortcuts = load([WebShortcut].self, from: Car2TVConstants.SharedKeys.shortcutsFile) ?? []
        progressByChannelID = load([String: PlaybackProgress].self, from: Car2TVConstants.SharedKeys.progressFile) ?? [:]
    }

    private func save<T: Encodable>(_ value: T, to filename: String) {
        let url = storageDirectory.appendingPathComponent(filename)
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = storageDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }
}
