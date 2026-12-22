# SPETTRI AR 0.2.0 · Prova dei fantasmi

Copia separata di VECTOR AR (da `f7de77c`), repository `giocrosti/spettri-ar`. Bundle `it.spettriar.game`: si installa accanto all'originale. Target e scheme si chiamano ancora `VectorAR`.

## Cosa contiene la prova

Scansione, scelta di porta o finestra mirando i due stipiti, un fantasma che entra, raggiunge il giocatore, colpisce con una manata e muore con due colpi di P9. Stanza virtuale per provarlo senza LiDAR.

- `Core/.../GhostCloth.swift`: stoffa simulata. `Ghost.swift`: varco, comportamento, percorso, pistola, vita.
- `App/Ghost`: resa, ingresso, partita, schermate.

## Verifiche

- Eseguite: 12 test Python, controllo di sintassi Swift, forma della stoffa nell'anteprima 3D sul PC (`Docs/anteprima-fantasma.png`).
- Superate in CI sul commit `babff65` (lo stesso dell'IPA consegnato): compilazione iPhone, test Core e 3 test UI sul simulatore, compresi i due colpi col pulsante di sparo (run 51133064175 e 51141561572).
- I Mac arm64 di GitHub sono spesso occupati: `runner=macos-15-intel` va bene per core e IPA, ma la prova UI li' supera i 40 minuti.
- Difetto noto, solo nella stanza virtuale: la maschera del varco mostra lo sfondo, quindi un rettangolo piu' grande della cornice finche' il fantasma non e' entrato. Nella stanza vera li' si vede la fotocamera.
- Da provare su iPhone: resa di stoffa e texture, uscita da porta chiusa, vano aperto e vetro, fluidita', audio, distanza della manata.

## Fuori dalla prova

Ondate, soldi, casse, altre armi, piu' fantasmi insieme. Il codice dei droni e' ancora presente ma non raggiungibile dal menu.
