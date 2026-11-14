# Privacy Policy

Last updated: November 14, 2026

This policy describes what BrightTube ("the app") does with your data. BrightTube is an open-source YouTube client; "we" means the maintainers of this repository.

**In short:** we run no servers and receive nothing from the app. BrightTube has no analytics, no advertising, and no crash reporting. To work as a YouTube client, the app talks directly from your device to Google/YouTube and to the SponsorBlock service, as described below.

## What the maintainers collect

Nothing. The app does not send any data to us, and we have no way to see who uses it or how.

## What stays on your device

The following is stored only on your device and is removed when you delete the app:

- **Settings and preferences.**
- **Watch history, playback positions, search history, the play queue, local subscriptions and RSS feeds.**
- **Downloaded videos**, and any you choose to save to your Photos library.
- **Google sign-in tokens**, kept in the system Keychain. Signing out removes them, along with the Google and YouTube web session stored by the app.
- **Diagnostic logs**, written to the device's system log. They are not uploaded. They can be read by someone with access to the device or to a diagnostic report you choose to share.

## What the app sends to others

The app contacts these services directly from your device. Each one sees your IP address and receives the data listed, and handles it under its own privacy policy.

### Google and YouTube

All browsing, search and playback goes through YouTube's servers, as it would in a browser. This includes search queries, the videos and channels you open, and thumbnails and video streams.

Signing in with a Google account is optional. If you sign in:

- The app obtains access tokens from Google and sends them with your requests, so YouTube can return your subscriptions, playlists, history and recommendations.
- Actions you take — such as liking a video or adding to a playlist — are sent to YouTube.
- Depending on your watch-history setting, the app reports what you watch to your YouTube account.

Google's policy: <https://policies.google.com/privacy>

### SponsorBlock and DeArrow

When SponsorBlock or DeArrow is enabled, the app sends the ID of the video you are opening to `sponsor.ajay.app` to fetch skip segments and community titles and thumbnails. If you report a segment, that report is sent to the same service. You can turn both features off in Settings.

SponsorBlock's website: <https://sponsor.ajay.app>

### Optional token server

If you configure a custom PO-token service URL in Settings, the app sends requests to the server you entered. This is off by default.

## Extensions

- The **Share extension** reads the link you share to it and opens it in the app.
- The **Safari extension** runs on YouTube pages to redirect video links to the app. It does not send browsing data anywhere.

## Children

The app is not directed at children under 16, and we do not collect data from anyone.

## Changes to this policy

Changes are published in this file, with the "Last updated" date revised. The file's history is available in the repository.

## Contact

Questions about this policy can be raised as an issue at <https://github.com/Aixile/SmartTubeIOS/issues>.
