# Guida alla scansione LiDAR

## Avvio rapido

Tocca **Gioca** per entrare in Sopravvivenza. Autorizza la fotocamera e inquadra uno spazio libero. ARKit segue la posizione relativa del telefono mentre il LiDAR aggiorna il volume osservato durante la partita. I droni arrivano appena trovano un punto libero verificato. L'arena rapida si estende per 10 metri in ogni direzione orizzontale dall'origine, entro un quadrato di 20 × 20 metri. Il tracking deve restare stabile.

Per cambiare modalità, difficoltà o arma scegli **Personalizza partita → Gioca subito**.

## Preparazione manuale facoltativa

1. Installa l'ultima versione single player e apri VECTOR AR.
2. Scegli **Personalizza partita**, configura la modalità e seleziona **Prepara l’arena manualmente**. Autorizza la fotocamera. È richiesto un iPhone con ARKit, ricostruzione della scena e profondità LiDAR; controlla la voce hardware nella diagnostica.
3. Rimani fermo durante l'avvio. Inquadra lentamente pavimento, pareti, angoli, soffitto e mobili. Evita movimenti bruschi e mantieni visibile l'ambiente circostante.
4. Controlla la qualità del tracking, il volume libero osservato e le indicazioni dinamiche. La mesh mostra la geometria ricostruita da ARKit. La copertura misura la parte dell'arena realmente osservata e può restare bassa dove ci sono ostacoli o zone inaccessibili.
5. In **Controlli scansione** scegli il semilato dell'arena. Aggiungi barriere virtuali davanti al telefono nelle zone che vuoi escludere. Reimposta la scansione se hai cambiato ambiente.
6. Attendi **Ambiente pronto**. Questo stato richiede evidenze di profondità e tracking normale; verifica comunque lo spazio fisico prima di giocare.

## Salvataggio e ripristino

Quando la mappatura è sufficientemente stabile, puoi salvare l'ambiente in **Controlli scansione**. La mappa ARKit e le impostazioni restano sul dispositivo. Quando ripristini la mappa, inquadra nuovamente lo stesso ambiente e attendi la relocalizzazione; il sistema deve acquisire osservazioni fresche. Se il tracking non si ristabilisce, reimposta e scansiona da capo.

## Diagnostica

Apri **Diagnostica** per vedere prestazioni, tracking, triangoli, ancore, superfici e dati della griglia. Attiva le visualizzazioni desiderate per vedere le normali, i voxel (ciano liberi, rosso occupati, arancione sconosciuti), il volume navigabile (verde), collider, percorsi e raggi. I campioni sono limitati alle zone vicine al dispositivo per preservare le prestazioni. Premi **Prepara diagnostica JSON** e condividi il file con Codex. L'esportazione non include immagini, video, coordinate precise o mappa dell'ambiente.

Le istruzioni e le soglie dovranno essere confermate tramite prove fisiche su iPhone 15 Pro. [Ricostruzione ARKit](https://developer.apple.com/documentation/arkit/arworldtrackingconfiguration/scenereconstruction), [salvataggio e relocalizzazione](https://developer.apple.com/documentation/arkit/managing-session-life-cycle-and-tracking-quality).
