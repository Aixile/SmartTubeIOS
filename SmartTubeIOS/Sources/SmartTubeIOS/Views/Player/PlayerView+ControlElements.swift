import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

private let controlsLog = DiagnosticLogger(category: "Player")

// MARK: - PlayerControlsOverlay
//
// Dedicated view for the interactive transport controls overlaid on the player.
// Extracted from PlayerView.body to reduce the compiled function size and
// the Swift generic type tree depth in __swift5_typeref.

struct PlayerControlsOverlay: View {
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    let video: Video
    let controlScale: CGFloat
    @Binding var showMoreMenu: Bool
    @Binding var channelDestination: ChannelDestination?

    #if os(iOS)
    @Binding var pipController: AVPictureInPictureController?
    @Binding var isPiPActive: Bool
    @Binding var isLandscapeLocked: Bool
    let onToggleOrientation: () -> Void
    @Environment(PlayerStateStore.self) var playerState
    var vm: PlaybackViewModel { playerState.vm }
    #else
    let vm: PlaybackViewModel
    #endif
    #if !os(tvOS)
    @Binding var showQualityPicker: Bool
    @Binding var showSpeedPicker: Bool
    @Binding var showAudioTrackPicker: Bool
    @Binding var showSleepTimerPicker: Bool
    #endif
    #if os(tvOS)
    @Binding var highlightedControl: PlayerView.TVPlayerControl?
    #endif
    @Environment(SettingsStore.self) var store
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Group {
            #if os(iOS)
            if usesCompactLandscapeControls {
                landscapeControls
            } else {
                standardControls
            }
            #else
            standardControls
            #endif
        }
        .frame(width: size.width, height: size.height)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.6), .clear, .clear, .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
            .contentShape(Rectangle())
            .onTapGesture {
                controlsLog.notice("[menu] gradient background tap — controlsVisible=\(vm.controlsVisible)")
                vm.toggleControls()
            }
            #if os(iOS)
            .simultaneousGesture(
                DragGesture(minimumDistance: PlayerReturnGesture.minimumDistance)
                    .onEnded { value in
                        guard !vm.isScrubbing,
                            PlayerReturnGesture.matches(
                                horizontal: value.translation.width, vertical: value.translation.height,
                                allowsSwipeDown: true)
                        else { return }
                        if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                    }
            )
            #endif
        )
        #if os(tvOS)
        .appGlassGrouping(spacing: 0)
        // Controls overlay is not a focus section — the outer view handles all input.
        .onTapGesture { vm.toggleControls() }
        #endif
    }

    private var standardControls: some View {
        let currentVideo = vm.videoDetails(fallback: video)
        return VStack {
            topBar

            #if !os(tvOS)
            VStack(spacing: 8) {
                #if !os(tvOS)
                PlayerUploaderRow(video: currentVideo, foreground: .white) {
                    guard let cid = currentVideo.channelId, !cid.isEmpty else { return }
                    #if os(iOS)
                    NotificationCenter.default.post(name: .openChannel, object: nil, userInfo: ["channelId": cid])
                    if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                    #else
                    channelDestination = ChannelDestination(channelId: cid)
                    #endif
                }
                #endif
                PlayerPublicationInfo(video: currentVideo, foreground: .white.opacity(0.9))
            }
            .padding(.horizontal, 20)
            #endif

            Spacer()

            // Centre: rewind / play-pause / forward
            HStack(spacing: 40) {
                #if os(tvOS)
                seekButton(
                    symbol: "gobackward.\(store.settings.seekBackSeconds)",
                    seconds: -Double(store.settings.seekBackSeconds),
                    tvHighlighted: highlightedControl == .seekBack)
                #else
                seekButton(
                    symbol: "gobackward.\(store.settings.seekBackSeconds)",
                    seconds: -Double(store.settings.seekBackSeconds))
                #endif
                playPauseButton
                #if os(tvOS)
                seekButton(
                    symbol: "goforward.\(store.settings.seekForwardSeconds)",
                    seconds: Double(store.settings.seekForwardSeconds),
                    tvHighlighted: highlightedControl == .seekForward)
                #else
                seekButton(
                    symbol: "goforward.\(store.settings.seekForwardSeconds)",
                    seconds: Double(store.settings.seekForwardSeconds))
                #endif
            }
            .disabled(vm.isLoading)
            .opacity(vm.isLoading ? 0.3 : 1)

            Spacer()

            // Bottom: progress bar + prev/next
            VStack(spacing: 8) {
                #if os(iOS)
                PlayerVideoNavigationButtons(
                    hasPrevious: vm.hasPrevious && !vm.isLoading,
                    hasNext: vm.hasNext && !vm.isLoading,
                    previousIdentifier: AccessibilityID.Player.previousVideo,
                    nextIdentifier: AccessibilityID.Player.nextVideo,
                    onPrevious: { vm.playPrevious() }, onNext: { vm.playNext() }
                )
                .padding(.horizontal, 20)
                #endif
                // Current chapter title — shown whenever chapters are available
                if let chapter = vm.currentChapter {
                    Text(chapter.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: chapter.title)
                }
                progressBar
                #if !os(tvOS)
                quickAccessButtonRow
                #endif
                HStack {
                    // Previous video button
                    #if os(tvOS)
                    tvOverlayControl(
                        highlighted: highlightedControl == .prevVideo,
                        shadowRadius: 14,
                        identifier: AccessibilityID.Player.previousVideo,
                        enabled: vm.hasPrevious && !vm.isLoading,
                        width: 64,
                        height: 64
                    ) {
                        Image(systemName: AppSymbol.previousTrack)
                            .font(.system(size: 18 * controlScale))
                    }
                    #elseif !os(iOS)
                    Button {
                        vm.playPrevious()
                    } label: {
                        Image(systemName: AppSymbol.previousTrack)
                            .font(.system(size: 18 * controlScale))
                            .foregroundStyle(vm.hasPrevious && !vm.isLoading ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                    .disabled(!vm.hasPrevious || vm.isLoading)
                    .accessibilityIdentifier(AccessibilityID.Player.previousVideo)
                    #endif

                    // Previous chapter button — only present when the video has chapters
                    if !vm.chapters.isEmpty {
                        #if os(tvOS)
                        tvOverlayControl(
                            highlighted: highlightedControl == .prevChapter,
                            shadowRadius: 14,
                            identifier: "player.prevChapterBtn",
                            enabled: vm.hasPreviousChapter && !vm.isLoading,
                            width: 64,
                            height: 64
                        ) {
                            Image(systemName: AppSymbol.previousChapter)
                                .font(.system(size: 18 * controlScale))
                        }
                        #else
                        Button {
                            vm.skipToPreviousChapter()
                        } label: {
                            Image(systemName: AppSymbol.previousChapter)
                                .font(.system(size: 18 * controlScale))
                                .foregroundStyle(vm.hasPreviousChapter && !vm.isLoading ? .white : .white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                        .disabled(!vm.hasPreviousChapter || vm.isLoading)
                        .accessibilityIdentifier(AccessibilityID.Player.previousChapter)
                        #endif
                    }

                    #if !os(tvOS)
                    Text(formatDuration(vm.currentTime))
                        .padding(.leading, 6)
                        .accessibilityIdentifier(AccessibilityID.Player.currentTime)
                    Spacer()
                    Text(formatDuration(vm.duration))
                        .padding(.trailing, 6)
                        .accessibilityIdentifier(AccessibilityID.Player.duration)
                    #else
                    Spacer()
                    #endif

                    // Next chapter button — only present when the video has chapters
                    if !vm.chapters.isEmpty {
                        #if os(tvOS)
                        tvOverlayControl(
                            highlighted: highlightedControl == .nextChapter,
                            shadowRadius: 14,
                            identifier: "player.nextChapterBtn",
                            enabled: vm.hasNextChapter && !vm.isLoading,
                            width: 64,
                            height: 64
                        ) {
                            Image(systemName: AppSymbol.nextChapter)
                                .font(.system(size: 18 * controlScale))
                        }
                        #else
                        Button {
                            vm.skipToNextChapter()
                        } label: {
                            Image(systemName: AppSymbol.nextChapter)
                                .font(.system(size: 18 * controlScale))
                                .foregroundStyle(vm.hasNextChapter && !vm.isLoading ? .white : .white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                        .disabled(!vm.hasNextChapter || vm.isLoading)
                        .accessibilityIdentifier(AccessibilityID.Player.nextChapter)
                        #endif
                    }

                    #if os(iOS)
                    orientationAndAudioButtons
                    #endif

                    // Next video button
                    #if os(tvOS)
                    tvOverlayControl(
                        highlighted: highlightedControl == .nextVideo,
                        shadowRadius: 14,
                        identifier: AccessibilityID.Player.nextVideo,
                        enabled: vm.hasNext,
                        width: 64,
                        height: 64
                    ) {
                        Image(systemName: AppSymbol.nextTrack)
                            .font(.system(size: 18 * controlScale))
                    }
                    #elseif !os(iOS)
                    Button {
                        vm.playNext()
                    } label: {
                        Image(systemName: AppSymbol.nextTrack)
                            .font(.system(size: 18 * controlScale))
                            .foregroundStyle(vm.hasNext ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                    .disabled(!vm.hasNext)
                    .accessibilityIdentifier(AccessibilityID.Player.nextVideo)
                    #endif
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                #if os(tvOS)
                .padding(.horizontal, 40)
                #else
                .padding(.horizontal, 20)
                #endif
            }
            .padding(.bottom, 20)
        }
    }

    #if os(tvOS)
    private func tvInformationShortcut(
        _ control: PlayerView.TVPlayerControl, title: String, symbol: String, identifier: String
    ) -> some View {
        tvOverlayControl(
            highlighted: highlightedControl == control, shadowRadius: 12, identifier: identifier
        ) {
            Label(title, systemImage: symbol)
                .font(.system(size: 22, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .accessibilityLabel(title)
    }

    private var tvHeader: some View {
        let currentVideo = vm.videoDetails(fallback: video)
        return HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                VideoTitleText(video: currentVideo)
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("player.titleLabel")
                HStack(spacing: 16) {
                    tvOverlayControl(
                        highlighted: highlightedControl == .channel, shadowRadius: 12,
                        identifier: AccessibilityID.Player.channel,
                        enabled: currentVideo.channelId?.isEmpty == false
                    ) {
                        HStack(spacing: 12) {
                            Image(systemName: AppSymbol.personRectangle)
                            Text(currentVideo.channelTitle)
                                .font(.system(size: 25, weight: .medium))
                                .lineLimit(1)
                            Text("Go to channel", bundle: .module)
                                .font(.system(size: 19, weight: .medium))
                                .opacity(0.7)
                            Image(systemName: AppSymbol.chevronRight).font(.system(size: 18, weight: .semibold))
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    tvInformationShortcut(
                        .description, title: "Description", symbol: AppSymbol.descriptionText,
                        identifier: AccessibilityID.Player.descriptionShortcut)
                    tvInformationShortcut(
                        .comments, title: "Comments", symbol: AppSymbol.comments,
                        identifier: AccessibilityID.Player.commentsShortcut)
                }
                PlayerPublicationInfo(video: currentVideo, foreground: .white.opacity(0.75))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            tvOverlayControl(
                highlighted: highlightedControl == .back, shadowRadius: 12,
                identifier: "player.backButton", width: 64, height: 64
            ) {
                Image(systemName: AppSymbol.chevronLeft).font(.system(size: 30))
            }
            tvOverlayControl(
                highlighted: highlightedControl == .captions, shadowRadius: 12,
                identifier: AccessibilityID.Player.toggleCaptions,
                enabled: !vm.availableCaptions.isEmpty,
                width: 64, height: 64
            ) {
                Image(systemName: AppSymbol.captions)
                    .font(.system(size: 30))
                    .overlay(alignment: .bottom) {
                        Capsule().frame(width: 26, height: 3)
                            .offset(y: 8)
                            .opacity(vm.selectedCaption == nil ? 0 : 1)
                    }
            }
            .accessibilityLabel(vm.selectedCaption == nil ? "Show captions" : "Hide captions")
            .accessibilityValue(
                vm.availableCaptions.isEmpty ? "Unavailable" : (vm.selectedCaption == nil ? "Off" : "On"))
            tvOverlayControl(
                highlighted: highlightedControl == .more, shadowRadius: 12,
                identifier: "player.moreButton", width: 64, height: 64
            ) {
                Image(systemName: AppSymbol.ellipsis).font(.system(size: 30))
            }
        }
        .padding(.horizontal, TVBrowseLayout.horizontalInset)
        .padding(.top, 36)
    }
    #endif

    var topBar: some View {
        #if os(tvOS)
        tvHeader
        #else
        let currentVideo = vm.videoDetails(fallback: video)
        return HStack {
            #if os(tvOS)
            tvOverlayControl(
                highlighted: highlightedControl == .back,
                shadowRadius: 12,
                identifier: "player.backButton",
                width: 64,
                height: 64
            ) {
                Image(systemName: AppSymbol.chevronLeft)
                    .font(.title2)
            }
            #else
            Button {
                #if os(iOS)
                if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                #else
                vm.stop()
                withAnimation(.none) { dismiss() }
                #endif
            } label: {
                Image(systemName: AppSymbol.chevronLeft)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.4))
                    .clipShape(Circle())
            }
            .accessibilityIdentifier("player.backButton")
            #endif
            VStack(alignment: .leading, spacing: 2) {
                VideoTitleText(video: currentVideo)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(size.width > size.height ? 1 : 2)
                    .accessibilityIdentifier("player.titleLabel")
                #if os(tvOS)
                let channelId = currentVideo.channelId
                let channelTitle = currentVideo.channelTitle
                tvOverlayControl(
                    highlighted: highlightedControl == .channel,
                    shadowRadius: 12,
                    identifier: AccessibilityID.Player.channel,
                    enabled: channelId?.isEmpty == false
                ) {
                    Text(channelTitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                #endif
            }
            Spacer()
            #if os(iOS)
            // Picture-in-Picture button — shown when PiP is enabled in settings and supported on this device
            if store.settings.pipEnabled, let pip = pipController {
                Button {
                    if isPiPActive {
                        pip.stopPictureInPicture()
                    } else {
                        pip.startPictureInPicture()
                    }
                } label: {
                    Image(systemName: isPiPActive ? "pip.exit" : "pip.enter")
                        .font(.system(size: 18 * controlScale))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.4))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("player.pipButton")
            }
            // AirPlay route picker
            AirPlayRoutePickerView()
                .frame(width: 40, height: 40)
                .accessibilityIdentifier("player.airPlayButton")
            #endif
            // Share / Download menu
            #if os(tvOS)
            tvOverlayControl(
                highlighted: highlightedControl == .more,
                shadowRadius: 12,
                identifier: "player.moreButton",
                width: 64,
                height: 64
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18 * controlScale))
            }
            #else
            Button {
                controlsLog.notice(
                    "[menu] ... button tapped — controlsVisible=\(vm.controlsVisible) showMoreMenu=\(showMoreMenu)")
                showMoreMenu = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18 * controlScale))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(.black.opacity(0.4))
                    .clipShape(Circle())
            }
            .accessibilityIdentifier("player.moreButton")
            .buttonStyle(.plain)
            #endif
        }
        .padding(.horizontal, usesCompactLandscapeControls ? 0 : 20)
        #if os(tvOS)
        .padding(.top, 0)
        #else
        .padding(.top, usesCompactLandscapeControls ? 0 : max(safeAreaInsets.top, 20))
        #endif
        #endif
    }

    #if os(iOS)
    @ViewBuilder var orientationAndAudioButtons: some View {
        Button(action: onToggleOrientation) {
            Image(systemName: AppSymbol.rotateOrientation)
                .font(.system(size: 18 * controlScale))
                .foregroundStyle(.white)
                .frame(minWidth: BrowseHeaderLayout.controlSize, minHeight: BrowseHeaderLayout.controlSize)
                .background(.black.opacity(0.4))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.Player.rotateOrientation)
        .accessibilityLabel(
            vm.isLandscape
                ? Text("Switch to portrait", bundle: .module)
                : Text("Switch to landscape", bundle: .module)
        )

        // Landscape lock button
        Button {
            isLandscapeLocked.toggle()
        } label: {
            Image(systemName: isLandscapeLocked ? "lock.rotation" : "lock.rotation.open")
                .font(.system(size: 18 * controlScale))
                .foregroundStyle(.white)
                .padding(8)
                .background(.black.opacity(0.4))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("player.landscapeLockButton")

        // Audio-only button
        Button {
            vm.toggleAudioOnlyLive()
            store.settings.audioOnlyMode = vm.isAudioOnlyMode
        } label: {
            Image(systemName: store.settings.audioOnlyMode ? "video" : AppSymbol.audioOnly)
                .font(.system(size: 18 * controlScale))
                .foregroundStyle(store.settings.audioOnlyMode ? Color.accentColor : .white)
                .padding(8)
                .background(.black.opacity(0.4))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("player.audioOnlyButton")
    }
    #endif
}

// MARK: - Control element views

extension PlayerControlsOverlay {

    #if os(tvOS)
    /// The outer player routes remote input; glass is visual and adds no focus targets.
    func tvOverlayControl<Content: View>(
        highlighted: Bool,
        shadowOpacity: Double = 0.85,
        shadowRadius: CGFloat,
        identifier: String,
        enabled: Bool = true,
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(width: width, height: height)
            // Keep the native glass unchanged when focus moves. Animating its
            // tint together with the label color can briefly flash the surface.
            .foregroundStyle(highlighted ? Color.black : Color.white)
            .background(.white.opacity(highlighted ? 1 : 0), in: RoundedRectangle(cornerRadius: 24))
            // Apply glass to the labelled control, not a separate background
            // sibling that GlassEffectContainer can composite over the label.
            .appGlassSurface(cornerRadius: 24, tint: .black.opacity(0.2))
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(.white.opacity(highlighted ? 1 : 0), lineWidth: 3)
            }
            // Keep the label at its native size for sharp text and symbols.
            .animation(nil, value: highlighted)
            .shadow(color: .black.opacity(shadowOpacity * 0.35), radius: shadowRadius)
            .opacity(enabled ? 1 : 0.3)
            .disabled(!enabled)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(identifier)
    }
    #endif

    // MARK: - Play / Pause

    @ViewBuilder
    var playPauseButton: some View {
        #if os(tvOS)
        tvOverlayControl(
            highlighted: highlightedControl == .playPause,
            shadowOpacity: 0.65,
            shadowRadius: 8,
            identifier: "player.playPauseButton",
            width: 88,
            height: 88
        ) {
            playPauseIcon
        }
        #else
        Button {
            vm.togglePlayPause()
        } label: {
            playPauseIcon
                .padding(12)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier("player.playPauseButton")
        #endif
    }

    var playPauseIcon: some View {
        Image(systemName: vm.videoEnded ? "arrow.counterclockwise" : (vm.isPlaying ? "pause.fill" : "play.fill"))
            #if !os(tvOS)
        .renderingMode(.original)
            #endif
            .font(.system(size: 42 * controlScale))
            #if !os(tvOS)
        .foregroundStyle(.white)
        #endif
    }

    // MARK: - Seek buttons

    @ViewBuilder
    func seekButton(symbol: String, seconds: TimeInterval, tvHighlighted: Bool = false) -> some View {
        #if os(tvOS)
        tvOverlayControl(
            highlighted: tvHighlighted,
            shadowOpacity: 0.6,
            shadowRadius: 7,
            identifier: seconds < 0 ? "player.seekBackButton" : "player.seekForwardButton",
            width: 72,
            height: 72
        ) {
            seekIcon(symbol: symbol)
        }
        #else
        Button {
            vm.seekRelative(seconds: seconds)
        } label: {
            seekIcon(symbol: symbol)
                .padding(12)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier(seconds < 0 ? "player.seekBackButton" : "player.seekForwardButton")
        #endif
    }

    func seekIcon(symbol: String) -> some View {
        Image(systemName: symbol)
            #if !os(tvOS)
        .renderingMode(.original)
            #endif
            .font(.system(size: 28 * controlScale))
            #if !os(tvOS)
        .foregroundStyle(.white)
        #endif
    }

    // MARK: - Progress bar

    var progressBar: some View {
        #if os(tvOS)
        tvProgressBar
        #else
        iosProgressBar
        #endif
    }

    var iosProgressBar: some View {
        // Wrap in an outer GeometryReader so the highPriorityGesture below can
        // reference the bar's width.  The gesture is placed on the full-height
        // VStack (tooltip row + track row = 60 pt) so any touch in that area —
        // including the 28 pt invisible tooltip strip above the visible bar — will
        // activate the scrub drag.  Previously the gesture was only on the inner
        // 28 pt track ZStack, which meant touches on the empty tooltip row were
        // silently swallowed without triggering the seek.
        GeometryReader { outerGeo in
            let hPad: CGFloat = 20
            let trackW = outerGeo.size.width - hPad * 2

            VStack(spacing: 4) {
                // Tooltip row — always occupies space so layout doesn't jump
                GeometryReader { geo in
                    if vm.isScrubbing && vm.duration > 0 {
                        let fraction = CGFloat(vm.scrubTime / vm.duration)
                        let thumbX = hPad + trackW * fraction
                        let chapterAtScrub = vm.chapters.last(where: { $0.startTime <= vm.scrubTime })
                        let labelW: CGFloat = chapterAtScrub != nil ? min(outerGeo.size.width * 0.5, 180) : 64
                        let clampedX = min(max(thumbX, hPad + labelW / 2), outerGeo.size.width - hPad - labelW / 2)

                        VStack(spacing: 2) {
                            if let chapter = chapterAtScrub {
                                Text(chapter.title)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Text(formatDuration(vm.scrubTime))
                                .font(.caption.monospacedDigit())
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                        .frame(width: labelW)
                        .position(x: clampedX, y: geo.size.height / 2)
                    }
                }
                .frame(height: usesCompactLandscapeControls ? 0 : 28)
                .offset(y: usesCompactLandscapeControls ? -12 : 0)

                // Track + slider row (custom — fully transparent thumb and track)
                GeometryReader { geo in
                    let time = vm.isScrubbing ? vm.scrubTime : vm.currentTime
                    let progress = vm.duration > 0 ? CGFloat(time / vm.duration) : 0
                    let thumbX = hPad + trackW * progress

                    ZStack {
                        // Background track
                        Capsule()
                            .fill(Color.white.opacity(0.2))
                            .frame(height: 4)
                            .padding(.horizontal, hPad)

                        // Progress fill
                        HStack(spacing: 0) {
                            Capsule()
                                .fill(Color.red.opacity(0.5))
                                .frame(width: max(thumbX - hPad, 0), height: 4)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, hPad)

                        // Thumb
                        Circle()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 16, height: 16)
                            .position(x: thumbX, y: geo.size.height / 2)
                    }
                    .overlay(sponsorBlockMarkers)
                    .overlay(chapterMarkers)
                }
                .frame(height: usesCompactLandscapeControls ? BrowseHeaderLayout.controlSize : 28)
            }
            .contentShape(Rectangle())
            #if !os(tvOS)
            // highPriorityGesture on the full VStack (tooltip + track, 60 pt total)
            // ensures the seek-bar drag beats any child-view tap gestures (e.g.
            // chapter-marker hit areas) and activates even when the touch lands on
            // the invisible tooltip strip above the visible progress bar.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max((value.location.x - hPad) / trackW, 0), 1)
                        if !vm.isScrubbing { vm.beginScrubbing() }
                        vm.updateScrub(to: Double(fraction) * vm.duration)
                    }
                    .onEnded { _ in vm.commitScrub() }
            )
            #endif
        }
        .frame(height: usesCompactLandscapeControls ? BrowseHeaderLayout.controlSize : 60)
        .accessibilityIdentifier("player.progressBar")
    }

    // Chapter tick marks on the progress bar — small white notches at each chapter boundary.
    // Each tick has a 24×44 pt transparent tap area so the user can tap to jump to it.
    var chapterMarkers: some View {
        GeometryReader { geo in
            let hPad: CGFloat = 20
            let trackW = geo.size.width - hPad * 2
            ForEach(vm.chapters) { chapter in
                let x = hPad + trackW * CGFloat(chapter.startTime / max(vm.duration, 1))
                ZStack {
                    // Invisible enlarged hit area
                    Color.clear
                        .frame(width: 24, height: 44)
                    // Visible tick
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 12)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !vm.isScrubbing else { return }
                    vm.seek(to: chapter.startTime)
                }
                .position(x: x, y: geo.size.height / 2)
            }
        }
    }

    // SponsorBlock segment markers on the progress bar
    var sponsorBlockMarkers: some View {
        GeometryReader { geo in
            let hPad: CGFloat = 20
            let trackW = geo.size.width - hPad * 2
            ForEach(vm.sponsorSegments) { seg in
                let x = hPad + trackW * CGFloat(seg.start / max(vm.duration, 1))
                let w = trackW * CGFloat((seg.end - seg.start) / max(vm.duration, 1))
                Rectangle()
                    .fill(seg.category.color.opacity(0.8))
                    .frame(width: max(w, 2), height: 4)
                    .position(x: x + w / 2, y: geo.size.height / 2)
            }
        }
    }
}

// MARK: - Toast/error (PlayerView extension)

extension PlayerView {

    // MARK: - Toast / error

    var sponsorSkipToast: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if let seg = vm.currentToastSegment {
                    Button {
                        vm.skipToastSegment()
                    } label: {
                        #if os(tvOS)
                        Label("Skip \(seg.category.displayName)", systemImage: AppSymbol.skipSegment)
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(skipToastButtonFocused ? Color.black : Color.white)
                            .padding(.horizontal, 24).padding(.vertical, 18)
                            .background(
                                skipToastButtonFocused ? Color.white : Color(white: 0.08).opacity(0.95),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 16).strokeBorder(
                                    .white.opacity(skipToastButtonFocused ? 1 : 0.25))
                            }
                        #else
                        Text("Skip \(seg.category.displayName)")
                        #endif
                    }
                    #if os(tvOS)
                    .buttonStyle(TVHomeNavigationButtonStyle())
                    .focusEffectDisabled()
                    .accessibilityIdentifier(AccessibilityID.Player.skipSegment)
                    #else
                    .buttonStyle(.borderedProminent)
                    .tint(seg.category.color)
                    #endif
                    #if os(tvOS)
                    // When the skip-toast button is focused, D-pad left/right must still
                    // seek. Without this modifier the move event is consumed by the button
                    // and the ConditionalMoveCommand on the player body never fires
                    // (it is intentionally disabled while the toast is active so that the
                    // focus engine can see the button). Adding onMoveCommand here gives
                    // the button a way to pass the direction through to seeking.
                    .onMoveCommand { direction in
                        switch direction {
                        case .left: vm.seekRelative(seconds: -Double(store.settings.seekBackSeconds))
                        case .right: vm.seekRelative(seconds: Double(store.settings.seekForwardSeconds))
                        default: break
                        }
                    }
                    .focused($skipToastButtonFocused)
                    #endif
                    #if os(tvOS)
                    .padding(.trailing, TVBrowseLayout.horizontalInset)
                    .padding(.bottom, 48)
                    #else
                    .padding()
                    #endif
                    .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(.easeInOut, value: vm.currentToastSegment?.id)
    }

    // Returns true when the error is an IP/VPN block (APIError.ipBlocked).
    // Extracted to a separate function so the Swift type-checker does not have to
    // resolve a closure-in-body pattern while simultaneously inferring `some View`.
    private func isIPBlockError(_ err: Error) -> Bool {
        if let apiError = err as? APIError, case .ipBlocked = apiError { return true }
        return false
    }

    // Returns true when the error requires the user to sign in (APIError.signInRequired).
    // Retrying is futile — show a "Sign In" button instead of "Try Again".
    private func isSignInRequiredError(_ err: Error) -> Bool {
        if let apiError = err as? APIError, case .signInRequired = apiError { return true }
        return false
    }

    @ViewBuilder
    func errorBanner(_ err: Error) -> some View {
        // IP-block errors show a specific message and no retry button — retrying
        // with the same IP will also fail and may extend the YouTube block duration.
        let isIPBlock = isIPBlockError(err)
        let isSignInRequired = isSignInRequiredError(err)
        VStack(spacing: 12) {
            HStack {
                Image(systemName: AppSymbol.warning)
                    .foregroundStyle(.yellow)
                Text(err.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.white)
            }
            if !isIPBlock && !isSignInRequired {
                Button {
                    vm.retryLoad()
                } label: {
                    Text("Try Again")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .accessibilityIdentifier("player.retryButton")
            }
            if isSignInRequired {
                SignInButtonView()
            }
        }
        .padding()
        .background(.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding()
        .accessibilityIdentifier(isIPBlock ? "player.ipBlockBanner" : "player.errorBanner")
    }
}

#if !os(tvOS)
// MARK: - Quick-access row (iOS and macOS)
//
// Compact pill buttons giving one-tap access to speed, quality, audio track,
// and sleep-timer pickers without opening the 3-dot more menu.
// Surfaced directly below the progress bar as requested in GitHub issue #52.
extension PlayerControlsOverlay {

    @ViewBuilder var quickAccessButtonRow: some View {
        HStack(spacing: 8) {
            quickAccessButton(
                systemImage: "speedometer",
                label: speedLabel,
                accessibilityId: "player.quickAccess.speed"
            ) { showSpeedPicker = true }

            if !vm.isAudioOnlyMode {
                quickAccessButton(
                    systemImage: "film.stack",
                    label: qualityLabel,
                    accessibilityId: "player.quickAccess.quality"
                ) { showQualityPicker = true }
                .disabled(vm.availableFormats.isEmpty)
                .opacity(vm.availableFormats.isEmpty ? 0.4 : 1)
            }

            if vm.availableAudioTracks.count > 1 {
                quickAccessButton(
                    systemImage: "waveform",
                    label: audioTrackLabel,
                    accessibilityId: "player.quickAccess.audioTrack"
                ) { showAudioTrackPicker = true }
            }

            quickAccessButton(
                systemImage: "moon.zzz",
                label: sleepTimerLabel,
                accessibilityId: "player.quickAccess.sleepTimer"
            ) { showSleepTimerPicker = true }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.quickAccessRow")
    }

    // MARK: - Quick-access label helpers

    private var speedLabel: String {
        store.settings.playbackSpeed == 1.0
            ? "Normal"
            : String(format: "%.2g", store.settings.playbackSpeed) + "×"
    }

    private var qualityLabel: String {
        vm.selectedFormat?.qualityLabel
            ?? (vm.pendingQualityLabel.isEmpty ? "Auto" : vm.pendingQualityLabel)
    }

    private var audioTrackLabel: String {
        vm.selectedAudioTrack.map { $0.isOriginal ? "Original" : $0.languageCode } ?? "Original"
    }

    private var sleepTimerLabel: String {
        vm.sleepTimerMinutes.map { "\($0) min" } ?? "Off"
    }

    // MARK: - Single pill button

    @ViewBuilder
    private func quickAccessButton(
        systemImage: String,
        label: String,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(label, systemImage: systemImage)
                .lineLimit(1)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.18))
                .clipShape(Capsule())
                .frame(minHeight: usesCompactLandscapeControls ? BrowseHeaderLayout.controlSize : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }
}
#endif

// MARK: - Sign-in button (age-restricted / login-required errors)
//
// Isolated into its own view so the @State sheet-presentation flag lives in a
// dedicated scope.  PlayerControlsOverlay cannot hold its own mutable @State in
// the extension methods where this is used, so we delegate to this tiny helper.
private struct SignInButtonView: View {
    @State private var showSignIn = false

    var body: some View {
        Button {
            showSignIn = true
        } label: {
            Text("Sign In")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color.white)
                .clipShape(Capsule())
        }
        .accessibilityIdentifier("player.signInButton")
        .sheet(isPresented: $showSignIn) { SignInView() }
    }
}
