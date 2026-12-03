# Contributing to Dictate

Dictate is a native Swift app for Apple silicon. The main app lives in `Sources/Dictate` and the Live Activity widget lives in `Sources/DictateActivity`.

## Build and test

Use Xcode with the macOS 26 SDK or newer. The macOS 27.3 SDK builds the optional menu-bar Live Activity. Clone this repository and run:

```sh
./scripts/build-mac.sh --preview
open .build/preview/Dictate.app
./scripts/test-mac.sh
```

Preview builds use ad-hoc signing. For repeated cross-app typing tests, use a consistent signing identity so macOS can recognize your changes as updates:

```sh
VOICEFLOW_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build-mac.sh
open dist/Dictate.app
```

The build script also recognizes a local certificate named `Dictate Development`. Individual signing keys belong in the developer’s keychain.

## Check a change

- **Proofreading** — Run `./scripts/test-mac.sh --proofread` on a Mac with Apple Intelligence enabled. Inspect the reported source and corrected text. Include a synthetic regression example when changing the acceptance rules.
- **Recording indicator** — Try a quiet sentence, speak louder, pause, and stop. Check light and dark appearance, Reduce Motion, and the transition after copying or inserting.
- **Browser insertion** — With the macOS 27.3 SDK, run the app-hosted check below. It opens a temporary Chrome profile, places a test phrase on the clipboard, and verifies the text received in both a textarea and a rich-text editor. An optional path to a standalone Electron.app after the final argument tests Electron.

```sh
xcodebuild -project Dictate.xcodeproj -target Dictate -configuration Debug \
  CONFIGURATION_BUILD_DIR="$PWD/.build/browser-check-product" \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DICTATE_MACOS_27_3_SDK DICTATE_BROWSER_CHECK' build
open -n -W --stdout "$PWD/.build/browser-check.out" --stderr "$PWD/.build/browser-check.err" \
  "$PWD/.build/browser-check-product/Dictate.app" --args --check-browser-insertion
cat .build/browser-check.out .build/browser-check.err
```

For recognition benchmarks, prepare a UTF-8 manifest with an audio path and reference text per line, separated by a tab. Relative paths resolve from the manifest. Run `dist/Dictate.app/Contents/MacOS/Dictate --benchmark samples.tsv en-US` to print word error rates and processing times. Add `Dictation --install` to select that engine and request its language model.

Open a pull request with what changed and the checks you ran. For UI changes, include a screenshot with sample text. Please use invented dictations when reporting a bug.

## Package a release

Build with a consistent signing identity and run the regression suite. From the repository root, run:

```sh
./scripts/build-mac.sh
./scripts/test-mac.sh
./scripts/package-dmg.sh 0.1.0-beta.1
```

The packaging script verifies the app signature and CPU architecture, creates a compressed read-only disk image with an Applications shortcut, and writes its SHA-256 checksum under `dist`. Upload the DMG and checksum to a GitHub release tagged with the same version. Identify the signing and notarization status in the release notes. Developer ID distribution also requires an Apple-issued distribution identity and notarization.
