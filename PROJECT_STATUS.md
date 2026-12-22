# SPETTRI AR 0.2.0 · Prova dei fantasmi

Copia separata di VECTOR AR (da `f7de77c`), repository `giocrosti/spettri-ar`. Bundle `it.spettriar.game`: si installa accanto all'originale. Target e scheme si chiamano ancora `VectorAR`.

## Cosa contiene la prova

Scansione, scelta di porta o finestra mirando i due stipiti, da 1 a 5 fantasmi che entrano a 2 secondi l'uno dall'altro, si allargano e colpiscono a turno. Due colpi di P9 ciascuno, mira con le tacche, stanza virtuale per provare senza LiDAR.

- `Core/.../GhostCloth.swift`: stoffa simulata, stretta del 20% (`slimness`). `Ghost.swift`: varco, comportamento, percorso, pistola, vita. `GhostPack.swift`: gruppo e turni. `GyroLook.swift`: verso del giroscopio.
- `App/Ghost`: resa, ingresso, partita, schermate.

## Verifiche

- Superate in CI sul commit `4c11e36`, lo stesso dell'IPA 0.2.0: compilazione iPhone, test Core, 4 test UI sul simulatore (run 51189838551 e 51189832262).
- Stoffa su Mac arm64 a 3 core: 2,1 ms per passo con un fantasma, 4,3 con 3, 6,0 con 5. Griglie piu' rade riallargano il lenzuolo: non usarle per alleggerire.
- Provata dall'utente su iPhone la 0.1.0, giudicata buona nel complesso. La 0.2.0 e' da provare: fluidita' con piu' fantasmi, mira, giroscopio in orizzontale.
- I Mac arm64 di GitHub sono spesso occupati: `runner=macos-15-intel` va bene per core e IPA, ma la prova UI li' supera i 40 minuti.
- Nel disegno di controllo del simulatore la porta della stanza virtuale puo' sparire dietro il muro: e' l'ordinamento delle facce, non la scena.

## Fuori dalla prova

Ondate, soldi, casse, altre armi, altri tipi di fantasma. Il codice dei droni e' ancora presente ma non raggiungibile dal menu.
