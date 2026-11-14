import Foundation

/// Shared navigation rules for the Home topics and Library categories.
public enum FeedCategorySwipe {
    public enum Direction: Equatable, Sendable { case previous, next }
    public static let recognitionDistance: CGFloat = 16
    public static let minimumDistance: CGFloat = 100
    private static let horizontalDominance: CGFloat = 2

    public static func direction(horizontal: CGFloat, vertical: CGFloat) -> Direction? {
        guard abs(horizontal) >= minimumDistance else { return nil }
        return dragDirection(horizontal: horizontal, vertical: vertical)
    }

    public static func dragDirection(horizontal: CGFloat, vertical: CGFloat) -> Direction? {
        guard abs(horizontal) > abs(vertical) * horizontalDominance else { return nil }
        return horizontal < 0 ? .next : .previous
    }

    public static func adjacentIndex(from index: Int, count: Int, direction: Direction) -> Int? {
        guard (0..<count).contains(index) else { return nil }
        let target = index + (direction == .next ? 1 : -1)
        return (0..<count).contains(target) ? target : nil
    }
}
