# Riprendere il lavoro in una chat nuova

## Testo da incollare

> Continua a sviluppare Spettri AR, https://github.com/giocrosti/spettri-ar. Lavora sul ramo main. Leggi CLAUDE.md, PROJECT_STATUS.md, DECISIONI.md e RIPRESA_PROGETTO.md, controlla lo stato di Git e dell'ultima compilazione, poi dimmi a che punto siamo prima di modificare qualcosa.

Sotto aggiungi quello che vuoi cambiare, e gli screenshot dal telefono: quelli vecchi non passano da una chat all'altra.

## Cosa serve

- `git`, Python 3.11 o successivo e GitHub CLI (`gh auth login`) con un account che puo' scrivere nel repository e avviare Actions. Non serve un Mac.
- Per gli strumenti: `pip install tree-sitter tree-sitter-swift pillow numpy`.
- Solo per rifare modelli, vernici o immagini delle armi: Blender 5.3 e i modelli originali (sotto).

## Cosa non e' su GitHub

| Cosa | Perche' | Se manca |
| --- | --- | --- |
| Modelli originali delle armi, 600 MB, in `Build/armi` sul PC dell'utente | Troppo grandi per Git | I file del gioco sono gia' in `Resources`. Per rifarli si riscaricano gratis, in formato GLB, dai link in [LICENZE.md](Resources/LICENZE.md); `pezzi` la ricreano gli script |
| IPA delle versioni passate, in `Build/ipa-*` | Gli artefatti di GitHub durano 7 giorni | Si ricompila il commit indicato in `PROJECT_STATUS.md` |
| Mappe, anime e sblocchi | Stanno solo sull'iPhone | Restano se si installa sopra senza cancellare l'app |
| Conversazioni e screenshot | Non passano da Git | Le scelte sono in [DECISIONI.md](DECISIONI.md), gli esiti in [PROJECT_STATUS.md](PROJECT_STATUS.md) |

## Punto di ripresa: 26 dicembre 2026

- Ultima versione: **0.13.0**, build 15, compilata e provata in CI, unita a `main`. La 0.12.2 e' compresa.
- **L'utente non ha ancora provato ne' la 0.12.2 ne' la 0.13.0.** L'installazione si e' fermata con l'errore -20970 di AltStore: dal 25 dicembre Apple rifiuta l'accesso di questi strumenti, anche con la password giusta. Non dipende dal gioco. Stato e consigli in [GUIDA_ALTSTORE.md](GUIDA_ALTSTORE.md).
- L'artefatto della 0.13.0 scade il 2 gennaio 2027. Dopo, serve una nuova run su `main`.

Da chiedere all'utente quando riesce a installarla:

1. Nella casa con le vetrate i fantasmi si vedono interi ed entrano da tutti gli ingressi?
2. Il vortice nella stanza gira bene, non e' storto ne' troppo forte? Non l'ha mai visto nessuno in RealityKit.
3. Riepilogo di fine partita: fps, scatti e "principale".
4. Le anime arrivano al ritmo giusto?

## Prima dell'App Store

- Dall'utente: account sviluppatore Apple (99 € l'anno), nome definitivo, nome di chi pubblica ed email di contatto pubblica, rilettura dei testi legali da parte di una persona competente.
- Da fare: prodotti in App Store Connect e prova in sandbox (StoreKit non e' mai stato provato davvero), `SVILUPPO` tolto da Release, icona, schermate e scheda, email al posto della pagina delle segnalazioni in `LegalScreens.swift` e `PRIVACY.md`.
