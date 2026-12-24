# Jarvis iPhone — app personale locale

App SwiftUI di alev, pensata per iPhone 16 Pro Max (8 GB RAM).

## Cosa fa
- Chat testuale in italiano.
- Pulsante microfono enorme: tocchi, parli, tocchi per inviare.
- Riconoscimento vocale Apple `it-IT` con `requiresOnDeviceRecognition = true`: se il modello italiano locale non è disponibile, l'app si ferma e lo dice, non manda audio a server.
- Voce italiana con `AVSpeechSynthesizer` (`it-IT`).
- Cervello locale MLX Swift LM 3.32.3, modello `mlx-community/Qwen3-1.7B-4bit`.
  - Prima apertura: serve internet e Wi-Fi per scaricare il modello da Hugging Face, circa 1 GB.
  - Dopo il download, chat e voce girano sul telefono.
- Memoria locale persistente: `ricorda che ...`, `cosa ricordi`, `dimentica ...`, `dimentica tutto`; ricordi iniettati nel prompt locale.
- Promemoria e timer con notifiche locali: `promemoria tra 10 minuti chiama Mario`, `timer 5 minuti`.
- Calendario: `calendario` legge prossimi 7 giorni con permesso. Contatti: `cerca contatto Mario`.
- Telefono: torcia, batteria, `copia risposta`, apertura YouTube/Instagram/Google/WhatsApp/Impostazioni.
- Traduttore via LLM locale: `traduci in inglese: ...`. Riassunto: `riassumi: ...` oppure `riassumi testo incollato`.
- Idee video: `idee video ...` o modalità idee video ofc_alev_ nelle impostazioni.
- Modalità Ultron: `modalità Ultron`, voce italiana più grave/lenta e tono tagliente; `modalità Jarvis` torna normale.
- App Intent **Parla con Jarvis** per Scorciatoie/Pulsante Azione: apre app e avvia ascolto.
- Ally: impostazioni con indirizzo Tailscale, `apri Comfy` apre `http://<indirizzo>:8188`.
- Foto: pulsante foto, OCR italiano/inglese + classificazione Vision locale. Non è descrizione multimodale completa.
- Note salvate solo sul telefono.

## Limiti onesti iOS
- Niente “Ehi Jarvis” sempre in ascolto in background: Apple non lo consente a un'app personale. Si apre l'app, oppure Pulsante Azione/Scorciatoia **Parla con Jarvis** la apre già in ascolto.
- Modello 1.7B: veloce e sicuro sugli 8 GB, ma meno intelligente di un modello cloud grande. Il 4B è più bravo ma rischia chiusure per memoria.
- Prima risposta più lenta: caricamento modello.
- Telefono caldo e batteria: uso lungo del modello consuma.

## Percorso senza Mac — GitHub Actions + AltStore/SideStore
Non serve possedere un Mac: la compilazione avviene su un runner macOS GitHub.
**Niente è pubblicato su GitHub finché alev non dà OK esplicito.**

1. Creare repo GitHub privato o pubblico e caricare questa cartella.
   - Repo privato: i minuti macOS consumano quota Actions molto più in fretta.
   - Repo pubblico: minuti standard gratuiti, ma il codice è visibile a tutti. In questo progetto non ci sono segreti.
2. GitHub > Actions > **Compila Jarvis IPA non firmata** > Run workflow.
3. A fine build: Artifacts > scarica `Jarvis-unsigned-ipa`, dentro trovi `Jarvis-unsigned.ipa`.
4. Installa l'IPA con **SideStore** oppure **AltStore Classic**:
   - SideStore: setup iniziale una volta con computer per pairing + VPN locale, poi refresh sul telefono.
   - AltStore Classic: AltServer su PC/Mac sulla stessa Wi-Fi per installare e rinnovare.
   - **Non AltStore PAL**: in UE installa solo app notarizzate Apple, non questa IPA personale.
5. In SideStore/AltStore: My Apps > + > scegli `Jarvis-unsigned.ipa`, firma con Apple ID gratuito.
6. iPhone: Impostazioni > Privacy e sicurezza > Modalità sviluppatore ON; poi Impostazioni > Generali > VPN e gestione dispositivo > fidati del tuo Apple ID.
7. Con Apple ID gratuito la firma dura circa 7 giorni: rinnova da SideStore/AltStore prima della scadenza.

L'IPA prodotta da Actions è **non firmata di proposito**: la firma la mette SideStore/AltStore con l'Apple ID di alev. Non esiste una IPA già firmata in questo pacchetto.

## Percorso con Mac + Xcode
1. Installa Xcode recente e XcodeGen (`brew install xcodegen`).
2. Nella cartella progetto: `xcodegen generate`
3. Apri `Jarvis.xcodeproj`.
4. Target Jarvis > Signing & Capabilities: scegli il tuo team Apple ID personale.
5. Collega iPhone, selezionalo come destinazione, Run.
6. Prima apertura in Wi-Fi per scaricare Qwen3 1.7B.

## Struttura
- `Jarvis/ContentView.swift` — UI scura, chat, microfono enorme.
- `Jarvis/SpeechRecognizer.swift` — microfono + Speech italiano locale.
- `Jarvis/Speaker.swift` — voce italiana.
- `Jarvis/JarvisBrain.swift` — MLX + Qwen3 1.7B.
- `Jarvis/NotesStore.swift` — note locali.
- `Jarvis/MemoryStore.swift` — memoria persistente.
- `Jarvis/DeviceServices.swift` — notifiche, calendario, contatti, torcia, batteria, apertura app.
- `Jarvis/PhotoAnalyzer.swift` — OCR/classificazione Vision locale.
- `Jarvis/JarvisIntents.swift` — App Intent Pulsante Azione/Scorciatoie.
- `project.yml` — progetto XcodeGen, permessi microfono/speech/calendario/contatti/foto/camera/rete locale, pacchetti MLX.
- `.github/workflows/build-unsigned-ipa.yml` — build macOS e IPA non firmata.

## Verifica fatta qui
- API MLX controllata sul README ufficiale ml-explore/mlx-swift-lm: pacchetti `mlx-swift-lm` 3.32.3, `swift-huggingface` 0.9.0, `swift-transformers` 1.3.0; macro `#huggingFaceLoadModelContainer`, `ChatSession`, `session.respond(to:)`.
- `ModelConfiguration(id:)` usato per il repo Hugging Face custom.
- Qui siamo su Linux: **non è possibile compilare iOS né firmare IPA**. La prima vera compilazione sarà GitHub Actions macOS o Xcode su Mac; eventuali errori Swift/Xcode si correggono da quel log.

- Nota build 24/12/2026: le run #3 e #4 sono fallite prima di compilare (runner macOS non assegnato dopo più tentativi, errore interno GitHub, job cancellato), quindi la correzione import Combine non è ancora stata verificata; questo commit riavvia la compilazione.

<!-- build retry 2026-12-24 20:57 -->
