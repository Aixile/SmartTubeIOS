import Foundation
import Testing

@testable import SmartTubeIOSCore

private final class PlayerMetadataURLProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var json =
            #"{"playabilityStatus":{"status":"OK"},"videoDetails":{"title":"Chinese video","author":"Uploader","channelId":"UC-uploader","viewCount":"1234"},"microformat":{"playerMicroformatRenderer":{"publishDate":"2020-08-23","uploadDate":"2020-08-21"}},"streamingData":{"hlsManifestUrl":"https://example.invalid/master.m3u8"}}"#
        if request.value(forHTTPHeaderField: "X-Player-Fixture") == "watchPage" {
            if request.httpMethod == "GET" {
                json =
                    #"<link rel="canonical" href="https://www.youtube.com/watch?v=fixture1234"><meta itemprop="datePublished" content="2020-08-23"><script>ytcfg.set({"VISITOR_DATA":"visitor-fixture"});</script>"#
            } else {
                json =
                    #"{"playabilityStatus":{"status":"OK"},"videoDetails":{"title":"Chinese video","author":"Uploader","channelId":"UC-uploader"},"streamingData":{"hlsManifestUrl":"https://example.invalid/master.m3u8"}}"#
            }
        }
        if let fixture = request.value(forHTTPHeaderField: "X-Player-Fixture"), fixture.hasPrefix("metadata") {
            let id = fixture == "metadataWrongID" ? "other" : "fixture"
            json = """
                {"playabilityStatus":{"status":"UNPLAYABLE"},"videoDetails":{"videoId":"\(id)","title":"Episode","author":"Creator","viewCount":"3456"},"microformat":{"playerMicroformatRenderer":{"publishDate":"2026-11-12"}}}
                """
        }
        guard let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Player video metadata")
struct PlayerVideoMetadataTests {
    @Test("Player responses retain uploader ID and exact publication date")
    func playerResponseKeepsMetadata() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMetadataURLProtocol.self]
        let api = InnerTubeAPI(authToken: nil, session: URLSession(configuration: configuration))
        let info = try await api.fetchPlayerInfo(videoId: "fixture")
        #expect(info.video.channelId == "UC-uploader")
        #expect(info.video.publishedDateText == "2020-08-23")
        #expect(info.video.publishedAt == Video.parsePublicationDate("2020-08-23"))
        #expect(info.video.viewCount == 1234)
    }

    @Test("Browse metadata does not require playable streams and rejects a mismatched response")
    func browseMetadataWithoutStreams() async throws {
        for fixture in ["metadataOnly", "metadataWrongID"] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PlayerMetadataURLProtocol.self]
            configuration.httpAdditionalHeaders = ["X-Player-Fixture": fixture]
            let api = InnerTubeAPI(authToken: nil, session: URLSession(configuration: configuration))
            if fixture == "metadataOnly" {
                let video = try await api.fetchVideoMetadata(videoId: "fixture")
                #expect(video.channelTitle == "Creator")
                #expect(video.viewCount == 3456)
                #expect(video.publishedDateText == "2026-11-12")
            } else {
                await #expect(throws: APIError.self) { try await api.fetchVideoMetadata(videoId: "fixture") }
            }
        }
    }

    @Test("Native playback recovers a missing date from its existing session watch request")
    func visionOSUsesWatchPageDate() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMetadataURLProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Player-Fixture": "watchPage"]
        let api = InnerTubeAPI(authToken: nil, session: URLSession(configuration: configuration))
        let info = try await api.fetchPlayerInfoVisionOS(videoId: "fixture1234")
        #expect(info.video.publishedDateText == "2020-08-23")
        #expect(info.video.publishedAt == Video.parsePublicationDate("2020-08-23"))
    }

    @Test("Watch date extraction accepts either attribute order and preserves the publication day")
    func watchDateAttributes() {
        let html =
            #"<LINK href='https://www.youtube.com/watch?v=fixture1234' rel='canonical'><META CONTENT='2020-08-23T19:30:00-07:00' ITEMPROP='datePublished'><meta itemprop='uploadDate' content='2020-08-21'>"#
        #expect(extractYouTubePublicationDate(from: html, videoID: "fixture1234") == "2020-08-23")
    }

    @Test("Watch dates reject redirected pages and unrelated video dates")
    func watchDateIdentity() {
        let wrongVideo =
            #"<link rel="canonical" href="https://www.youtube.com/watch?v=other123456"><meta itemprop="datePublished" content="2020-08-23">"#
        #expect(extractYouTubePublicationDate(from: wrongVideo, videoID: "fixture1234") == nil)
        let suggestionsOnly =
            #"<meta property="og:url" content="https://www.youtube.com/watch?v=fixture1234"><script>{"relatedVideos":[{"publishDate":"2020-08-23"}]}</script>"#
        #expect(extractYouTubePublicationDate(from: suggestionsOnly, videoID: "fixture1234") == nil)
        let noIdentity = #"<meta itemprop="datePublished" content="2020-08-23">"#
        #expect(extractYouTubePublicationDate(from: noIdentity, videoID: "fixture1234") == nil)
    }

    @Test("An invalid publication day can fall back to the watch page's upload date")
    func invalidWatchDateFallback() {
        let html =
            #"<meta property="og:url" content="https://www.youtube.com/watch?v=fixture1234&amp;feature=share"><meta itemprop="datePublished" content="2020-02-30"><meta content="2020-08-21" itemprop="uploadDate">"#
        #expect(extractYouTubePublicationDate(from: html, videoID: "fixture1234") == "2020-08-21")
    }

    @Test("Show browse cards retain the episode title and resolve creator, views and publication")
    func showBrowseMetadata() {
        let feed = Video(id: "episode", title: "Episode title", channelTitle: "Incorrect episode subtitle")
        let player = Video(
            id: "episode", title: "Translated title", channelTitle: "Actual creator", channelId: "UC-creator",
            viewCount: 12345, publishedDateText: "2026-11-12")
        let result = feed.mergingBrowseMetadata(player)
        #expect(result.title == "Episode title")
        #expect(result.channelTitle == "Actual creator")
        #expect(result.channelId == "UC-creator")
        #expect(result.viewCount == 12345)
        #expect(result.publishedDateText == "2026-11-12")
        #expect(result.mergingBrowseMetadata(nil) == result)
        #expect(result.mergingBrowseMetadata(Video(id: "other", title: "Other", channelTitle: "Other")) == result)
        let sparse = result.mergingBrowseMetadata(Video(id: "episode", title: "", channelTitle: ""))
        #expect(sparse == result)
    }

    @Test("Sparse streaming metadata preserves the feed channel and relative date")
    func sparseResponseUsesFeedMetadata() {
        let source = Video(
            id: "same", title: "Feed title", channelTitle: "Feed channel", channelId: "UC-feed",
            viewCount: 100, publishedTimeText: "3 months ago")
        let streaming = Video(id: "same", title: "Player title", channelTitle: "")
        let result = source.mergingPlaybackMetadata(streaming)
        #expect(result.title == "Player title")
        #expect(result.channelTitle == "Feed channel")
        #expect(result.channelId == "UC-feed")
        #expect(result.viewCount == 100)
        #expect(result.publicationLabel == "3 months ago")
    }

    @Test("A late response from a previous video cannot replace the current uploader")
    func mismatchedResponseIsIgnored() {
        let current = Video(id: "current", title: "Current", channelTitle: "New channel", channelId: "UC-new")
        let stale = Video(
            id: "previous", title: "Previous", channelTitle: "Old channel", channelId: "UC-old",
            publishedDateText: "2020-08-23")
        #expect(current.mergingPlaybackMetadata(stale) == current)
    }

    @Test("An exact player date replaces the relative feed approximation")
    func exactDateHasPriority() throws {
        let feed = Video(id: "same", title: "", channelTitle: "", publishedTimeText: "6 years ago")
        let streaming = Video(
            id: "same", title: "", channelTitle: "", publishedAt: Video.parsePublicationDate("2020-08-23"),
            publishedDateText: "2020-08-23")
        let result = feed.mergingPlaybackMetadata(streaming)
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = .gmt
        let expected = try #require(Video.parsePublicationDate("2020-08-23")).formatted(style)
        #expect(result.publicationLabel == expected)
    }

    @Test("Publication dates reject invalid calendar days and accept timestamp days")
    func dateParsing() {
        #expect(Video.parsePublicationDate("2020-02-30") == nil)
        #expect(Video.parsePublicationDate("garbage") == nil)
        #expect(Video.parsePublicationDate("2020-8-23") == nil)
        #expect(Video.parsePublicationDate("2020-08-23T20:45:00-07:00") == Video.parsePublicationDate("2020-08-23"))
        let unknown = Video(id: "unknown", title: "", channelTitle: "")
        #expect(unknown.publicationLabel == nil)
    }

    @Test("Saved videos from older builds still decode without an exact date")
    func oldVideoJSONDecodes() throws {
        let original = Video(
            id: "saved", title: "Saved video", channelTitle: "Channel", publishedTimeText: "2 years ago")
        let encoded = try JSONEncoder().encode(original)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "publishedDateText")
        let restored = try JSONDecoder().decode(Video.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(restored.publishedDateText == nil)
        #expect(restored.publicationLabel == "2 years ago")
    }
}
