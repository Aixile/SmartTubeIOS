#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// TV settings use a stable category rail and a separate panel for each choice.
struct TVSettingsView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(AuthService.self) private var auth
    @Environment(\.tvSettingsCategoryFocusRequest) private var categoryFocusRequest
    @State private var category: Category = .playback
    @State private var picker: ChoicePicker?
    @State private var showsSignIn = false
    @State private var showsCountry = false
    @State private var showsGitHub = false
    @State private var parentalMode: ParentalControlsMode?
    @State private var confirmation: Confirmation?
    @State private var showsExcludedChannels = false
    @State private var returnRow: String?
    @FocusState private var focusedSetting: String?
    @FocusState private var focusedCategory: String?

    private enum Category: String, CaseIterable {
        case account = "Account", playback = "Playback", feed = "Feed & history", browsing = "Browsing"
        case sponsorBlock = "SponsorBlock", titles = "Video titles", parental = "Parental controls", about = "About"
        var symbol: String {
            switch self {
            case .account: AppSymbol.personCircle
            case .playback: AppSymbol.play
            case .feed: AppSymbol.globe
            case .browsing: AppSymbol.topics
            case .sponsorBlock: AppSymbol.sponsorBlock
            case .titles: AppSymbol.descriptionText
            case .parental: AppSymbol.membersOnly
            case .about: AppSymbol.questionCircle
            }
        }
        var summary: String {
            switch self {
            case .account: "Your YouTube account on this Apple TV."
            case .playback: "Choose how videos play and how your remote controls them."
            case .feed: "Set your region and manage watch history."
            case .browsing: "Make the feed work the way you watch."
            case .sponsorBlock: "Choose which parts of a video to skip."
            case .titles: "Choose the titles and thumbnails you see."
            case .parental: "Protect Settings with a PIN."
            case .about: "SmartTube for Apple TV."
            }
        }
    }

    private struct ChoicePicker {
        let title: String
        let identifier: String
        let choices: [TVPlayerChoice]
        let onSelect: (String) -> Void
    }
    private enum Confirmation: String, Identifiable {
        case signOut = "Sign out of YouTube?"
        case clearHistory = "Clear watch history on this device?"
        case reset = "Reset all settings?"
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            HStack(alignment: .top, spacing: 36) {
                categoryRail.frame(width: 290)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(category.rawValue).font(.system(size: 34, weight: .bold))
                        Text(category.summary).font(.system(size: 20)).foregroundStyle(.white.opacity(0.55))
                            .padding(.bottom, 18)
                        detail
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                    .padding(.bottom, 8)
                }
                .appGlassSurface(cornerRadius: 28)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .id(category)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .left { focusCategory() }
                }
            }
            .padding(.leading, 24).padding(.trailing, TVBrowseLayout.horizontalInset)
            .padding(.top, 12)
            .disabled(picker != nil || showsExcludedChannels)
            if let picker {
                TVPlayerChoicePanel(
                    title: picker.title, identifier: picker.identifier, choices: picker.choices, backTitle: "Settings",
                    onSelect: { id in
                        picker.onSelect(id)
                        self.picker = nil
                    },
                    onBack: { self.picker = nil })
            }
            if showsExcludedChannels { excludedChannelsPanel }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: categoryFocusRequest) { _, _ in focusCategory() }
        .sheet(isPresented: $showsSignIn, onDismiss: restoreSettingFocus) { SignInView() }
        .sheet(isPresented: $showsCountry, onDismiss: restoreSettingFocus) { FeedCountryPicker() }
        .sheet(isPresented: $showsGitHub, onDismiss: restoreSettingFocus) { GitHubQRView() }
        .sheet(item: $parentalMode, onDismiss: restoreSettingFocus) { ParentalControlsSheet(mode: $0) }
        .onChange(of: picker != nil || showsExcludedChannels) { _, visible in
            if !visible { restoreSettingFocus() }
        }
        .onChange(of: confirmation != nil) { _, visible in
            if !visible { restoreSettingFocus() }
        }
        .onChange(of: category) { _, _ in returnRow = nil }
        .confirmationDialog(
            confirmation?.rawValue ?? "",
            isPresented: Binding(
                get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible, presenting: confirmation
        ) { item in
            switch item {
            case .signOut: Button("Sign out", role: .destructive) { auth.signOut() }
            case .clearHistory: Button("Clear history", role: .destructive) { LocalWatchHistoryStore.shared.clear() }
            case .reset: Button("Reset settings", role: .destructive) { store.reset() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier(AccessibilityID.TVSettings.view)
    }

    private var categoryRail: some View {
        VStack(spacing: 10) {
            ForEach(Category.allCases, id: \.self) { item in
                TVSettingsCategoryButton(
                    title: item.rawValue, symbol: item.symbol, selected: category == item,
                    focusID: item.rawValue, focus: $focusedCategory
                ) {
                    category = item
                }
                .accessibilityIdentifier(AccessibilityID.TVSettings.category(item.rawValue))
                .accessibilityAddTraits(category == item ? [.isSelected] : [])
            }
        }
        .appGlassGrouping(spacing: 10)
        .focusSection()
        .accessibilityIdentifier(AccessibilityID.TVSettings.categories)
    }

    private func focusCategory() {
        focusedSetting = nil
        focusedCategory = category.rawValue
    }

    @ViewBuilder private var detail: some View {
        switch category {
        case .account: accountSettings
        case .playback: playbackSettings
        case .feed: feedSettings
        case .browsing: browsingSettings
        case .sponsorBlock: sponsorSettings
        case .titles: titleSettings
        case .parental: parentalSettings
        case .about: aboutSettings
        }
    }

    private var accountSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            if auth.isSignedIn {
                HStack(spacing: 24) {
                    AsyncImage(url: auth.accountAvatarURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: AppSymbol.personCircle).resizable().scaledToFit()
                    }
                    .frame(width: 84, height: 84).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 10) {
                        Text(auth.accountName ?? "YouTube account").font(.system(size: 28, weight: .semibold))
                        Text("Connected to YouTube").font(.system(size: 20)).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
                row("Sign out", id: "signOut") { confirmation = .signOut }
            } else {
                row(
                    "Sign in with Google", id: "signIn",
                    subtitle: "Get your subscriptions and personalized recommendations."
                ) {
                    showsSignIn = true
                }
            }
        }
    }

    private var playbackSettings: some View {
        @Bindable var store = store
        return VStack(spacing: 12) {
            choice(
                "Playback speed", id: "speed", values: AppSettings.availableSpeeds,
                selection: $store.settings.playbackSpeed
            ) {
                $0 == 1 ? "Normal" : "\($0.formatted(.number.precision(.fractionLength(0...2))))×"
            }
            choice(
                "Default quality", id: "quality", values: AppSettings.VideoQuality.allCases,
                selection: $store.settings.preferredQuality
            ) { $0.rawValue.capitalized }
            audioPreference
            toggle(
                "Show captions by default", id: "captionsByDefault",
                subtitle: "Use your last chosen caption language when available.",
                selection: $store.settings.captionsEnabledByDefault)
            choice(
                "Seek back", id: "seekBack", values: AppSettings.availableSeekOptions,
                selection: $store.settings.seekBackSeconds
            ) { "\($0) seconds" }
            choice(
                "Seek forward", id: "seekForward", values: AppSettings.availableSeekOptions,
                selection: $store.settings.seekForwardSeconds
            ) { "\($0) seconds" }
            choice(
                "Hide controls after", id: "controlsTimeout", values: [2, 3, 4, 5, 8, 10],
                selection: $store.settings.controlsHideTimeout
            ) { "\($0) seconds" }
            choice(
                "Video fit", id: "videoFit", values: AppSettings.VideoGravityMode.allCases,
                selection: $store.settings.videoGravityMode
            ) {
                $0 == .fit ? "Fit entire video" : "Fill screen (crop)"
            }
            toggle("Autoplay next video", id: "autoplay", selection: $store.settings.autoplayEnabled)
            toggle("Loop video", id: "loop", selection: $store.settings.loopEnabled)
            toggle("Shuffle", id: "shuffle", selection: $store.settings.shuffleEnabled)
            toggle(
                "Background playback", id: "backgroundPlayback", selection: $store.settings.backgroundPlaybackEnabled)
            toggle("Prefer H.264", id: "preferH264", selection: $store.settings.preferH264)
        }
    }

    private var audioPreference: some View {
        @Bindable var store = store
        let languages: [String?] = [
            AudioTrackPreference.original, AudioTrackPreference.system, "en", "es", "fr", "de", "ja", "ko", "pt-BR",
            "zh-Hans", "zh-Hant",
        ]
        let normalized = Binding<String?>(
            get: { store.settings.preferredAudioLanguage ?? AudioTrackPreference.original },
            set: { store.settings.preferredAudioLanguage = $0 })
        return choice("Audio language", id: "audioLanguage", values: languages, selection: normalized) {
            switch $0 {
            case AudioTrackPreference.original, nil: "Original audio"
            case AudioTrackPreference.system: "Device language"
            default: Locale.current.localizedString(forLanguageCode: $0 ?? "") ?? "Original audio"
            }
        }
    }

    private var feedSettings: some View {
        @Bindable var store = store
        return VStack(spacing: 12) {
            row(
                "Feed country", id: "country", value: FeedCountry.name(for: store.settings.feedCountryCode),
                opensPicker: true
            ) { showsCountry = true }
            choice(
                "Watch history", id: "watchHistory", values: AppSettings.HistoryState.allCases,
                selection: $store.settings.historyState
            ) { $0.rawValue.capitalized }
            toggle("Sync to iCloud", id: "iCloud", selection: $store.settings.iCloudSyncEnabled)
            if !LocalWatchHistoryStore.shared.entries.isEmpty {
                row("Clear history on this device", id: "clearHistory") { confirmation = .clearHistory }
            }
        }
    }

    private var browsingSettings: some View {
        @Bindable var store = store
        return VStack(spacing: 12) {
            toggle("High-resolution thumbnails", id: "highRes", selection: $store.settings.highResThumbnails)
            toggle("Hide Shorts", id: "hideShorts", selection: $store.settings.hideShorts)
            toggle("Hide live Shorts", id: "hideLiveShorts", selection: $store.settings.hideLiveShorts)
            toggle("Hide video premieres", id: "hidePremieres", selection: $store.settings.hideVideoPremieres)
            toggle(
                "Per-device recommendations", id: "perDevice",
                selection: $store.settings.perDeviceRecommendationsEnabled)
            toggle("Hide watched videos", id: "hideWatched", selection: $store.settings.hideWatchedVideos)
            if store.settings.hideWatchedVideos {
                choice(
                    "Watched threshold", id: "watchedThreshold", values: Array(stride(from: 50, through: 100, by: 5)),
                    selection: Binding(
                        get: { Int((store.settings.hideWatchedThreshold * 100).rounded()) },
                        set: { store.settings.hideWatchedThreshold = Double($0) / 100 })
                ) { "\($0)%" }
            }
        }
    }

    private var sponsorSettings: some View {
        @Bindable var store = store
        return VStack(spacing: 12) {
            toggle("Enable SponsorBlock", id: "sponsorBlock", selection: $store.settings.sponsorBlockEnabled)
            if store.settings.sponsorBlockEnabled {
                ForEach(SponsorSegment.Category.allCases, id: \.self) { category in
                    choice(
                        category.displayName, id: "sponsorBlock.\(category.rawValue)",
                        values: AppSettings.SponsorBlockAction.allCases,
                        selection: Binding(
                            get: { store.settings.sponsorBlockActions[category] ?? .nothing },
                            set: { store.settings.sponsorBlockActions[category] = $0 })
                    ) { action in
                        switch action {
                        case .skip: "Skip automatically"
                        case .showToast: "Show skip button"
                        case .nothing: "Play normally"
                        }
                    }
                }
                choice(
                    "Minimum segment length", id: "minimumSegment", values: [0.0, 1, 2, 5, 10],
                    selection: $store.settings.sponsorBlockMinSegmentDuration
                ) {
                    $0 == 0 ? "Off" : "\(Int($0)) seconds"
                }
                row(
                    "Excluded channels", id: "excludedChannels",
                    value: "\(store.settings.sponsorBlockExcludedChannels.count)", opensPicker: true
                ) { showsExcludedChannels = true }
            }
        }
    }

    private var titleSettings: some View {
        @Bindable var store = store
        return VStack(spacing: 12) {
            toggle(
                "Show original video titles", id: "originalTitles",
                subtitle: "Prefer creator titles over automatic translations.",
                selection: $store.settings.preferOriginalTitles)
            toggle(
                "Enable DeArrow", id: "deArrow", subtitle: "Use community alternatives for titles and thumbnails.",
                selection: $store.settings.deArrowEnabled)
        }
    }

    private var parentalSettings: some View {
        VStack(spacing: 12) {
            if store.settings.settingsPINHash == nil {
                row("Set PIN", id: "setPIN", opensPicker: true) { parentalMode = .set }
            } else {
                row("Change PIN", id: "changePIN", opensPicker: true) { parentalMode = .change }
                row("Remove PIN", id: "removePIN", opensPicker: true) { parentalMode = .remove }
            }
        }
    }

    private var aboutSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
            Text("Version \(version) (\(build))").font(.system(size: 24)).foregroundStyle(.secondary).padding(24)
            row("View project on GitHub", id: "github", opensPicker: true) { showsGitHub = true }
            row("Reset all settings", id: "reset") { confirmation = .reset }
        }
    }

    private var excludedChannelsPanel: some View {
        TVPlayerOptionsPanel(
            title: "Excluded channels", subtitle: "Select a channel to enable SponsorBlock again.", isRoot: true,
            backTitle: "Settings",
            identifier: AccessibilityID.TVSettings.picker("excludedChannels"), onBack: { showsExcludedChannels = false }
        ) {
            if store.settings.sponsorBlockExcludedChannels.isEmpty {
                Text("No excluded channels").font(.system(size: 24))
            }
            ForEach(store.settings.sponsorBlockExcludedChannels.sorted(by: { $0.value < $1.value }), id: \.key) {
                id, title in
                TVSettingsRow(
                    title: title, value: "Remove", focusID: id, focus: $focusedSetting
                ) {
                    store.settings.sponsorBlockExcludedChannels.removeValue(forKey: id)
                }
            }
        }
    }

    private func toggle(_ title: String, id: String, subtitle: String? = nil, selection: Binding<Bool>) -> some View {
        TVSettingsRow(
            title: title, value: selection.wrappedValue ? "On" : "Off", subtitle: subtitle,
            selected: selection.wrappedValue,
            focusID: AccessibilityID.TVSettings.row(id), focus: $focusedSetting
        ) {
            selection.wrappedValue.toggle()
        }
        .accessibilityIdentifier(AccessibilityID.TVSettings.row(id))
        .accessibilityValue(selection.wrappedValue ? "On" : "Off")
    }

    private func row(
        _ title: String, id: String, value: String? = nil, subtitle: String? = nil, opensPicker: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        TVSettingsRow(
            title: title, value: value, subtitle: subtitle, opensPicker: opensPicker,
            focusID: AccessibilityID.TVSettings.row(id), focus: $focusedSetting
        ) {
            returnRow = AccessibilityID.TVSettings.row(id)
            action()
        }
        .accessibilityIdentifier(AccessibilityID.TVSettings.row(id))
    }

    private func restoreSettingFocus() {
        guard let returnRow else { return }
        Task { @MainActor in
            await Task.yield()
            focusedSetting = returnRow
        }
    }

    private func choice<Value: Hashable>(
        _ title: String, id: String, values: [Value], selection: Binding<Value>, label: @escaping (Value) -> String
    ) -> some View {
        row(title, id: id, value: label(selection.wrappedValue), opensPicker: true) {
            picker = ChoicePicker(
                title: title, identifier: AccessibilityID.TVSettings.picker(id),
                choices: values.enumerated().map { index, value in
                    TVPlayerChoice(id: String(index), title: label(value), selected: selection.wrappedValue == value)
                },
                onSelect: { id in
                    guard let index = Int(id), values.indices.contains(index) else { return }
                    selection.wrappedValue = values[index]
                })
        }
    }
}
/// A sidebar entry always targets the category rail, regardless of the last
/// setting remembered by the enclosing content focus scope.
private struct TVSettingsCategoryFocusRequestKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var tvSettingsCategoryFocusRequest: Int {
        get { self[TVSettingsCategoryFocusRequestKey.self] }
        set { self[TVSettingsCategoryFocusRequestKey.self] = newValue }
    }
}
#endif
