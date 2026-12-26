# Architettura

## Milestone 0

| Percorso | Responsabilità |
| --- | --- |
| `App/` | Entry point SwiftUI, schermata di avvio e Info.plist |
| `Core/` | Package Swift indipendente, identità del progetto e XCTest |
| `Resources/` | Catalogo asset e icona originale |
| `Scripts/` | Build iOS, controlli architettura e packaging |
| `Tests/` | Test Python per i metadati e la struttura dell'IPA |
| `.github/workflows/` | Pipeline macOS attivata manualmente |

`project.yml` genera `VectorAR.xcodeproj` con lo scheme condiviso `VectorAR`. L'app dipende dal package locale `VectorARCore`, che può essere compilato e testato su macOS indipendentemente da iOS. Non sono presenti librerie applicative di terze parti.

## Milestone 1

- `App/AR` gestisce la sessione ARKit e la sua integrazione RealityKit, il tracking, i permessi, la diagnostica e il ripristino della mappa AR.
- `App/Reconstruction` converte vertici e indici degli anchor in coordinate globali, e campiona la profondità filtrando le osservazioni a bassa affidabilità.
- `ScanOccupancyGrid` in `VectorARCore` rappresenta l'occupazione sparsa di voxel nel volume delimitato. Le celle sconosciute restano tali finché raggi di profondità validi non forniscono evidenza, e una cella occupata non viene liberata da osservazioni successive durante la stessa scansione.
- L'interfaccia SwiftUI usa un modello osservabile con snapshot dello stato. Il file diagnostico JSON è distinto dalla mappa privata salvata in locale.

## Milestone 2

- `ArenaCollision` verifica l'ordine delle intersezioni, il volume libero e lo sweep continuo sfera-triangolo. `CollisionMesh` contiene collider per anchor e per barriere virtuali orientate, con limiti spaziali per escludere geometrie lontane.
- La ricostruzione pubblica snapshot immutabili. La BVH per anchor accelera i test geometrici di A* in background.
- `PracticeSession` gestisce un drone, punteggio e tiro. Il raggio è generato dal centro effettivo del viewport AR; la visualizzazione del drone usa RealityKit e la sua occlusione ambientale.
- L’avvio rapido richiede tracking normale. La simulazione si congela durante una perdita breve e passa in pausa oltre due secondi o oltre mezzo metro fuori arena. Le entità restano presenti.

## Milestone 3

- `ArenaNavigation` usa una ricerca A* tridimensionale con preferenza per le celle osservate, con verifica dei singoli collegamenti per il raggio e il margine del drone e semplificazione sicura del percorso.
- `DroneBehavior` decide azioni, percorso e ingaggio con una macchina a stati. `DroneMotion` calcola passi con accelerazione, decelerazione e separazione dagli altri droni.
- `DroneAutonomy` conserva il percorso e lo invalida quando cambia l'obiettivo, la linea visiva o l'esecuzione di un passo non è sicura. Le rotazioni del modello sono interpolate.
- I colpi del drone al giocatore passano attraverso lo stesso motore di verifica dei colpi del giocatore.

## Milestone 4

- `MatchConfiguration` raccoglie regole di modalità, difficoltà e parametri di droni e blaster. `MatchRules` gestisce durata, punteggi, ondate, boss, energia, scudi, bonus, surriscaldamento e ricarica.
- `PracticeSession` coordina la partita single player e associa i droni logici a entità `ActiveDrone`. Gli spawn, i percorsi e i colpi usano le query sul motore precedente. La perdita del tracking sospende la partita e preserva la progressione.
- `MatchHistory` conserva risultati e record sul dispositivo; i risultati sono modelli Codable e non richiedono rete.

## Milestone 5

- `DroneVisual` costruisce quattro modelli originali con geometrie RealityKit, materiali metallici, luci e rotori. L'anteprima del menu usa una scena non AR.
- `GameEffects` visualizza fasci e impatti temporanei, con lunghezza ricavata da `ArenaCollision` e occlusione ambientale RealityKit. Lo snapshot HUD include direzione del drone, energia, calore, tempo e statistiche.
- `SoundDesign` nel Core produce campioni originali ripetibili. `GameAudio` usa nodi AVFoundation riutilizzati e l'orientamento della fotocamera per l'audio 3D. `GameHaptics` riproduce pattern di breve durata.
- `GamePreferences` salva equipaggiamento, volumi, audio spaziale, feedback aptico, comandi mancini e opzioni di riduzione degli effetti.

## Milestone 7 — single player

- `PerformanceTuning` seleziona frequenza di campionamento, limite di ricerca, aggiornamenti, FPS obiettivo e numero di droni secondo profilo e stato del dispositivo. Il server di scansione limita e recupera gli aggiornamenti mesh in attesa. I controlli di sicurezza restano invariati.
- Il formato di acquisizione viene selezionato dalle configurazioni ARKit effettivamente supportate. Una riduzione per temperatura o risparmio energetico sospende il gioco e innesca il recupero del tracking.
- Gli effetti e le primitive diagnostiche usano pool di entità e risorse geometriche; i livelli di dettaglio dei droni si adattano a profilo e distanza.
- Il renderer diagnostico mostra campioni locali di voxel, normali, navigabilità, volumi di collisione, percorsi e raggi reali; le metriche e gli stati provengono dagli snapshot. L'esportazione JSON non contiene immagini o mappe dell'ambiente.
- La suite include XCTest del Core, verifiche Python di packaging e test UI facoltativi sul simulatore iOS. I test su LiDAR, occlusione, firma e prestazioni richiedono iPhone reale.

## Evoluzione prevista

- ARKit e RealityKit saranno confinati ai moduli che gestiscono sessione, ricostruzione e rendering. La matematica, il modello di occupazione, le collisioni e la navigazione risiederanno in moduli indipendenti.
- La navigazione ordinaria conserva le verifiche di movimento anche nello spazio sconosciuto. Le raccolte, la comparsa e i salti dei droni richiedono volume osservato libero. DroneEntry verifica la sagoma inquadrata e la profondità corrente. Il fuoco nemico richiede anche il passaggio libero verso la camera e dal lato opposto. Le celle occupate bloccano la linea di vista e i proiettili nemici.
- Occlusione, collisioni continue e verifica dei colpi saranno sistemi separati con test mirati.
- Il multiplayer è rinviato. Quando verrà richiesto, potrà riutilizzare i modelli e le configurazioni del Core; richiederà coordinate calibrate e host autorevole.

Il servizio Bonjour dichiarato segue [le indicazioni Apple sulla rete locale](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

## Stanza virtuale

La modalità di prova usa ARView in modalità nonAR, camera prospettica e geometrie originali con collisioni nel gruppo sceneUnderstanding. VirtualRoom fornisce posa e griglia sintetiche e riusa i test di collisione della scena tramite WorldQueries. L’accesso è esplicito da Personalizza partita. Il percorso AR continua a usare le sole osservazioni dei sensori. La CI conserva le schermate del simulatore per sette giorni.

## 0.12.3 · Grafica sul simulatore

Solo sul simulatore la stanza virtuale proietta con Core Graphics i volumi orientati delle parti animate della scena RealityKit. Verificare nelle immagini posizione, orientamento, HUD e munizioni. Su iPhone restano il rendering RealityKit completo e le prove di materiali, luci, traccianti e particelle.
