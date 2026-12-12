#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library Sources/Engine.swift Sources/Voice.swift Sources/SimpleSearch.swift Sources/DesktopShortcut.swift Sources/FolderBrowser.swift Tests/SimpleIntegration.swift -o build/SimpleIntegrationTests -framework SwiftUI -framework AppKit -framework PDFKit -framework AVFoundation -framework CoreText -framework Quartz -framework Carbon -framework ApplicationServices -lsqlite3
build/SimpleIntegrationTests
