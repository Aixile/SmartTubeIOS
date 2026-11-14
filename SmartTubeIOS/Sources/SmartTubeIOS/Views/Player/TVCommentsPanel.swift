#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// Remote-friendly server sorting, paging, and navigation into nested reply threads.
struct TVCommentsPanel: View {
    let model: CommentsController
    let returnsToPlayer: Bool
    let onBack: () -> Void
    @FocusState private var focusedItem: String?
    @State private var backFocusRequest = 0

    private var selectedSortID: String {
        model.sort == .top ? AccessibilityID.Comments.top : AccessibilityID.Comments.newest
    }

    private var rowIDs: [String] {
        var ids = model.comments.map { AccessibilityID.Player.comment($0.id) }
        if model.currentList.parent != nil { ids.insert(AccessibilityID.Comments.parent, at: 0) }
        if model.currentList.error != nil {
            ids.append(AccessibilityID.Comments.retry)
        } else if model.currentList.continuation != nil {
            ids.append(AccessibilityID.Comments.loadMore)
        }
        return ids
    }

    var body: some View {
        ScrollViewReader { proxy in
            TVPlayerOptionsPanel(
                title: model.depth == 0 ? "Comments" : "Replies",
                isRoot: model.depth == 0 && returnsToPlayer,
                backTitle: model.depth == 0 ? nil : (model.depth == 1 ? "Comments" : "Replies"),
                prefersBackFocus: true, backFocusRequest: backFocusRequest,
                onDownFromBack: { focusedItem = model.depth == 0 ? selectedSortID : rowIDs.first },
                identifier: AccessibilityID.TVPlayerOptions.comments, onBack: onBack
            ) {
                if model.depth == 0 { sortControls }
                if let parent = model.currentList.parent {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Replying to \(parent.author)").font(.system(size: 20, weight: .semibold))
                        CommentRowView(comment: parent)
                    }
                    .padding(20)
                    .background(
                        focusedItem == AccessibilityID.Comments.parent ? Color.white : .white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                    .foregroundStyle(focusedItem == AccessibilityID.Comments.parent ? Color.black : .white)
                    .focusable().focusEffectDisabled()
                    .focused($focusedItem, equals: AccessibilityID.Comments.parent)
                    .onMoveCommand { move(from: AccessibilityID.Comments.parent, direction: $0) }
                    .id(AccessibilityID.Comments.parent)
                }
                if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else if model.comments.isEmpty && model.currentList.error == nil {
                    Text(model.depth == 0 ? "No comments available." : "No replies available.")
                        .font(.system(size: 24)).foregroundStyle(.secondary)
                }
                ForEach(model.comments) { comment in
                    commentRow(comment)
                }
                if let error = model.currentList.error {
                    Text(error).font(.system(size: 22)).foregroundStyle(.secondary)
                    action("Try again", id: AccessibilityID.Comments.retry) { model.retry() }
                } else if model.currentList.continuation != nil {
                    action(
                        model.currentList.isLoadingMore ? "Loading…" : "Load more",
                        id: AccessibilityID.Comments.loadMore
                    ) {
                        model.loadMore()
                    }
                }
            }
            .onChange(of: focusedItem) { _, id in
                if let id { proxy.scrollTo(id, anchor: .top) }
            }
            .onChange(of: model.depth) { old, new in
                if new < old, let id = model.lastClosedThreadID {
                    focusedItem = AccessibilityID.Player.comment(id)
                } else {
                    focusedItem = nil
                    backFocusRequest += 1
                }
            }
            .onChange(of: model.sort) { _, _ in focusedItem = selectedSortID }
        }
    }

    private var sortControls: some View {
        HStack(spacing: 12) {
            sortButton(.top, id: AccessibilityID.Comments.top)
            sortButton(.newest, id: AccessibilityID.Comments.newest)
        }
        .padding(.bottom, 8)
    }

    private func sortButton(_ sort: CommentSort, id: String) -> some View {
        Button {
            model.selectSort(sort)
        } label: {
            HStack(spacing: 8) {
                if model.sort == sort { Image(systemName: AppSymbol.checkmark) }
                Text(sort.title)
            }
            .font(.system(size: 20, weight: .semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .foregroundStyle(focusedItem == id ? Color.black : .white)
            .background(
                focusedItem == id ? Color.white : .white.opacity(model.sort == sort ? 0.18 : 0.06),
                in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(TVPlayerOptionButtonStyle()).focusEffectDisabled()
        .focused($focusedItem, equals: id)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(model.sort == sort ? [.isSelected] : [])
        .onMoveCommand { direction in
            switch direction {
            case .down: focusedItem = rowIDs.first
            case .left: focusedItem = AccessibilityID.Comments.top
            case .right: focusedItem = AccessibilityID.Comments.newest
            case .up: focusBack()
            @unknown default: break
            }
        }
        .id(id)
    }

    private func commentRow(_ comment: Comment) -> some View {
        let id = AccessibilityID.Player.comment(comment.id)
        return Button {
            model.openReplies(to: comment)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                CommentRowView(comment: comment)
                if comment.hasReplies {
                    Label(
                        comment.replyCount.map { "View replies (\($0))" } ?? "View replies",
                        systemImage: AppSymbol.comments
                    )
                    .font(.system(size: 21, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .foregroundStyle(focusedItem == id ? Color.black : .white)
            .background(focusedItem == id ? Color.white : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(TVPlayerOptionButtonStyle()).focusEffectDisabled()
        .focused($focusedItem, equals: id)
        .onMoveCommand { move(from: id, direction: $0) }
        .accessibilityIdentifier(id)
        .id(id)
    }

    private func action(_ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.system(size: 23, weight: .semibold))
                .frame(maxWidth: .infinity).padding(20)
                .foregroundStyle(focusedItem == id ? Color.black : .white)
                .background(
                    focusedItem == id ? Color.white : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(TVPlayerOptionButtonStyle()).focusEffectDisabled()
        .focused($focusedItem, equals: id)
        .onMoveCommand { move(from: id, direction: $0) }
        .accessibilityIdentifier(id).id(id)
    }

    private func focusBack() {
        focusedItem = nil
        backFocusRequest += 1
    }

    private func move(from id: String, direction: MoveCommandDirection) {
        guard let index = rowIDs.firstIndex(of: id) else { return }
        switch direction {
        case .down:
            if index + 1 < rowIDs.count { focusedItem = rowIDs[index + 1] }
        case .up:
            if index > 0 {
                focusedItem = rowIDs[index - 1]
            } else if model.depth == 0 {
                focusedItem = selectedSortID
            } else {
                focusBack()
            }
        default: break
        }
    }
}
#endif
