# Problemi noti e verifiche aperte

## 0.13.3 e 0.13.4 · Da verificare su iPhone

- Gli scatti con 3–4 droni e i ritardi nelle stanze piccole sono segnalazioni della 0.13.2. Restano aperti fino alle [misure A/B](GUIDA_TEST.md). La stanza virtuale non misura LiDAR, riscaldamento o resa delle mesh accorpate su dispositivo.
- Un metro è il limite del centro. Profondità assente, mesh, pavimento, confini e altri droni possono impedire un ingresso anche con spazio apparentemente libero. Una mesh reale persistente impedisce di liberare la cella.
- A 30 fps il budget di una visuale per fotogramma con quattro droni consente al massimo 7,5 Hz per drone. I limiti termici possono ridurre il numero di droni e il frame rate. Il fallback dei modelli conserva i pezzi originali se RealityKit non consente l’accorpamento.

Le prime due CI A e B non hanno trovato il bersaglio statico esattamente a 3 m. Il simulatore ora vincola la distanza della prova come per il bersaglio mobile. B ha anche registrato un’uscita inattesa all’avvio della prova di configurazione. La suite completa della 0.13.4 è poi passata con 7 test UI su 7.

## 0.13.2 · Attesa di spazio libero

Nella [prima prova completa](https://github.com/giocrosti/-Vector-ar/actions/runs/51042523187) il tredicesimo tocco sul bersaglio mobile non ha prodotto uno sparo dopo 12/12 centri, con bersaglio pronto. Prolungare la pressione nella versione precedente non ha eliminato il problema. Il tasto delle semiautomatiche usa ora direttamente touchDown, indipendente dal rilascio del gesto precedente. La verifica successiva ha registrato 20/20 centri in movimento e 10/10 da fermo. Verificare anche sul telefono.

Nella 0.13.1 il posizionamento poteva usare settori posteriori e celle sconosciute. La 0.13.2 rinvia la comparsa in mancanza di evidenza. Un ambiente molto stretto o una parete oltre la portata di profondità adottata possono prolungare l’attesa. Inquadrare una zona libera con una superficie di fondo rilevabile. Verificare su iPhone soprattutto bordi dei mobili, aperture e passaggio tra stanze. Il contatore `spawn.waitingForVisibleSpace` registra i tentativi senza posizione valida con griglia disponibile.

## 0.13.1 · Copertura reale da verificare

Il primo [test UI](https://github.com/giocrosti/-Vector-ar/actions/runs/51009546427) si è fermato a 3/3 dopo il quarto tocco sintetico. Lo stato era pronto e il contatore era rimasto a tre spari. Il test ora usa una pressione di 0,18 s per attraversare più frame del gesto di tiro, senza ripetere gli input o cambiare le soglie. Dopo un annullamento per indisponibilità del runner macOS, la [verifica completa](https://github.com/giocrosti/-Vector-ar/actions/runs/51015587971) ha superato tutti i test. Verificare anche i tocchi rapidi su iPhone.

Nella 0.13.0 un mobile poteva lasciare visibile il drone e consentire la prosecuzione di una raffica. L’occlusione di RealityKit era già abilitata. Il direttore controllava la linea di vista soltanto prima della carica. Mancava una verifica diretta della profondità in attesa della mesh. La causa esatta della mancata occlusione sul dispositivo richiede una prova reale.

Controllare soprattutto schienali bassi e bordi sottili. Se né la mesh né la profondità affidabile rilevano una superficie, il gioco non può dedurre che ci sia una copertura. Verificare anche la fluidità con quattro droni e il recupero del tracking.

## Verifica della fase 2

Il processo 50888377417 è stato annullato al limite di 30 minuti. Limite portato a 50 minuti. Verifiche cumulative 50998169638, 50998840939 e 51000042367 superate. Il simulatore continua a registrare i colpi tramite sfera di riserva. Verificare su iPhone la ripartizione tra trigger e sfera.

- [Prima misura statica](https://github.com/giocrosti/-Vector-ar/actions/runs/50877618844) con Pulse a 3 m sul simulatore, 0/10 e scafo al 100%. Fallita anche la chiusura dell’app prima di testSetupAndScanner. La verifica successiva distingue i contatti trigger dalle intersezioni geometriche di recupero.

- [Seconda misura statica](https://github.com/giocrosti/-Vector-ar/actions/runs/50880042522) interrotta al cambio di bersaglio con 8/8, zero contatti trigger e otto recuperi. XCTest ha superato i 15 s leggendo più volte la gerarchia anche se lo stato successivo era pronto. Il test campiona una sola lettura per tentativo e omette solo il disegno software di supporto. La scena RealityKit e la prova separata delle schermate restano attive.
- [Verifica finale fase 0](https://github.com/giocrosti/-Vector-ar/actions/runs/50882219807) superata con 10/10 a 3 m, zero contatti diretti e dieci recuperi sulla sfera. Sul dispositivo occorre ancora distinguere omissioni di RealityKit, geometria LiDAR e movimento.
- Su simulatore GitHub la cattura della 0.12.1 tagliava il campo. La 0.12.2 cattura tutto lo schermo ma mostra il solo colore di sfondo di RealityKit dietro l’HUD anche a drone attivo. Per rendere verificabile la partita uso una proiezione software semplificata dei volumi dei modelli nel solo simulatore. Luci, materiali ed effetti GPU vanno verificati su iPhone.

- La stanza virtuale verifica il ciclo di gioco senza LiDAR. Sul telefono vanno ancora verificati avvio, traiettorie dei droni, leggibilità dei colpi e comodità dei comandi in orizzontale.
- Restano da misurare su iPhone 15 Pro la stabilità del tracking tra stanze, la precisione delle occlusioni, la fluidità e la temperatura. Lo spazio sconosciuto è percorribile dai droni. I premi richiedono spazio libero osservato.
- La resa di audio spaziale, aptica, modelli ed effetti e l'ergonomia dell'HUD richiedono le prove in `GUIDA_TEST.md`. Le metriche diagnostiche FPS misurano il flusso AR e non costituiscono un benchmark hardware del rendering.
- La diagnostica grafica campiona localmente la griglia e la geometria per limitare il carico. Il JSON non include mappe o immagini dell'ambiente.
- Il multiplayer è rinviato per decisione dell'utente.
