#if os(tvOS)
import SwiftUI

/// A separate modal navigation root, including when the player came from Library.
struct TVPlayerChannelView: View {
    let channelId: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ChannelView(channelId: channelId, onReturn: { dismiss() })
        }
        .background(Color.black.ignoresSafeArea())
    }
}
#endif
