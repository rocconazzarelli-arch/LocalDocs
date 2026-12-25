<picture><source media="(prefers-color-scheme: dark)" srcset="docs/cover-dark.svg"><img src="docs/cover-light.svg" alt="A search is typed, then spoken, and the matching documents appear with the words found highlighted in the text" width="100%"></picture>

# LocalDocs

One bar that finds any document on the Mac, by typing or by voice. It looks inside the files, shows the
sentence that matches, and never sends anything online: search uses the Spotlight index, dictation a local Whisper model.

The animation shows real results of the app on a folder of invented documents.

<img src="docs/search.webp" alt="The LocalDocs window: three documents found for 'rental deposit', with the matching words highlighted and the PDF page number" width="100%">

## How it finds a file

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/index-dark.svg"><img src="docs/index-light.svg" alt="An index links words to files. The search for rental deposit keeps only the three files that hold both words, then shows the sentence found in each" width="100%"></picture>

## What it does

- **Searches the whole Mac or one folder.** Global search queries Spotlight through the native `MDQuery` API, with no
  cap on the number of results. Inside a chosen folder the app also reads the files itself, so it works where
  Spotlight has no index.
- **Shows why a file matches.** The words are highlighted in their sentence, with the page number for PDFs. Text comes
  straight from PDF, DOCX, RTF, Markdown, plain text and code.
- **Listens, offline.** Press the microphone and speak in Italian, English or Portuguese. Whisper transcribes on the
  Mac, and the recording is deleted afterwards.
- **Opens with the Space bar.** Press Space on the Desktop, or Control + Option + Space from any app. The shortcut
  steps aside while you rename a file, use a menu or work in a Finder window.
- **Previews** with Quick Look, and remembers the folders you gave it access to.

The [guide](docs/GUIDE.md) covers every function, the limits and the permissions.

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
