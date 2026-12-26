# SPETTRI AR 0.12.2

Copia separata di VECTOR AR (da `f7de77c`), repository `giocrosti/spettri-ar`. Bundle `it.spettriar.game`: si installa accanto all'originale. Target e scheme si chiamano ancora `VectorAR`.

## Cosa contiene

Scansione di una stanza o della casa intera, piu' mappe salvate con nome, pianta e ingressi modificabili (altezza, quota, tipo, eliminazione), riconosciute la volta dopo, fino a 8 ingressi (porte e finestre) e 5 casse, ondate crescenti a tre livelli, urlatori che colpiscono da lontano, fantasma rosso che lancia fantasmini, mappina, soldi, 13 armi da comprare oltre alla P9, fino a 5 miglioramenti per arma, zaino con due armi comprate (alla terza si sceglie quale lasciare, rimborso 30%), conferma degli acquisti, pausa, mani sull'arma con ricarica animata, stanza virtuale per provare senza LiDAR.

- `Core/.../GhostMatch.swift`: partita, soldi, vita, urli. `GhostHorde.swift`: livelli, ondate, posti, turni. `Ghost.swift`: varco, comportamento, percorso. `ScreamWave.swift`: onda sonora. `Arsenal.swift`: armi, scorte, listino. `GhostCloth.swift`: stoffa, stretta del 20% (`slimness`).
- Fantasma rosso (`GhostKind.crimson`): da ondata 8, 6, 4 secondo il livello, vita tripla, un lancio di 2 fantasmini ogni 8 s a circa 1 m dal giocatore, massimo 4 vivi. `Grenade.swift`, `GhostMatch.volley/arc/launch`: pallini, scarica a catena, granate. `MapSketch.swift` e `MiniMap.swift`: mappina.
- `Core/.../WeaponUpgrade.swift`: miglioramenti e scheda dell'arma. `ReloadMotion.swift`: tempi della ricarica.
- `App/Rendering/HandModel.swift`, `WeaponRig.swift`: mani e arma in prima persona. `App/Ghost/ArmoryView.swift`: zaino e cassa.
- `Core/.../HouseMesh.swift`, `FloorPlan.swift`, `HouseRoutes.swift`: mesh della casa a tessere, pianta, strade verso il giocatore; `HouseLinks.swift`: varchi dove la mappa e' spezzata; `HouseCover.swift`: che cosa nasconde i fantasmi e ferma i colpi. `App/House`: elenco delle mappe (`Mappe/<id>`, la casa della 0.9.0 si sposta da sola), editor di ingressi e casse, occlusione. I fantasmi lontani e non visti seguono la strada piu' breve; in vista valgono le regole complete.
- Armi: modelli CC BY 4.0 (`Resources/LICENZE.md`, crediti in Impostazioni). `Scripts/build_weapons.py` (dentro Blender) li gira, li divide e aggiunge i pezzi; `pack_weapons.py` toglie i marchi e scrive gli USDZ; `draw_weapons.py` (Blender) disegna il negozio. Gli originali stanno in `Build/armi`, fuori da git. `generate_hands.py`: mani e loro posto sulle armi.
- `App/Ghost`: resa, ingressi, casse, onde, partita, schermate, misure di fluidita'.

## Negozio e menu

- `Core/.../PlayerProfile.swift`: anime, sblocchi, record, obiettivi del giorno, ricevute gia' accreditate. `Catalog.swift`: prezzi, vernici, guanti, colori delle porte, pacchetti. Le anime si versano a ogni ondata, alla fine e uscendo. Il profilo sta in `Application Support/profilo.json`.
- Prezzi in anime (56 fantasmi e ondata 6 a Difficile ne danno circa 100): SMG-9 500, SG-12 900, AK-762 1.500, MG-5 2.500, SR-8 3.500, LX-1 5.000, GL-40 7.000, LX-C 10.000, TZ-9 15.000, VX-6 25.000. Gratis P9, M45, PDW-57, AR-556. Una partita resta in euro.
- `App/Home`, `App/Store`: menu, scelta partita, armeria, stile, anime, obiettivi. Le immagini del negozio (`Resources/StoreArt`) escono da `Scripts/draw_store.py` e dai file Blender in `Art/negozio`.
- Vernici (0.12.0): solo su alcuni pezzi per arma (`PARTS` in `Scripts/paint_maps.py`), mai su canna, slitte e meccanica; sugli spigoli sono scheggiate. `paint_patterns.py` disegna gli otto motivi, `paint_maps.py` dice dove vanno, `PaintShop.swift` compone la texture sul telefono e `WeaponSkin.swift` la mette sul modello. Le immagini del negozio usano le stesse texture: `paint_maps.py --prova`, `draw_weapons.py ... vernici`, `draw_store.py armi`; `PaintShopTests` controlla che telefono e negozio dicano la stessa cosa.
- Lingue: `tr("italiano", "inglese")` accanto nel codice, scelta da iOS; inglese per chi non ha ne' l'uno ne' l'altro.
- `SVILUPPO` in `project.yml`: acquisti finti, sezione Sviluppo, misure a fine partita. Senza, `SoulStore` usa StoreKit 2: mai provato, servono account Apple e prodotti `it.spettriar.game.anime500/1800/4000/10000`.

## Prima dell'App Store

Account sviluppatore, nome definitivo, prodotti in App Store Connect e prova in sandbox, `SVILUPPO` tolto da Release, informativa sulla privacy, schermate per la scheda, icona definitiva.

## Verifiche

- Superate in CI sul commit `61a5a61`, lo stesso dell'IPA 0.5.0: compilazione iPhone, 178 test Core (uno saltato: misura solo con ottimizzazioni), 4 test UI sul simulatore (run 51280988979 e 51280993988).
- Difficolta' calibrata con partite simulate, non con giocatori veri: un giocatore forte arriva circa all'ondata 9 a Normale, 6 a Difficile, 3 a Incubo.
- 0.3.0 provata dall'utente su iPhone: nessun fantasma visibile prima della porta; 47-59 fps, scatti 1-21%, nostro calcolo 2-4 ms. Con 5 fantasmi vicini 59 fps: il sospetto e' lo sparo, non i fantasmi.
- 0.4.0 provata dall'utente: perde all'ondata 7 a Normale e 6 a Difficile, prezzi giusti, onda troppo larga, fantasmi fermi dietro un muro. 42 fps, scatti 35%, solo il 28% di questi dopo uno sparo, calcolo 3 ms: il limite principale non e' lo sparo.
- 0.5.0 provata dall'utente: 45 fps, scatti 23%, calcolo 3,8 ms, nitidezza scesa al 58% senza guadagno (il limite non sono i pixel), un fantasma attraverso un muro perimetrale.
- 0.6.0, commit `7adecb0`, lo stesso dell'IPA: superati in CI compilazione iPhone, 183 test Core (uno saltato) e 4 test UI (run 51286571059). `FloorKind` distingue mobili (attraversabili) da muri e zone senza pavimento (mai).
- 0.6.0 provata dall'utente: "funziona bene"; 51 fps, scatti 13% (54% dopo uno sparo), calcolo 2,6 ms, nitidezza 80%; perde all'ondata 6 a Difficile.
- 0.7.0: superati in CI compilazione iPhone, test Core e 4 test UI (run 51316239152); schermate di cassa, zaino, pausa e ricarica guardate. Dopo quella run sono cambiati solo testi dei miglioramenti: l'esito della build finale e' nella pagina Actions.
- 0.7.0 provata dall'utente: arma e mani vanno bene; 29 fps, scatti 99%, calcolo 3,8 ms, calore 2/3. Causa: a telefono caldo sceglievamo noi la camera a 30 fps. Perde all'ondata 8 a Difficile.
- 0.8.0, commit `0774ff5`, lo stesso dell'IPA: superati in CI compilazione iPhone, 200 test Core (uno saltato) e test UI (run 51383059155 e 51383081718); schermate di cassa, zaino, ricarica e cambio arma guardate.
- 0.8.0 provata dall'utente: casa riconosciuta, armi bene; 34 fps, scatti 73% (31% dopo uno sparo), calcolo 1,8 ms, nitidezza 80%, calore 2/3; perde all'ondata 13 a Difficile con 21.000 euro non spesi (prezzi rialzati nella 0.9.0).
- 0.9.0, obiettivo 40 fps stabili: tolti granulosita', HDR, ombre di contatto e occlusione delle persone; meno aggiornamenti delle maglie e dell'interfaccia. Il riepilogo di fine partita misura anche il filo principale ("principale"): dice se il limite e' il processore o la scheda grafica. L'effetto si misura solo su iPhone.
- 0.9.0, commit `66b3b03`, lo stesso dell'IPA: superati in CI compilazione iPhone, 210 test Core (uno saltato) e 6 test UI (run 51442704204). Guardate nel simulatore: cassa, scelta dell'arma da lasciare, mappina, rosso coi fantasmini, le sei armi nuove in mano, ottica. La raffica della minigun e' coperta solo dai test Core (la prova UI tocca il grilletto meno degli 0,7 s di avvio delle canne). Una run precedente (51410487825) ha perso l'app prima della partita, senza rapporto di errore e senza ripetersi: causa non accertata.
- 0.9.0 provata dall'utente: 59 fps, scatti 1% (73% di questi dopo uno sparo, sparo max 19 ms), nitidezza 100%, calore 1/3; perde all'ondata 6 a Difficile con 6.000 euro. Fantasmi da un solo ingresso su tre: a stanza piena ogni posto libero toccava sempre al primo della lista (corretto, `GhostHorde.admit`).
- 0.10.0, commit `9805a21`, lo stesso dell'IPA: superati in CI compilazione iPhone, 215 test Core (uno saltato) e 8 test UI (run 51616291499). Guardate nel simulatore: contorno rosso, modifica degli ingressi sul posto e dal menu, elenco delle mappe, rosso che lancia da vicino (prima, sotto 1,1 m, smetteva). Mai provati, perche' servono LiDAR e telefono: salvataggio di piu' mappe vere, passaggio della casa della 0.9.0 nel nuovo elenco, ingressi grigi.
- Da provare la 0.10.0 su iPhone: la casa gia' salvata compare in Le mie mappe, salvataggio di una seconda mappa, altezza dal mirino su una porta vera, alone rosso, ingressi grigi quando la mappa non li collega, scatto al primo colpo (ora anche le voci degli effetti partono in anticipo; il riepilogo dice l'arma del colpo piu' lento).
- 0.11.0, commit `573857b`, lo stesso dell'IPA: superati in CI compilazione iPhone, 224 test Core (uno saltato) e 10 test UI (run 51654595882). Guardate nel simulatore: menu, armeria, anime, stile, obiettivi, impostazioni, inglese, armi verniciate e guanti in mano, armi bloccate nella cassa. Mai provati: vernici, guanti e colore delle porte con RealityKit (il simulatore disegna forme semplificate), fluidita' con le vernici, StoreKit.
- 0.11.0 provata dall'utente: "i colori delle armi sono troppo finti", tinta su tutta l'arma (rifatti nella 0.12.0).
- 0.12.0, commit `4086653`, lo stesso dell'IPA: superati in CI compilazione iPhone, 229 test Core (due saltati: valgono solo in release) e 10 test UI (run 51696224504). Una vernice a 2048 punti richiede 0,2-0,35 s sul Mac di GitHub; intanto l'arma si vede coi colori originali. Guardate le 112 immagini del negozio, l'AR-556 in prima persona in Blender e le armi in mano nel simulatore. Mai visto: il risultato con RealityKit su iPhone (luce vera, metallo dell'oro, linee accese del fosforescente), memoria e fluidita' con piu' armi verniciate.
- 0.12.0 provata dall'utente: i colori vanno bene; due ingressi su tre spenti ("da li' non si arriva a te") benche' raggiungibili. La finestra della cucina ha i pensili accanto, ad altezza della testa, e la pianta li prende per un muro.
- 0.12.1: nessun ingresso si spegne piu'. `HouseLinks.swift` apre nella pianta i varchi che mancano (prima gli stipiti stretti, poi il pavimento mai visto, per ultimo una parete interna) e la ricalcola se chi gioca entra dove la mappa non arriva. Corretto anche un incastro precedente: il percorso saltava uno spigolo sottile e il fantasma ci restava piantato. Commit `e496761`, lo stesso dell'IPA: superati in CI compilazione iPhone, 236 test Core (due saltati: valgono solo in release) e 10 test UI (run 51756047708). I casi di `HouseLinksTests` sono case finte: sulla mappa vera dell'utente non e' ancora provato.
- 0.12.1 provata dall'utente in una casa nuova con grandi vetrate: i fantasmi arrivano da piu' ingressi, ma si vedono a pezzi, scompaiono e ricompaiono. Copriva la mesh del LiDAR cosi' com'era, con lembi sospesi sui vetri e buchi nelle pareti.
- 0.12.2: coprono solo i muri (interi, buchi chiusi) e i mobili fino a 1,1 m; niente davanti agli ingressi scelti. La mesh intera resta per mirare gli stipiti (`HouseView.survey`). Gli ingressi sono chiusi in uscita e le finestre riconosciute da ARKit contano come muri, cosi' nessuno passa dal giardino.
- I Mac arm64 di GitHub sono spesso occupati: `runner=macos-15-intel` va bene per core e IPA, ma la prova UI li' supera i 40 minuti.

Il codice dei droni e' ancora presente ma non raggiungibile dal menu.
