import Foundation
import Observation

public protocol HistorySyncReporting: Sendable {
    func fetchHistory(continuationToken: String?) async throws -> VideoGroup
    func uploadWatchHistory(videoID: String, position: TimeInterval, duration: TimeInterval) async throws
}

/// A durable outbox for actual playback checkpoints, never imported older local history.
@MainActor @Observable
public final class WatchHistorySync {
    public static let shared = WatchHistorySync()
    private static let defaultsKey = "smarttube.youtubeHistoryOutbox.v1"
    private static let maximumEntries = 300

    struct Entry: Codable, Equatable, Sendable {
        let accountID: String
        let videoID: String
        let position: TimeInterval
        let duration: TimeInterval
        let recordedAt: Date
    }

    public private(set) var accountID: String?
    public private(set) var isSyncing = false
    public private(set) var errorMessage: String?
    private var entries: [Entry]
    private let defaults: UserDefaults
    private var reporter: (any HistorySyncReporting)?
    private var enabled = false
    @ObservationIgnored private var task: Task<Void, Never>?
    private var generation = UUID()

    public var pendingCount: Int { entries.filter { $0.accountID == accountID }.count }

    /// Reconcile server history fetched by browsing as well as by the uploader;
    /// YouTube can publish a new watch after the upload's immediate verification.
    public func confirm(videoIDs: Set<String>) {
        guard let accountID else { return }
        entries.removeAll { $0.accountID == accountID && videoIDs.contains($0.videoID) }
        if pendingCount == 0 { errorMessage = nil }
        persist()
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries =
            defaults.data(forKey: Self.defaultsKey).flatMap {
                try? JSONDecoder().decode([Entry].self, from: $0)
            } ?? []
    }

    public func configure(accountID: String?, reporter: (any HistorySyncReporting)?, enabled: Bool) {
        task?.cancel()
        generation = UUID()
        task = nil
        isSyncing = false
        self.accountID = accountID
        self.reporter = reporter
        self.enabled = enabled
        errorMessage = nil
        retry()
    }

    /// Called only for new playback with a known positive playhead and duration.
    public func record(accountID: String?, videoID: String, position: TimeInterval, duration: TimeInterval) {
        guard enabled, let accountID, accountID == self.accountID, !videoID.isEmpty,
            position.isFinite, duration.isFinite, position > 0, duration > 0
        else { return }
        entries.removeAll { $0.accountID == accountID && $0.videoID == videoID }
        entries.append(
            Entry(
                accountID: accountID, videoID: videoID, position: min(position, duration), duration: duration,
                recordedAt: Date()))
        if entries.count > Self.maximumEntries { entries.removeFirst(entries.count - Self.maximumEntries) }
        persist()
        retry()
    }

    @discardableResult
    public func retry() -> Task<Void, Never>? {
        guard enabled, !isSyncing, let accountID, let reporter, pendingCount > 0 else { return task }
        let batch = entries.filter { $0.accountID == accountID }
        let generation = generation
        isSyncing = true
        errorMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.generation == generation {
                    self.isSyncing = false
                    self.task = nil
                }
            }
            do {
                var confirmed = Set(try await reporter.fetchHistory(continuationToken: nil).videos.map(\.id))
                for entry in batch {
                    guard !Task.isCancelled, self.generation == generation else { return }
                    if !confirmed.contains(entry.videoID) {
                        try await reporter.uploadWatchHistory(
                            videoID: entry.videoID, position: entry.position, duration: entry.duration)
                        guard !Task.isCancelled, self.generation == generation else { return }
                        confirmed = Set(try await reporter.fetchHistory(continuationToken: nil).videos.map(\.id))
                    }
                    guard !Task.isCancelled, self.generation == generation else { return }
                    if confirmed.contains(entry.videoID) {
                        self.entries.removeAll { $0 == entry }
                        self.persist()
                    } else {
                        self.errorMessage = "Waiting for YouTube to confirm watch history."
                    }
                }
            } catch {
                guard !Task.isCancelled, self.generation == generation else { return }
                self.errorMessage = "Watch history will retry syncing when connected."
            }
        }
        return task
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
