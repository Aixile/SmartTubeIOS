import SwiftUI

// MARK: - CaptionCueView
//
// Renders the active caption cue over the video.
// Positioned at the bottom of the player just above the progress bar.
// YouTube-style: semi-transparent black pill background, white semibold text.

public struct CaptionCueView: View {
    public let text: String

    private var fontSize: CGFloat {
        #if os(tvOS)
        48
        #else
        17
        #endif
    }

    private var textHorizontalPadding: CGFloat {
        #if os(tvOS)
        24
        #else
        10
        #endif
    }

    private var textVerticalPadding: CGFloat {
        #if os(tvOS)
        14
        #else
        5
        #endif
    }

    private var screenHorizontalPadding: CGFloat {
        #if os(tvOS)
        80
        #else
        24
        #endif
    }

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            #if os(tvOS)
        .lineSpacing(6)
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, textHorizontalPadding)
            .padding(.vertical, textVerticalPadding)
            .background(Color.black.opacity(backgroundOpacity))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .shadow(color: .black.opacity(0.4), radius: 2, x: 0, y: 1)
            .padding(.horizontal, screenHorizontalPadding)
            .accessibilityIdentifier(AccessibilityID.Player.captionCue)
    }

    private var backgroundOpacity: Double {
        #if os(tvOS)
        0.86
        #else
        0.78
        #endif
    }
}
