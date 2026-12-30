import XCTest
@testable import Car2TV

final class M3UParserTests: XCTestCase {
    func testParsesExtInfAttributesAndQuotedComma() throws {
        let sample = """
        \u{FEFF}#EXTM3U
        #EXTINF:-1 tvg-id="news.1" tvg-name="World News" tvg-logo="https://example.com/logo.png" group-title="News",News, Live HD
        https://example.com/live/news.m3u8
        #EXTINF:120 group-title="Movies",Sample Short Film
        #EXTVLCOPT:http-user-agent=CustomPlayer/1.0
        #EXTVLCOPT:http-referrer=https://example.com/
        https://example.com/vod/film.mp4
        """

        let channels = try M3UParser.parse(sample)
        XCTAssertEqual(channels.count, 2)

        XCTAssertEqual(channels[0].name, "News, Live HD")
        XCTAssertEqual(channels[0].groupTitle, "News")
        XCTAssertEqual(channels[0].tvgID, "news.1")
        XCTAssertEqual(channels[0].logoURL?.absoluteString, "https://example.com/logo.png")
        XCTAssertTrue(channels[0].isLive)

        XCTAssertEqual(channels[1].name, "Sample Short Film")
        XCTAssertEqual(channels[1].groupTitle, "Movies")
        XCTAssertEqual(channels[1].userAgent, "CustomPlayer/1.0")
        XCTAssertEqual(channels[1].referrer, "https://example.com/")
        XCTAssertFalse(channels[1].isLive)
    }

    func testParsesPipeHeadersSingleQuotesAndPlainHTTP() throws {
        let sample = """
        #EXTM3U
        #EXTINF:-1 group-title='Sports' tvg-id=sport.1,Football HD
        http://iptv.example.com:8080/live/user/pass/1234.ts|User-Agent=VLC/3.0&Referer=http://iptv.example.com/
        """
        let channels = try M3UParser.parse(sample)
        XCTAssertEqual(channels.count, 1)
        XCTAssertEqual(channels[0].groupTitle, "Sports")
        XCTAssertEqual(channels[0].tvgID, "sport.1")
        XCTAssertEqual(channels[0].streamURL.absoluteString, "http://iptv.example.com:8080/live/user/pass/1234.ts")
        XCTAssertEqual(channels[0].userAgent, "VLC/3.0")
        XCTAssertEqual(channels[0].referrer, "http://iptv.example.com/")
    }

    func testDecodesUTF16WithBOM() throws {
        let m3u = "#EXTM3U\n#EXTINF:-1 group-title=\"News\",UTF16 Channel\nhttps://example.com/utf16.m3u8\n"
        var data = Data([0xFF, 0xFE])
        data.append(m3u.data(using: .utf16LittleEndian)!)
        let decoded = try XCTUnwrap(M3UParser.decodeText(from: data))
        let channels = try M3UParser.parse(decoded)
        XCTAssertEqual(channels.count, 1)
        XCTAssertEqual(channels[0].name, "UTF16 Channel")
    }

    func testDetectsHTMLResponse() {
        XCTAssertTrue(M3UParser.looksLikeHTML("<!DOCTYPE html><html><body>Login</body></html>"))
        XCTAssertFalse(M3UParser.looksLikeHTML("#EXTM3U\n#EXTINF:-1,Test\nhttps://example.com/a.m3u8"))
    }

    func testIgnoresHLSMediaPlaylistSegments() throws {
        let hls = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:1
        #EXTINF:6.0,
        https://example.com/seg1.ts
        """
        let channels = try M3UParser.parse(hls)
        XCTAssertTrue(channels.isEmpty)
    }

    func testExtGrpFallbackAndDeduplication() throws {
        let sample = """
        #EXTM3U
        #EXTGRP:Sports
        #EXTINF:-1,Sports One
        https://example.com/sports1.m3u8
        #EXTINF:-1,Sports One
        https://example.com/sports1.m3u8
        """
        let channels = try M3UParser.parse(sample)
        XCTAssertEqual(channels.count, 1)
        XCTAssertEqual(channels[0].groupTitle, "Sports")
    }

    func testSamplePlaylistUsesHTTPSURLs() {
        let sample = M3UParser.samplePlaylist()
        XCTAssertFalse(sample.channels.isEmpty)
        for channel in sample.channels {
            XCTAssertEqual(channel.streamURL.scheme, "https")
        }
    }
}
