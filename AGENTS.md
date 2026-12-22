# Istruzioni permanenti VECTOR AR

## Metodo di lavoro

- Lavora su una milestone alla volta e leggi solo i file pertinenti.
- Riutilizza il codice esistente, evita riscritture superflue e suddividi gli interventi in passi verificabili.
- Esegui i test pertinenti dopo ogni modifica. Evita compilazioni complete ripetute se bastano test mirati.
- Dopo due tentativi falliti sullo stesso problema, documenta il risultato e rivaluta l'approccio.
- Mantieni `PROJECT_STATUS.md` conciso e aggiornato. Registra qui le decisioni architetturali e aggiorna la documentazione pertinente.
- Registra commit descrittivi quando autorizzato. Chiedi autorizzazione prima di nuove pubblicazioni o servizi a pagamento.
- Distingui sempre test eseguiti, test falliti, test mancanti e prove che richiedono iPhone.

## Coordinamento multi-agente e consumo del plafond

Il coordinatore principale usa GPT-6.2 Sol a impegno medio. Quando conviene delegare un intervento circoscritto, seleziona il modello meno costoso adeguato alla sua complessità, secondo i ruoli di `.codex/agents/`.

| Ruolo | Modello | Impegno | Attività |
| --- | --- | --- | --- |
| `documentazione` | GPT-6 Luna | Basso | Documentazione e modifiche semplici |
| `interfaccia` | GPT-6.1 Terra | Medio | Interfaccia grafica e modifiche ordinarie circoscritte |
| `sviluppo` | GPT-6.2 Sol | Medio | Sviluppo generale e integrazione |
| `architettura` | GPT-6.2 Sol | Alto | Architettura e algoritmi complessi |
| `motore_ar` | GPT-6.3 Astra | Alto | Collisioni, LiDAR, occlusioni, colpi e bug persistenti |

- Delega automaticamente secondo questa tabella quando il lavoro indipendente trae vantaggio dal cambio di modello. Il coordinatore gestisce direttamente i passi brevi o strettamente dipendenti, per evitare duplicazioni del contesto.
- Usa normalmente un solo sottoagente. Il limite configurato è due sottoagenti simultanei, oltre al coordinatore. Evita deleghe ricorsive e modifiche concorrenti agli stessi file.
- Assegna obiettivo, file pertinenti, vincoli e verifiche attese. Richiedi al sottoagente soltanto risultati, test e blocchi. Il coordinatore verifica l'integrazione.
- Aumenta modello o impegno quando la complessità lo richiede o dopo due tentativi mirati falliti, documentando il problema e rivalutando l'approccio.
- Usa il plafond Codex dell'account e i sottoagenti integrati. Non usare chiavi o API OpenAI a pagamento, servizi esterni a consumo o un livello di servizio più caro senza autorizzazione.
- Se il client non applica i ruoli personalizzati, specifica direttamente modello e impegno quando avvii un sottoagente. Se anche questa scelta è indisponibile, indica all'utente il modello e l'impegno da selezionare manualmente prima di iniziare l'attività.
- Le impostazioni di `.codex/config.toml` valgono per il progetto attendibile. Controlla il modello selezionato per una nuova conversazione. La scelta del ruolo è guidata da queste istruzioni, secondo la [configurazione ufficiale Codex](https://learn.chatgpt.com/docs/agent-configuration/subagents).

## Decisioni architetturali

- La diagnostica conta una volta ogni sparo accettato. Priorità a danno allo scafo, assorbimento totale, bersaglio invisibile, superficie e mancato. La stima geometrica usa solo la posa del modello per misurare il distacco, senza decidere i danni. Il JSON conserva le ultime 1024 osservazioni di blocco senza coordinate.
- Se il raycast di RealityKit omette il trigger, mirino e colpo verificano la stessa sfera alla posa renderizzata. La tolleranza della fase 1 riguarda esclusivamente il tiro del giocatore. Le collisioni di movimento restano invariate.
- In CI eseguire i test senza pubblicare artefatti. Abilitare publish_artifacts solo su autorizzazione esplicita.

- App iOS nativa SwiftUI, deployment target iOS 18, Swift 6, iPhone come famiglia prioritaria.
- XcodeGen con `project.yml` come fonte del progetto e dello scheme condiviso. Il progetto generato è ignorato da Git.
- `Core` è un package Swift locale senza dipendenze esterne o API ARKit e RealityKit. La logica di gioco futura deve essere testabile isolatamente con `swift test --package-path Core`.
- `App` contiene composizione SwiftUI e metadati. I moduli AR, ricostruzione, fisica, navigazione, AI, modalità, rendering, audio, haptics, rete, persistenza e diagnostica sono da introdurre progressivamente.
- Il servizio Bonjour previsto è `vector-ar`, da mantenere coerente con `ProjectIdentity` e `Info.plist`. Il bundle identifier provvisorio è `it.vectorar.game`.
- Compilazione manuale su GitHub Actions con macOS 15 e Xcode 16.4. Build Release per iphoneos arm64, firma disabilitata, artefatti temporanei. Nessun segreto Apple, profilo o entitlement a pagamento nel codice.
- Lo spazio sconosciuto resta attraversabile durante la navigazione ordinaria con controlli di collisione. Per la comparsa di un drone, i salti Phantom e i punti di raccolta occorre un volume osservato libero. Le celle occupate possono interrompere anche la linea di vista e i proiettili nemici.
- La griglia `ScanOccupancyGrid` registra solo voxel attraversati da raggi di profondità validi e superfici osservate. Le evidenze occupate prevalgono e impediscono di inferire spazio libero dietro di esse. Le coordinate sono espresse in metri nel sistema globale AR. La copertura è il rapporto tra voxel osservati e voxel del volume d'arena; il volume libero è la misura dei voxel liberi osservati.
- `ArenaCollision` è il motore matematico indipendente. Ogni mesh AR aggiorna il proprio collider triangolare in coordinate globali. Il movimento richiede l'intero volume della sfera e del margine libero da mesh, con collisione continua contro facce e spigoli. Per i colpi il raggio è verificato fino alla prima superficie del bersaglio con tolleranza conservativa. Le barriere virtuali sono collider solidi.
- L’avvio rapido richiede tracking normale. La simulazione si congela durante una perdita breve e passa in pausa oltre due secondi o oltre mezzo metro fuori arena. Le entità restano presenti.
- `ArenaNavigation` trova percorsi A* in 3D con un limite di ricerca e levigatura verificata con collisione continua. La ricerca usa uno snapshot immutabile su una coda separata da ARKit. Ogni passo viene ricontrollato sui dati geometrici più recenti prima dell'applicazione.
- `DroneBehavior` e `DroneMotion` sono indipendenti da ARKit; la macchina a stati, la cadenza del fuoco, l'accelerazione e la separazione tra droni appartengono al Core.
- `MatchConfiguration` e `MatchRules` contengono i parametri e lo stato autorevole della partita singola. Le regole non dipendono da RealityKit. Il controller crea rappresentazioni `ActiveDrone` solo dopo uno spawn verificato, associa ogni entità a un ID delle regole e ordina i bersagli per la prima intersezione del raggio. Un ostacolo impone una manovra visibile.
- La partita mantiene al massimo quattro droni attivi nella sopravvivenza. Prima di ogni spostamento verifica spazio, collisioni reali e separazione dagli altri droni. Le statistiche sono salvate in locale con `MatchHistory`.
- `SoundDesign` genera forme d'onda mono deterministiche originali; `GameAudio` le riproduce con AVAudioEnvironmentNode e sorgenti 3D, con volumi indipendenti. `GameHaptics` usa Core Haptics e gestisce l'indisponibilità. `GameEffects` crea effetti visivi temporanei in coordinate AR, con il raggio visivo limitato da mesh e spazio osservato. Preferenze e profili grafici risiedono in `GamePreferences`.
- `PerformanceTuning` modifica solo budget di calcolo e rappresentazione in base a profilo, temperatura e risparmio energetico. Le verifiche di collisione e sicurezza sono sempre attive. Il formato camera usa le opzioni effettivamente supportate, riduce gli FPS quando necessario e richiede recupero del tracking prima di riprendere. Gli effetti e gli overlay diagnostici riutilizzano entità e mesh in pool limitati.
- I modelli procedurali PBR e le particelle native preservano la compatibilità iOS 18. Il glow locale limita il costo per pixel rispetto a un passaggio bloom sull’intero schermo.
- La diagnostica avanzata è disattivata per impostazione iniziale. I campioni voxel, normali, spazio navigabile, collider, percorsi e colpi derivano dalla geometria e dallo stato verificati. Il JSON comprende statistiche e dati diagnostici sintetici, senza immagini, posizione precisa o mappa AR privata.
- Interfaccia in italiano, modalità single player offline, multiplayer locale con host autorevole e coordinate AR condivise. Nessuna identificazione biometrica o trasmissione di immagini della fotocamera.
- Ambito aggiornato dall'utente: completare le milestone single player, 5 e 7 incluse, e rinviare la Milestone 6 multiplayer fino a una richiesta esplicita successiva.

- Il gameplay in orizzontale usa SceneEvents.Update con accumulatore a 60 Hz. WorldQueries esegue raycast e convex cast sincroni in RealityKit.
- Il direttore coordina la carica e le raffiche per tipo. Una capsula mobile rappresenta il giocatore, centrata 10 cm dietro la camera.
- I proiettili avanzano a passo fisso fino al primo impatto sul giocatore o su una superficie reale.
- L'arena può misurare fino a 20 × 20 m in orizzontale. L'ampliamento conserva la griglia rilevata e lascia sconosciuti i voxel nuovi; gli spazi collegati devono essere scansionati.

- L’avvio rapido usa tracking ARKit locale e LiDAR continuo. La preparazione manuale mantiene i criteri di copertura completi.
- La navigazione può estendere la rotta a partire dall'ultimo waypoint ancora valido. La velocità di uscita dipende dall'angolo di virata. La mira centra l’arma 3D e riduce la dispersione e aumenta l’assistenza mantenendo la risoluzione della camera. Il lancio nemico produce audio e il danno confermato produce il doppio impulso aptico.

## Stanza virtuale

La modalità di prova usa ARView in modalità nonAR, camera prospettica e geometrie originali con collisioni nel gruppo sceneUnderstanding. VirtualRoom fornisce posa e griglia sintetiche e riusa i test di collisione della scena tramite WorldQueries. L’accesso è esplicito da Personalizza partita. Il percorso AR continua a usare le sole osservazioni dei sensori. Solo su autorizzazione la CI conserva le schermate del simulatore per sette giorni.

## 0.12.3 · Grafica sul simulatore

Solo sul simulatore la stanza virtuale proietta con Core Graphics i volumi orientati delle parti animate della scena RealityKit. Verificare nelle immagini posizione, orientamento, HUD e munizioni. Su iPhone restano il rendering RealityKit completo e le prove di materiali, luci, traccianti e particelle.

- Fase 1. Risoluzione separata tra bersagli e superfici, raggio di tiro indipendente dal movimento, assistenza in mira e Phantom colpibile. Le tarature aggiuntive usano controlli con limiti e valori predefiniti per i profili precedenti.

- Fase 2. Volo e schivate configurabili per tipo, sosta durante attacco e dopo il tiro, ingresso e salti Phantom vincolati al campo visivo dalla 0.13.2. La difficoltà e il numero di ondata scalano la velocità una volta sola.

- Fase 3. La vita visiva comprende scudo e scafo. Numeri e barre derivano dalle differenze effettive prima e dopo il tiro. Il contraccolpo passa dalla verifica geometrica e la caduta conserva il modello senza bersaglio attivo.

- Fase 4. WeaponSpec definisce le otto armi. MatchRules conserva caricatori e calore al cambio. Il rinculo modifica reticolo e tiro, senza ruotare la camera. Preferenze, storico e tarature migrano pulse → lx1, nova → lxc, flux → smg9 e arc → ak762.

- Fase 5. Tabella e partita condividono scafo e scudo tramite GameplayTuning. La tabella assume danno pieno in Normale alla prima ondata. Il confronto delle prestazioni usa solo frame con quattro droni e fuoco automatico.

## Copertura LiDAR · 0.13.1

La mesh RealityKit resta attiva. In AR, DepthCoverFrame legge una sola volta per timestamp profondità e confidenza nel riferimento nativo della camera. CoverDepth usa una mediana locale e converte la profondità assiale in distanza lungo il raggio. Per la vista e i colpi del giocatore prevale la superficie più vicina. La hitbox ingrandita e la tolleranza non superano una copertura davanti al volume visivo. La perdita di vista del centro interrompe la carica o la raffica anche quando resta visibile un bordo. DroneCoverMask integra la mesh con geometria locale di sola occlusione, senza collider. La profondità non modifica griglia, sicurezza o collisioni di movimento. La stanza virtuale continua a usare le query della scena senza dati AR.

## Comparsa e fuoco · 0.13.2

In AR la griglia deve certificare la sfera del drone. Il centro e gli otto punti della sagoma devono essere inquadrati con margine, con profondità affidabile oltre il drone e raggi liberi in entrambe le direzioni. Distanza iniziale e di salto tra 2 e 4 m. In caso di attesa, il worker campiona più fittamente la zona centrale al prossimo aggiornamento. Il controllo precede MatchRules.spawnDrone per evitare di consumare la quota di ondata. Il fuoco richiede conferma attuale della profondità verso il centro oltre ai controlli su mesh e griglia. La stanza virtuale usa proiezione e griglia sintetiche.

## 0.13.3–4 · Comparsa e prestazioni

- La griglia libera un ostacolo con tre acquisizioni distinte, almeno 0,5 s e 20 cm oltre la cella, se la mesh non la protegge. La fase live usa profondità e mesh attuali. Restano attive le verifiche di volume, confine, pavimento e separazione.
- EntrySearch gestisce stadi e cursore, MatchRules conserva identità e risorse al rientro. FrameProfile associa l’intervallo al frame precedente e separa ondata, popolazione, temperatura e fps obiettivo.
- Percezione e maschera hanno ciascuna un solo aggiornamento per frame. Il tiro nemico richiede conferma immediata. MotionCorridor riusa un volume libero per sei passi al massimo, invalidato da deviazioni o revisione mesh. Mantenere i test dei proiettili precisi.
- La 0.13.3 è il riferimento strumentato per la 0.13.4. Confrontare i JSON iPhone con Scripts/compare_frames.py prima di dichiarare raggiunti gli obiettivi.
