<img src="Resources/Dictate.png" alt="Dictate microphone icon" width="86">

# Dictate for Mac

Dictate types from the menu bar using Apple's on-device speech models. The local build targets Apple silicon on macOS 26 or later.

Launch `dist/Dictate.app`. Right-click the menu-bar microphone to open Settings. In **Speech & Language**, select your language and download its speech model if needed. macOS asks for microphone access on first use. For insertion, open **Dictation → Choose Apps…**. On macOS 27.3, add Dictate in **System & App Protection Override** and select the individual editors you want it to control. Earlier versions of macOS use the Accessibility permission.

Place the cursor in an editable field. Press **Control–Option–Space** once or click the menu-bar microphone. Speak, then click **Stop** or press the shortcut again. Dictate inserts the result in the original field. In editors that support direct insertion the clipboard stays untouched. Other compatible editors use their native Paste command. If the field or selection changes, permission is missing, or the editor rejects insertion, the transcript is available to copy. Escape cancels. The Transcript pane shows the latest result and an Original/Final switch when proofreading changes the wording.

**Proofread** uses the on-device Apple Foundation Model for supported languages and preserves a basic formatting fallback. **As Dictated** uses the recognizer's punctuation and personal vocabulary. Each recording uses one selected recognition locale. Audio and the latest transcript are held in memory. The native Paste fallback places its text on the clipboard. **Dictate Here** keeps practice results inside the app until you choose Copy.

## Development

Build with `./scripts/build-mac.sh` using Swift 6 and the macOS 27 SDK, or open `Dictate.xcodeproj` in Xcode. The script produces an ad-hoc signed local application under `dist`. Set `VOICEFLOW_SIGN_IDENTITY` to select a signing identity for a build. Public distribution also requires notarization.

Run `./scripts/test-mac.sh` for regression checks. Pass `--proofread` to exercise the local model on synthetic English sentences. The test reports whether Apple Intelligence or basic formatting supplied each result.

To compare recognizers, prepare a UTF-8 TSV with an audio file path and a human reference transcript per line, separated by one tab. Paths are relative to the manifest. Run:

```sh
dist/Dictate.app/Contents/MacOS/Dictate --benchmark samples.tsv en-US
dist/Dictate.app/Contents/MacOS/Dictate --benchmark hindi.tsv hi-IN Dictation --install
```

The benchmark prints per-clip edit counts, processing time and normalized word error rate. Model installation is explicit. Representative speaker recordings and cross-editor insertion trials are needed for a release accuracy assessment.

The layered app icon lives in `Resources/AppIcon.icon`. Xcode compiles the artwork for macOS appearance modes. Command Line Tools builds use the checked-in compiled catalog. After changing the artwork, run the icon workflow and refresh `Resources/CompiledIcon` from its artifact.
