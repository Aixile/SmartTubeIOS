import SmartTubeIOSCore
import SwiftUI

/// Shared touch interface for comments, server sorting, and nested replies.
struct CommentsOverlayView: View {
    let model: CommentsController
    let onDismiss: () -> Void
    #if os(tvOS)
    var focusNamespace: Namespace.ID
    #endif
    var accessibilityId: String? = nil

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 0) {
                HStack {
                    Button(action: close) {
                        Image(systemName: model.depth == 0 ? AppSymbol.xmark : AppSymbol.chevronLeft)
                            .font(.system(size: 16, weight: .semibold)).padding(12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.depth == 0 ? "Close comments" : "Back to parent thread")
                    Spacer()
                    Text(model.depth == 0 ? "Comments" : "Replies").fontWeight(.semibold)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, 4)
                Divider()
                if model.depth == 0 {
                    Picker("Sort comments", selection: Binding(get: { model.sort }, set: { model.selectSort($0) })) {
                        ForEach(CommentSort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).padding()
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            if let parent = model.currentList.parent {
                                CommentRowView(comment: parent).padding()
                                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            }
                            if model.isLoading {
                                ProgressView().frame(maxWidth: .infinity).padding(40)
                            } else if model.comments.isEmpty && model.currentList.error == nil {
                                Text(model.depth == 0 ? "No comments available." : "No replies available.")
                                    .foregroundStyle(.secondary).padding()
                            }
                            ForEach(model.comments) { comment in
                                VStack(alignment: .leading, spacing: 10) {
                                    CommentRowView(comment: comment)
                                    if comment.hasReplies {
                                        Button {
                                            model.openReplies(to: comment)
                                        } label: {
                                            Label(
                                                comment.replyCount.map { "View replies (\($0))" } ?? "View replies",
                                                systemImage: AppSymbol.comments)
                                        }
                                        .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                                        .accessibilityIdentifier(AccessibilityID.Player.comment(comment.id))
                                    }
                                }
                                .id(comment.id)
                            }
                            if let error = model.currentList.error {
                                Text(error).foregroundStyle(.secondary)
                                Button("Try again") { model.retry() }
                            } else if model.currentList.continuation != nil {
                                Button(model.currentList.isLoadingMore ? "Loading…" : "Load more") { model.loadMore() }
                                    .disabled(model.currentList.isLoadingMore)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                    .frame(maxHeight: 440)
                    .onChange(of: model.depth) { old, new in
                        if new < old, let id = model.lastClosedThreadID { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            #if os(tvOS)
            .focusScope(focusNamespace).onExitCommand(perform: close)
            #endif
            .padding(.horizontal, 8).safeAreaPadding(.horizontal).padding(.bottom, 8)
        }
        .ignoresSafeArea()
        .accessibilityIdentifier(accessibilityId ?? AccessibilityID.TVPlayerOptions.comments)
    }

    private func close() {
        if !model.closeReplies() { onDismiss() }
    }
}
