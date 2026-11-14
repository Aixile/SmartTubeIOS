import Foundation

extension InnerTubeAPI: HistorySyncReporting {
    /// Uses a fresh authenticated playback session. The outbox verifies account
    /// history separately because an accepted stats ping alone is not confirmation.
    public func uploadWatchHistory(videoID: String, position: TimeInterval, duration: TimeInterval) async throws {
        guard authToken != nil || sapisid != nil,
            let urls = await fetchHistoryTrackingURLs(videoId: videoID),
            Self.trackingSession(from: urls) != nil
        else { throw APIError.unavailable("YouTube history session is unavailable.") }
        try Task.checkCancellation()
        let cpn = Self.generateCPN()
        await reportPlaybackStarted(
            videoId: videoID, cpn: cpn, trackingURLs: urls, lengthSeconds: duration, startPosition: 0)
        try Task.checkCancellation()
        await reportWatchtime(
            videoId: videoID, cpn: cpn, trackingURLs: urls, lengthSeconds: duration, segmentStart: 0,
            segmentEnd: min(position, duration))
    }
}
