<p align="center"><img src="Resources/Dictate.png" alt="" width="88"></p>

# Dictate for Mac

Press **Control–Option–Space**, speak, then press it again. Dictate proofreads your words on your Mac and inserts them at the cursor in your editor, browser, or chat app.

**[Download the Mac preview](https://github.com/r69shabh/dictate/releases/tag/v0.1.0-beta.3)** · [All releases](https://github.com/r69shabh/dictate/releases) · [Buy me a coffee](https://buymeacoffee.com/r69shabh)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/recording-dark.png">
  <img src="docs/images/recording-light.png" width="302" alt="Dictate’s recording pill with a live microphone waveform and Stop button">
</picture>

## Install

1. Download the Apple silicon DMG from Releases. Open it and drag **Dictate** into **Applications**.
2. Open Dictate. In **Speech & Language**, open **Spoken language**, search by language or region, and download the speech model if prompted. Dictate selects a compatible on-device recognizer. Allow microphone access when macOS asks.
3. Open **Dictation → Insert at cursor → Set Up Typing** and approve Dictate in System Settings. On macOS 27.3 this opens **System & App Protection Override**. Earlier releases use **Accessibility**. Return to Dictate to see the current permission status.

This preview is locally signed and unnotarized. Gatekeeper may block the downloaded app. You can also [build from source](CONTRIBUTING.md#build-and-test).

## Dictate

| What you want to do | How |
| --- | --- |
| Type into another app | Focus its text field. Press **⌃⌥Space** to record and again to finish, or click **Stop**. |
| Cancel a recording | Press **Escape**. |
| Choose how recording appears | Select **Floating Bar** or **Live Activity** under **Dictation → Recording indicator**. The indicator closes after insertion or copying. |
| Correct grammar and punctuation | Turn **Dictation → Automatically correct grammar** on or off. With it off, Dictate keeps the recognizer’s wording and punctuation and applies your dictionary spellings. |
| Keep a name or technical term spelled correctly | Add its spelling and optional spoken form in **Dictionary**. |
| Recover a result | Open **Transcript** from Settings to compare the original and final text or copy it again. Right-click the menu-bar waveform to open Settings. |

## Requirements and privacy

- **Apple silicon, macOS 26 or later.** Live Activity recording controls require macOS 27.3 or later and the embedded widget.
- **On-device models.** Speech recognition requires an installed model for the selected language. Proofreading uses Apple Intelligence when available for that language. Dictate starts proofreading during pauses and checks the final transcript before insertion. If the model takes too long, Dictate uses basic formatting and shows the reason in Transcript.
- **Local processing.** Dictate keeps audio and the latest transcript in memory. Cross-app Paste and Live Activity copying write text to the system clipboard. Copied text can outlive the app.

## Contribute

[Build instructions, tests, and release packaging](CONTRIBUTING.md) · [Report a bug](https://github.com/r69shabh/dictate/issues/new?template=bug.yml) · [MIT license](LICENSE)
