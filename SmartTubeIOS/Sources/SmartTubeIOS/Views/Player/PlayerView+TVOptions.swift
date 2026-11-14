#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

extension PlayerView {
    var tvOptionsOverlay: some View {
        let currentVideo = vm.videoDetails(fallback: video)
        return TVPlayerOptionsPanel(
            title: "Playback options", subtitle: currentVideo.title, isRoot: true,
            identifier: AccessibilityID.TVPlayerOptions.menu, onBack: { showMoreMenu = false }
        ) {
            tvOptionsSection("PLAYBACK")
            tvOption(
                .speed, title: "Playback speed", symbol: AppSymbol.playbackSpeed,
                value: store.settings.playbackSpeed == 1
                    ? "Normal" : tvSpeedText(store.settings.playbackSpeed),
                opensPicker: true
            ) { tvOpenPicker(.speed) }
            if !vm.availableFormats.isEmpty {
                tvOption(
                    .quality, title: "Quality", symbol: AppSymbol.videoQuality,
                    value: vm.selectedFormat?.qualityLabel
                        ?? (vm.pendingQualityLabel.isEmpty ? "Auto" : vm.pendingQualityLabel),
                    opensPicker: true
                ) { tvOpenPicker(.quality) }
            }
            if !vm.availableCaptions.isEmpty {
                tvOption(
                    .captions, title: "Captions", symbol: AppSymbol.captions,
                    value: vm.selectedCaption?.name ?? "Off", opensPicker: true
                ) { tvOpenPicker(.captions) }
            }
            if vm.availableAudioTracks.count > 1 {
                tvOption(
                    .audioTrack, title: "Audio track", symbol: AppSymbol.waveform,
                    value: vm.selectedAudioTrack?.name ?? "Original", opensPicker: true
                ) { tvOpenPicker(.audioTrack) }
            }
            tvOption(
                .sleepTimer, title: "Sleep timer", symbol: AppSymbol.sleepTimer,
                value: vm.sleepTimerMinutes.map { "\($0) min" } ?? "Off", opensPicker: true
            ) { tvOpenPicker(.sleepTimer) }
            tvOption(
                .audioOnly, title: "Audio only", symbol: AppSymbol.audioOnly,
                value: vm.isAudioOnlyMode ? "On" : "Off"
            ) {
                vm.toggleAudioOnlyLive()
                store.settings.audioOnlyMode = vm.isAudioOnlyMode
                showMoreMenu = false
            }
            if currentVideo.playlistId == CurrentQueueStore.playlistID {
                tvOption(
                    .queueShuffle, title: "Shuffle queue", symbol: AppSymbol.shuffle,
                    value: store.settings.queueShuffleEnabled ? "On" : "Off"
                ) {
                    store.settings.queueShuffleEnabled.toggle()
                }
            }
            if authService.isSignedIn {
                tvOptionsSection("YOUR FEEDBACK")
                tvOption(
                    .like, title: vm.likeStatus == .like ? "Liked" : "Like", symbol: AppSymbol.thumbsUp,
                    selected: vm.likeStatus == .like
                ) {
                    vm.like()
                    showMoreMenu = false
                }
                tvOption(
                    .dislike, title: vm.likeStatus == .dislike ? "Disliked" : "Dislike", symbol: AppSymbol.thumbsDown,
                    selected: vm.likeStatus == .dislike
                ) {
                    vm.dislike()
                    showMoreMenu = false
                }
            }
            tvOptionsSection("ABOUT THIS VIDEO")
            if currentVideo.channelId?.isEmpty == false {
                tvOption(
                    .channel, title: "Go to channel", symbol: AppSymbol.personRectangle,
                    value: currentVideo.channelTitle, opensPicker: true
                ) { tvOpenChannel() }
            }
            if !(currentVideo.description ?? "").isEmpty {
                tvOption(.description, title: "Description", symbol: AppSymbol.descriptionText, opensPicker: true) {
                    tvOpenPicker(.description)
                }
            }
            tvOption(.comments, title: "Comments", symbol: AppSymbol.comments, opensPicker: true) {
                tvOpenPicker(.comments)
                loadComments()
            }
            tvOption(
                .statsForNerds, title: "Stats for nerds", symbol: AppSymbol.statistics,
                value: vm.statsForNerdsVisible ? "On" : "Off"
            ) {
                vm.toggleStatsForNerds()
                showMoreMenu = false
            }
        }
        .focusScope(moreMenuNamespace)
        .defaultFocus($moreMenuFocusedRow, tvOptionsReturnRow)
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            moreMenuFocusedRow = tvOptionsReturnRow
        }
    }

    private func tvSpeedText(_ speed: Double) -> String {
        "\(speed.formatted(.number.precision(.fractionLength(0...2))))×"
    }

    private func tvOptionsSection(_ title: String) -> some View {
        Text(title).font(.system(size: 16, weight: .bold)).tracking(2)
            .foregroundStyle(.white.opacity(0.45)).padding(.top, 12).padding(.bottom, 6)
    }

    private func tvOption(
        _ row: MoreMenuRow, title: String, symbol: String, value: String? = nil,
        selected: Bool = false, opensPicker: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            TVPlayerOptionLabel(
                title: title, symbol: symbol, value: value, selected: selected,
                showsChevron: opensPicker, focused: moreMenuFocusedRow == row)
        }
        .buttonStyle(TVPlayerOptionButtonStyle())
        .focusEffectDisabled()
        .focused($moreMenuFocusedRow, equals: row)
        .prefersDefaultFocus(row == tvOptionsReturnRow, in: moreMenuNamespace)
        .accessibilityIdentifier(AccessibilityID.TVPlayerOptions.row(row.rawValue))
    }

    private func tvOpenPicker(_ row: MoreMenuRow) {
        tvOptionsReturnRow = row
        showMoreMenu = false
        switch row {
        case .quality: showQualityPicker = true
        case .speed: showSpeedPicker = true
        case .sleepTimer: showSleepTimerPicker = true
        case .captions: showCaptionPicker = true
        case .audioTrack: showAudioTrackPicker = true
        case .description: showDescriptionSheet = true
        case .comments: showCommentsSheet = true
        default: break
        }
    }

    func tvReturnToOptions() {
        showQualityPicker = false
        showSpeedPicker = false
        showSleepTimerPicker = false
        showCaptionPicker = false
        showAudioTrackPicker = false
        showDescriptionSheet = false
        showCommentsSheet = false
        showMoreMenu = true
    }

    var tvQualityPickerOverlay: some View {
        let automatic = TVPlayerChoice(
            id: AccessibilityID.TVPlayerOptions.automaticChoice, title: "Auto", subtitle: "Adapt to your connection",
            selected: vm.selectedFormat == nil)
        let choices =
            [automatic]
            + vm.availableFormats.map {
                TVPlayerChoice(
                    id: $0.id.uuidString, title: $0.qualityLabel, subtitle: $0.codecShortLabel,
                    selected: vm.selectedFormat?.id == $0.id)
            }
        return TVPlayerChoicePanel(
            title: "Quality", identifier: AccessibilityID.TVPlayerOptions.quality, choices: choices
        ) { id in
            let format = vm.availableFormats.first { $0.id.uuidString == id }
            vm.selectFormat(format)
            qualityToastMessage = format.map { "\($0.qualityLabel) · may take up to 30s" } ?? "Auto quality"
            showQualityPicker = false
        } onBack: {
            tvReturnToOptions()
        }
        .task { await vm.prefetchAllQualityTracks() }
    }

    var tvSpeedPickerOverlay: some View {
        let choices = AppSettings.availableSpeeds.map {
            TVPlayerChoice(
                id: String($0), title: $0 == 1 ? "Normal (1×)" : tvSpeedText($0),
                selected: abs(store.settings.playbackSpeed - $0) < 0.01)
        }
        return TVPlayerChoicePanel(
            title: "Playback speed", identifier: AccessibilityID.TVPlayerOptions.speed, choices: choices
        ) { id in
            guard let speed = Double(id) else { return }
            store.settings.playbackSpeed = speed
            vm.setPlaybackSpeed(speed)
            showSpeedPicker = false
        } onBack: {
            tvReturnToOptions()
        }
    }

    var tvSleepTimerPickerOverlay: some View {
        let choices =
            [
                TVPlayerChoice(
                    id: AccessibilityID.TVPlayerOptions.offChoice, title: "Off", selected: vm.sleepTimerMinutes == nil)
            ]
            + PlaybackViewModel.sleepTimerOptions.map {
                TVPlayerChoice(id: String($0), title: "\($0) minutes", selected: vm.sleepTimerMinutes == $0)
            }
        return TVPlayerChoicePanel(
            title: "Sleep timer", identifier: AccessibilityID.TVPlayerOptions.sleepTimer, choices: choices
        ) { id in
            vm.setSleepTimer(minutes: Int(id))
            showSleepTimerPicker = false
        } onBack: {
            tvReturnToOptions()
        }
    }

    var tvCaptionPickerOverlay: some View {
        let choices =
            [
                TVPlayerChoice(
                    id: AccessibilityID.TVPlayerOptions.offChoice, title: "Off", selected: vm.selectedCaption == nil)
            ]
            + vm.availableCaptions.map {
                TVPlayerChoice(
                    id: $0.id, title: $0.name, subtitle: $0.isAutoGenerated ? "Auto-generated" : nil,
                    selected: vm.selectedCaption?.id == $0.id)
            }
        return TVPlayerChoicePanel(
            title: "Captions", identifier: AccessibilityID.TVPlayerOptions.captions, choices: choices
        ) { id in
            vm.selectCaption(vm.availableCaptions.first { $0.id == id })
            showCaptionPicker = false
        } onBack: {
            tvReturnToOptions()
        }
    }

    var tvAudioTrackPickerOverlay: some View {
        let original = TVPlayerChoice(
            id: AccessibilityID.TVPlayerOptions.automaticChoice, title: "Original audio",
            subtitle: "Use the creator’s audio by default",
            selected: store.settings.preferredAudioLanguage == AudioTrackPreference.original)
        let choices =
            [original]
            + vm.availableAudioTracks.map {
                TVPlayerChoice(
                    id: $0.id, title: $0.name, subtitle: $0.isOriginal ? "Original" : nil,
                    selected: store.settings.preferredAudioLanguage != AudioTrackPreference.original
                        && vm.selectedAudioTrack?.id == $0.id)
            }
        return TVPlayerChoicePanel(
            title: "Audio track", identifier: AccessibilityID.TVPlayerOptions.audio, choices: choices
        ) { id in
            let track = vm.availableAudioTracks.first { $0.id == id }
            vm.selectAudioTrack(track)
            store.settings.preferredAudioLanguage =
                track.map(AudioTrackPreference.savedPreference(for:)) ?? AudioTrackPreference.original
            showAudioTrackPicker = false
        } onBack: {
            tvReturnToOptions()
        }
    }

    var tvDescriptionOverlay: some View {
        let currentVideo = vm.videoDetails(fallback: video)
        return TVPlayerOptionsPanel(
            title: "Description", identifier: AccessibilityID.TVPlayerOptions.description, onBack: tvReturnToOptions
        ) {
            VideoTitleText(video: currentVideo).font(.system(size: 28, weight: .semibold))
            Text(currentVideo.channelTitle).font(.system(size: 23)).foregroundStyle(.secondary)
            PlayerPublicationInfo(video: currentVideo)
            Text(descriptionAttributedString(currentVideo.description ?? "No description available."))
                .font(.system(size: 24)).lineSpacing(8).padding(.top, 16)
                .focusable()
        }
        .focusScope(descriptionOverlayNamespace)
    }

    var tvCommentsOverlay: some View {
        TVPlayerOptionsPanel(
            title: "Comments", identifier: AccessibilityID.TVPlayerOptions.comments, onBack: tvReturnToOptions
        ) {
            if vm.comments.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if vm.comments.comments.isEmpty {
                Text("No comments available.").font(.system(size: 24)).foregroundStyle(.secondary)
            } else {
                ForEach(vm.comments.comments) { comment in
                    CommentRowView(comment: comment).padding(20)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
                        .focusable()
                }
            }
        }
        .focusScope(commentsOverlayNamespace)
    }
}
#endif
