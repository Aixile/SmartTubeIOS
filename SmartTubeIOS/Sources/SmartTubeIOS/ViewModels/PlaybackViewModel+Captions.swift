import Foundation
import SmartTubeIOSCore

// MARK: - Caption Track Selection (thin wrapper — logic lives in CaptionsManager)

extension PlaybackViewModel {

    public func selectCaption(_ track: CaptionTrack?, rememberLanguage: Bool = true) {
        captionsManager.selectCaption(track, currentTime: currentTime)
        settings.captionsEnabledByDefault = track != nil
        // Keep the last language when switching Off, so enabling the default
        // again restores that language rather than discarding the preference.
        if rememberLanguage, let track { settings.preferredCaptionLanguage = track.languageCode }
    }

    func updateCaptionCue(for time: TimeInterval) {
        captionsManager.updateCaptionCue(for: time)
    }

    /// Applies the saved caption language preference to the available tracks.
    /// Call this after `availableCaptions` is populated on video load.
    func autoApplyCaptionPreference(tracks: [CaptionTrack]) {
        guard
            let track = CaptionPreference.select(
                from: tracks, enabled: settings.captionsEnabledByDefault,
                preferredLanguage: settings.preferredCaptionLanguage)
        else { return }
        captionsManager.selectCaption(track, currentTime: currentTime)
    }
}
