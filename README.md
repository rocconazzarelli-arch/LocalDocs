<picture><source media="(prefers-color-scheme: dark)" srcset="docs/cover-dark.webp"><img src="docs/cover-light.webp" alt="A magnifying glass over three document pages" width="100%"></picture>

# LocalDocs

A native macOS app that searches the names and contents of your documents from a single bar, by typing or by
voice. Everything runs on the Mac: search uses Spotlight's index and dictation uses a local Whisper model.

The interface is in Italian. The original, more detailed documentation is in [README.it.md](README.it.md).

## Features

- **Search the whole Mac or one folder.** Global search queries Spotlight directly through the native `MDQuery`
  API, with no cap on the number of results. Inside a chosen folder the app also checks the files itself, so it
  works where Spotlight has no index.
- **Excerpts in context.** Matching words are highlighted in the text, with the page number for PDFs. Text
  is extracted directly from PDF, DOCX, RTF, Markdown, plain text and code.
- **Offline dictation.** Press the microphone and speak. Whisper transcribes locally in Italian, English or
  Portuguese, and the temporary recording is deleted afterwards.
- **Opens with the space bar.** From the Desktop, press Space; from any other app, Control + Option + Space.
  The Space shortcut is released while you rename a file, use a menu or work in a Finder window.
- **Quick Look** previews, and folder access that is remembered between launches through security-scoped bookmarks.

## Build

Requires a Mac with Apple Silicon, macOS 14 or later, the Xcode command line tools and Homebrew.

```bash
brew install whisper-cpp ggml libomp
bash build.sh              # creates build/LocalDocs.app
bash build.sh --install    # also copies it to ~/Applications and links it on the Desktop
```

The build bundles the Whisper engine and its libraries inside the app. The speech model is not included. For
dictation, download `ggml-base.bin` (about 148 MB) from
[ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp) on Hugging Face and save it as
`~/Library/Application Support/LocalDesk/Models/ggml-base.bin`.

The app is signed locally and is not notarised.

## Tests

`bash test-simple.sh` creates a temporary folder in Documents, has Spotlight index it and checks search by name and
content, multi-word queries, PDF pages and excerpts. It then removes the folder.

## Code

| File | Role |
|---|---|
| `Sources/App.swift` | Window, menu bar item and search interface (SwiftUI) |
| `Sources/SimpleSearch.swift` | Spotlight queries, filtering, ranking and excerpts |
| `Sources/FolderBrowser.swift` | Folder browsing and direct search |
| `Sources/DesktopShortcut.swift` | Global shortcuts and Desktop focus detection |
| `Sources/Voice.swift` | Recording and local Whisper transcription |
| `Sources/Engine.swift` | Text extraction, plus the semantic index of the first version |
| `Sources/DeskModel.swift`, `Sources/Views.swift` | First version (semantic search and chat with Ollama), kept for reference and not compiled |

The app was first called LocalDesk, and that name survives in some internal identifiers.
