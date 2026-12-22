# SPETTRI AR 0.3.0 · Prova dei fantasmi

Copia separata di VECTOR AR (da `f7de77c`), repository `giocrosti/spettri-ar`. Bundle `it.spettriar.game`: si installa accanto all'originale. Target e scheme si chiamano ancora `VectorAR`.

## Cosa contiene la prova

Scansione, scelta di porta o finestra mirando i due stipiti, da 1 a 5 fantasmi che si allargano e colpiscono a turno, tre livelli (`GhostLevel`: 2, 3 o 4 colpi di P9), mira con le tacche, stanza virtuale per provare senza LiDAR.

- `Core/.../GhostCloth.swift`: stoffa simulata, stretta del 20% (`slimness`). `Ghost.swift`: varco, comportamento, percorso, pistola, vita. `GhostPack.swift`: gruppo e turni. `FloorMemory.swift`: risposte della stanza ricordate per 3 secondi. `GyroLook.swift`: verso del giroscopio.
- `App/Ghost`: resa, ingresso, partita, schermate.

## Verifiche

- Superate in CI sul commit `e9530d9`, lo stesso dell'IPA 0.3.0: compilazione iPhone, 168 test Core, 4 test UI sul simulatore (run 51195788444 e 51195782972).
- Stoffa su Mac arm64 a 3 core: 1,1 ms per passo con un fantasma, 2,1 con 3, 3,1 con 5. I passi sono 30 al secondo e a turno, quindi per fotogramma si calcola circa meta' dei fantasmi. Griglia 31 e passo 1/30 vanno insieme: cambiando solo uno dei due la stoffa si allarga.
- Provata dall'utente su iPhone la 0.2.0: stanza virtuale a posto, pistola accettabile, scatti da 3 fantasmi in su, fantasmi visibili prima della porta, troppo facile anche con 5.
- Da provare la 0.3.0: a fine partita una riga riporta fps, scatti e millisecondi per parte. Se il collo di bottiglia fosse il disegno, provare fantasmi piu' piccoli.
- I Mac arm64 di GitHub sono spesso occupati: `runner=macos-15-intel` va bene per core e IPA, ma la prova UI li' supera i 40 minuti.
- Nel disegno di controllo del simulatore la porta della stanza virtuale puo' sparire dietro il muro: e' l'ordinamento delle facce, non la scena.

## Fuori dalla prova

Ondate, soldi, casse, altre armi, altri tipi di fantasma. Il codice dei droni e' ancora presente ma non raggiungibile dal menu.
