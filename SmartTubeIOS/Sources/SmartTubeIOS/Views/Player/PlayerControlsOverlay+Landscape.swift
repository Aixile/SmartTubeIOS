import SmartTubeIOSCore
import SwiftUI

extension PlayerControlsOverlay {
    var usesCompactLandscapeControls: Bool {
        #if os(iOS)
        size.width > size.height
        #else
        false
        #endif
    }

    #if os(iOS)
    var landscapeControls: some View {
        let currentVideo = vm.videoDetails(fallback: video)
        return VStack(spacing: 4) {
            topBar

            HStack(spacing: 16) {
                PlayerUploaderRow(video: currentVideo, foreground: .white) {
                    guard let channelID = currentVideo.channelId, !channelID.isEmpty else { return }
                    NotificationCenter.default.post(name: .openChannel, object: nil, userInfo: ["channelId": channelID])
                    if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                }
                .frame(maxWidth: size.width * 0.45)
                PlayerPublicationInfo(video: currentVideo, foreground: .white.opacity(0.9))
            }

            Spacer(minLength: 0)

            HStack(spacing: 28) {
                adjacentVideoButton(previous: true)
                seekButton(
                    symbol: "gobackward.\(store.settings.seekBackSeconds)",
                    seconds: -Double(store.settings.seekBackSeconds))
                playPauseButton
                seekButton(
                    symbol: "goforward.\(store.settings.seekForwardSeconds)",
                    seconds: Double(store.settings.seekForwardSeconds))
                adjacentVideoButton(previous: false)
            }

            Spacer(minLength: 0)

            if let chapter = vm.currentChapter {
                Text(chapter.title)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 0) {
                if !vm.chapters.isEmpty { chapterButton(previous: true) }
                Text(formatDuration(vm.currentTime))
                    .accessibilityIdentifier(AccessibilityID.Player.currentTime)
                progressBar
                Text(formatDuration(vm.duration))
                    .accessibilityIdentifier(AccessibilityID.Player.duration)
                if !vm.chapters.isEmpty { chapterButton(previous: false) }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.9))

            HStack(spacing: 12) {
                quickAccessButtonRow
                Spacer(minLength: 0)
                orientationAndAudioButtons
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func adjacentVideoButton(previous: Bool) -> some View {
        let enabled = (previous ? vm.hasPrevious : vm.hasNext) && !vm.isLoading
        return Button {
            if previous { vm.playPrevious() } else { vm.playNext() }
        } label: {
            Image(systemName: previous ? AppSymbol.previousTrack : AppSymbol.nextTrack)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: BrowseHeaderLayout.controlSize, height: BrowseHeaderLayout.controlSize)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(previous ? "Previous video" : "Next video")
        .accessibilityIdentifier(previous ? AccessibilityID.Player.previousVideo : AccessibilityID.Player.nextVideo)
    }

    private func chapterButton(previous: Bool) -> some View {
        let enabled = (previous ? vm.hasPreviousChapter : vm.hasNextChapter) && !vm.isLoading
        return Button {
            if previous { vm.skipToPreviousChapter() } else { vm.skipToNextChapter() }
        } label: {
            Image(systemName: previous ? AppSymbol.previousChapter : AppSymbol.nextChapter)
                .foregroundStyle(.white)
                .frame(width: BrowseHeaderLayout.controlSize, height: BrowseHeaderLayout.controlSize)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(previous ? "Previous chapter" : "Next chapter")
        .accessibilityIdentifier(previous ? AccessibilityID.Player.previousChapter : AccessibilityID.Player.nextChapter)
    }
    #endif
}
