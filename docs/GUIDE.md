# LocalDocs guide

## Use

1. Open `LocalDocs.app` from the Desktop. While the app is running, click the Desktop and press **Space**, or use
   **Control + Option + Space** from any app.
2. Type one or more words, such as `rental deposit`, and press Return.
3. Scroll through the results. The words found are highlighted in the excerpt when the text can be extracted, and PDFs
   show the page number.
4. Click the title for a preview, **Open** to open the document in its own app, or the **⋯** menu to show it in the Finder.

**Open folder** lists everything in a folder, whatever the format, without relying on Spotlight. Click a subfolder to enter it
and the up arrow to go back. When a folder is open, typing in the bar searches its subfolders too: names for every
format, contents for the supported ones. Hidden files stay hidden, as in the Finder. **Whole Mac** goes back to the
global search.

Choosing a folder in the macOS panel gives the app access to it. The permission is stored as a security-scoped bookmark
and restored the next time you open the app. You can choose your home folder, or a single folder or volume.

Every meaningful word must appear in the name or in the text of the file. You can also type a phrase, with no special
syntax. The list has no maximum length and can be sorted by relevance, name or date.

The microphone dictates the same search: press it, speak, press Stop. Whisper transcribes on the Mac and starts the search.
The **?** button chooses the language: Italian, English, Portuguese or automatic. macOS asks for permission to use the
microphone the first time.

## Opening with the Space bar

To recognise when the Desktop is in front, LocalDocs needs the macOS Accessibility permission, which you can grant from the
app. The key is registered only while the Desktop is active. It stays free in other apps, in Finder windows, in menus and
while you rename a file. What you type is never recorded. Control + Option + Space works without this permission.

Closing the window leaves LocalDocs in the menu bar. Quitting it (Command + Q) also turns the shortcuts off. Nothing is
added to the programs that start with the Mac.

## What it can and cannot find

- Global search uses Spotlight's native `MDQuery` API on every indexed volume, with no limit on the results. It leaves out
  system folders, hidden files, app resources and caches.
- Coverage depends on Spotlight's settings and on the permissions given to LocalDocs. Folders excluded from
  Spotlight, online-only files and contents not yet indexed may not appear.
- Scanned PDFs without text are found by name. Searching their contents would need text recognition.
- Excerpts are read only for the results on screen, from PDF, DOCX, RTF, Markdown, plain text and code. For other
  formats the app shows the match found by Spotlight and offers the system preview.
- Excerpts cover files up to 20 MB and the first 180 portions of text, to keep the window responsive. This limits the
  excerpt, not the number of results.

## Privacy

Text search goes through macOS, with no cloud service. Audio is transcribed on the Mac by the multilingual Whisper base
model, and the temporary WAV file is deleted afterwards. The app never listens in the background. Your files are never
modified.

The speech model is stored in `~/Library/Application Support/LocalDesk/Models/ggml-base.bin` (about 148 MB). The app carries
its own copy of the Whisper engine and its libraries, so later Homebrew updates do not affect it.

## Tests

- `test-simple.sh` creates a temporary folder in Documents, has Spotlight index it and checks search by name and by
  content, PDFs, phrases of several words, more than 20 results, the right page in the excerpt, and that nothing is found
  when nothing should be. It then deletes only its own folder.
- `Tests/DesktopShortcutTests.swift` checks when Space opens the app, and when it must not.
- `test.sh` covers the engine of the first version, and needs Ollama and a sample audio file.

To test the installed app itself, use `open -n -g ~/Applications/LocalDocs.app --args --verify-search WORD` or
`--verify-folder PATH --query WORD`. The app searches with its own permissions, writes
`Diagnostics.noindex/verification.json` in its data folder and quits. The report contains the paths of the
results, so use a test word. This mode never starts in normal use.

## Names

The first version, LocalDesk, also had semantic search and a chat based on Ollama. Its sources are kept for reference
and are not compiled. The bundle identifier and the data folder still use the old name, so that existing permissions and
data keep working. macOS may ask for permissions again after an update, because the app is signed locally.

References: [whisper.cpp](https://github.com/ggml-org/whisper.cpp) ·
[Whisper base model](https://huggingface.co/ggerganov/whisper.cpp). The licences of the audio engine are included in the app.
