<img src="Resources/Dictate.png" alt="Dictate microphone icon" width="86">

# Dictate for Mac

Dictate types from the menu bar using Apple's on-device speech models. The local build targets Apple silicon on macOS 26 or later.

Launch `dist/Dictate.app`. Click the waveform in the menu bar to open Settings. In the sidebar, choose **Speech & Language**, select your language, and download its speech model if needed. macOS asks for microphone access on first use. Accessibility permission enables insertion into supported text fields. The Transcript pane also works with copy-only delivery.

Hold **Control–Option–Space**, wait for the microphone indicator, speak, and release. Add **Shift** to toggle hands-free recording. Escape cancels. The floating indicator keeps the same size throughout recording. The Transcript pane shows live text, the latest result, and an Original/Final switch when proofreading changes the wording. Use Command–F to search the settings sidebar. Right-click the menu-bar icon for Settings or Quit.

**Proofread** uses the on-device Apple Foundation Model for supported languages and preserves a basic formatting fallback. **As Dictated** uses the recognizer's punctuation and personal vocabulary. Each recording uses one selected recognition locale. Input audio and transcripts stay in memory. Copy explicitly writes the result to the macOS clipboard.

## Development

Build with `./scripts/build-mac.sh` using Swift 6 and the macOS 27 SDK, or open `Dictate.xcodeproj` in Xcode. The script produces an ad-hoc signed local application under `dist`. Set `VOICEFLOW_SIGN_IDENTITY` to select a signing identity for a build. Public distribution also requires notarization.

Run `./scripts/test-mac.sh` for regression checks. Pass `--proofread` to exercise the local model on synthetic English sentences. The test reports whether Apple Intelligence or basic formatting supplied each result.

To compare recognizers, prepare a UTF-8 TSV with an audio file path and a human reference transcript per line, separated by one tab. Paths are relative to the manifest. Run:

```sh
dist/Dictate.app/Contents/MacOS/Dictate --benchmark samples.tsv en-US
dist/Dictate.app/Contents/MacOS/Dictate --benchmark hindi.tsv hi-IN Dictation --install
```

The benchmark prints per-clip edit counts, processing time and normalized word error rate. Model installation is explicit. Representative speaker recordings and cross-editor insertion trials are needed for a release accuracy assessment.
