/// The TV player keeps a single remote-navigation path, including transient Skip prompts.
public enum TVPlayerNavigation {
    public enum Control: CaseIterable, Hashable, Sendable {
        case back, channel, description, comments, captions, more
        case seekBack, playPause, seekForward
        case prevVideo, prevChapter, nextChapter, nextVideo, skipSegment

        fileprivate var isTopRow: Bool {
            switch self {
            case .back, .channel, .description, .comments, .captions, .more: true
            default: false
            }
        }
        fileprivate var isCenterRow: Bool {
            switch self {
            case .seekBack, .playPause, .seekForward: true
            default: false
            }
        }
    }

    public enum Direction: CaseIterable, Sendable { case left, right, up, down }

    public static func next(
        from current: Control, direction: Direction, hasChapters: Bool, skipAvailable: Bool
    ) -> Control {
        if current == .skipSegment {
            guard skipAvailable else { return .playPause }
            switch direction {
            case .left: return .seekBack
            case .right: return .seekForward
            case .up: return .playPause
            case .down: return .nextVideo
            }
        }
        switch direction {
        case .left:
            switch current {
            case .more: return .captions
            case .captions: return .back
            case .back: return .comments
            case .comments: return .description
            case .description: return .channel
            case .playPause: return .seekBack
            case .seekForward: return .playPause
            case .prevChapter: return .prevVideo
            case .nextChapter: return .prevChapter
            case .nextVideo: return hasChapters ? .nextChapter : .prevVideo
            default: return current
            }
        case .right:
            switch current {
            case .back: return .captions
            case .captions: return .more
            case .channel: return .description
            case .description: return .comments
            case .comments: return .back
            case .seekBack: return .playPause
            case .playPause: return .seekForward
            case .prevVideo: return hasChapters ? .prevChapter : .nextVideo
            case .prevChapter: return .nextChapter
            case .nextChapter: return .nextVideo
            case .nextVideo: return skipAvailable ? .skipSegment : current
            default: return current
            }
        case .up:
            if current == .channel || current == .description || current == .comments { return .more }
            if current.isCenterRow {
                switch current {
                case .seekBack: return .channel
                case .seekForward: return .comments
                default: return .description
                }
            }
            if !current.isTopRow {
                switch current {
                case .prevVideo, .prevChapter: return .seekBack
                default: return .seekForward
                }
            }
            return current
        case .down:
            if current.isTopRow { return .playPause }
            if current.isCenterRow {
                switch current {
                case .seekBack: return hasChapters ? .prevChapter : .prevVideo
                default: return hasChapters ? .nextChapter : .nextVideo
                }
            }
            return skipAvailable ? .skipSegment : current
        }
    }

    /// An arriving prompt must not take over active navigation or a modal panel.
    public static func afterSkipChange(
        current: Control?, skipAvailable: Bool, controlsVisible: Bool, overlayVisible: Bool
    ) -> Control? {
        guard !overlayVisible else { return current }
        if skipAvailable { return current ?? .skipSegment }
        return current == .skipSegment ? (controlsVisible ? .playPause : nil) : current
    }
}
