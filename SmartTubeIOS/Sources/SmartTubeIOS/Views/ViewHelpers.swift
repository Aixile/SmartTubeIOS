import SmartTubeIOSCore
import SwiftUI

// MARK: - ShortsPresentation
//
// Shared Identifiable wrapper used by BrowseView and ChannelView to present
// ShortsPlayerView via .fullScreenCover(item:).

struct ShortsPresentation: Identifiable {
    let id = UUID()
    let videos: [Video]
    let startIndex: Int
}

// MARK: - ChannelDestination
//
// Identifiable wrapper used to drive navigationDestination(item:) for channel navigation
// triggered by the .openChannel NotificationCenter event.

struct ChannelDestination: Identifiable, Hashable {
    let channelId: String
    var id: String { channelId }
}

// MARK: - Shared layout constants

enum BrowseHeaderLayout {
    static let controlSize: CGFloat = 44
}

/// TV cards need room for readable titles and a focus outline from couch distance.
#if os(tvOS)
enum TVBrowseLayout {
    static let columns = 3
    static let horizontalInset: CGFloat = 56
    static let cornerRadius: CGFloat = 16
    static let focusScale: CGFloat = 1.025
    static let sidebarWidth: CGFloat = 272
    static let compactSidebarWidth: CGFloat = 84
    static let shelfCardWidth: CGFloat = 560
    static let thumbnailAspectRatio: CGFloat = 16 / 9
    static let cardMetadataHeight: CGFloat = 224
    static let shelfVerticalInset: CGFloat = 20
    static let shelfHeight = shelfCardWidth / thumbnailAspectRatio + cardMetadataHeight + shelfVerticalInset * 2
    static let brandGradient = LinearGradient(
        colors: [Color(red: 0.62, green: 0.42, blue: 1), Color(red: 0.32, green: 0.36, blue: 0.95)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
let videoGridRowSpacing: CGFloat = 40
let videoGridColumns = Array(
    repeating: GridItem(.flexible(), spacing: videoGridRowSpacing), count: TVBrowseLayout.columns)
#else
let videoGridRowSpacing: CGFloat = 12

/// Fixed (not adaptive) columns avoid the rotation hit-test mismatch of issue #82.
func videoGridColumns(_ settings: AppSettings, landscape: Bool) -> [GridItem] {
    let count = landscape ? settings.gridColumnsLandscape : settings.gridColumnsPortrait
    return Array(repeating: GridItem(.flexible(), spacing: videoGridRowSpacing), count: count)
}
#endif

// MARK: - Layout orientation

private struct IsLandscapeLayoutKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// `true` when the root window is wider than tall; set by `RootView`.
    var isLandscapeLayout: Bool {
        get { self[IsLandscapeLayoutKey.self] }
        set { self[IsLandscapeLayoutKey.self] = newValue }
    }
}

// MARK: - Accent color

extension AppSettings.AccentColorChoice {
    /// `nil` falls back to the `AccentColor` asset.
    public var color: Color? {
        switch self {
        case .system: return nil
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .mint: return .mint
        case .teal: return .teal
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        }
    }

    var displayName: String {
        switch self {
        case .system: return String(localized: "Default", bundle: .module)
        case .red: return String(localized: "Red", bundle: .module)
        case .orange: return String(localized: "Orange", bundle: .module)
        case .yellow: return String(localized: "Yellow", bundle: .module)
        case .green: return String(localized: "Green", bundle: .module)
        case .mint: return String(localized: "Mint", bundle: .module)
        case .teal: return String(localized: "Teal", bundle: .module)
        case .blue: return String(localized: "Blue", bundle: .module)
        case .indigo: return String(localized: "Indigo", bundle: .module)
        case .purple: return String(localized: "Purple", bundle: .module)
        case .pink: return String(localized: "Pink", bundle: .module)
        }
    }

    /// Pre-tinted, because Picker menus re-tint template images with the current accent.
    var swatch: Image {
        #if canImport(UIKit)
        let tint = color.map { UIColor($0) } ?? UIColor(named: "AccentColor") ?? .systemBlue
        let base = UIImage(systemName: AppSymbol.colorSwatch) ?? UIImage()
        return Image(uiImage: base.withTintColor(tint, renderingMode: .alwaysOriginal))
        #else
        let tint = color.map { NSColor($0) } ?? NSColor(named: "AccentColor") ?? .systemBlue
        let base = NSImage(systemSymbolName: AppSymbol.colorSwatch, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
        return Image(nsImage: base ?? NSImage())
        #endif
    }
}

// MARK: - DownloadAlertItem

/// Shared alert payload used by views that trigger video downloads.
struct DownloadAlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

// MARK: - AppSymbol
//
// Single source of truth for SF Symbol names used across the app.
// Use these constants instead of raw strings in Image(systemName:) and Label(..., systemImage:).

enum AppSymbol {
    static let ellipsis = "ellipsis"
    // MARK: - Navigation tabs
    static let home = "house.fill"
    static let subscriptions = "play.rectangle.on.rectangle"
    static let news = "newspaper"
    static let gaming = "gamecontroller"
    static let music = "music.note"
    static let live = "dot.radiowaves.left.and.right"
    static let sports = "sportscourt"
    static let refresh = "arrow.clockwise"
    static let search = "magnifyingglass"
    static let library = "square.stack.fill"
    static let settings = "gearshape.fill"
    static let sponsorBlock = "forward.frame.fill"
    static let skipSegment = "forward.fill"

    // MARK: - Navigation / chevrons
    static let chevronLeft = "chevron.left"
    static let chevronRight = "chevron.right"
    static let chevronUp = "chevron.up"
    static let chevronDown = "chevron.down"
    static let topics = "square.grid.2x2"
    static let globe = "globe"
    static let filters = "line.3.horizontal.decrease.circle"
    static let sort = "arrow.up.arrow.down"
    static let grouping = "rectangle.3.group"
    static let membersOnly = "lock.fill"

    static let playbackSpeed = "speedometer"
    static let videoQuality = "film.stack"
    static let captions = "captions.bubble"
    static let waveform = "waveform"
    static let sleepTimer = "moon.zzz"
    static let shuffle = "shuffle"
    static let descriptionText = "text.alignleft"
    static let comments = "bubble.left.and.bubble.right"
    static let statistics = "chart.bar.xaxis"

    // MARK: - Playback controls
    static let play = "play.fill"
    static let pause = "pause.fill"
    static let expandVideo = "arrow.up.left.and.arrow.down.right"
    static let rotateOrientation = "rotate.right"
    static let previousTrack = "backward.end.fill"
    static let nextTrack = "forward.end.fill"
    static let previousChapter = "backward.end.alt.fill"
    static let nextChapter = "forward.end.alt.fill"
    static let thumbsUp = "hand.thumbsup"
    static let thumbsDown = "hand.thumbsdown"

    // MARK: - Actions
    static let checkmark = "checkmark"
    static let xmark = "xmark"
    static let xmarkCircle = "xmark.circle.fill"
    static let share = "square.and.arrow.up"
    static let copyDoc = "doc.on.doc"
    static let download = "arrow.down.to.line"
    static let watchLater = "clock.badge"
    static let audioOnly = "waveform.circle"

    // MARK: - Status / info
    static let warning = "exclamationmark.triangle.fill"
    static let clock = "clock"
    static let calendar = "calendar"
    static let questionCircle = "questionmark.circle"
    static let qrcode = "qrcode"
    static let colorSwatch = "circle.fill"

    // MARK: - People / account
    static let personCircle = "person.crop.circle"
    static let personRectangle = "person.crop.rectangle"
    static let personCircleQuestion = "person.crop.circle.badge.questionmark"
    static let personCircleWarning = "person.crop.circle.badge.exclamationmark"

    // MARK: - Content
    static let stackLayers = "square.stack"
    static let tvMediabox = "tv.and.mediabox"
    static let tvPlay = "play.tv"
}
