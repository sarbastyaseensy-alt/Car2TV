import Foundation
import Combine

/// Shared library state used by both the SwiftUI iPhone app and the CarPlay scene delegate.
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var playlists: [Playlist] = [] {
        didSet { rebuildIndex() }
    }
    @Published private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var recentIDs: [String] = []
    @Published private(set) var shortcuts: [WebShortcut] = []
    @Published private(set) var progressByChannelID: [String: PlaybackProgress] = [:]

    @Published var isImporting: Bool = false
    @Published var lastErrorMessage: String?
    @Published var lastSuccessMessage: String?

    private var cachedAllChannels: [Channel] = []
    private var cachedChannelsByID: [String: Channel] = [:]
    private var cachedCategories: [String] = []

    private let maxRecents = 30
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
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
        rebuildIndex()
    }

    // MARK: - Computed / Cached Collections

    var allChannels: [Channel] { cachedAllChannels }
    var categories: [String] { cachedCategories }

    var favoriteChannels: [Channel] {
        cachedAllChannels.filter { favoriteIDs.contains($0.id) }
    }

    var recentChannels: [Channel] {
        recentIDs.compactMap { cachedChannelsByID[$0] }
    }

    func channels(inCategory category: String?, matching query: String = "") -> [Channel] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let wantsAllCategories = (category == nil || category == "All")
        if wantsAllCategories && trimmed.isEmpty {
            return cachedAllChannels
        }
        return cachedAllChannels.filter { channel in
            if !wantsAllCategories && channel.groupTitle != category {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return channel.name.lowercased().contains(trimmed)
                || channel.groupTitle.lowercased().contains(trimmed)
        }
    }

    private func rebuildIndex() {
        var seen = Set<String>()
        var all: [Channel] = []
        var byID: [String: Channel] = [:]
        var cats = Set<String>()
        for playlist in playlists {
            for channel in playlist.channels where seen.insert(channel.id).inserted {
                all.append(channel)
                byID[channel.id] = channel
                cats.insert(channel.groupTitle)
            }
        }
        cachedAllChannels = all
        cachedChannelsByID = byID
        cachedCategories = cats.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func clearStatus() {
        lastErrorMessage = nil
        lastSuccessMessage = nil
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
        clearStatus()
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = M3UParser.validatedStreamURL(from: trimmed) else {
            lastErrorMessage = M3UParserError.invalidURL.errorDescription
            return false
        }

        isImporting = true
        defer { isImporting = false }

        do {
            let playlist = try await M3UParser.fetchPlaylist(from: url, name: name)
            playlists.insert(playlist, at: 0)
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            lastSuccessMessage = "Imported \(playlist.channels.count) \(playlist.channels.count == 1 ? "channel" : "channels") from \"\(playlist.name)\"."
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    func importPlaylistAsync(rawText: String, name: String) async -> Bool {
        clearStatus()
        isImporting = true
        defer { isImporting = false }

        let playlistID = UUID()
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let channels = try await Task.detached(priority: .userInitiated) {
                try M3UParser.parse(rawText, playlistID: playlistID)
            }.value

            guard !channels.isEmpty else {
                let firstLine = rawText
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: .newlines)
                    .first ?? "(empty)"
                lastErrorMessage = "No valid http/https stream entries found. File starts with: \(firstLine.prefix(80))"
                return false
            }

            let finalName = title.isEmpty ? "Imported Playlist" : title
            let playlist = Playlist(
                id: playlistID,
                name: finalName,
                sourceURL: nil,
                isBuiltIn: false,
                lastUpdated: Date(),
                channels: channels
            )
            playlists.insert(playlist, at: 0)
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            lastSuccessMessage = "Imported \(channels.count) \(channels.count == 1 ? "channel" : "channels") from \"\(finalName)\"."
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func importPlaylist(rawText: String, name: String) -> Bool {
        clearStatus()
        do {
            let id = UUID()
            let channels = try M3UParser.parse(rawText, playlistID: id)
            guard !channels.isEmpty else {
                lastErrorMessage = "No valid http/https stream entries were found in that playlist text."
                return false
            }
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = title.isEmpty ? "Pasted Playlist" : title
            let playlist = Playlist(
                id: id,
                name: finalName,
                sourceURL: nil,
                isBuiltIn: false,
                lastUpdated: Date(),
                channels: channels
            )
            playlists.insert(playlist, at: 0)
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            lastSuccessMessage = "Imported \(channels.count) \(channels.count == 1 ? "channel" : "channels") from \"\(finalName)\"."
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    /// Reads an `.m3u` / `.m3u8` / `.txt` file safely from Files, iCloud Drive, Telegram, WhatsApp,
    /// or "Open in Car2TV" using security-scoped access + NSFileCoordinator + multi-encoding decoding.
    func importPlaylist(fileURL: URL) async -> Bool {
        clearStatus()
        isImporting = true
        defer { isImporting = false }

        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try Self.readDataSafely(from: fileURL)
            }.value

            guard !data.isEmpty else {
                lastErrorMessage = "The selected file is empty (0 bytes). Make sure it finished downloading."
                return false
            }

            guard let text = M3UParser.decodeText(from: data) else {
                lastErrorMessage = M3UParserError.decodingFailure.errorDescription
                return false
            }

            let rawName = fileURL.deletingPathExtension().lastPathComponent
            let name = rawName.isEmpty ? fileURL.lastPathComponent : rawName
            return await importPlaylistAsync(rawText: text, name: name)
        } catch {
            lastErrorMessage = "Could not read file (\(fileURL.lastPathComponent)): \(error.localizedDescription)"
            return false
        }
    }

    nonisolated private static func readDataSafely(from url: URL) throws -> Data {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // First try coordinated read (required for iCloud Drive & third-party file providers).
        var coordinatorError: NSError?
        var readResult: Result<Data, Error>?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                let data = try Data(contentsOf: coordinatedURL, options: [.mappedIfSafe])
                readResult = .success(data)
            } catch {
                // Fallback: copy into a temporary location and read locally.
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("car2tv_import_\(UUID().uuidString)_\(coordinatedURL.lastPathComponent)")
                do {
                    if FileManager.default.fileExists(atPath: tempURL.path) {
                        try FileManager.default.removeItem(at: tempURL)
                    }
                    try FileManager.default.copyItem(at: coordinatedURL, to: tempURL)
                    let data = try Data(contentsOf: tempURL)
                    try? FileManager.default.removeItem(at: tempURL)
                    readResult = .success(data)
                } catch {
                    readResult = .failure(error)
                }
            }
        }

        if let readResult {
            return try readResult.get()
        }
        if let coordinatorError {
            throw coordinatorError
        }
        return try Data(contentsOf: url)
    }

    func addDirectStream(name: String, urlString: String, category: String = "Direct Streams") -> Bool {
        clearStatus()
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
        lastSuccessMessage = "Added \"\(channel.name)\"."
        return true
    }

    func refreshPlaylist(_ playlist: Playlist) async {
        guard let url = playlist.sourceURL,
              let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        clearStatus()
        isImporting = true
        defer { isImporting = false }
        do {
            let updated = try await M3UParser.fetchPlaylist(from: url, name: playlist.name)
            playlists[index].channels = updated.channels
            playlists[index].lastUpdated = Date()
            save(playlists, to: Car2TVConstants.SharedKeys.playlistsFile)
            lastSuccessMessage = "Refreshed \"\(playlist.name)\" (\(updated.channels.count) channels)."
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
        clearStatus()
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
