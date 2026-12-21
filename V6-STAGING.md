# Urban Freeride V6 — anteprima di sviluppo

Base V5.3 del ramo main, commit 88b6ed2. La configurazione è volutamente vuota. Usare esclusivamente un ambiente isolato con dati sintetici.

1. Riprodurre schema, funzioni e bucket V5.3 su un progetto Supabase di prova. Il solo migration-v5.sql non contiene lo schema completo.
2. Revisionare migration-v6-preview.sql e provarlo solo nel progetto di test. Non è stato eseguito sul database reale.
3. Impostare stagingUrl e publishableKey in v6-config.js con URL e chiave pubblicabile del progetto di test. Per gli ospiti configurare anche accesso anonimo, Turnstile e turnstileSiteKey. Conservare tutti i segreti lato server.
4. Servire il sito via HTTPS. Eseguire node tests/v6-geometry.cjs e, con Playwright e Chromium installati, node tests/v6-browser.cjs. Il secondo test simula i servizi esterni.

Prima del rilascio verificare permessi e privacy dei contenuti della beta, decodifica e ricodifica server delle immagini, classifica precedente, flussi di accesso e moderazione, importazione OSM e regressioni mobili. Rider Pass e importatore OSM sono parziali. Nessun lotto importato. Per annullare la prova ripristinare lo snapshot del database di test e il codice V5.3.
