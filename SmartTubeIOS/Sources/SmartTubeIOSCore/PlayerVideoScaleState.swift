import Foundation

/// A playback gesture overrides only the current video, never the saved default.
public struct PlayerVideoScaleState: Sendable {
    private var videoID: String?
    private var overrideMode: AppSettings.VideoGravityMode?

    public init() {}

    public mutating func selectVideo(_ id: String?) {
        guard videoID != id else { return }
        videoID = id
        overrideMode = nil
    }

    public func mode(for id: String?, defaultMode: AppSettings.VideoGravityMode) -> AppSettings.VideoGravityMode {
        videoID == id ? overrideMode ?? defaultMode : defaultMode
    }

    public mutating func toggle(for id: String?, defaultMode: AppSettings.VideoGravityMode) {
        selectVideo(id)
        overrideMode = mode(for: id, defaultMode: defaultMode) == .fit ? .fill : .fit
    }
}

extension AppSettings {
    static let videoFitMigrationVersion = 2

    /// Older player gestures persisted Fill globally, silently cropping later videos.
    /// Repair that default once; explicit choices made after the upgrade are retained.
    @discardableResult
    public mutating func migrateVideoFitDefault() -> Bool {
        guard settingsVersion < Self.videoFitMigrationVersion else { return false }
        videoGravityMode = .fit
        settingsVersion = Self.videoFitMigrationVersion
        return true
    }
}
