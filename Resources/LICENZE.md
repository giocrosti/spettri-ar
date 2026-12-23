# Risorse VECTOR AR

Le geometrie dei droni, dei blaster, dei portali e degli effetti sono originali del progetto e vengono costruite proceduralmente in RealityKit. I materiali sono definiti nel codice Swift. Le riflessioni AR sono prodotte sul dispositivo.

Le mani guantate (`Scripts/generate_hands.py`), i pezzi montabili sulle armi (`Scripts/generate_weapons.py`) e le immagini di zaino e negozio (`Scripts/render_weapon_art.py`) sono generate da codice originale del progetto, senza modelli o immagini di terzi.

Le forme d’onda di gioco vengono generate da SoundDesign.swift a partire da oscillatori, inviluppi e rumore deterministico originali. I simboli di sistema e gli effetti particellari RealityKit sono forniti dai framework Apple.

## Campioni audio originali

I file WAV di questa sezione sono stati sintetizzati appositamente per VECTOR AR con Python, usando oscillatori, modulazione, inviluppi e rumore deterministico. Sono originali del progetto. Formato PCM mono, 16 bit, 44.100 Hz.

- `pulse.wav`, `flux.wav`, `nova.wav`, `arc.wav`: spari delle quattro armi.
- `hit.wav`, `blocked.wav`, `destroyed.wav`: impatti ed esplosione del drone.
- `reload.wav`, `bonus.wav`, `enemy.wav`, `charging.wav`, `whistle.wav`, `shield.wav`, `heartbeat.wav`: azioni, carica, passaggio del proiettile e feedback del giocatore.
- `droneScout.wav`, `droneSentinel.wav`, `droneTitan.wav`, `dronePhantom.wav`: ronzii in loop da due secondi.
- `ambient.wav`, `musicTension.wav`: composizione originale in due tracce sincronizzate da otto secondi a 120 BPM. Il secondo strato cresce con le ondate.

`SoundDesign.swift` conserva la sintesi deterministica di riserva per tutti i segnali.

## Campioni delle armi e dei meccanismi · Fase 4

I campioni `<segnale>_1.wav`, `<segnale>_2.wav`, `<segnale>_3.wav` sono varianti PCM stereo, 16 bit, 44.100 Hz. I campioni registrati derivano dalle anteprime MP3 CC0 delle fonti qui elencate. Le modifiche consistono in ritaglio del singolo evento, dissolvenze, normalizzazione, equalizzazione e variazione di velocità. Le varianti LX1, LXC e charging sono sintesi originali del progetto. Tutti i nuovi WAV sono riproducibili tramite `Scripts/prepare_weapon_audio.py`.

Per gli spari a proiettile quei ritagli stanno in `Scripts/weapon_audio` e `Scripts/enhance_weapon_audio.py` ne ricava i file di gioco: saturazione, spinta bassa e risposta della stanza sintetizzate, piu' il carrello di `slide`.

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

Geometrie e materiali originali VECTOR AR, generati con Scripts/generate_weapons.py. Nessun modello o marchio di terzi. I file USDZ in Resources/Weapons sono in metri con parti animate separate.
