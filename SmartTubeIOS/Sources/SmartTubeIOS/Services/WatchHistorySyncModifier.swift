import CryptoKit
import SmartTubeIOSCore
import SwiftUI

/// Keeps the outbox scoped to one sign-in and respects the app's history setting.
struct WatchHistorySyncModifier: ViewModifier {
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var settings
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.scenePhase) private var scenePhase

    private var accountID: String? {
        guard let refresh = auth.refreshToken else { return nil }
        // A stable, non-secret partition across access-token refreshes. Re-signing
        // in creates a separate partition instead of sending another account's outbox.
        return SHA256.hash(data: Data(refresh.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private var context: String {
        "\(accountID ?? ""):\(auth.accessToken ?? ""):\(settings.settings.historyState.rawValue)"
    }

    func body(content: Content) -> some View {
        content
            .task(id: context) {
                let token = auth.accessToken
                await api.setAuthToken(token)
                guard !Task.isCancelled else { return }
                WatchHistorySync.shared.configure(
                    accountID: accountID, reporter: token == nil ? nil : api,
                    enabled: settings.settings.historyState == .enabled)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { WatchHistorySync.shared.retry() }
            }
    }
}
