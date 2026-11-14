import Foundation
import Testing

@testable import SmartTubeIOSCore

private actor SubscriptionFake: ChannelSubscriptionAPI {
    var subscribed: Bool?
    var fails = false
    var updates: [(String, Bool)] = []
    init(subscribed: Bool?) { self.subscribed = subscribed }
    func failUpdates() { fails = true }
    func fetchChannelSubscriptionState(channelId: String) -> Bool? { subscribed }
    func setChannelSubscription(channelId: String, subscribed: Bool) throws {
        updates.append((channelId, subscribed))
        if fails { throw APIError.httpError(403) }
        self.subscribed = subscribed
    }
}

private final class SubscriptionURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        var json = "{}"
        if request.value(forHTTPHeaderField: "X-Subscription-Fixture") == "error" {
            json = #"{"error":{"message":"Subscription denied"}}"#
        } else if url.path.hasSuffix("/browse") {
            json = #"{"header":{"subscribeButtonRenderer":{"channelId":"UC-fixture","subscribed":false}}}"#
        } else if let body = bodyData(),
            let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let context = object["context"] as? [String: Any],
            let clientContext = context["client"] as? [String: Any],
            clientContext["clientName"] as? String == "TVHTML5",
            object["channelIds"] as? [String] == ["UC-fixture"],
            request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token",
            request.value(forHTTPHeaderField: "X-YouTube-Client-Name") == InnerTubeClients.TV.nameID,
            url.host == "youtubei.googleapis.com", url.query == nil
        {
            let subscribed = url.path.hasSuffix("/subscribe")
            json = """
                {"responseContext":{},"actions":[{"updateSubscribeButtonAction":{"channelId":"UC-fixture","subscribed":\(subscribed)}}]}
                """
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    private func bodyData() -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}

@Suite("Channel subscription")
struct ChannelSubscriptionTests {
    @Test("Following and unfollowing update the YouTube state through the API")
    @MainActor func followsThroughAPI() async {
        let api = SubscriptionFake(subscribed: false)
        let model = ChannelSubscriptionViewModel(api: api)
        await model.load(channelId: "UC-fixture")
        #expect(model.isSubscribed == false)
        await model.toggle()
        #expect(model.isSubscribed == true)
        await model.toggle()
        #expect(model.isSubscribed == false)
        let updates = await api.updates
        #expect(updates.map(\.0) == ["UC-fixture", "UC-fixture"])
        #expect(updates.map(\.1) == [true, false])
    }

    @Test("A rejected change preserves the previous subscription and exposes an error")
    @MainActor func rejectedUpdate() async {
        let api = SubscriptionFake(subscribed: true)
        let model = ChannelSubscriptionViewModel(api: api)
        await model.load(channelId: "UC-fixture")
        await api.failUpdates()
        await model.toggle()
        #expect(model.isSubscribed == true)
        #expect(model.errorMessage != nil)
        #expect(!model.isUpdating)
    }

    @Test("An unknown subscription state can only subscribe, never accidentally unsubscribe")
    @MainActor func unknownState() async {
        let api = SubscriptionFake(subscribed: nil)
        let model = ChannelSubscriptionViewModel(api: api)
        await model.load(channelId: "UC-fixture")
        await model.toggle()
        #expect(model.isSubscribed == true)
        #expect(await api.updates.map(\.1) == [true])
    }

    @Test("TV requests use Bearer authentication, canonical channel IDs and both subscription endpoints")
    func authenticatedTransport() async throws {
        let api = makeAPI()
        #expect(try await api.fetchChannelSubscriptionState(channelId: "UC-fixture") == false)
        try await api.setChannelSubscription(channelId: "UC-fixture", subscribed: true)
        try await api.setChannelSubscription(channelId: "UC-fixture", subscribed: false)
    }

    @Test("HTTP-success error responses and unacknowledged responses cannot report success")
    func serverRejection() async {
        await #expect(throws: APIError.self) {
            try await makeAPI(fixture: "error").setChannelSubscription(channelId: "UC-fixture", subscribed: true)
        }
        await #expect(throws: APIError.self) {
            try await makeAPI().setChannelSubscription(channelId: "UC-unknown", subscribed: true)
        }
        await #expect(throws: APIError.self) {
            try await InnerTubeAPI().setChannelSubscription(channelId: "UC-fixture", subscribed: true)
        }
    }

    @Test("Subscription parsing preserves false and ignores another channel's button")
    func subscriptionParser() async {
        let api = InnerTubeAPI()
        let json: [String: Any] = [
            "actions": [
                ["updateSubscribeButtonAction": ["channelId": "UC-other", "subscribed": true]],
                ["updateSubscribeButtonAction": ["channelId": "UC-fixture", "subscribed": false]],
            ]
        ]
        #expect(await api.channelSubscriptionState(in: json, channelId: "UC-fixture") == false)
        #expect(await api.channelSubscriptionState(in: [:], channelId: "UC-fixture") == nil)
    }

    private func makeAPI(fixture: String? = nil) -> InnerTubeAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SubscriptionURLProtocol.self]
        if let fixture { configuration.httpAdditionalHeaders = ["X-Subscription-Fixture": fixture] }
        return InnerTubeAPI(authToken: "fixture-token", session: URLSession(configuration: configuration))
    }
}
