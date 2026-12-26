# Preparazione e compilazione da Windows

La compilazione avviene sui runner macOS di GitHub Actions. Windows serve per accedere al repository, scaricare l'artefatto e firmare l'IPA tramite AltServer.

## Compilazione

1. Accedi al [repository VECTOR AR](https://github.com/giocrosti/-Vector-ar).
2. Apri **Actions** e abilita i workflow se richiesto da GitHub.
3. Seleziona **Compila VECTOR AR unsigned** e premi **Run workflow**, scegliendo il branch `main`. Se vuoi eseguire anche i test UI sul simulatore, abilita l'opzione `run_ui_tests`.
4. Apri l'esecuzione, attendi il risultato e, se tutti i passaggi sono verdi, scarica **VectorAR-unsigned** nella sezione Artifacts.
5. Estrai lo ZIP per ottenere `VectorAR-unsigned.ipa`. Se la compilazione fallisce, scarica **VectorAR-build-logs** e condividi il log dell'errore.

Il workflow si avvia solo su richiesta, ha un limite di 30 minuti e conserva gli artifact per 7 giorni. Controlla le quote di Actions prima di ripetere una build. [Documentazione GitHub](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow).

## Preparazione del telefono

Segui [GUIDA_ALTSTORE.md](../../GUIDA_ALTSTORE.md) per configurare AltServer su Windows e [INSTALLAZIONE_IPHONE.md](INSTALLAZIONE_IPHONE.md) per la prova su iPhone.
