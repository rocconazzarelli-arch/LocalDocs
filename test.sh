#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library Sources/Engine.swift Sources/Voice.swift Tests/Integration.swift -o build/IntegrationTests -framework AppKit -framework PDFKit -framework AVFoundation -framework CoreText -lsqlite3
build/IntegrationTests
