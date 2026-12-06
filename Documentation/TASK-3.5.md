# TASK 3.5 — estensioni, seconda parte, e rilascio

Messa in coda dall'utente il 6 dic 2026, dopo la patch 0318 (`chrome.extension`,
`chrome.notifications`, correzione di `RenderWidgetHostViewQt::Hide`) e la correzione della
traduzione sulle pagine React (0d16d98). Ordine consigliato: 1, poi 2+3 in un'unica patch
0319 (un solo giro di build e di rigenerazione GN), poi 4 e 5.

Già fatto e non ancora rilasciato (commit locali): 0318 aarch64 (5e6a13f), traduzione su
GitHub (0d16d98), pannello di Proton Pass (02f3b08), patch Maliit nel NOTICE (89e23bf).

## 1. «Failed to create API on Chrome object» — ~mezza giornata

Nel log c'era già con la 3.2-3. Lo stampa
`extensions/renderer/native_extension_bindings_system.cc` (~riga 713) quando non riesce a
creare l'accessor di un'API sull'oggetto `chrome`, e in quel ramo fa `return`: **tutte le API
successive (in ordine alfabetico) spariscono** da quel contesto. Possibile causa di guasti di
estensioni non ancora collegati. Da fare: capire per quale feature fallisce (log con il nome),
in quale contesto (pagina, content script, worker) e perché; correggere la causa o almeno
proseguire con le API successive invece di uscire.

## 2. `chrome.downloads` — ~1 giornata (versione utile), 2-3 giorni (completa)

Nessuna delle 17 estensioni di prova si blocca all'avvio per questo: la usano a richiesta
(esportazione del portachiavi di Bitwarden/1Password, controllo dei file di Malwarebytes).
- Versione utile: `download()`, `search()`, eventi `onCreated`/`onChanged`, appoggiati al
  gestore download dell'app (stessa destinazione e stessa pagina Download dei download normali).
- Completa: `pause`/`resume`/`cancel`, `erase`, `open`, `show`, `getFileIcon`, conflitti sui
  nomi. Il codice di Chrome (`chrome/browser/extensions/api/downloads/`) dipende dalla sua UI:
  va riscritto quasi tutto, come per contextMenus.

## 3. `i18n.getAcceptLanguages` e `storage.managed` — ~1-2 ore

Gli ultimi avvisi di Tampermonkey dopo la 0318: `getAcceptLanguages` restituisce undefined
(«accept-languages is empty»: probabilmente la preferenza delle lingue non arriva al profilo
delle estensioni; RooTitanium imposta già `httpAcceptLanguage`) e `"managed" is not available
in this instance of Chrome` (area `storage.managed` assente: basta una vuota, in sola lettura).

## 4. armv7hl della 0318 (e della 0319) — ~mezza giornata, quasi tutta macchina

Compilare il motore armv7hl con le nuove patch (sotto qemu; trappole note: patch 0305/0306,
GN a mano DENTRO `sb2 -t …-armv7hl-qt612` con `--threads=1`).

## 5. Rilascio — ~mezza giornata

RPM aarch64 + armv7hl con tutto quanto sopra (pipeline `/rilascia_rootitanium`), versione in
DUE punti (spec + appVersion). Sul POCO sono installati a mano motore 0318, app e `pagina.js`
nuovi: originali in `/home/debugging/2026-12-06-estensioni-0318/` e
`/home/debugging/2026-12-06-traduzione-github/`, da togliere dopo l'installazione dell'RPM.
