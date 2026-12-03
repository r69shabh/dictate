<img src="Resources/Dictate.png" alt="Dictate microphone icon" width="86">

# Dictate for Mac

Dictate types from the menu bar using Apple's on-device speech models. The local build targets Apple silicon on macOS 26 or later.

Launch `dist/Dictate.app`. Right-click the menu-bar waveform to open Settings. In **Speech & Language**, select your language and download its speech model if needed. macOS asks for microphone access on first use. For automatic insertion, click **Dictation → Insert at cursor → Allow Typing…** and approve the macOS prompt. Dictate updates the status while you grant access. If the prompt doesn’t appear, click **Open System Settings…**. In Privacy & Security, select Dictate under **System & App Protection Override** on macOS 27.3 or later, or under **Accessibility** on earlier versions.

Place the cursor in an editable field. Press **Control–Option–Space** once. With **Floating Bar** selected, clicking the menu-bar waveform also starts dictation. With **Live Activity** selected, the menu-bar waveform opens Settings. Speak, then click **Stop** in the recording controls or press the shortcut again. Dictate inserts the result in the original field. Editors that support direct insertion can receive text without using the clipboard. Other compatible editors use their native Paste command. If the field or selection changes, permission is missing, or the editor rejects insertion, the transcript is available to copy. The floating bar shows the finished text after Stop. Click the preview to read the full transcript. Escape cancels. The Transcript pane shows the latest result and an Original/Final switch when proofreading changes the wording.

**Proofread** uses the on-device Apple Foundation Model for supported languages and preserves a basic formatting fallback. **As Dictated** uses the recognizer's punctuation and personal vocabulary. Each recording uses one selected recognition locale. Audio and the latest transcript are held in memory. The native Paste fallback places its text on the clipboard. With **Floating Bar** selected, **Dictate Here** keeps practice results inside the app until you choose Copy.

Choose **Dictation → Recording indicator → Floating Bar** or **Live Activity**. The dark Liquid Glass bar sits at the bottom of the screen. Errors without a transcript clear from the bar after eight seconds and remain available in Transcript. On supported Macs the Live Activity shows a red microphone waveform in the menu bar or Dynamic Island. Dictate requests expansion when recording starts. Click the compact activity to reopen the elapsed timer and Stop control at any time during recording. In Live Activity mode, Dictate copies the transcript as soon as it is ready after Stop. A successful copy shows a checkmark and “Copied” in the compact activity. The result stays available for 15 seconds. If macOS can’t start the Live Activity in the background, keep using the dictation shortcut to stop. Opening Dictate while recording retries the Live Activity. The latest result is available in Transcript.

## Development

Build with `./scripts/build-mac.sh` using Swift 6 and the macOS 27 SDK, or open `Dictate.xcodeproj` in Xcode with the macOS 27.3 SDK or newer to build the app and its embedded widget extension. The script produces an ad-hoc signed local application under `dist`. Set `VOICEFLOW_SIGN_IDENTITY` to select a signing identity for a build. Public distribution also requires notarization.

Run `./scripts/test-mac.sh` for regression checks. Pass `--proofread` to exercise the local model on synthetic English sentences. The test reports whether Apple Intelligence or basic formatting supplied each result.

To compare recognizers, prepare a UTF-8 TSV with an audio file path and a human reference transcript per line, separated by one tab. Paths are relative to the manifest. Run:

```sh
dist/Dictate.app/Contents/MacOS/Dictate --benchmark samples.tsv en-US
dist/Dictate.app/Contents/MacOS/Dictate --benchmark hindi.tsv hi-IN Dictation --install
```

The benchmark prints per-clip edit counts, processing time and normalized word error rate. Model installation is explicit. Representative speaker recordings and cross-editor insertion trials are needed for a release accuracy assessment.

The layered app icon lives in `Resources/AppIcon.icon`. Xcode compiles the artwork for macOS appearance modes. Command Line Tools builds use the checked-in compiled catalog. After changing the artwork, run the icon workflow and refresh `Resources/CompiledIcon` from its artifact.
