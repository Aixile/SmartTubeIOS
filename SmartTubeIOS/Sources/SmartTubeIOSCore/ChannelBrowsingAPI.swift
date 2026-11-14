import Foundation

public enum ChannelVideoSource: Equatable, Sendable { case uploads, streams }

public protocol ChannelBrowsingAPI: Sendable {
    func fetchChannel(
        channelId: String, source: ChannelVideoSource
    ) async throws -> (channel: Channel, videos: VideoGroup)
    func fetchChannelVideos(channelId: String, continuationToken: String?) async throws -> VideoGroup
    func fetchChannelStreams(channelId: String, continuationToken: String?) async throws -> VideoGroup
}

public extension ChannelBrowsingAPI {
    func fetchChannel(channelId: String) async throws -> (channel: Channel, videos: VideoGroup) {
        try await fetchChannel(channelId: channelId, source: .uploads)
    }
}
