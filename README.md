<img src="Resources/Dictate.png" alt="Dictate microphone icon" width="86">

# Dictate for Mac

Dictate types from the menu bar using Apple's on-device speech models. The local build targets Apple silicon on macOS 26 or later.

Launch `dist/Dictate.app`. Right-click the menu-bar waveform to open Settings. In **Speech & Language**, select your language and download its speech model if needed. macOS asks for microphone access on first use. For automatic insertion, open **Dictation → Insert at cursor → Set Up Typing…**. On macOS 27.3 this opens **System & App Protection Override**. Select Dictate and choose **Control Your Entire Mac and All Apps** if you want typing across apps. If you prefer to approve individual apps, macOS supports that too. Earlier versions manage Dictate under **Accessibility**. Return to Dictate and check for **Allowed**. You can dictate immediately when macOS reports the grant. If Settings already shows full access and Dictate still asks for it, choose **Restart Dictate…** to recheck from a fresh process.

Place the cursor in an editable field. Press **Control–Option–Space** once. With **Floating Bar** selected, clicking the menu-bar waveform also starts dictation. With **Live Activity** selected, the menu-bar waveform opens Settings. Speak, then click **Stop** in the recording controls or press the shortcut again. Dictate inserts the result into the editable field that has focus when the transcript is ready. Web editors receive a normal Paste action. “Paste sent” means the editor accepted Paste but did not expose the text field for Dictate to read back. If typing access is needed or the editor rejects insertion, the transcript is available to copy. After insertion or copying, the recording indicator closes immediately. An undelivered transcript remains available to copy. Escape cancels. The Transcript pane shows the latest result and an Original/Final switch when proofreading changes the wording.

**Proofread** uses the on-device Apple Foundation Model for supported languages and shows the proofreading source in Transcript, including the reason when it falls back to basic formatting. **As Dictated** uses the recognizer's punctuation and personal vocabulary. Each recording uses one selected recognition locale. Audio and the latest transcript are held in memory. The native Paste fallback places its text on the clipboard. With **Floating Bar** selected, **Dictate Here** keeps practice results inside the app until you choose Copy.

Choose **Dictation → Recording indicator → Floating Bar** or **Live Activity**. The bottom pill uses native Liquid Glass and follows the system’s light or dark appearance. Errors without a transcript clear from the bar after eight seconds and remain available in Transcript. On supported Macs the Live Activity shows a red microphone waveform in the menu bar or Dynamic Island. Dictate requests expansion when recording starts. Click the compact activity to reopen the elapsed timer and Stop control at any time during recording. In Live Activity mode, Dictate copies the transcript as soon as it is ready after Stop. The Live Activity ends immediately after the transcript is inserted or copied. If macOS can’t start the Live Activity in the background, keep using the dictation shortcut to stop. Opening Dictate while recording retries the Live Activity. The latest result is available in Transcript.

## Development

Build with `./scripts/build-mac.sh` using Swift 6 and the macOS 27 SDK, or open `Dictate.xcodeproj` in Xcode with the macOS 27.3 SDK or newer to build the app and its embedded widget extension. The script signs both the app and widget with the same identity on every build. It defaults to a local code-signing certificate named `Dictate Development`. Set `VOICEFLOW_SIGN_IDENTITY` to the same Apple Development or Developer ID Application identity for subsequent builds if you use one instead. For Xcode builds select the same identity for both targets. The signed app lives in `dist/Dictate.app`. Migrating from an older ad-hoc build can require one fresh permission grant. For an ad-hoc compile check, use `./scripts/build-mac.sh --preview`, which writes to `.build/preview`. Public distribution also requires notarization.

Run `./scripts/test-mac.sh` for regression checks. Pass `--proofread` to exercise the local model on synthetic English sentences. The test reports whether Apple Intelligence or basic formatting supplied each result.

To run the browser insertion regression, build the developer-only check with the macOS 27.3 SDK and launch it through Launch Services. The check opens a temporary Chrome profile, places a synthetic phrase on the clipboard, and verifies the exact DOM text and an input event in both a textarea and a contenteditable composer. Pass the path to a standalone Electron.app after `--check-browser-insertion` to test Electron instead.

```sh
xcodebuild -project Dictate.xcodeproj -target Dictate -configuration Debug \
  CONFIGURATION_BUILD_DIR="$PWD/.build/browser-check-product" \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DICTATE_MACOS_27_3_SDK DICTATE_BROWSER_CHECK' build
open -n -W --stdout "$PWD/.build/browser-check.out" --stderr "$PWD/.build/browser-check.err" \
  "$PWD/.build/browser-check-product/Dictate.app" --args --check-browser-insertion
cat .build/browser-check.out .build/browser-check.err
```

To compare recognizers, prepare a UTF-8 TSV with an audio file path and a human reference transcript per line, separated by one tab. Paths are relative to the manifest. Run:

```sh
dist/Dictate.app/Contents/MacOS/Dictate --benchmark samples.tsv en-US
dist/Dictate.app/Contents/MacOS/Dictate --benchmark hindi.tsv hi-IN Dictation --install
```

The benchmark prints per-clip edit counts, processing time and normalized word error rate. Model installation is explicit. Representative speaker recordings and cross-editor insertion trials are needed for a release accuracy assessment.

The layered app icon lives in `Resources/AppIcon.icon`. Xcode compiles the artwork for macOS appearance modes. Command Line Tools builds use the checked-in compiled catalog. After changing the artwork, run the icon workflow and refresh `Resources/CompiledIcon` from its artifact.
