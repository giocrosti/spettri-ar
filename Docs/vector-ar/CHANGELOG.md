# Changelog

## 0.13.4 B · Build 24

- Percezione a turno, verifica alla partenza del proiettile, evitamento sfalsato e massimo due passi per fotogramma. Il movimento riusa solo tratti verificati sulla stessa revisione della geometria.
- Maschere parziali riutilizzabili, geometrie dei modelli precaricate e accorpate, HUD aggiornato per differenze e reticolo a 20 Hz o allo sparo. Misure iPhone ancora necessarie.

## 0.13.3 A · Build 23

- Celle obsolete liberate dopo conferme LiDAR distinte e verifica mesh. Comparse progressive fino a 1 m, recupero dei droni nascosti, orbite adattive e ritardo del primo attacco ravvicinato.
- Diagnostica degli ingressi, popolazione, limite termico e distribuzioni p50/p95 per fotogramma e sottosistema. Base del confronto con B.

## 0.13.2 · Build 22 per iPhone

- Il pulsante di fuoco delle semiautomatiche registra la pressione iniziale anche sotto carico.

- I droni compaiono tra 2 e 4 m nello spazio libero già osservato, con margine dai bordi dello schermo. Anche il salto del Phantom rispetta queste condizioni.
- Se manca un punto valido, il gioco attende e aumenta il dettaglio del campionamento centrale. Resta disponibile l’avvio senza scansione preventiva.
- Il fuoco nemico richiede una misura attuale di profondità oltre il bersaglio e la linea libera nei due sensi. La griglia intercetta ulteriori ostacoli sul percorso dei colpi.

## 0.13.1 · Build 21 per iPhone

- Il gioco combina la mesh con la profondità LiDAR corrente per nascondere i droni dietro i mobili, anche parzialmente. Modello e indicatori spariscono dietro una copertura completa.
- La perdita di vista interrompe la carica e le raffiche. Il drone prova un settore laterale con i controlli di movimento abituali.
- La parte allargata del bersaglio non consente di sparare attraverso la copertura. I proiettili nemici verificano anche le superfici rivolte verso il giocatore e la copertura prima di applicare il danno.

## 0.13.0 · Build 20 per iPhone

Revisione del combattimento single player, fasi 0–5. Supporto da iOS 18. Firma personale richiesta.

## Fase 5 · Bilanciamento

Scafo e scudo regolabili, boss ×1,5. Tabella calcolata per le 32 coppie arma e drone, test contro i danni di partita e misure dei tempi con quattro droni durante il fuoco automatico. La dispersione cresce anche alla cadenza effettiva.

## Fase 4 · Otto armi

Due pistole, quattro automatiche e due laser. Aggiunti doppio equipaggiamento, rinculo deterministico, ricarica tattica, audio stereo, aptica e modelli USDZ con ripiego procedurale. Migrazione dei salvataggi 0.12.3.

## Revisione del combattimento · fase 3 — Danni visibili

La vita visiva comprende scudo e scafo. Numeri e barre derivano dalle differenze effettive prima e dopo il tiro. Il contraccolpo passa dalla verifica geometrica e la caduta conserva il modello senza bersaglio attivo.

## Revisione del combattimento · fase 2 — Finestre di tiro

Volo e schivate configurabili per tipo, sosta durante attacco e dopo il tiro, ingresso preferenziale davanti al giocatore e salti Phantom entro il campo visivo. La difficoltà e il numero di ondata scalano la velocità una volta sola.

## Revisione del combattimento · fase 1 — Registrazione dei colpi

Risoluzione separata tra bersagli e superfici, raggio di tiro indipendente dal movimento, assistenza in mira e Phantom colpibile. Le tarature aggiuntive usano controlli con limiti e valori predefiniti per i profili precedenti.

## Diagnostica dei colpi · fase 0

Cinque esiti per sparo, distanza tra superficie e bersaglio nei blocchi, overlay e JSON. Aggiunta una prova UI con dieci tocchi su bersaglio statico a 3 m. Recupero dei trigger mancanti sulla sfera originale davanti alla prima superficie, condiviso col mirino. Nessuna modifica al bilanciamento.

## 0.12.3 · Grafica sul simulatore

Solo sul simulatore la stanza virtuale proietta con Core Graphics i volumi orientati delle parti animate della scena RealityKit. Verificare nelle immagini posizione, orientamento, HUD e munizioni. Su iPhone restano il rendering RealityKit completo e le prove di materiali, luci, traccianti e particelle.

## 0.12.2

Test UI con controllo dei droni attivi e cattura dello schermo in orizzontale.

## Revisione gameplay · fase 7 — Stanza virtuale 0.12.1

Partita senza sensori AR, mira touch e giroscopio, movimento a due dita e schermate automatiche nei test UI. Sincronizzato l’avvio delle tracce musicali.

## Revisione gameplay · fase 6 — HUD, audio e ondate 0.12

Indicatori dei droni, audio posizionale, aptica per arma, pausa di 4,5 secondi, boss e raccolte in aree osservate.

## Revisione gameplay · fase 5 — Grafica 0.11

Modelli procedurali PBR, luci emissive, ombre, riflessi e particelle. La fase 4 ha superato 95 test Core e 7 Python.

## Revisione gameplay · fase 4 — Fuoco nemico

Direttore degli attacchi, preavviso sonoro, mira predittiva, capsula del giocatore e danni direzionali.

## Revisione gameplay · fase 3 — Volo e manovre

Sterzata continua, ingresso con portale, slot tattici e manovre distinte. Fase 2 verificata con 82 test Core e 7 Python.

## Revisione gameplay · fase 2 — Armi e mira

Mira assistita regolabile, traccianti dalla bocca dell’arma, arma 3D e danni multipli per Arc e Nova. Fase 1 verificata con 77 test Core e 7 Python.

## Revisione gameplay · fase 1 — Simulazione e collisioni

Simulazione a 60 Hz, collisioni sincrone su mesh e pausa senza rimozione dei droni. Fase 0 verificata con 74 test Core e 7 Python.

## Revisione gameplay · fase 0 — Taratura e diagnostica

Parametri persistenti, scambio JSON, contatori per causa e tempi p50/p95.

## 0.9.0 — partita immediata

- Gioca apre Sopravvivenza. Le altre modalità hanno un avvio rapido e una preparazione facoltativa.
- Rilevamento LiDAR continuo con convalida locale di spawn, percorsi e colpi. Pianificazione anticipata delle virate e variazioni di quota.
- Mira a pressione con zoom centrato, arma in prospettiva, vita e colpi laterali, avviso di attacco e feedback aptico distinto al danno.

## 0.8.0 — feedback gameplay su iPhone

- Scansione e partita in orizzontale, comandi grandi e specchiabili, munizioni, animazioni di sparo e ricarica.
- Movimento continuo dei droni lungo segmenti certificati e attacchi anticipati da un segnale visivo.
- Proiettili nemici in volo, schivabili e bloccati dalle superfici, laser del giocatore più luminosi.
- Arena ampliabile fino a 20 × 20 m con conservazione della scansione esistente.

## 0.7.0 — Milestone 7 single player

- Profili prestazionali adattivi, riduzione acquisizione in condizioni termiche o energetiche limitanti, aggiornamenti geometrici incrementali e recupero tracking.
- Pool di entità ed effetti, dettaglio adattivo, diagnostica visuale selettiva e JSON di scansione e partita.
- 7 nuovi XCTest Core e 3 test UI su iPhone 16 Pro simulato. Tutti i 68 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.
- Milestone 6 multiplayer rinviata. La versione richiede verifica fisica e firma personale su iPhone.

## 0.6.0 — Milestone 5

- Menu e HUD finalizzati per il single player, anteprima 3D, quattro modelli con propulsori animati e scudo Titan.
- Effetti di tiro verificati, impatti, distruzione, audio originale spaziale, feedback aptico, impostazioni mancini e riduzione degli effetti.
- 3 nuovi XCTest. Tutti i 58 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.

## 0.5.0 — Milestone 4

- Modalità Allenamento, Sopravvivenza con ondate/boss e Time Attack, difficoltà, equipaggiamento e statistiche offline.
- Quattro droni con profili e modelli distinti, più droni nell'arena con separazione, blaster Pulse, Flux, Nova e Arc, cinque bonus.
- 13 nuovi XCTest. Tutti i 55 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.

## 0.4.0 — Milestone 3

- Navigazione 3D A*, macchina a stati, linea di vista, ricerca di copertura, ricarica e attacchi del drone.
- Accelerazione e orientamento interpolato, separazione tra droni nella logica matematica, nuova ricerca dei percorsi su scansione modificata.
- 11 nuovi XCTest. Tutti i 42 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.

## 0.3.0 — Milestone 2

- Primo drone Scout procedurale e prova di tiro con HUD, mirino e statistiche.
- Motore continuo di collisione sfera-triangolo, controllo di spazio osservato, verifica dei colpi e barriere virtuali. Pausa per tracking o confini non sicuri.
- 14 nuovi XCTest. Tutti i 31 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.

## 0.2.0 — Milestone 1

- Scansione LiDAR nativa con ricostruzione e wireframe della scena, tracking, indicazioni di scansione e copertura a voxel.
- Controlli dell'arena e barriere virtuali, mappa locale salvabile e ripristinabile, diagnostica JSON senza immagini.
- Otto nuovi XCTest della griglia di occupazione. Tutti i 17 test automatici superati, build iOS 18 arm64 e IPA unsigned verificati.

## 0.1.0 — Milestone 0

- Creato il prototipo SwiftUI e il package Swift indipendente.
- Configurati progetto XcodeGen, scheme condiviso, permessi, icona e impostazioni iOS 18.
- Aggiunti test iniziali, workflow manuale macOS, script di build e packaging unsigned e documentazione in italiano.
- Completata la prima build iOS arm64 con nove test automatici superati e IPA verificato.
- Definiti i profili multi-agente Codex e le regole di delega per le sessioni successive.
