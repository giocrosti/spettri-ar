# Risorse VECTOR AR

Le geometrie dei droni, dei blaster, dei portali e degli effetti sono originali del progetto e vengono costruite proceduralmente in RealityKit. I materiali sono definiti nel codice Swift. Le riflessioni AR sono prodotte sul dispositivo.

Le mani guantate (`Scripts/generate_hands.py`) e i pezzi montabili sulle armi (`Scripts/build_weapons.py`) sono generati da codice originale del progetto. Le armi derivano da modelli di terzi, elencati in fondo.

Le forme d’onda di gioco vengono generate da SoundDesign.swift a partire da oscillatori, inviluppi e rumore deterministico originali. I simboli di sistema e gli effetti particellari RealityKit sono forniti dai framework Apple.

## Campioni audio originali

I file WAV di questa sezione sono stati sintetizzati appositamente per VECTOR AR con Python, usando oscillatori, modulazione, inviluppi e rumore deterministico. Sono originali del progetto. Formato PCM mono, 16 bit, 44.100 Hz.

- `pulse.wav`, `flux.wav`, `nova.wav`, `arc.wav`: spari delle quattro armi.
- `hit.wav`, `blocked.wav`, `destroyed.wav`: impatti ed esplosione del drone.
- `reload.wav`, `bonus.wav`, `enemy.wav`, `charging.wav`, `whistle.wav`, `shield.wav`, `heartbeat.wav`: azioni, carica, passaggio del proiettile e feedback del giocatore.
- `droneScout.wav`, `droneSentinel.wav`, `droneTitan.wav`, `dronePhantom.wav`: ronzii in loop da due secondi.
- `ambient.wav`, `musicTension.wav`: composizione originale in due tracce sincronizzate da otto secondi a 120 BPM. Il secondo strato cresce con le ondate.

`SoundDesign.swift` conserva la sintesi deterministica di riserva per tutti i segnali.

## Suoni dei fantasmi, del buio e musica

Sintesi originale del progetto, da `Scripts/make_ghost_audio.py`: voci (`ghostMoan`, `ghostAttack`, `ghostDeath`, `ghostInhale`, `ghostScream`, `crimsonMoan`, `crimsonCast`, `miniGiggle`), `miniLand`, `lampFlicker`, `lampSwitch`, `torchClick`, colpi a vuoto (`impactWall`, `impactWood`, `impactGlass`), `banished` e le due tracce di musica (`ghostTension`, `ghostFight`). Nessuna registrazione di terzi. Se una viene sostituita con una registrazione, va scritta qui con autore, pagina e licenza.

## Campioni delle armi e dei meccanismi · Fase 4

I campioni `<segnale>_1.wav`, `<segnale>_2.wav`, `<segnale>_3.wav` sono varianti PCM stereo, 16 bit, 44.100 Hz. I campioni registrati derivano dalle anteprime MP3 CC0 delle fonti qui elencate. Le modifiche consistono in ritaglio del singolo evento, dissolvenze, normalizzazione, equalizzazione e variazione di velocità. Le varianti LX1, LXC e charging sono sintesi originali del progetto. Tutti i nuovi WAV sono riproducibili tramite `Scripts/prepare_weapon_audio.py`.

Per gli spari a proiettile quei ritagli stanno in `Scripts/weapon_audio` e `Scripts/enhance_weapon_audio.py` ne ricava i file di gioco: saturazione, spinta bassa e risposta della stanza sintetizzate, piu' il carrello di `slide`.

Lo stesso script ricava anche i segnali senza una registrazione propria; valgono le fonti CC0 della tabella qui sotto:

- `sg12`, `mg5`, `gl40`, `vx6`, `sr8`, `explosion`: ritagli di `m45`, `ak762`, `ar556` e `pdw57` abbassati o alzati di tono e sommati a rumore, spinta bassa e stanza sintetizzati; la pompa di `sg12` usa `slide`.
- `tz9`: sintesi originale del progetto.
- `spinup`: sintesi originale del progetto, con gli scatti delle canne ricavati da `slide`.

Fonti registrate o elaborate da registrazioni, con licenza [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/):

| Segnale | Registrazione, autore e fonte |
| --- | --- |
| p9 | [ASP Pistol](https://freesound.org/people/areniporgen/sounds/734061/), areniporgen. Suono reale di pistola 9 mm. |
| m45 | [Colt 1911](https://freesound.org/people/areniporgen/sounds/740897/), areniporgen. Suono reale di pistola .45. |
| smg9 | [Shot Beretta M12 9mm](https://bigsoundbank.com/shot-beretta-m12-9-mm-s0437.html), Joseph Sardin / BigSoundBank. |
| pdw57 | [Five seveN gun shot and silenced.wav](https://freesound.org/people/mnslugger20/sounds/248204/), mnslugger20. Registrazione .22 Magnum elaborata per approssimare il timbro 5,7 mm. |
| ar556 | [AR15 rifle shot](https://freesound.org/people/michorvath/sounds/427596/), michorvath. |
| ak762 | [An AK-47 being shot, variant 2](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/855842/), serøutōnin//deprivəd. Suono composto da registrazioni reali di spari e meccanismi. |
| emptyClick | [Pistol, disarming hammer #1](https://bigsoundbank.com/pistol-disarming-hammer-1-s1994.html), Joseph Sardin / BigSoundBank. |
| reload | [Gun, loading #4](https://bigsoundbank.com/gun-loading-4-s1991.html), Joseph Sardin / BigSoundBank. |
| slide | [Pistol, Cocking #4](https://bigsoundbank.com/pistol-cocking-4-s1987.html), Joseph Sardin / BigSoundBank. |
| casing | [Cartridge case 7.62mm on concrete #1](https://bigsoundbank.com/douille-de-7-62mm-sur-beton-1-s1367.html), Joseph Sardin / BigSoundBank. |

## Stanza virtuale

Geometria, materiali e illuminazione della stanza sono originali e generati in VirtualRoom.swift. Nessuna risorsa esterna.

I segnali di conferma, impatto e rottura dello scudo sono sintesi originali di SoundDesign.swift.

## Modelli delle otto armi

Modelli scaricati da Sketchfab, tutti con licenza [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modifiche: orientamento e scala, divisione in parti mobili, rimozione di accessori, scritte e marchi, texture ridotte, aggiunta di tacche di mira, punto rosso, calci, caricatori e anelli, vernici su alcune parti. Le stesse modifiche valgono per le immagini in Resources/WeaponArt e Resources/StoreArt, comprese le cartucce, prese dal modello m45. Lo stesso elenco e' nel gioco, in Impostazioni, Crediti.

| Arma | Titolo originale | Autore |
| --- | --- | --- |
| p9 | [Beretta M9](https://sketchfab.com/3d-models/beretta-m9-d1200d9aa28f466484f7d3fdd7724e76) | [emran.bayati](https://sketchfab.com/emran.bayati) |
| m45 | [Colt Government Model 1911 "Pre-Series 70"](https://sketchfab.com/3d-models/colt-government-model-1911-pre-series-70-d678acd79a3e48c7a390922192a3cc2f) | [8sianDude](https://sketchfab.com/haoliu95) |
| smg9 | [MP5 Submachine Gun](https://sketchfab.com/3d-models/mp5-submachine-gun-a73b61932a0e4eecb5db5c63c158aa24) | [Rotuma](https://sketchfab.com/Rotuma) |
| pdw57 | [P90](https://sketchfab.com/3d-models/p90-82d8b9f1e02b48f9b012698dcfa3352b) | [Rotuma](https://sketchfab.com/Rotuma) |
| ar556 | [AR-15 style rifle](https://sketchfab.com/3d-models/ar-15-style-rifle-50d33435445e439c95e3b36e9d4bd798) | [Mateusz Woliński](https://sketchfab.com/jeandiz) |
| ak762 | [AKM - Free Lowpoly](https://sketchfab.com/3d-models/akm-free-lowpoly-409c8845a8034f92b860fdff752dc2dc) | [Vlasov Daniil](https://sketchfab.com/dan741vlasov) |
| lx1 | [Pistol](https://sketchfab.com/3d-models/pistol-54c52df11e164b42992a7d418d99cd3f) | [SINNIK](https://sketchfab.com/sinnik) |
| lxc | [Sci-fi rifle M13-Gaus](https://sketchfab.com/3d-models/sci-fi-rifle-m13-gaus-648847589fec4ecc9b91d7cdcc9c4d84) | [DigitalTales](https://sketchfab.com/irons) |
| sg12 | [Remington 870 Police Magnum 12 Gauge Shotgun](https://sketchfab.com/3d-models/remington-870-police-magnum-12-gauge-shotgun-eea11de7e9d24b6683962b8388c319eb) | [8sianDude](https://sketchfab.com/haoliu95) |
| sr8 | [Sci-Fi Sniper Rifle](https://sketchfab.com/3d-models/sci-fi-sniper-rifle-2d1bef3aa9ae47c5aee26cc3f032ab31) | [Matija Švaco](https://sketchfab.com/svacomatija) |
| mg5 | [LMG](https://sketchfab.com/3d-models/lmg-8c24d7374ea64bdab1c30f49c69d5ed8) | [DJMaesen](https://sketchfab.com/bumstrum) |
| gl40 | [Game Ready PBR Grenade Launcher GL-06](https://sketchfab.com/3d-models/game-ready-pbr-grenade-launcher-gl-06-c06031637904402c85179bfce8b73e28) | [Leo_Newman](https://sketchfab.com/Leo_Newman) |
| tz9 | [Tesla Rifle](https://sketchfab.com/3d-models/tesla-rifle-71670e1c37ee471f815e21c457051bc8) | [giuseppe302](https://sketchfab.com/giuseppe302) |
| vx6 | [M134 handheld (Minigun)](https://sketchfab.com/3d-models/m134-handheld-minigun-8f008c3e18934707a834cde8c72364f5) | [Alexander_Borisevich](https://sketchfab.com/boriseviav) |

I file si rigenerano con `Scripts/build_weapons.py`, `pack_weapons.py` e `draw_weapons.py`. I nomi reali compaiono solo come titoli delle opere citate.
