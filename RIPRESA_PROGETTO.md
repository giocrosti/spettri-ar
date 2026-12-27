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

## Punto di ripresa: 27 dicembre 2026

- Ultima versione: **0.14.0**, build 16 (buio e torcia, prezzi, audio, impatto, icona). Contiene 0.12.2 e 0.13.0.
- **L'utente non ha ancora provato nessuna versione dopo la 0.12.1**: AltStore si ferma con l'errore -20970 di Apple ([GUIDA_ALTSTORE.md](GUIDA_ALTSTORE.md)). TestFlight e' pronto ([GUIDA_TESTFLIGHT.md](GUIDA_TESTFLIGHT.md)) ma in pausa: il 27 dicembre l'utente ha deciso di non pagare ancora i 99 dollari ad Apple. Non riproporlo finche' non ne riparla. Fino ad allora si resta su AltStore.
- I suoni dei fantasmi sono sintetici, in attesa del suo consenso a scaricare le registrazioni CC0 in [Docs/suoni-da-registrare.md](Docs/suoni-da-registrare.md).
- Poi, una alla volta: 0.15 (mappa a mano, avvio rapido) e 0.16 (La notte col boss, iCloud).

Mai visto da nessuno, perche' il simulatore non disegna RealityKit. Da chiedere all'utente alla prima prova:

1. Al buio della quinta ondata il cono segue il mirino, e i muri nascondono occhi e vortici delle altre stanze? E' la prima verifica: dipende dalla profondita' dei muri invisibili in `Dark.metal`.
2. Occhi, anelli dell'urlo e cerchi a terra si vedono fuori dal cono? Il buio sembra uguale di giorno e di sera?
3. Riepilogo di fine partita dopo dieci minuti: fps (almeno 40), "grafica", "senza profondita'", "buio semplice". Manca la misura di partenza: la 0.13.0 non e' mai stata provata.
4. I fori stanno appoggiati alle pareti? L'arco rosso viene dal lato giusto?
5. Suoni e musica: nessuno li ha ancora ascoltati.
6. Dalla 0.12.2 e 0.13.0: fantasmi interi e da tutti gli ingressi nella casa con le vetrate, vortice nella stanza, ritmo delle anime.

## Prima dell'App Store

- Dall'utente: account sviluppatore Apple (99 € l'anno), nome definitivo, nome di chi pubblica ed email di contatto pubblica, rilettura dei testi legali da parte di una persona competente.
- Da fare: prodotti in App Store Connect e prova in sandbox (StoreKit non e' mai stato provato davvero), `SVILUPPO` tolto da Release, schermate e scheda, email al posto della pagina delle segnalazioni in `LegalScreens.swift` e `PRIVACY.md`.
