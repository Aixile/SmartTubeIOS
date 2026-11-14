import SmartTubeIOSCore
import SwiftUI

extension View {
    func feedCategorySwiping(
        selection: Int, count: Int, enabled: Bool = true,
        onSwipe: @escaping (FeedCategorySwipe.Direction) -> Void
    ) -> some View {
        #if os(iOS)
        modifier(FeedCategorySwipeModifier(selection: selection, count: count, enabled: enabled, onSwipe: onSwipe))
        #else
        self
        #endif
    }

    /// Horizontal shelves and swipe-to-delete rows retain their own gestures.
    func excludesFeedCategorySwiping() -> some View {
        #if os(iOS)
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: FeedCategorySwipeExclusions.self, value: [geometry.frame(in: .global)])
            }
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct FeedCategorySwipeExclusions: PreferenceKey {
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

private struct FeedCategorySwipeModifier: ViewModifier {
    let selection: Int
    let count: Int
    let enabled: Bool
    let onSwipe: (FeedCategorySwipe.Direction) -> Void
    @State private var excludedFrames: [CGRect] = []
    @State private var blocksCurrentDrag: Bool?
    @State private var dragOffset: CGFloat = 0
    @State private var direction: FeedCategorySwipe.Direction = .next
    @GestureState private var isDragging = false
    private static let edgeResistance: CGFloat = 0.18
    private static let settlingAnimation = Animation.interactiveSpring(response: 0.3, dampingFraction: 0.86)

    func body(content: Content) -> some View {
        if enabled {
            GeometryReader { geometry in
                ZStack {
                    content
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .offset(x: dragOffset)
                        .id(selection)
                        .transition(
                            .asymmetric(
                                insertion: .offset(x: direction == .next ? geometry.size.width : -geometry.size.width),
                                removal: .offset(x: direction == .next ? -geometry.size.width : geometry.size.width)))
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .clipped()
                .simultaneousGesture(swipeGesture(width: geometry.size.width))
            }
            .onPreferenceChange(FeedCategorySwipeExclusions.self) { excludedFrames = $0 }
            .onChange(of: isDragging) { _, active in
                if !active {
                    withAnimation(Self.settlingAnimation) { dragOffset = 0 }
                    blocksCurrentDrag = nil
                }
            }
        } else {
            content
        }
    }

    private func swipeGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: FeedCategorySwipe.recognitionDistance, coordinateSpace: .global)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { value in
                if blocksCurrentDrag == nil {
                    blocksCurrentDrag =
                        excludedFrames.contains { $0.contains(value.startLocation) }
                        || FeedCategorySwipe.dragDirection(
                            horizontal: value.translation.width, vertical: value.translation.height) == nil
                }
                guard blocksCurrentDrag == false else { return }
                direction = value.translation.width < 0 ? .next : .previous
                let canNavigate =
                    FeedCategorySwipe.adjacentIndex(from: selection, count: count, direction: direction) != nil
                let translation =
                    min(abs(value.translation.width), width)
                    * (value.translation.width < 0 ? -1.0 : 1.0)
                dragOffset = translation * (canNavigate ? 1 : Self.edgeResistance)
            }
            .onEnded { value in
                let target = FeedCategorySwipe.direction(
                    horizontal: value.translation.width, vertical: value.translation.height)
                withAnimation(Self.settlingAnimation) {
                    if blocksCurrentDrag == false, let target,
                        FeedCategorySwipe.adjacentIndex(from: selection, count: count, direction: target) != nil
                    {
                        onSwipe(target)
                    }
                    dragOffset = 0
                }
                blocksCurrentDrag = nil
            }
    }
}
#endif
