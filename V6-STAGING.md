# V6 · Beta privata sul progetto Supabase urban-freeride

21 dicembre 2026. La V6 usa gli account e il database della V5.3. Solo i tester attivi possono consultare i dati. Il ramo main resta sulla V5.3. La sessione web della V6 è separata.

La migrazione urban_freeride_v6_private_beta è già applicata. Non rieseguire lo script. Le nuove tabelle sono in uf_v6_private, con RLS attiva. Le RPC v6_* controllano l'accesso. Nessuna modifica alle tabelle e alle policy Storage della V5. Le decisioni di moderazione reali vengono registrate anche nel registro esistente. Su spot V6 le bandiere, i commenti, i like e le foto aggiuntive restano da integrare. Per gli spot V5 rimangono i controlli preesistenti.

Per provare il ramo servirlo via HTTPS con gli asset del repository. Usare un account già attivo, proporre un GPX privo di dati privati, controllare la coda in admin.html e verificare la traccia approvata sulla mappa. Evitare contenuti personali nelle prove. Prima dell'apertura pubblica occorrono revisione privacy, gestione consensi, ricodifica immagini server, protezioni antiabuso e test mobili. Il flusso ospite è disattivato. Non è stato effettuato alcun import reale.

Verifiche SQL in tests/v6-db.sql. Il blocco annulla i propri record sintetici. Eseguire il test solo in ambiente controllato con un admin e un rider attivi. Il test browser con mock per la modalità ospite richiede Playwright e Chromium. Non sostituisce il collaudo da smartphone.

Per sospendere le prove mantenere main sulla V5.3 e revocare EXECUTE sulle sole RPC v6_* ad authenticated. Conservare i dati V6 per la revisione, senza rimuovere tabelle o record V5.
