#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
project_dir="$PWD"
app_dir="$project_dir/build/LocalDocs.app"
if [[ "${1:-}" != "--install-only" ]]; then
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources/bin" "$app_dir/Contents/Resources/lib" "$project_dir/build/LocalDocs.iconset"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -O -parse-as-library Sources/App.swift Sources/Engine.swift Sources/Voice.swift Sources/SimpleSearch.swift Sources/DesktopShortcut.swift Sources/FolderBrowser.swift -o "$app_dir/Contents/MacOS/LocalDocs" -framework SwiftUI -framework AppKit -framework PDFKit -framework AVFoundation -framework Carbon -framework Quartz -framework ApplicationServices -lsqlite3
cp Resources/Info.plist "$app_dir/Contents/Info.plist"
cp -R Resources/ExampleLibrary "$app_dir/Contents/Resources/"
xcrun swift Resources/Icon.swift "$project_dir/build/icon.png"
for pixels in 16 32 128 256 512; do
    sips -z "$pixels" "$pixels" "$project_dir/build/icon.png" --out "$project_dir/build/LocalDocs.iconset/icon_${pixels}x${pixels}.png" >/dev/null
    retina=$((pixels*2))
    sips -z "$retina" "$retina" "$project_dir/build/icon.png" --out "$project_dir/build/LocalDocs.iconset/icon_${pixels}x${pixels}@2x.png" >/dev/null
done
iconutil -c icns "$project_dir/build/LocalDocs.iconset" -o "$app_dir/Contents/Resources/LocalDocs.icns"
# Bundle the audio engine and its dependencies, so Homebrew updates cannot break the installed app.
cp /opt/homebrew/bin/whisper-cli "$app_dir/Contents/Resources/bin/whisper-cli"
cp /opt/homebrew/opt/whisper.cpp/lib/libwhisper.1.dylib "$app_dir/Contents/Resources/lib/"
cp /opt/homebrew/opt/ggml/lib/libggml.1.dylib /opt/homebrew/opt/ggml/lib/libggml-base.1.dylib /opt/homebrew/opt/libomp/lib/libomp.dylib "$app_dir/Contents/Resources/lib/"
chmod u+w "$app_dir/Contents/Resources/bin/whisper-cli" "$app_dir"/Contents/Resources/lib/*.dylib
for binary in "$app_dir/Contents/Resources/bin/whisper-cli" "$app_dir"/Contents/Resources/lib/*.dylib; do
    while IFS= read -r dependency; do
        name="${dependency##*/}"
        if [[ "$dependency" == /opt/homebrew/* || "$dependency" == @rpath/* ]]; then
            if [[ -f "$app_dir/Contents/Resources/lib/$name" ]]; then
                install_name_tool -change "$dependency" "@loader_path/../lib/$name" "$binary"
            fi
        fi
    done < <(otool -L "$binary" | awk 'NR>1 { print $1 }')
    if [[ "$binary" == *.dylib ]]; then install_name_tool -id "@rpath/$(basename "$binary")" "$binary"; fi
    codesign --force --sign - "$binary"
done
mkdir -p "$app_dir/Contents/Resources/Licenses"
cp /opt/homebrew/opt/whisper.cpp/share/whisper.cpp/LICENSE "$app_dir/Contents/Resources/Licenses/Whisper.txt" 2>/dev/null || cp /opt/homebrew/Cellar/whisper.cpp/*/LICENSE "$app_dir/Contents/Resources/Licenses/Whisper.txt"
cp /opt/homebrew/Cellar/ggml/*/LICENSE "$app_dir/Contents/Resources/Licenses/GGML.txt"
codesign --force --deep --sign - "$app_dir"
codesign --verify --deep --strict "$app_dir"
printf 'Built %s\n' "$app_dir"
fi
if [[ "${1:-}" == "--install" || "${1:-}" == "--install-only" ]]; then
    codesign --verify --deep --strict "$app_dir"
    install_dir="$HOME/Applications/LocalDocs.app"
    if [[ -d "$install_dir" ]]; then
        backup_dir="$project_dir/build/Previous-$(date +%Y%m%d-%H%M%S).app"
        mv "$install_dir" "$backup_dir"
    fi
    legacy_app="$HOME/Applications/LocalDesk.app"
    if [[ -d "$legacy_app" ]] && [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$legacy_app/Contents/Info.plist")" == "local.rocco.LocalDesk" ]]; then
        mv "$legacy_app" "$project_dir/build/Previous-LocalDesk-$(date +%Y%m%d-%H%M%S).app"
    fi
    ditto "$app_dir" "$install_dir"
    legacy_link="$HOME/Desktop/LocalDesk.app"
    if [[ -L "$legacy_link" ]] && [[ "$(readlink "$legacy_link")" == "$legacy_app" ]]; then
        mv "$legacy_link" "$project_dir/build/Previous-Desktop-LocalDesk-$(date +%Y%m%d-%H%M%S).link"
    fi
    desktop_link="$HOME/Desktop/LocalDocs.app"
    if [[ ! -e "$desktop_link" && ! -L "$desktop_link" ]]; then ln -s "$install_dir" "$desktop_link"; fi
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$install_dir"
    printf 'Installed %s\n' "$install_dir"
fi
