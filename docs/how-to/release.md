> status: current

# How to cut a release

**When to use:** bumping the version and preparing a changelog entry before shipping a build.

## What's actually automated today

1. Bump the version in `SmartTubeApp/Config/Base.xcconfig` — `MARKETING_VERSION` (user-facing,
   e.g. `5.1`) and `CURRENT_PROJECT_VERSION` (build number, monotonic integer). These are single
   source of truth once WS1-T1.4's pbxproj wiring lands (see `docs/adr/0001-maintainability-baseline.md`
   for status); until then also check `project.pbxproj` doesn't have a stale hardcoded value.
2. `just changelog` regenerates the `Unreleased` section of `CHANGELOG.md` from Conventional
   Commits since the last tag (`cliff.toml`, WS1-T1.7). Review and edit before committing — it's a
   draft, not a final copy-paste.
3. `just ci` — must pass before tagging.

## Signed builds and TestFlight

The BrightTube TestFlight workflow on `master` exports signed iOS/iPadOS and tvOS IPAs. Run it first with **Upload the signed builds to TestFlight** disabled and verify both artifacts. Enable upload after the App Store Connect record for `io.github.aixile.brighttube` has iOS and tvOS configured.

### One-time configuration

1. Register `io.github.aixile.brighttube`, `io.github.aixile.brighttube.SafariExtension`, `io.github.aixile.brighttube.shareextension`, and `io.github.aixile.brighttube.downloadwidget` with Apple Developer team `654S6DYXS8`. Add App Store Match profiles for all four iOS targets and for the tvOS app in the private signing repository. The workflow reads those profiles with Fastlane Match.
2. Have a repository admin create the `brighttube-release` GitHub Actions environment. Limit it to deployments from the `master` branch before adding credentials. Review release workflow changes before merging them to `master`.
3. Add `MATCH_GIT_PRIVATE_KEY` (a dedicated read-only deploy key for the private signing repository) and `MATCH_PASSWORD` to that environment.
4. To enable uploads, add `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_P8` (the full key contents) for an App Store Connect key authorized to upload BrightTube builds.
