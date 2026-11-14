import Foundation

public protocol ChannelSubscriptionAPI: Sendable {
    func fetchChannelSubscriptionState(channelId: String) async throws -> Bool?
    func setChannelSubscription(channelId: String, subscribed: Bool) async throws
}

extension InnerTubeAPI: ChannelSubscriptionAPI {
    public func fetchChannelSubscriptionState(channelId: String) async throws -> Bool? {
        guard authToken != nil else { throw APIError.notAuthenticated }
        var body = makeBody(client: tvClientContext)
        body["browseId"] = channelId
        let json = try await postTV(endpoint: "browse", body: body)
        try validateSubscriptionResponse(json)
        if let state = channelSubscriptionState(in: json, channelId: channelId) { return state }
        // The guide can confirm a subscription, but absence from a truncated
        // guide/feed is not evidence that the account is unsubscribed.
        if try await fetchSubscribedChannels().contains(where: { $0.id == channelId }) { return true }
        return nil
    }

    public func setChannelSubscription(channelId: String, subscribed: Bool) async throws {
        guard authToken != nil else { throw APIError.notAuthenticated }
        guard channelId.hasPrefix("UC"), channelId.count > 2 else {
            throw APIError.unavailable("The channel ID is unavailable")
        }
        var body = makeBody(client: tvClientContext)
        body["channelIds"] = [channelId]
        body["params"] = ""
        let endpoint = subscribed ? "subscription/subscribe" : "subscription/unsubscribe"
        let json = try await postTV(endpoint: endpoint, body: body)
        try validateSubscriptionResponse(json)
        if let confirmed = channelSubscriptionState(in: json, channelId: channelId) {
            guard confirmed == subscribed else { throw APIError.unavailable("YouTube did not update the subscription") }
        } else if json["responseContext"] == nil && json["actions"] == nil {
            throw APIError.unavailable("YouTube did not confirm the subscription")
        }
    }

    private func validateSubscriptionResponse(_ json: [String: Any]) throws {
        if let error = json["error"] as? [String: Any] {
            throw APIError.unavailable(error["message"] as? String ?? "YouTube could not update the subscription")
        }
    }

    func channelSubscriptionState(in json: [String: Any], channelId: String) -> Bool? {
        func walk(_ value: Any, depth: Int = 0) -> Bool? {
            guard depth < 40 else { return nil }
            if let object = value as? [String: Any] {
                for key in ["subscribeButtonRenderer", "subscribeButtonViewModel", "updateSubscribeButtonAction"] {
                    if let button = object[key] as? [String: Any] {
                        if let id = button["channelId"] as? String, id != channelId { continue }
                        if let ids = button["channelIds"] as? [String], !ids.contains(channelId) { continue }
                        if let subscribed = button["subscribed"] as? Bool ?? button["isSubscribed"] as? Bool {
                            return subscribed
                        }
                    }
                }
                for key in object.keys.sorted() {
                    if let value = object[key], let state = walk(value, depth: depth + 1) { return state }
                }
            } else if let values = value as? [Any] {
                for value in values {
                    if let state = walk(value, depth: depth + 1) { return state }
                }
            }
            return nil
        }
        return walk(json)
    }
}
