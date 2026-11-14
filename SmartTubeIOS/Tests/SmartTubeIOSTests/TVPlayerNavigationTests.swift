import Testing

@testable import SmartTubeIOSCore

@Suite("TV player navigation with Skip prompts")
struct TVPlayerNavigationTests {
    typealias Control = TVPlayerNavigation.Control

    @Test(arguments: [false, true])
    func skipDoesNotTrapAnyDirection(hasChapters: Bool) {
        for direction in TVPlayerNavigation.Direction.allCases {
            let next = TVPlayerNavigation.next(
                from: .skipSegment, direction: direction, hasChapters: hasChapters, skipAvailable: true)
            #expect(next != .skipSegment)
        }
        #expect(
            TVPlayerNavigation.next(from: .skipSegment, direction: .up, hasChapters: hasChapters, skipAvailable: true)
                == .playPause)
    }

    @Test(arguments: [false, true])
    func everyAvailableControlRemainsReachable(hasChapters: Bool) {
        var reached: Set<Control> = [.playPause]
        var remaining: [Control] = [.playPause]
        while let current = remaining.popLast() {
            for direction in TVPlayerNavigation.Direction.allCases {
                let next = TVPlayerNavigation.next(
                    from: current, direction: direction, hasChapters: hasChapters, skipAvailable: true)
                if reached.insert(next).inserted { remaining.append(next) }
            }
        }
        let available = Control.allCases.filter { hasChapters || ($0 != .prevChapter && $0 != .nextChapter) }
        #expect(reached == Set(available))
    }

    @Test func absentSkipCannotReceiveFocus() {
        for control in Control.allCases {
            for direction in TVPlayerNavigation.Direction.allCases {
                #expect(
                    TVPlayerNavigation.next(
                        from: control, direction: direction, hasChapters: true, skipAvailable: false) != .skipSegment)
            }
        }
    }

    @Test func arrivingSkipPreservesActiveNavigation() {
        for control in Control.allCases {
            #expect(
                TVPlayerNavigation.afterSkipChange(
                    current: control, skipAvailable: true, controlsVisible: true, overlayVisible: false) == control)
        }
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: nil, skipAvailable: true, controlsVisible: false, overlayVisible: false) == .skipSegment)
    }

    @Test func skipNeverTakesFocusFromAnOpenPanel() {
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: nil, skipAvailable: true, controlsVisible: true, overlayVisible: true) == nil)
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: .more, skipAvailable: true, controlsVisible: true, overlayVisible: true) == .more)
    }

    @Test func expiredSkipReturnsToVisibleControlsOnly() {
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: .skipSegment, skipAvailable: false, controlsVisible: true, overlayVisible: false) == .playPause
        )
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: .skipSegment, skipAvailable: false, controlsVisible: false, overlayVisible: false) == nil)
        #expect(
            TVPlayerNavigation.afterSkipChange(
                current: .channel, skipAvailable: false, controlsVisible: true, overlayVisible: false) == .channel)
    }
}
