import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("Video fit and per-video zoom")
struct PlayerVideoScaleStateTests {
    @Test("Zooming a video never changes the saved fit default")
    func currentVideoOnly() {
        let settings = AppSettings()
        var state = PlayerVideoScaleState()
        state.toggle(for: "first", defaultMode: settings.videoGravityMode)
        #expect(state.mode(for: "first", defaultMode: settings.videoGravityMode) == .fill)
        #expect(settings.videoGravityMode == .fit)
        state.selectVideo("first")
        #expect(state.mode(for: "first", defaultMode: .fit) == .fill)
        state.toggle(for: "first", defaultMode: .fit)
        #expect(state.mode(for: "first", defaultMode: .fit) == .fit)
    }

    @Test("The next video fits even before the view receives the video-change notification")
    func nextVideoDoesNotInheritZoom() {
        var state = PlayerVideoScaleState()
        state.toggle(for: "first", defaultMode: .fit)
        #expect(state.mode(for: "second", defaultMode: .fit) == .fit)
        state.selectVideo("second")
        state.selectVideo("first")
        #expect(state.mode(for: "first", defaultMode: .fit) == .fit)
    }

    @Test("An explicit saved default remains available independently of a temporary gesture")
    func explicitDefault() {
        var state = PlayerVideoScaleState()
        #expect(state.mode(for: "first", defaultMode: .fill) == .fill)
        state.toggle(for: "first", defaultMode: .fill)
        #expect(state.mode(for: "first", defaultMode: .fill) == .fit)
        state.selectVideo("second")
        #expect(state.mode(for: "second", defaultMode: .fill) == .fill)
    }

    @Test("Upgrading repairs legacy global crop without resetting other preferences")
    func legacyCropMigration() throws {
        var settings = AppSettings()
        settings.settingsVersion = 1
        settings.videoGravityMode = .fill
        settings.playbackSpeed = 1.5
        settings.seekBackSeconds = 15
        let migrated = settings.migrateVideoFitDefault()
        #expect(migrated)
        #expect(settings.videoGravityMode == .fit)
        #expect(settings.playbackSpeed == 1.5)
        #expect(settings.seekBackSeconds == 15)
        let stored = try JSONEncoder().encode(settings)
        var reloaded = try JSONDecoder().decode(AppSettings.self, from: stored)
        reloaded.videoGravityMode = .fill
        let migratedAgain = reloaded.migrateVideoFitDefault()
        #expect(!migratedAgain)
        #expect(reloaded.videoGravityMode == .fill)
    }

    @Test("Settings from before version tracking are repaired too")
    func unversionedSettings() throws {
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"videoGravityMode":"fill"}"#.utf8))
        let migrated = settings.migrateVideoFitDefault()
        #expect(migrated)
        #expect(settings.videoGravityMode == .fit)
    }
}
