# Guida ai test

## Prova attuale · 0.13.4 A + B

Installa solo la 0.13.4. Segui gli scenari sotto con una sola partita di 5 minuti dalla terza ondata. Esporta VECTOR-0.13.4.json. Il confronto separato resta facoltativo per lo sviluppo.

## Confronto iPhone · 0.13.3 A e 0.13.4 B

- [ ] Installa prima A, poi B con lo stesso account AltStore. Salva il JSON prima di aggiornare o iniziare un’altra partita. Usa lo stesso iPhone orizzontale, stanza, luce, difficoltà, equipaggiamento e profilo a 60 fps. Disattiva il risparmio energetico e lascia raffreddare il telefono tra le prove.
- [ ] Per ogni versione gioca in Sopravvivenza per **5 minuti dall’inizio della terza ondata**. Mantieni quattro droni attivi per alcuni tratti, spara raffiche e libera posti. Annota modello, iOS, profilo, ondata, eventuali scatti e stato termico. Se la partita termina prima, esportala e segnala la durata.
- [ ] Con un posto disponibile e un drone previsto, inquadra prima 4 m liberi (atteso 2–4 m), poi 1,5 m liberi (entro 3 s), anche dopo il passaggio di una persona. Davanti a una parete a 1,1 m senza altri spazi attendi l’invito a girarti. Verifica che il centro resti ad almeno 1 m alla comparsa e che nessun drone attraversi muri o mobili.
- [ ] Sotto 2 m verifica la tregua di 1,5 s e l’arretramento se c’è spazio. Ferisci un drone, coprilo completamente per 8 s senza attacco e verifica il rientro con la stessa vita e scudo. Ruotando soltanto il telefono verifica la freccia. Controlla che l’ondata finisca e che il boss resti unico.
- [ ] In B confronta anche scudo, rotori, materiali, segni di danno e copertura parziale dietro al divano. Nessun colpo deve oltrepassare il riparo.
- [ ] Apri **Diagnostica → Prepara diagnostica JSON → Condividi JSON → Salva su File**. Rinomina i file `A-0.13.3.json` e `B-0.13.4.json`. Se hai personalizzato i parametri, allega anche il file di **Esporta taratura**.

Sul computer esegui `python Scripts/compare_frames.py A-0.13.3.json B-0.13.4.json`. Confronta in `game.metrics.frames` solo gruppi `wave3plus.drones4.*.fps60` con lo stesso stato termico. Obiettivi per B: `interval.p95 < 20` ms e `spawnInterval.over50ms == 0` con comparse misurate. I gruppi vuoti non confermano il risultato. Controlla anche `game.metrics.entries` (distanza, stadio, attesa) e `counters` con prefisso `spawn.reject.`. La presenza di spazio libero va verificata sul posto.

## 0.13.2 · Comparsa e copertura su iPhone

- [ ] Avvia Gioca senza scansione preventiva, con una parete a meno di due metri che riempie lo schermo. Nessun drone deve comparire. Ruota verso una zona libera e controlla che la comparsa sia tra 2 e 4 m, interamente inquadrata, con margine dai bordi.
- [ ] Ripeti da entrambi i lati in orizzontale, in Allenamento, con profilo ridotto e con il salto del Phantom. Controlla che il contatore `spawn.waitingForVisibleSpace` aumenti se manca spazio verificato.
- [ ] Inquadra una porta e poi una seconda stanza. Nessun ingresso oltre il muro o in una zona ancora sconosciuta. Verifica che il gioco trovi un punto dopo aver inquadrato la nuova zona libera.
- [ ] Riparati dietro un mobile durante una carica o una raffica. Verifica che il drone non inizi o prosegua il fuoco e che i colpi già in volo si fermino. Riemergi e controlla che la carica riparta.
- [ ] Se non compare un drone in uno spazio libero, annota distanza dalla parete in fondo, illuminazione, modalità, temperatura e tempo di attesa.

## Regressione copertura LiDAR single player su iPhone

- [ ] Avvia Gioca senza scansione preventiva. Inquadra il mobile o divano e abbassati dietro lo schienale, mantenendo il tracking normale.
- [ ] Sul bordo il mobile deve nascondere la parte coperta. Se il sensore centrale del drone è nascosto, verifica che non inizi una carica. Mira a una parte esposta e poi attraverso il mobile.
- [ ] Dietro la copertura completa devono sparire modello, ombra, barra vita e indicatore. Nessun aggancio del reticolo. Il drone può tentare di aggirare il mobile rispettando gli ostacoli.
- [ ] Riparati durante una carica, durante una raffica e con un colpo già in volo. Nessun danno attraverso il mobile. Riemergi e controlla che il drone debba ricaricare il tiro. Prova anche LX-C contro due bersagli separati dal mobile.
- [ ] Ripeti da entrambi i lati in orizzontale, dopo una perdita di tracking e in profilo ridotto. Registra eventuali lampeggi, FPS e temperatura con quattro droni.

## Fase 5 · Accettazione su iPhone

- [ ] In orizzontale a sinistra e a destra, bersaglio fermo a 3 m, almeno 9 centri su 10. Confronta reticolo e diagnostica. Per il test automatico mobile servono almeno 12 centri su 20 a 3,5 m.
- [ ] Riprendi ad alta frequenza flash, scintille e barra. Controlla che conferma audio e visiva inizino entro un frame. Con effetti ridotti controlla barra e flash sostitutivi.
- [ ] Distingui scudo, scafo e colpo fermato dal muro. Mantieni il mirino sullo Scout e verifica che resti quasi sempre in vista. Segui un Phantom durante la mimetizzazione. Controlla la pausa in carica.
- [ ] Verifica vibrazioni, rinculo compensato abbassando il telefono, ricarica tattica e a vuoto come indicato nella fase 4.
- [ ] In Taratura confronta Scout, Sentinel, Titan e Phantom con P9 (3, 6, 15, 4), SMG-9 (5, 10, 25, 7) e AK-762 (3, 5, 14, 4). A danno pieno la PDW-57 impiega 30 colpi per il Titan.
- [ ] Per le prestazioni usa lo stesso iPhone, stanza, profilo, temperatura e cadenza. In Sopravvivenza dalla seconda ondata mantieni quattro droni e spara a raffica a lato. Esporta la diagnostica dopo almeno 120 frame di fuoco automatico. Confronta due versioni dotate della stessa strumentazione con `python Scripts/compare_performance.py prima.json dopo.json`. Il comando segnala aumenti superiori al 15% della mediana o del 95° percentile. Per misurare la regressione rispetto alla versione precedente occorre applicare anche alla base il solo campionamento dei frame equivalenti. Il JSON storico aggregato non è confrontabile.

## Fase 4 · Armi su iPhone

- Prova le otto armi in orizzontale. Con P9 e M45 mantieni il dito premuto e verifica un solo colpo. Con AR-556 passa da automatico a raffica e conta tre colpi. Con LX-C interrompi la carica e poi completala contro due droni allineati.
- Abbassa leggermente il telefono per compensare il rinculo. Controlla che il tiro segua il reticolo. Cambia arma due volte e confronta i colpi residui.
- P9 con colpi residui deve tornare a 18 in 1,4 s, a vuoto a 17 in 1,9 s. Disabilita la ricarica automatica e verifica click a vuoto, carrello aperto, cambio caricatore e rilascio.
- Verifica caricamento USDZ, vampa, bossoli sul pavimento, vibrazioni durante la raffica e silenzio al rilascio. Nessun bossolo sui laser.

## Revisione del combattimento · fase 3 — Danni visibili

Controlla barra e scia ritardata, numero blu sullo scudo, segno di rottura e X rossa. Ripeti in profilo minimo e Riduci effetti. Disattiva solo i numeri e verifica che le barre restino. Confronta spinta, caduta, rotore, suoni e vibrazione su tutti i tipi di drone.

## Revisione del combattimento · fase 2 — Finestre di tiro

Segui uno Scout per oltre un secondo senza sparare, poi colpiscilo due volte. Verifica la sosta prima dello scarto e durante ogni carica. Controlla che il Titan non schivi e che i salti di Phantom terminino sullo schermo. Ripeti in una stanza piccola vicino a mobili reali.

## Revisione del combattimento · fase 1 — Registrazione dei colpi

Prova entrambe le rotazioni con bersaglio statico, poi con Scout in movimento. Confronta ADS e tiro libero a 3 e 8 m. Prova il Phantom mimetizzato e confronta un bersaglio vicino al bordo di un mobile con uno interamente dietro una parete. Verifica nella diagnostica gli esiti e la distanza dalla superficie.

## Diagnostica dei colpi · fase 0

- Su iPhone abilita Raggi di tiro nella diagnostica. In Allenamento scegli Statici e Pulse. Mantieni il telefono fermo, attendi il nuovo drone dopo ogni distruzione e conta dieci colpi. Confronta Scafo + Scudo con il totale a segno. Scudo indica assorbimento completo.
- Ripeti con una superficie interposta e poi in campo libero. Esporta il JSON dalla diagnostica. In game.metrics verifica i cinque counters e blockedShots. Il campo shot numera lo sparo, gapMeters misura lo spazio fra superficie e prima intersezione con il drone visibile. Se manca un bersaglio dietro la superficie, il campo è assente e il distacco è n/d.
- In game.metrics.counters confronta registration.trigger e registration.sphere. Il primo conta i raggi che trovano direttamente il modello, il secondo i recuperi sulla stessa sfera prima di una superficie. registration.surface ed empty distinguono gli altri raggi. Arc genera più raggi per sparo.
- In Sopravvivenza controlla un passaggio del Phantom durante il mimetismo. Invisibile conta solo raggi sulla sua sagoma prima di un ostacolo, senza danni ad altri bersagli. Con quattro droni e Flux annota p50/p95 di simulazione, durata, profilo e temperatura per il confronto futuro.
- Per le fasi successive verifica insieme flash, scintille, barra e suono entro un frame, permanenza nel campo visivo, distinzione fra scudo, scafo e parete, compensazione del rinculo abbassando il telefono e differenza tra ricarica tattica e a vuoto.

## 0.12.3 · Grafica sul simulatore

Solo sul simulatore la stanza virtuale proietta con Core Graphics i volumi orientati delle parti animate della scena RealityKit. Verificare nelle immagini posizione, orientamento, HUD e munizioni. Su iPhone restano il rendering RealityKit completo e le prove di materiali, luci, traccianti e particelle.

## Revisione gameplay · fase 7 — Stanza virtuale 0.12.1

In Personalizza partita → Stanza virtuale, prova le tre modalità. Trascina un dito per mirare e due per muoverti. Verifica giroscopio in entrambi gli orientamenti orizzontali, collisioni con tavolo e pareti, pausa, rientro, schivata e raccolta. Ripeti in AR con Gioca e confronta i tempi di risposta.

## Revisione gameplay · fase 6 — HUD, audio e ondate 0.12

Verifica suono con interruttore silenzioso e opzione disattivata e attivata, posizione dei ronzii e conto alla rovescia. Controlla boss alla quinta ondata, vita, munizioni e scudo dai punti di raccolta. Evita zone con ostacoli.

## Revisione gameplay · fase 5 — Grafica 0.11

Confronta 0.10 e 0.11 dalla stessa posizione e illuminazione. Acquisisci immagini dei droni a 5 m e degli impatti a 4 m. Misura FPS e temperatura con quattro droni e due esplosioni.

## Revisione gameplay · fase 4 — Fuoco nemico

In Sopravvivenza dalla seconda ondata, a Normale confronta due prove da 30 s contro tre droni, da fermo e con spostamenti prudenti. Obiettivo 40–60% di vita persa da fermo e meno della metà in movimento. Verifica preavviso, schivate, suoni e vita critica.

## Revisione gameplay · fase 3 — Volo e manovre

Osserva tre minuti in Sopravvivenza e conta i quadranti occupati. Controlla che i droni evitino le pareti e che solo Phantom salti con una scia. In ambienti piccoli si usano distanze di ingresso ridotte.

## Revisione gameplay · fase 2 — Armi e mira

In Allenamento a 3 m registra 100 tiri centrati e punta ad almeno 95 impatti. Verifica cadenza Flux, vampa entro un frame, cono nullo, ADS, tap destro, rosa di Arc e area Nova.

## Revisione gameplay · fase 1 — Simulazione e collisioni

Gioca tre minuti con quattro droni e misura FPS e percentili. Ruota rapidamente il telefono, inquadra una finestra e verifica ripresa, confini e tiri in campo libero.

## Revisione gameplay · fase 0 — Taratura e diagnostica

Modifica un valore per gruppo, esporta, ripristina e reimporta. Riavvia l’app e controlla i valori e il JSON diagnostico dopo una partita.

## Verifiche automatiche

| Comando | Scopo |
| --- | --- |
| `python -m unittest discover -s Tests -p 'test_*.py' -v` | Permessi, icona e packaging su Windows o macOS |
| `swift test --package-path Core` | Compilazione del package e XCTest, su macOS con Xcode |
| `bash Scripts/build_unsigned.sh` | Generazione progetto, test, build iOS arm64 e verifica Mach-O |
| `RUN_SIMULATOR_TESTS=true bash Scripts/build_unsigned.sh` | Include le prove UI su iPhone 16 Pro simulato (Xcode 16.4) |
| `python Scripts/verify_ipa.py percorso/VectorAR-unsigned.ipa --version 0.9.0` | Verifica locale di integrità, architettura e assenza di firma dell'IPA scaricato |

La pipeline GitHub Actions esegue questi controlli prima del packaging. Conserva il log della compilazione, i risultati XCTest e il risultato Xcode negli artifact. I test di packaging usano bundle sintetici per verificare la struttura e il rifiuto di input errati.

## Prova rapida 0.9.0 su iPhone

1. Tocca **Gioca** e autorizza la fotocamera. Verifica l'apertura diretta in orizzontale. Misura il tempo fino al primo drone in uno spazio libero ben illuminato.
2. Tieni premuto **Mira** mentre tocchi **Fuoco** con l'altro pollice. Controlla allineamento al centro, rinculo, tacche e ricarica automatica a zero.
3. Distingui l'impulso breve allo sparo dal doppio impulso al danno. Schiva un proiettile e verifica che la vita resti invariata. Ripeti disattivando il feedback aptico.
4. Osserva le virate e i cambi di quota durante il fuoco e la ricarica dei droni. Verifica occlusione e collisioni anche quando inquadri una zona nuova.
5. Metti in pausa e riprendi. Verifica che la perdita di tracking arresti la partita. Esci e verifica l'accesso a **Personalizza partita** e alla preparazione manuale.

## Prova fisica Milestone 0

1. Firma e installa l'IPA con AltStore Classic.
2. Verifica che il nome e l'icona siano corretti.
3. Apri l'app e controlla che mostri VECTOR AR, Prototipo tecnico e la versione 0.1.0.
4. Ruota il telefono, chiudi e riapri l'app. Segnala eventuali crash o problemi visivi.

## Milestone 1

I test Swift della griglia verificano lo spazio sconosciuto, l'integrazione dei raggi, la precedenza delle superfici occupate, i limiti dell'arena, la conversione in voxel e il reset.

Prove su iPhone 15 Pro:

1. Avvia la scansione e concedi il permesso fotocamera. Controlla che il tracking diventi normale e la mesh compaia sulle superfici reali; disattiva e riattiva la mesh.
2. Scansiona pareti, pavimento, mobili e angoli. Verifica che il numero di triangoli e il volume osservato crescano con le osservazioni e non con il semplice tempo trascorso.
3. Copri temporaneamente la fotocamera o manda l'app in background. Verifica che lo stato pronto venga revocato e che il recupero del tracking sia segnalato.
4. Cambia il confine dell'arena, aggiungi e rimuovi una barriera, salva una mappa stabile e ripristinala. Controlla la relocalizzazione nello stesso spazio e la richiesta di nuova scansione se il ripristino fallisce.
5. Esporta la diagnostica JSON. Condividi il file in caso di problemi, indicando la versione iOS e il comportamento osservato.

## Milestone 2

I test sintetici verificano raggi contro sfere e triangoli, muro davanti/dietro il bersaglio, collisione continua contro una parete sottile, bloccaggio dei colpi nella parte coperta da un divano, passaggio attraverso un'apertura sufficientemente larga, zone sconosciute e barriere virtuali. Verificano anche il criterio di pausa per tracking e confini non sicuri.

Prove su iPhone:

1. Completa la scansione e avvia **Avvia prova**. Il drone compare soltanto quando il volume richiesto è libero e osservato.
2. Inquadra il drone e spara. Verifica che il punteggio cresca solo quando colpisci e che il drone non appaia o attraversi le pareti.
3. Usa una barriera reale e successivamente una barriera virtuale. Verifica che la mesh nasconda la porzione del drone dietro la barriera reale e che i colpi da dietro un ostacolo vengano bloccati.
4. Interrompi il tracking e controlla che il bersaglio sia rimosso e il tiro disabilitato. Riprendi solo quando la scena è di nuovo stabile.

## Milestone 3

Verifiche automatiche per ricerca A* tridimensionale, percorsi attorno ai muri e attraverso aperture, spazio sconosciuto, macchina a stati e separazione di droni con traiettorie convergenti.

Su iPhone ripeti la prova con lo Scout autonomo e osserva che cerchi una posizione con visibilità sul giocatore, interrompa l'attacco dietro una copertura reale, si allontani dal giocatore se è troppo vicino e ricalcoli il percorso quando nuove osservazioni bloccano uno spostamento. Controlla la pausa per tracking e confini non sicuri e la riduzione di energia quando il drone colpisce. La prova in questa milestone usa un unico drone attivo; gli scenari con più droni vengono estesi nella Milestone 4.

La resa dell'occlusione visiva, la precisione della geometria LiDAR, i tempi di ricerca e le prestazioni richiedono prove fisiche.

## Milestone 4

I test Core verificano durata e pausa, difficoltà, punteggio e combo, ricarica e surriscaldamento, carica Nova, gittata Arc, bonus, ondate e boss, serializzazione dei risultati e sconfitta.

Su iPhone prova tutte e tre le modalità. Configura bersagli statici e mobili in allenamento, verifica il conto alla rovescia di Time Attack e le ondate progressivamente più impegnative in Sopravvivenza. Prova Pulse e Arc con un tocco, Flux mantenendo premuto Spara e Nova mantenendo premuto fino alla carica completa e rilasciando. Verifica le barre di energia e i bonus ottenuti dopo le eliminazioni, la presenza di più droni separati e la cronologia dopo la conclusione di una partita.

## Milestone 5

Verifiche automatiche per le forme d'onda dei suoni originali e per la distanza visiva del laser, limitata da ostacoli e zone sconosciute. Su iPhone controlla menu e anteprima, resa dei quattro modelli, rottura dello scudo Titan, mimetizzazione Phantom, laser, particelle, audio spaziale, feedback aptico e impostazioni. Prova l'HUD sia in orizzontale sia in verticale. Attiva i comandi mancini e la riduzione degli effetti e verifica che le preferenze vengano conservate al riavvio.

## Milestone 7

La regressione Core include i test sintetici 01–08, navigazione, punteggi, armi, suoni, profili prestazionali e diagnostica geometrica. Il workflow può eseguire anche i test UI del simulatore, selezionando `run_ui_tests` all'avvio.

### Prove finali su iPhone 15 Pro

1. Installa l'IPA tramite AltStore e prova menu, impostazioni, scansione, salvataggio e ripristino.
2. In Allenamento prova i casi di muro davanti/dietro il bersaglio e l'occlusione parziale. Controlla che il laser si arresti e che il punteggio aumenti solo quando il centro del mirino colpisce una parte esposta.
3. In Sopravvivenza prova più droni, una porta libera e ostacoli reali. Osserva il comportamento vicino ai limiti dell'arena e dopo una perdita del tracking.
4. Prova i tre profili grafici e il risparmio energetico iOS. Registra FPS AR, tempo frame, stato termico e comportamento quando il gioco adatta il formato di acquisizione. Il target è 60 FPS quando sostenibile, da misurare fisicamente.
5. Attiva le singole opzioni di diagnostica, esporta un JSON dopo una partita e verifica che non contenga fotografie o mappe. In caso di problema condividi il log, la versione dell'app e una descrizione riproducibile.

I test UI del simulatore verificano navigazione e gestione dell'hardware non supportato. Le prove LiDAR, firma e installazione personale, audio spaziale, feedback aptico e prestazioni reali restano separate.

## Regressione 0.8.0 su iPhone

1. Apri la scansione con il telefono in orizzontale in entrambi i versi. Verifica che il mirino coincida con il centro della camera.
2. Avvia Time Attack o Sopravvivenza. Inquadra i droni in movimento e verifica fluidità, segnale arancione prima del fuoco, proiettili visibili, schivata laterale e arresto davanti a una parete.
3. Prova Pulse (tocco), Flux (pressione continua), Nova (carica e rilascio) e Arc. Verifica il laser, il contatore, il caricatore vuoto, il feedback e l'indicatore di ricarica.
4. Nei controlli della scansione aumenta il semilato da 3 a 6–10 m. Scansiona due stanze comunicanti e osserva che la scansione precedente resti disponibile. Verifica il movimento soltanto nei volumi osservati.
5. Durante la prova esporta diagnostica e annota modello iPhone, profilo grafico, FPS e difetti riproducibili.
