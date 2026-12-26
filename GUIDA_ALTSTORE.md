# AltStore Classic e AltServer su Windows

La build prevista è un'app iOS arm64 senza profilo di distribuzione o capability a pagamento. L'IPA va firmato con il proprio account Apple prima dell'installazione. Il gioco è già stato installato così più volte.

## Configura AltServer

1. Installa iTunes e iCloud dalle fonti ufficiali Apple indicate nella [guida Windows di AltStore](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows).
2. Scarica AltServer per Windows dal [sito ufficiale AltStore](https://altstore.io/), estrai il pacchetto e avvia il programma di installazione.
3. Avvia AltServer come amministratore. Consenti l'accesso alla rete privata se richiesto.
4. Collega l'iPhone sbloccato via USB, autorizza il computer e abilita la sincronizzazione Wi-Fi in iTunes.
5. Dal menu AltServer nella barra delle applicazioni scegli **Install AltStore**, seleziona l'iPhone e accedi con il tuo account Apple nella finestra di AltServer.
6. Attendi che AltStore Classic compaia sull'iPhone. In Impostazioni > Generali > VPN e gestione dispositivo autorizza il profilo personale, se richiesto.

## Mantieni la firma attiva

Con un account Apple gratuito le app installate tramite AltStore Classic scadono normalmente dopo 7 giorni. AltStore stesso occupa uno dei tre slot attivi per le app sideloaded. Prima della scadenza, con AltServer in esecuzione sul PC e il telefono collegato via USB o sulla stessa Wi-Fi, apri **My Apps** e scegli **Refresh All**. Se AltStore scade, reinstallalo tramite AltServer senza cancellarlo. [Guida AltServer](https://faq.altstore.io/altstore-classic/altserver), [gestione delle app](https://faq.altstore.io/altstore-classic/activating-apps).

## Installa o aggiorna Spettri AR

1. Apri in Safari il link dell'artefatto e accedi a GitHub: senza accesso il download non parte.
2. In File tocca lo zip per aprirlo: dentro c'è `SpettriAR-unsigned.ipa`.
3. In AltStore vai in **My Apps**, tocca **+** e scegli l'IPA.
4. Installa **sopra** la versione che c'è già. Cancellando l'app si perdono mappe, anime e sblocchi.

## Errore -20970

"Your account information was entered incorrectly. (-20970)". Dal 25 dicembre 2026 Apple rifiuta l'accesso di AltStore e di strumenti simili prima ancora di controllare la password. Al 26 dicembre non c'era una correzione: seguire la [segnalazione ad AltStore](https://github.com/altstoreio/AltStore/issues/1922).

- Non riprovare di continuo: troppi tentativi possono bloccare l'account.
- Non uscire dall'account in AltStore: chi l'ha fatto non è riuscito a rientrare.
- Non cambiare password. Controlla solo che l'email sia scritta giusta: un errore lì dà lo stesso numero.
- Non cancellare il gioco. Se la firma scade non si apre, ma i dati restano.
