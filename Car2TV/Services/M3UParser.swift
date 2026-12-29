import Foundation

enum M3UParserError: LocalizedError {
    case emptyInput
    case invalidURL
    case networkFailure(Error)
    case decodingFailure

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "The playlist appears to be empty."
        case .invalidURL:
            return "Please enter a valid http:// or https:// stream or playlist URL."
        case .networkFailure(let error):
            return "Could not download playlist: \(error.localizedDescription)"
        case .decodingFailure:
            return "Could not decode playlist text as UTF-8."
        }
    }
}

/// Parses M3U / M3U8 IPTV playlists (including `#EXTINF`, `#EXTGRP`, and `#EXTVLCOPT` metadata)
/// and falls back gracefully when given a single direct HLS/MP4 link.
enum M3UParser {
    private static let attributePattern = #"([A-Za-z0-9_-]+)\s*=\s*"([^"]*)""#
    private static let attributeRegex = try? NSRegularExpression(pattern: attributePattern)

    static func parse(_ rawText: String, playlistID: UUID? = nil) throws -> [Channel] {
        // Strip UTF-8 BOM if present and normalize CRLF / CR line endings.
        let cleaned = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = cleaned
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            throw M3UParserError.emptyInput
        }

        // If the input looks like an HLS media/variant playlist (not an IPTV channel list),
        // avoid emitting individual `.ts` / `.m4s` segment entries.
        let isHLSMediaPlaylist = lines.contains {
            $0.hasPrefix("#EXT-X-TARGETDURATION") || $0.hasPrefix("#EXT-X-MEDIA-SEQUENCE")
        }
        if isHLSMediaPlaylist {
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
                if opt.lowercased().hasPrefix("http-user-agent=") {
                    pendingUserAgent = String(opt.dropFirst("http-user-agent=".count))
                } else if opt.lowercased().hasPrefix("http-referrer=") {
                    pendingReferrer = String(opt.dropFirst("http-referrer=".count))
                }
            } else if line.hasPrefix("#") {
                continue
            } else if let url = validatedStreamURL(from: line) {
                let title = resolvedTitle(
                    pendingName: pendingName,
                    attributes: pendingAttrs,
                    url: url,
                    fallbackIndex: channels.count + 1
                )
                let logoURL = pendingAttrs["tvg-logo"].flatMap { URL(string: $0) }
                let group = pendingGroup ?? "General"
                let isLive: Bool
                if let duration = pendingDuration, duration > 0 {
                    isLive = false
                } else {
                    let ext = url.pathExtension.lowercased()
                    isLive = !(ext == "mp4" || ext == "m4v" || ext == "mov" || ext == "mkv")
                }

                let channel = Channel(
                    name: title,
                    streamURL: url,
                    logoURL: logoURL,
                    groupTitle: group,
                    tvgID: pendingAttrs["tvg-id"],
                    tvgName: pendingAttrs["tvg-name"],
                    userAgent: pendingUserAgent,
                    referrer: pendingReferrer,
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
        var inQuotes = false
        var commaIndex: String.Index?

        for idx in payload.indices {
            let char = payload[idx]
            if char == "\"" {
                inQuotes.toggle()
            } else if char == "," && !inQuotes {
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
                guard match.numberOfRanges == 3,
                      let keyRange = Range(match.range(at: 1), in: header),
                      let valRange = Range(match.range(at: 2), in: header) else { continue }
                let key = header[keyRange].lowercased()
                let value = header[valRange].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    attributes[key] = value
                }
            }
        }

        return (duration, attributes, title)
    }

    static func validatedStreamURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    static func fetchPlaylist(from url: URL, name: String? = nil) async throws -> Playlist {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw M3UParserError.invalidURL
        }

        let data: Data
        do {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("Car2TV/1.0", forHTTPHeaderField: "User-Agent")
            let (responseData, _) = try await URLSession.shared.data(for: request)
            data = responseData
        } catch {
            throw M3UParserError.networkFailure(error)
        }

        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw M3UParserError.decodingFailure
        }

        let playlistID = UUID()
        let parsedChannels = try parse(text, playlistID: playlistID)
        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (resolvedName?.isEmpty == false)
            ? resolvedName!
            : (url.deletingPathExtension().lastPathComponent.isEmpty ? "Imported Playlist" : url.deletingPathExtension().lastPathComponent)

        if parsedChannels.isEmpty {
            // Treat a direct HLS / MP4 URL as a single-channel playlist so users can paste any link.
            let single = Channel(
                name: finalName,
                streamURL: url,
                groupTitle: "Direct Streams",
                isLive: url.pathExtension.lowercased() == "m3u8",
                playlistID: playlistID
            )
            return Playlist(id: playlistID, name: finalName, sourceURL: url, channels: [single])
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
