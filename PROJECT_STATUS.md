# SPETTRI AR 0.6.0

Copia separata di VECTOR AR (da `f7de77c`), repository `giocrosti/spettri-ar`. Bundle `it.spettriar.game`: si installa accanto all'originale. Target e scheme si chiamano ancora `VectorAR`.

## Cosa contiene

Scansione, fino a 4 ingressi (porte e finestre) e 3 casse, ondate crescenti a tre livelli, urlatori che colpiscono da lontano, soldi, 7 armi da comprare oltre alla P9, stanza virtuale per provare senza LiDAR.

- `Core/.../GhostMatch.swift`: partita, soldi, vita, urli. `GhostHorde.swift`: livelli, ondate, posti, turni. `Ghost.swift`: varco, comportamento, percorso. `ScreamWave.swift`: onda sonora. `Arsenal.swift`: armi, scorte, listino. `GhostCloth.swift`: stoffa, stretta del 20% (`slimness`).
- `App/Ghost`: resa, ingressi, casse, onde, partita, schermate, misure di fluidita'.

## Verifiche

- Superate in CI sul commit `61a5a61`, lo stesso dell'IPA 0.5.0: compilazione iPhone, 178 test Core (uno saltato: misura solo con ottimizzazioni), 4 test UI sul simulatore (run 51280988979 e 51280993988).
- Difficolta' calibrata con partite simulate, non con giocatori veri: un giocatore forte arriva circa all'ondata 9 a Normale, 6 a Difficile, 3 a Incubo.
- 0.3.0 provata dall'utente su iPhone: nessun fantasma visibile prima della porta; 47-59 fps, scatti 1-21%, nostro calcolo 2-4 ms. Con 5 fantasmi vicini 59 fps: il sospetto e' lo sparo, non i fantasmi.
- 0.4.0 provata dall'utente: perde all'ondata 7 a Normale e 6 a Difficile, prezzi giusti, onda troppo larga, fantasmi fermi dietro un muro. 42 fps, scatti 35%, solo il 28% di questi dopo uno sparo, calcolo 3 ms: il limite principale non e' lo sparo.
- 0.5.0 provata dall'utente: 45 fps, scatti 23%, calcolo 3,8 ms, nitidezza scesa al 58% senza guadagno (il limite non sono i pixel), un fantasma attraverso un muro perimetrale.
- 0.6.0, commit `7adecb0`, lo stesso dell'IPA: superati in CI compilazione iPhone, 183 test Core (uno saltato) e 4 test UI (run 51286571059). `FloorKind` distingue mobili (attraversabili) da muri e zone senza pavimento (mai).
- Da provare la 0.6.0 su iPhone: nessun fantasma oltre le pareti, suono e vibrazione degli spari, punto di domanda sulle casse, attraversamento dei muri, fluidita'. La definizione scende da sola se le immagini rallentano; la riga finale dice nitidezza, calore e tempo totale nostro.
- I Mac arm64 di GitHub sono spesso occupati: `runner=macos-15-intel` va bene per core e IPA, ma la prova UI li' supera i 40 minuti.

Il codice dei droni e' ancora presente ma non raggiungibile dal menu.
