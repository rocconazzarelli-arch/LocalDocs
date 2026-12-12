# Welcome to LocalDesk

LocalDesk is a private desktop companion for your Mac. It combines semantic file search with an offline voice assistant. Your documents, conversations, audio recordings, and search index stay on this Mac. Only folders you add to the Library are indexed. This Example Library contains demonstration material, not your personal files.

## Find by meaning

Try searching for “How are my documents kept private?” or “What can I do with my voice?”. LocalDesk finds related passages using nomic-embed-text through Ollama and combines semantic similarity with matching keywords. Open a result or reveal it in Finder. PDF results include the page number of the matching passage. Similarity is a ranking score, not a probability that an answer is correct.

## Talk to your Mac

Open Assistant, click the microphone, speak, and click stop. Whisper base transcribes the recording locally. Review the transcript, then press Send. Enable Read replies aloud to hear the answer through a macOS voice. English, Italian, and Portuguese can be selected in Settings. No audio is sent to a cloud provider. Temporary recordings are removed after transcription.

## Start with your own files

Go to Library and click Add folder. Choose a small folder of notes or PDFs, then wait for indexing to finish. Refresh after changing files. Removing a folder removes its index; it never deletes your original documents. Scanned PDFs need OCR before they can be searched by content. This app does not run commands or change your files on behalf of the language model.
