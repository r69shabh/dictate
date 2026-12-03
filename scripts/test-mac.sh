#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/module-cache
xcrun swiftc -swift-version 6 -parse-as-library -module-cache-path .build/module-cache \
  -target arm64-apple-macos26.0 Sources/Dictate/{ActivityAttributes,Benchmark,MenuActivity,Insertion,SettingsWindow,Shortcuts,Studio,TextProcessing,Transcription,Views}.swift \
  Tests/DictateTests/DictationTests.swift -o .build/dictate-checks
.build/dictate-checks "$@"
