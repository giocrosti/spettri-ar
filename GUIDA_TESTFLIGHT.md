# Dall'account Apple a TestFlight

TestFlight sostituisce AltStore: niente rinnovo ogni 7 giorni, ogni versione vale 90 giorni. Non serve un Mac: compila GitHub.
Requisiti letti sulle pagine di Apple il 27 dicembre 2026. **L'invio non e' mai stato provato**: serve prima l'account.

## 1. Iscrizione (99 USD l'anno, solo l'utente)

1. iPhone con autenticazione a due fattori e iCloud attivo. Installare l'app **Apple Developer**.
2. Account > accedi > **Enroll Now**. Nome e cognome legali, documento, tipo **Individual**.
3. Accettare il contratto e pagare con una carta propria. Senza conferma dopo 24 ore, contattare Apple.

Come individuo, sull'App Store compare il proprio nome e cognome.

## 2. Identificativo dell'app

[developer.apple.com/account](https://developer.apple.com/account) > Certificates, IDs & Profiles > Identifiers > + > App IDs > App. Bundle ID **Explicit**: `it.spettriar.game`. Se risulta occupato va cambiato in `project.yml` prima di proseguire: dopo il primo invio non si cambia piu'.

## 3. Scheda dell'app

[appstoreconnect.apple.com](https://appstoreconnect.apple.com): accettare il contratto in **Business**, poi Apps > + > New App. Piattaforma iOS, nome, lingua Italiano, il bundle ID del punto 2, SKU `spettri-ar`, Full Access. Il nome deve essere libero sull'App Store e si puo' cambiare prima di pubblicare.

## 4. Chiave per GitHub

App Store Connect > Users and Access > Integrations > App Store Connect API > Team Keys > Generate API Key. Accesso **Admin** (la firma automatica nel cloud crea certificati). Il file `.p8` si scarica una volta sola. **Non va mai messo nel repository ne' mandato in chat.**

Su GitHub, Settings > Secrets and variables > Actions > New repository secret, quattro volte:

| Nome | Valore |
| --- | --- |
| `ASC_KEY_ID` | Key ID della chiave |
| `ASC_ISSUER_ID` | Issuer ID, in cima alla stessa pagina |
| `ASC_KEY_P8` | tutto il testo del file `.p8` |
| `APPLE_TEAM_ID` | Team ID, in developer.apple.com/account > Membership |

## 5. Invio e prova

1. GitHub > Actions > **Manda a TestFlight** > Run workflow, dal ramo `main`.
2. App Store Connect > l'app > TestFlight > + accanto a Internal Testing, creare un gruppo e aggiungersi.
3. Installare **TestFlight** sull'iPhone e accettare l'invito.

La versione mandata cosi' e' solo per prove interne: contiene la sezione Sviluppo e gli acquisti finti (`SVILUPPO` in `project.yml`). Per tester esterni o App Store va tolta e vanno configurati gli acquisti veri.

L'app da TestFlight e' firmata da un altro team rispetto ad AltStore: puo' non installarsi sopra quella esistente, e cancellandola si perdono mappe e anime salvate.
