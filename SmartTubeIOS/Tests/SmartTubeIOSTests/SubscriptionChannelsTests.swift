import Foundation
import Testing

@testable import SmartTubeIOSCore

private enum SubscriptionChannelsFixture {
    static let firstID = "UC" + String(repeating: "a", count: 22)
    static let secondID = "UC" + String(repeating: "b", count: 22)

    static func tab(_ id: String, title: String) -> [String: Any] {
        let payload = Data([0x8a, 0x03, 0x1a, 0x0a, 0x18]) + Data(id.utf8)
        let params = payload.base64EncodedString().replacingOccurrences(of: "=", with: "%3D")
        return [
            "title": title,
            "endpoint": ["browseEndpoint": ["browseId": "FEsubscriptions", "params": params]],
            "thumbnail": ["thumbnails": [["url": "//example.invalid/avatar.jpg"]]],
        ]
    }

    static func response() -> [String: Any] {
        [
            "contents": [
                "tvBrowseRenderer": [
                    "content": [
                        "tvSecondaryNavRenderer": [
                            "sections": [
                                [
                                    "tvSecondaryNavSectionRenderer": [
                                        "tabs": [
                                            [
                                                "tabRenderer": [
                                                    "title": "All",
                                                    "endpoint": ["browseEndpoint": ["browseId": "FEsubscriptions"]],
                                                ]
                                            ],
                                            ["tabRenderer": tab(firstID, title: "Regular subscription")],
                                            ["expandableTabRenderer": tab(secondID, title: "Another subscription")],
                                            ["tabRenderer": tab(firstID, title: "Duplicate")],
                                            [
                                                "tabRenderer": [
                                                    "title": "Invalid",
                                                    "endpoint": ["browseEndpoint": ["params": "bad"]],
                                                ]
                                            ],
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
    }
}

private final class SubscriptionChannelsURLProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let json: [String: Any] =
            url.path.hasSuffix("/guide")
            ? [
                "items": [
                    [
                        "guideEntryRenderer": [
                            "title": "Paid membership",
                            "navigationEndpoint": ["browseEndpoint": ["browseId": "UC-paid"]],
                        ]
                    ]
                ]
            ]
            : SubscriptionChannelsFixture.response()
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil),
            let data = try? JSONSerialization.data(withJSONObject: json)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("Normal YouTube subscription channels")
struct SubscriptionChannelsTests {
    @Test("TV tabs include regular subscriptions, skip All, deduplicate IDs and normalize avatars")
    func parser() async {
        let channels = await InnerTubeAPI().parseTVSubscriptionChannels(from: SubscriptionChannelsFixture.response())
        #expect(channels.map(\.id) == [SubscriptionChannelsFixture.firstID, SubscriptionChannelsFixture.secondID])
        #expect(channels.first?.title == "Regular subscription")
        #expect(channels.first?.thumbnailURL?.scheme == "https")
        #expect(channels.allSatisfy { $0.isSubscribed })
    }

    @Test("A guide containing only a paid membership cannot replace the normal subscription list")
    func normalSubscriptionsTakePrecedence() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SubscriptionChannelsURLProtocol.self]
        let api = InnerTubeAPI(authToken: "fixture", session: URLSession(configuration: configuration))
        let channels = try await api.fetchSubscribedChannels()
        #expect(channels.map(\.id) == [SubscriptionChannelsFixture.firstID, SubscriptionChannelsFixture.secondID])
    }
}
