import Foundation
import SmartTubeIOSCore

extension PlaybackViewModel {
    /// History must also work when playback takes a fallback stream path, and
    /// must not wait for recommendations or end cards before opening its record.
    func resolveWatchHistory(videoID: String) {
        historyTrackingTask?.cancel()
        tracker.setTrackingURLs(nil)
        guard settings.historyState == .enabled, let token = currentAuthToken else { return }
        historyTrackingTask = Task { [weak self, api] in
            await api.setAuthToken(token)
            let urls = await api.fetchHistoryTrackingURLs(videoId: videoID)
            guard let self, !Task.isCancelled,
                self.currentVideoId == videoID, self.currentAuthToken == token,
                self.settings.historyState == .enabled
            else { return }
            self.tracker.setTrackingURLs(urls)
            // Catch up if playback already started while tracking was resolving.
            if self.currentTime > 0, self.duration > 0 {
                await self.tracker.checkpoint(position: self.currentTime, duration: self.duration)
            }
        }
    }
}
