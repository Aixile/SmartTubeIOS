import Foundation
import Testing

@testable import SmartTubeIOSCore

@MainActor private final class HistorySyncFake: HistorySyncReporting {
    var confirmed: Set<String> = []
    var uploads: [String] = []
    var acceptsUploads = true
    var fails = false

    func fetchHistory(continuationToken: String?) async throws -> VideoGroup {
        if fails { throw APIError.httpError(503) }
        return VideoGroup(videos: confirmed.sorted().map { Video(id: $0, title: $0, channelTitle: "Creator") })
    }
    func uploadWatchHistory(videoID: String, position: TimeInterval, duration: TimeInterval) async throws {
        uploads.append(videoID)
        if acceptsUploads { confirmed.insert(videoID) }
    }
}

@Suite("New watch history sync") @MainActor
struct HistorySyncTests {
    @Test("Only new playback is queued; disabled history and other accounts cannot upload")
    func newWatchesOnly() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let local = LocalWatchHistoryStore(defaults: defaults)
        local.record(Video(id: "old-local", title: "Old", channelTitle: "Creator"))
        let sync = WatchHistorySync(defaults: defaults)
        let api = HistorySyncFake()
        sync.configure(accountID: "a", reporter: api, enabled: true)
        #expect(sync.pendingCount == 0)
        sync.record(accountID: "b", videoID: "wrong-account", position: 10, duration: 100)
        sync.record(accountID: "a", videoID: "not-played", position: 0, duration: 100)
        sync.record(accountID: "a", videoID: "new-watch", position: 10, duration: 100)
        await sync.retry()?.value
        #expect(api.uploads == ["new-watch"])
        #expect(sync.pendingCount == 0)
        sync.configure(accountID: "a", reporter: api, enabled: false)
        sync.record(accountID: "a", videoID: "disabled", position: 10, duration: 100)
        #expect(sync.pendingCount == 0)
    }

    @Test("Accepted uploads remain pending until account history confirms them, across app restarts")
    func confirmationAndPersistence() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let api = HistorySyncFake()
        api.acceptsUploads = false
        let sync = WatchHistorySync(defaults: defaults)
        sync.configure(accountID: "a", reporter: api, enabled: true)
        sync.record(accountID: "a", videoID: "pending", position: 30, duration: 200)
        await sync.retry()?.value
        #expect(sync.pendingCount == 1)
        #expect(sync.errorMessage != nil)
        let reopened = WatchHistorySync(defaults: defaults)
        reopened.configure(accountID: "b", reporter: api, enabled: true)
        #expect(reopened.pendingCount == 0)
        #expect(api.uploads == ["pending"])
        api.acceptsUploads = true
        reopened.configure(accountID: "a", reporter: api, enabled: true)
        await reopened.retry()?.value
        #expect(reopened.pendingCount == 0)
        #expect(api.uploads == ["pending", "pending"])
        #expect(reopened.errorMessage == nil)
    }

    @Test("Offline watches retry later and existing account watches need no duplicate upload")
    func offlineRetry() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let api = HistorySyncFake()
        api.fails = true
        let sync = WatchHistorySync(defaults: defaults)
        sync.configure(accountID: "a", reporter: api, enabled: true)
        sync.record(accountID: "a", videoID: "already-saved", position: 30, duration: 200)
        await sync.retry()?.value
        #expect(sync.pendingCount == 1)
        api.fails = false
        api.confirmed.insert("already-saved")
        await sync.retry()?.value
        #expect(sync.pendingCount == 0)
        #expect(api.uploads.isEmpty)
    }

    @Test("A later History refresh clears pending watches confirmed after the upload returned")
    func delayedConfirmation() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let api = HistorySyncFake()
        api.acceptsUploads = false
        let sync = WatchHistorySync(defaults: defaults)
        sync.configure(accountID: "a", reporter: api, enabled: true)
        sync.record(accountID: "a", videoID: "delayed", position: 30, duration: 200)
        await sync.retry()?.value
        #expect(sync.pendingCount == 1)
        sync.confirm(videoIDs: ["delayed"])
        #expect(sync.pendingCount == 0)
        #expect(sync.errorMessage == nil)
    }
}
