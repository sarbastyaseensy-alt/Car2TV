import Foundation

enum M3UParserError: LocalizedError {
    case emptyInput
    case invalidURL
    case networkFailure(Error)
    case httpError(Int)
    case htmlResponse
    case decodingFailure
    case noChannelsFound(details: String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "The playlist appears to be empty."
        case .invalidURL:
            return "Please enter a valid http:// or https:// stream or playlist URL."
        case .networkFailure(let error):
            return "Could not download playlist: \(error.localizedDescription)"
        case .httpError(let code):
            return "Server returned HTTP \(code). Check the playlist URL or credentials."
        case .htmlResponse:
            return "The server returned a web page (HTML) instead of an M3U playlist."
        case .decodingFailure:
            return "Could not decode playlist text. Try saving it as UTF-8."
        case .noChannelsFound(let details):
            return details
        }
    }
}

/// Parses real-world M3U / M3U8 IPTV playlists (including `#EXTINF`, `#EXTGRP`, `#EXTVLCOPT`,
/// pipe-delimited headers like `|User-Agent=...`, single/double-quoted attributes, multiple text encodings,
/// and Xtream Codes `.ts` channels) and falls back cleanly for direct HLS/MP4 URLs.
enum M3UParser {
    private static let attributePattern = #"([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s,]+))"#
    private static let attributeRegex = try? NSRegularExpression(pattern: attributePattern)

    static func decodeText(from data: Data) -> String? {
        guard !data.isEmpty else { return "" }

        // Check explicit Unicode BOMs first.
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }

        // Fast path: UTF-8.
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }

        // Arabic / Middle East IPTV playlists often use Windows-1256.
        let windows1256 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        let fallbacks: [String.Encoding] = [
            .utf16,
            .utf16LittleEndian,
            .utf16BigEndian,
            .windowsCP1252,
            windows1256,
            .isoLatin1
        ]
        for encoding in fallbacks {
            if let decoded = String(data: data, encoding: encoding) {
                return decoded
            }
        }
        return nil
    }

    static func parse(_ rawText: String, playlistID: UUID? = nil) throws -> [Channel] {
        // Strip UTF-8/UTF-16 BOM & NUL bytes and normalize CRLF / CR line endings.
        let cleaned = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = cleaned
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            throw M3UParserError.emptyInput
        }

        // Distinguish an actual HLS media segment playlist (relative or segment `.m4s`/`.ts` chunks)
        // from an IPTV channel list. Real Xtream Codes IPTV lists have `#EXTINF:-1` with attributes
        // or full `http://` URLs without `#EXT-X-TARGETDURATION`.
        let hasHLSMediaTags = lines.contains {
            $0.hasPrefix("#EXT-X-TARGETDURATION") || $0.hasPrefix("#EXT-X-MEDIA-SEQUENCE")
        }
        if hasHLSMediaTags {
            return []
        }

        var channels: [Channel] = []
        var seenIDs = Set<String>()

        var pendingName: String?
        var pendingDuration: Double?
        var pendingAttrs: [String: String] = [:]
        var pendingGroup: String?
        var pendingUserAgent: String?
        var pendingReferrer: String?

        for line in lines {
            if line.hasPrefix("#EXTINF:") {
                let payload = String(line.dropFirst("#EXTINF:".count))
                let parsed = parseExtInf(payload)
                pendingDuration = parsed.duration
                pendingAttrs = parsed.attributes
                pendingName = parsed.title
                if let attrGroup = parsed.attributes["group-title"], !attrGroup.isEmpty {
                    pendingGroup = attrGroup
                }
            } else if line.hasPrefix("#EXTGRP:") {
                let grp = String(line.dropFirst("#EXTGRP:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !grp.isEmpty {
                    pendingGroup = grp
                }
            } else if line.hasPrefix("#EXTVLCOPT:") {
                let opt = String(line.dropFirst("#EXTVLCOPT:".count))
                let lower = opt.lowercased()
                if lower.hasPrefix("http-user-agent=") {
                    pendingUserAgent = String(opt.dropFirst("http-user-agent=".count))
                } else if lower.hasPrefix("http-referrer=") {
                    pendingReferrer = String(opt.dropFirst("http-referrer=".count))
                } else if lower.hasPrefix("http-referer=") {
                    pendingReferrer = String(opt.dropFirst("http-referer=".count))
                }
            } else if line.hasPrefix("#KODIPROP:") {
                continue
            } else if line.hasPrefix("#") {
                continue
            } else if let parsedStream = parseStreamLine(line) {
                let url = parsedStream.url
                let finalUserAgent = parsedStream.userAgent ?? pendingUserAgent
                let finalReferrer = parsedStream.referrer ?? pendingReferrer

                let title = resolvedTitle(
                    pendingName: pendingName,
                    attributes: pendingAttrs,
                    url: url,
                    fallbackIndex: channels.count + 1
                )
                let logoURL = pendingAttrs["tvg-logo"].flatMap { validatedStreamURL(from: $0) }
                let group = pendingGroup ?? "General"
                let isLive: Bool
                if let duration = pendingDuration, duration > 0 {
                    isLive = false
                } else {
                    let ext = url.pathExtension.lowercased()
                    isLive = !(ext == "mp4" || ext == "m4v" || ext == "mov" || ext == "mkv" || ext == "avi")
                }

                let channel = Channel(
                    name: title,
                    streamURL: url,
                    logoURL: logoURL,
                    groupTitle: group,
                    tvgID: pendingAttrs["tvg-id"],
                    tvgName: pendingAttrs["tvg-name"],
                    userAgent: finalUserAgent,
                    referrer: finalReferrer,
                    isLive: isLive,
                    playlistID: playlistID
                )

                if seenIDs.insert(channel.id).inserted {
                    channels.append(channel)
                }

                // Reset per-entry state.
                pendingName = nil
                pendingDuration = nil
                pendingAttrs = [:]
                pendingGroup = nil
                pendingUserAgent = nil
                pendingReferrer = nil
            }
        }

        return channels
    }

    /// Parses `#EXTINF:-1 tvg-id="..." group-title="News",Channel Name` while ignoring commas inside quotes.
    static func parseExtInf(_ payload: String) -> (duration: Double?, attributes: [String: String], title: String?) {
        var inDoubleQuotes = false
        var inSingleQuotes = false
        var commaIndex: String.Index?

        for idx in payload.indices {
            let char = payload[idx]
            if char == "\"" && !inSingleQuotes {
                inDoubleQuotes.toggle()
            } else if char == "'" && !inDoubleQuotes {
                inSingleQuotes.toggle()
            } else if char == "," && !inDoubleQuotes && !inSingleQuotes {
                commaIndex = idx
                break
            }
        }

        let header: String
        let title: String?
        if let commaIndex {
            header = String(payload[..<commaIndex])
            let rawTitle = String(payload[payload.index(after: commaIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            title = rawTitle.isEmpty ? nil : rawTitle
        } else {
            header = payload
            title = nil
        }

        let durationToken = header
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map(String.init)
        let duration = durationToken.flatMap(Double.init)

        var attributes: [String: String] = [:]
        if let regex = attributeRegex {
            let range = NSRange(header.startIndex..<header.endIndex, in: header)
            for match in regex.matches(in: header, options: [], range: range) {
                guard match.numberOfRanges >= 5,
                      let keyRange = Range(match.range(at: 1), in: header) else { continue }
                let valueRange = Range(match.range(at: 2), in: header)
                    ?? Range(match.range(at: 3), in: header)
                    ?? Range(match.range(at: 4), in: header)
                guard let valueRange else { continue }
                let key = header[keyRange].lowercased()
                let value = header[valueRange].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    attributes[key] = value
                }
            }
        }

        return (duration, attributes, title)
    }

    /// Parses stream URLs including optional Kodi/VLC pipe headers such as
    /// `http://host:8080/live/123.m3u8|User-Agent=VLC&Referer=http://host/`.
    static func parseStreamLine(_ line: String) -> (url: URL, userAgent: String?, referrer: String?)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let rawURLPart = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = validatedStreamURL(from: rawURLPart) else {
            return nil
        }

        var userAgent: String?
        var referrer: String?
        if parts.count == 2 {
            let headerPart = String(parts[1])
            for pair in headerPart.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard kv.count == 2 else { continue }
                let key = String(kv[0]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let rawValue = String(kv[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                let decoded = rawValue.removingPercentEncoding ?? rawValue
                if key == "user-agent" {
                    userAgent = decoded
                } else if key == "referer" || key == "referrer" {
                    referrer = decoded
                }
            }
        }

        return (url, userAgent, referrer)
    }

    static func validatedStreamURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate: URL?
        if let direct = URL(string: trimmed) {
            candidate = direct
        } else {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.formUnion(.urlPathAllowed)
            allowed.formUnion(.urlHostAllowed)
            allowed.insert(charactersIn: ":/?#[]@!$&'()*+,;=%-._~")
            candidate = trimmed.addingPercentEncoding(withAllowedCharacters: allowed).flatMap(URL.init(string:))
        }

        guard let url = candidate,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    static func looksLikeHTML(_ text: String) -> Bool {
        let prefix = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(512).lowercased()
        return prefix.contains("<!doctype html") || prefix.contains("<html") || prefix.contains("<head")
    }

    static func looksLikeDirectMediaURL(_ url: URL, body: String) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ["m3u8", "mp4", "m4v", "mov", "mkv", "ts", "mp3", "aac"].contains(ext) {
            return true
        }
        return body.contains("#EXT-X-TARGETDURATION") || body.contains("#EXT-X-STREAM-INF")
    }

    static func fetchPlaylist(from url: URL, name: String? = nil) async throws -> Playlist {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw M3UParserError.invalidURL
        }

        let data: Data
        let response: URLResponse
        do {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("Car2TV/1.0", forHTTPHeaderField: "User-Agent")
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw M3UParserError.networkFailure(error)
        }

        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw M3UParserError.httpError(http.statusCode)
        }

        guard let text = decodeText(from: data) else {
            throw M3UParserError.decodingFailure
        }

        if looksLikeHTML(text) {
            throw M3UParserError.htmlResponse
        }

        let playlistID = UUID()
        let parsedChannels = try parse(text, playlistID: playlistID)
        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = url.deletingPathExtension().lastPathComponent
        let finalName = (resolvedName?.isEmpty == false)
            ? resolvedName!
            : (fallbackName.isEmpty || fallbackName == "get" ? (url.host ?? "Imported Playlist") : fallbackName)

        if parsedChannels.isEmpty {
            if looksLikeDirectMediaURL(url, body: text) {
                let single = Channel(
                    name: finalName,
                    streamURL: url,
                    groupTitle: "Direct Streams",
                    isLive: url.pathExtension.lowercased() == "m3u8" || text.contains("#EXT-X-TARGETDURATION"),
                    playlistID: playlistID
                )
                return Playlist(id: playlistID, name: finalName, sourceURL: url, channels: [single])
            }
            let snippet = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)
            throw M3UParserError.noChannelsFound(
                details: "No playable http/https channels found in the URL response. Starts with: \(snippet)"
            )
        }

        return Playlist(id: playlistID, name: finalName, sourceURL: url, channels: parsedChannels)
    }

    private static func resolvedTitle(
        pendingName: String?,
        attributes: [String: String],
        url: URL,
        fallbackIndex: Int
    ) -> String {
        if let pendingName, !pendingName.isEmpty { return pendingName }
        if let tvgName = attributes["tvg-name"], !tvgName.isEmpty { return tvgName }
        let pathName = url.deletingPathExtension().lastPathComponent
        return pathName.isEmpty ? "Stream \(fallbackIndex)" : pathName
    }

    /// Public, legal test streams so the app works immediately out of the box.
    static let samplePlaylistID = UUID(uuidString: "C27B0001-1111-4000-8000-000000000001")!

    static func samplePlaylist() -> Playlist {
        let channels: [Channel] = [
            Channel(
                id: "demo::apple-bipbop",
                name: "Apple BipBop HLS (Demo)",
                streamURL: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!,
                groupTitle: "Test Streams",
                tvgID: "apple.bipbop",
                isLive: true,
                playlistID: samplePlaylistID
            ),
            Channel(
                id: "demo::mux-bbb",
                name: "Big Buck Bunny (HLS)",
                streamURL: URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!,
                groupTitle: "Open Movies",
                tvgID: "mux.bbb",
                isLive: false,
                playlistID: samplePlaylistID
            ),
            Channel(
                id: "demo::sintel",
                name: "Sintel (Open Movie MP4)",
                streamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4")!,
                groupTitle: "Open Movies",
                tvgID: "blender.sintel",
                isLive: false,
                playlistID: samplePlaylistID
            ),
            Channel(
                id: "demo::tears-of-steel",
                name: "Tears of Steel (Open Movie MP4)",
                streamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4")!,
                groupTitle: "Open Movies",
                tvgID: "blender.tos",
                isLive: false,
                playlistID: samplePlaylistID
            ),
            Channel(
                id: "demo::elephants-dream",
                name: "Elephants Dream (Demo MP4)",
                streamURL: URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4")!,
                groupTitle: "Test Streams",
                tvgID: "blender.ed",
                isLive: false,
                playlistID: samplePlaylistID
            )
        ]

        return Playlist(
            id: samplePlaylistID,
            name: "Car2TV Demo Streams",
            sourceURL: nil,
            isBuiltIn: true,
            lastUpdated: Date(),
            channels: channels
        )
    }
}
