# Spettri AR: come si lavora qui

Sparatutto a ondate in realta' aumentata per iPhone con LiDAR: si scansiona la casa, si scelgono porte e finestre, e da li' entrano fantasmi a lenzuolo. SwiftUI, ARKit, RealityKit, Swift 6, iOS 18, sempre in orizzontale.

Prima di toccare il codice leggi [PROJECT_STATUS.md](PROJECT_STATUS.md) (stato, file, esiti delle prove) e [DECISIONI.md](DECISIONI.md) (cosa ha scelto l'utente e perche'). Cosa resta da fare e' in [RIPRESA_PROGETTO.md](RIPRESA_PROGETTO.md).

## Regole

- Con l'utente si parla in italiano, in modo semplice: non e' uno sviluppatore. Vuole sapere cosa cambia nel gioco, cosa controllare sul telefono e cosa non e' stato verificato.
- Interfaccia in italiano e inglese: `tr("italiano", "English")`, i due testi accanto nel codice.
- I commenti dicono perche', in italiano e senza lettere accentate (`perche'`, `puo'`). Gli accenti veri stanno solo nei testi che si leggono a schermo.
- Il repository e' **pubblico**: niente email, nomi, chiavi o dati dell'utente, ne' nei file ne' nei commit.
- Non toccare mai il repository originale `giocrosti/-Vector-ar`: Spettri AR e' una copia separata.
- Le regole di gioco stanno in `Core`, senza ARKit ne' RealityKit, e ognuna ha i suoi test. `App` disegna e raccoglie i comandi.
- Un difetto segnalato si riproduce prima con una prova in `Core/Tests`, poi si corregge.
- `PROJECT_STATUS.md` si aggiorna a ogni versione: cosa e' cambiato, cosa e' stato provato e dove, cosa non lo e'.
- Privacy: `App/UI/LegalScreens.swift`, `PRIVACY.md` e `App/PrivacyInfo.xcprivacy` dicono le stesse cose. Se l'app inizia a salvare o inviare qualcosa di nuovo, si cambiano tutti e tre.

## Dove sta cosa

| Percorso | Contenuto |
| --- | --- |
| `Core/Sources/VectorARCore` | Fantasmi, ondate, percorsi nella casa, armi, prezzi, profilo, vernici |
| `App/Ghost` | Partita (`GhostTrial.swift`), fantasmi, ingressi, casse, zaino |
| `App/House` | Mappe salvate, editor degli ingressi, muri che nascondono |
| `App/Home`, `App/Store`, `App/UI` | Menu, istruzioni, armeria, stile, anime, impostazioni, testi legali |
| `App/Rendering` | Mani, armi, vernici, disegno del simulatore |
| `Resources` | Modelli, immagini e suoni pronti; licenze in `LICENZE.md` |
| `Scripts`, `Art` | Compilazione, controlli e rigenerazione di modelli, immagini e suoni: l'uso e' in testa a ogni file |
| `project.yml` | Il progetto Xcode, che XcodeGen ricrea; versione e build si cambiano qui |
| `Docs/vector-ar` | Vecchi documenti del gioco dei droni |

`VectorAR` nei nomi di target, scheme e cartelle e' ereditato. Il codice dei droni (`PracticeSession`, `Drone*`, `App/HomeView.swift`) c'e' ancora ma dal menu non ci si arriva.

## Compilare e provare

Su Windows Swift non c'e': si compila solo su GitHub Actions, a mano. Serve `gh` con accesso al repository.

```sh
python Scripts/controlla_sintassi.py            # errori di sintassi, in pochi secondi
python -m unittest discover -s Tests -p "test_*.py"
gh workflow run build-ios.yml --ref <ramo> -f run_ui_tests=true -f publish_artifacts=true -f runner=macos-15
bash Scripts/attendi_ci.sh <numero della run>   # aspetta, rilancia se manca il Mac, elenca gli errori
gh run download <run> -n SpettriAR-schermate -D Build/schermate-ui
python Scripts/schermate.py Build/schermate-ui testGuide foglio.png
```

- Tre lavori: `core` (test delle regole), `ui` (simulatore, circa 20 minuti), `ipa`. I Mac di GitHub mancano spesso: non e' un errore del codice.
- Le schermate vanno **guardate**, non basta che le prove passino.
- Il simulatore non disegna RealityKit: `SimulatorProjection.swift` mostra forme semplificate. Vernici, luci, vortice, occlusione, LiDAR e fluidita' si giudicano solo sull'iPhone.
- Opzioni d'avvio per il simulatore: `-GhostTest` (nessun danno e mira automatica), `-SingleGhost`, `-LateWave` (parte dall'ondata 5: salta la luce), `-RedWave`, `-LightsOn` (senza buio), `-HurtStays` (il segno del danno non svanisce), `-ShortTaste` (la prova di un'arma dura 8 secondi), `-Armory`, `-UnlockAll`, `-PaintAll`, `-FreshProfile`, `-SampleMaps`, `-VectorAR.guideSeen YES|NO`.
- Le espressioni lunghe con array e tuple fanno arrendere il compilatore ("unable to type-check"): spezzale e scrivi i tipi.

## Consegnare una versione

1. Ramo `lavoro-<versione>` da `main`; in `project.yml` alza `MARKETING_VERSION` e `CURRENT_PROJECT_VERSION`.
2. Run completa superata e schermate guardate.
3. `gh run download <run> -n SpettriAR-unsigned`, poi `python Scripts/verify_ipa.py --help`: versione, integrita', nessuna firma.
4. Esito in `PROJECT_STATUS.md`, poi `main` avanza sul ramo solo in avanti (`--ff-only`).
5. All'utente si manda il **link diretto dell'artefatto**: `https://github.com/giocrosti/spettri-ar/actions/runs/<run>/artifacts/<id>`. Dura 7 giorni e richiede l'accesso a GitHub. Ricordagli di installare **sopra** la versione che ha, o perde mappe e anime.

Sul PC dell'utente il ramo locale che segue `origin/main` si chiama `pubblico`; il `main` locale e' la storia di VECTOR AR e non va mai inviato.
