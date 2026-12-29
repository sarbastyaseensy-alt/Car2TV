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
