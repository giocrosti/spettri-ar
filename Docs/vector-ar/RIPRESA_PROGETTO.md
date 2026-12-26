# Riprendere VECTOR AR su un altro computer

## Primo avvio

Clona il ramo `main` in una cartella nuova. Apri la cartella che contiene `AGENTS.md` come progetto in Codex.

```sh
git clone https://github.com/giocrosti/-Vector-ar.git VectorAR
cd VectorAR
git status -sb
git log -1 --oneline
python -m unittest discover -s Tests -p "test_*.py"
```

Usa Python 3.11 o successivo per i controlli locali. Su macOS puoi usare `python3`. I test controllano anche la struttura dei modelli e le varianti audio. Per scrivere sul repository o avviare Actions configura il tuo accesso GitHub sul nuovo computer. Non trasferire credenziali tramite Git.

## Testo da incollare nella nuova conversazione

> Riprendi VECTOR AR dal ramo main. Leggi AGENTS.md, PROJECT_STATUS.md, BUG_NOTI.md e RIPRESA_PROGETTO.md. Verifica lo stato Git e i risultati più recenti prima di modificare il codice. Continua solo il single player in orizzontale, una fase alla volta, con test mirati e documentazione aggiornata. Usa i ruoli economici configurati quando opportuno. Non pubblicare nuove release o artefatti senza una nuova autorizzazione. Parti dalle prove su iPhone riportate qui sotto.

Aggiungi i risultati delle tue prove, la versione dell’app e il modello di iPhone. Se servono video o screenshot precedenti, allegali di nuovo. La cronologia della conversazione e i file personali restano fuori dal repository.

## Dove intervenire

- `App/Game/PracticeSession.swift` coordina partita e input. `ShotResolver.swift` interroga RealityKit. Il Core gestisce regole e geometria in `MatchRules`, `Ballistics` e `DroneSteering`.
- `WeaponSpec`, `GameplayTuning` e `TuningControl` definiscono armi e tarature. `App/UI/TuningPanel.swift` permette di modificarle. Conserva la migrazione dei profili 0.12.3.
- `App/Rendering`, `App/Audio`, `App/Haptics` e `App/UI` gestiscono la presentazione. I file USDZ e WAV pronti all’uso sono in `Resources`. Per rigenerare i WAV dalle registrazioni originali occorrono separatamente FFmpeg e gli MP3 descritti in [LICENZE](../../Resources/LICENZE.md) e in `Scripts/prepare_weapon_audio.py`. La compilazione usa direttamente i WAV.
- `project.yml` è la fonte del progetto Xcode. XcodeGen ricrea il file di progetto e lo scheme. La cartella `Build`, le cache, i profili di firma e i risultati locali non servono per ricostruire il gioco.

## Verifica su macOS o da Windows

Su macOS 15 con Xcode 16.4 e XcodeGen esegui `swift test --package-path Core`. Per l’intera verifica usa `RUN_SIMULATOR_TESTS=true bash Scripts/build_unsigned.sh` con simulatore iPhone 16 Pro iOS 18.5.

Da Windows puoi eseguire gli stessi controlli su GitHub Actions con GitHub CLI autenticata. Il comando seguente lascia disattivata la pubblicazione.

```sh
gh workflow run build-ios.yml --repo giocrosti/-Vector-ar --ref main -f run_ui_tests=true -f publish_artifacts=false
```

## Punto di ripresa · Comparsa e coperture LiDAR 0.13.4

Parti dalle prove di comparsa a 2–4 m, inquadratura, seconda stanza e copertura dietro mobili in [GUIDA_TEST.md](GUIDA_TEST.md). Controlla in PROJECT_STATUS.md quale versione è stata pubblicata prima di attribuire i risultati alla modifica. La 0.13.0 precede la correzione. Distingui i contatti diretti dai recuperi sulla sfera, controlla il comportamento vicino alle superfici LiDAR e verifica visibilità dei danni, modelli, audio e aptica. Per il confronto delle prestazioni occorrono due misure equivalenti sul dispositivo. I risultati simulati e i problemi già osservati sono in [PROJECT_STATUS.md](../../PROJECT_STATUS.md) e [BUG_NOTI.md](BUG_NOTI.md). Il multiplayer resta rinviato.
