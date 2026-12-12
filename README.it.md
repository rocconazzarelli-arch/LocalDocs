# LocalDocs

Applicazione nativa per Mac con Apple Silicon, macOS 14 o successivo. Una sola barra per cercare parole e frasi nei nomi e nei contenuti dei documenti indicizzati da macOS. L’icona usa beige caldo e verde kaki, con due fogli e una lente.

## Utilizzo

1. Apri `LocalDocs.app` sulla Scrivania. Quando l’app è in esecuzione, clicca sulla Scrivania e premi **Spazio**, oppure usa **Control + Option + Spazio** da qualsiasi app.
2. Scrivi una o più parole, per esempio `contratto affitto`, e premi Invio.
3. Scorri tutti i risultati. Le parole trovate vengono evidenziate nell’estratto, quando il testo può essere estratto. Per i PDF compare il numero di pagina.
4. Clicca sul titolo per l’anteprima, su **Apri** per aprire il documento nella sua app, oppure su **⋯ → Mostra nel Finder**.

**Apri cartella** mostra direttamente tutti gli elementi della cartella, senza filtri di formato e senza dipendere da Spotlight. Clicca sulle sottocartelle per navigare, usa la freccia in alto per tornare al livello superiore e **Apri** per aprire un documento. Scrivendo nella barra quando una cartella è aperta, la ricerca controlla direttamente anche le sottocartelle. I nomi vengono cercati per tutti i formati; il testo viene letto per i formati supportati. I file nascosti non vengono mostrati, come nel Finder predefinito.

La selezione tramite il pannello di macOS concede l’accesso alla cartella. I permessi scelti vengono salvati con bookmark di sicurezza e ripristinati quando riapri l’app. Puoi scegliere la tua cartella utente per accedere alle cartelle personali, oppure una cartella o un volume specifico. **Tutto il Mac** ritorna alla ricerca globale con Spotlight.

Tutte le parole significative della ricerca devono essere presenti nel nome o nel testo del file. Puoi scrivere anche una frase, per esempio `deposito cauzionale`: l’app ne cerca le parole senza richiedere una sintassi speciale. L’elenco non ha un limite numerico e può essere ordinato per pertinenza, nome o data.

Il microfono permette di dettare la stessa ricerca. Premi il microfono, parla e premi Stop. Whisper trascrive sul Mac e avvia la ricerca. La lingua predefinita è l’italiano; il pulsante **?** permette di scegliere inglese, portoghese o rilevamento automatico. macOS chiederà il permesso per il microfono al primo utilizzo.

## Ambito e limiti

La ricerca usa direttamente l’API nativa MDQuery di Spotlight su tutti i volumi indicizzati, senza un limite artificiale di risultati e senza avviare comandi esterni. Mostra i documenti accessibili, escludendo cartelle di sistema, file nascosti, risorse interne delle app e cache. La copertura dipende dalle impostazioni di Spotlight e dai permessi concessi a LocalDocs. Il pulsante **?** apre le impostazioni pertinenti.

## Apertura con Spazio

Il comando **Attiva Spazio dalla Scrivania** permette di concedere a LocalDocs il permesso Accessibilità di macOS. Serve per riconoscere il contesto del Finder. Il tasto viene registrato solo quando è attiva la Scrivania; rimane libero nelle altre app, nelle finestre del Finder, nei menu e quando stai rinominando un file. Non viene registrato il testo digitato. La combinazione alternativa Control + Option + Spazio funziona anche senza questo permesso.

Chiudendo la finestra, LocalDocs resta attiva nella barra menu. **Esci da LocalDocs** (o Command + Q) termina anche le scorciatoie; riapri l’app dalla Scrivania per riattivarle. Non viene aggiunto alcun servizio all’avvio del Mac.

Le cartelle escluse da Spotlight, i file solo online e i contenuti che macOS non ha ancora indicizzato possono non comparire. I PDF scansionati senza testo possono essere trovati per nome ma richiedono OCR per una ricerca nel contenuto. Nessuna applicazione può promettere accesso a file che macOS protegge o che non sono fisicamente disponibili.

Il testo degli estratti viene letto solo per i risultati visualizzati. PDF, DOCX, RTF, Markdown, testo e codice hanno estrazione diretta; per altri formati l’app mostra la corrispondenza rilevata da Spotlight e offre l’anteprima di sistema. Gli estratti sono limitati a file di 20 MB e alle prime 180 porzioni di testo, per mantenere la finestra reattiva. Questi limiti riguardano l’anteprima, non il numero di risultati di Spotlight.

## Privacy e dipendenze

La ricerca testuale avviene tramite macOS, senza servizi cloud e senza bisogno di Ollama. L’audio viene trascritto con Whisper base multilingue sul Mac; i file WAV temporanei vengono eliminati al termine. Non c’è ascolto continuo. Il modello è salvato in `~/Library/Application Support/LocalDesk/Models/ggml-base.bin` (circa 148 MB). L’app include il motore Whisper e le sue librerie, quindi non dipende da futuri aggiornamenti di Homebrew.

La prima versione comprendeva ricerca semantica con Ollama, libreria selezionata e chat. La nuova interfaccia risponde alla richiesta di una sola barra per la ricerca testuale sull’intero Mac. I sorgenti della prima versione e gli eventuali dati/conversazioni sono conservati; le schermate precedenti non vengono compilate nell’app semplificata. I file originali dell’utente non vengono modificati.

## Installazione e sorgenti

- App: `~/Applications/LocalDocs.app`
- Collegamento sulla Scrivania: `~/Desktop/LocalDocs.app`
- Build: `bash build.sh`
- Installa: chiudi l’app, poi `bash build.sh --install`
- Verifica ricerca semplice: `bash test-simple.sh`
- Verifica motore semantico precedente: `bash test.sh` (richiede Ollama e il file audio di prova)

La build richiede Xcode/Command Line Tools e le formule Homebrew `whisper-cpp`, `ggml`, `libomp`. L’app installata è firmata localmente e destinata a questo Mac, non notarizzata per distribuzione pubblica. La versione precedente viene conservata nella cartella `build/Previous-….app` a ogni installazione.

Il nome interno del bundle (`local.rocco.LocalDesk`) e la cartella dati (`Application Support/LocalDesk`) sono mantenuti per compatibilità con i dati e i permessi precedenti. Il nome visualizzato, la finestra, i menu, l’icona e il collegamento sulla Scrivania sono LocalDocs. macOS può richiedere nuovamente i permessi dopo un aggiornamento firmato localmente.

## Verifiche

La suite `test-simple.sh` crea una cartella di prova temporanea in Documenti, la fa indicizzare da Spotlight, verifica ricerca per nome e contenuto, PDF, frasi con più parole, restituzione di oltre 20 documenti, estratto della pagina corretta e assenza di risultati inventati. Rimuove poi solo la propria cartella di prova.

La suite originale ha verificato estrazione DOCX/PDF, ricerca semantica, persistenza, aggiornamenti incrementali, conservazione degli originali, risposte Ollama con citazioni e trascrizione offline di una frase sintetizzata. Il percorso di autorizzazione del microfono e la qualità sul parlato reale vanno verificati con la voce dell’utente.

`Tests/DesktopShortcutTests.swift` verifica i contesti in cui Spazio apre l’app, inclusi i casi di esclusione (altre app, finestre Finder, menu e rinomina di un file).

Per verificare lo stesso eseguibile installato, sono disponibili le modalità tecniche `open -n -g ~/Applications/LocalDocs.app --args --verify-search PAROLA_DI_PROVA` e `--verify-folder PERCORSO --query PAROLA_DI_PROVA`. L’app esegue la ricerca nel proprio contesto di permessi, salva `Diagnostics.noindex/verification.json` nella cartella dati e termina. Il rapporto include i percorsi dei risultati: usare solo una ricerca di prova scelta consapevolmente. La modalità non viene attivata nell’utilizzo normale.

Riferimenti tecnici: [Whisper.cpp](https://github.com/ggml-org/whisper.cpp), [modello Whisper base](https://huggingface.co/ggerganov/whisper.cpp), [Ollama embeddings](https://docs.ollama.com/api/embed), [Ollama chat](https://docs.ollama.com/api/chat). Le licenze del motore audio sono incluse nell’app.
