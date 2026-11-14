import Foundation

extension InnerTubeAPI {
    /// Normal subscriptions are TV secondary-navigation tabs, not guide entries.
    /// Their FEsubscriptions params carry the canonical channel ID.
    func parseTVSubscriptionChannels(from json: [String: Any]) -> [Channel] {
        let contents = json["contents"] as? [String: Any]
        let browse = contents?["tvBrowseRenderer"] as? [String: Any]
        let content = browse?["content"] as? [String: Any]
        let navigation = content?["tvSecondaryNavRenderer"] as? [String: Any]
        let sections = navigation?["sections"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        var result: [Channel] = []
        for section in sections {
            let renderer = section["tvSecondaryNavSectionRenderer"] as? [String: Any]
            for wrapper in renderer?["tabs"] as? [[String: Any]] ?? [] {
                guard
                    let tab = wrapper["tabRenderer"] as? [String: Any]
                        ?? wrapper["expandableTabRenderer"] as? [String: Any]
                else { continue }
                let endpoint = tab["endpoint"] as? [String: Any] ?? [:]
                let command = endpoint["innertubeCommand"] as? [String: Any] ?? endpoint
                let destination = command["browseEndpoint"] as? [String: Any] ?? [:]
                let browseID = destination["browseId"] as? String ?? ""
                let channelID =
                    browseID.hasPrefix("UC")
                    ? browseID
                    : Self.subscriptionChannelID(
                        params: destination["params"] as? String)
                guard let channelID, seen.insert(channelID).inserted else { continue }
                let title =
                    tab["title"] as? String
                    ?? (tab["title"] as? [String: Any]).flatMap { extractText($0) } ?? ""
                let thumbnail = tab["thumbnail"] as? [String: Any]
                let rawURL = (thumbnail?["thumbnails"] as? [[String: Any]])?.last?["url"] as? String
                let url = rawURL.flatMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
                result.append(Channel(id: channelID, title: title, thumbnailURL: url, isSubscribed: true))
            }
        }
        return result
    }

    private static func subscriptionChannelID(params: String?) -> String? {
        guard let params else { return nil }
        var encoded = (params.removingPercentEncoding ?? params)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let data = Data(base64Encoded: encoded) else { return nil }
        // The protobuf contains the UC identifier as a length-delimited UTF-8
        // string. Match its complete token rather than treating FEsubscriptions
        // itself as a channel or confusing it with the All tab.
        let decoded = String(decoding: data, as: UTF8.self)
        guard
            let range = decoded.range(
                of: #"(?<![A-Za-z0-9_-])UC[A-Za-z0-9_-]{22}(?![A-Za-z0-9_-])"#,
                options: .regularExpression)
        else { return nil }
        return String(decoded[range])
    }
}
