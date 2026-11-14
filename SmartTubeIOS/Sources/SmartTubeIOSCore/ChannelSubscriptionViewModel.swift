import Foundation
import Observation

@MainActor @Observable
public final class ChannelSubscriptionViewModel {
    public private(set) var isSubscribed: Bool?
    public private(set) var isLoading = false
    public private(set) var isUpdating = false
    public private(set) var errorMessage: String?
    private let api: any ChannelSubscriptionAPI
    private var channelId: String?
    private var generation = 0

    public init(api: any ChannelSubscriptionAPI = InnerTubeAPI()) { self.api = api }

    public func load(channelId: String) async {
        generation += 1
        let requestGeneration = generation
        self.channelId = channelId
        isSubscribed = nil
        errorMessage = nil
        isLoading = true
        defer { if generation == requestGeneration { isLoading = false } }
        do {
            let state = try await api.fetchChannelSubscriptionState(channelId: channelId)
            guard !Task.isCancelled, generation == requestGeneration else { return }
            isSubscribed = state
        } catch {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            errorMessage = error.localizedDescription
        }
    }

    public func toggle() async {
        guard let channelId, !isUpdating, !isLoading else { return }
        let requestGeneration = generation
        let requestedState = !(isSubscribed ?? false)
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }
        do {
            try await api.setChannelSubscription(channelId: channelId, subscribed: requestedState)
            guard !Task.isCancelled, generation == requestGeneration else { return }
            isSubscribed = requestedState
        } catch {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            errorMessage = error.localizedDescription
        }
    }
}
