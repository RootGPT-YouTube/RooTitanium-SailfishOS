# TASK 3.5 — estensioni, seconda parte, e rilascio

Messa in coda dall'utente il 6 dic 2026, dopo la patch 0318 (`chrome.extension`,
`chrome.notifications`, correzione di `RenderWidgetHostViewQt::Hide`) e la correzione della
traduzione sulle pagine React (0d16d98). Ordine consigliato: 1 (fatta: patch 0319), poi 2+3 in un'unica patch
0320 (un solo giro di build e di rigenerazione GN), poi 4, 5 (importazione da Sailfish
Browser, aggiunta il 7 dic) e 6 (rilascio).

Già fatto e non ancora rilasciato (commit locali): 0318 aarch64 (5e6a13f), traduzione su
GitHub (0d16d98), pannello di Proton Pass (02f3b08), patch Maliit nel NOTICE (89e23bf).

## 1. «Failed to create API on Chrome object» — ✅ FATTA 7 dic (patch 0319)

Causa: Proton Pass, nel suo service worker, si tiene il riferimento a `chrome` e poi
sostituisce `globalThis.chrome` con un Proxy che restituisce `undefined` («extension API is
protected»). `SetLazyDataProperty` su un Proxy fallisce sempre: a ogni aggiornamento dei
permessi (tre volte nei primi secondi dopo l'avvio) il ciclo usciva alla prima API e nessuna
API concessa dopo l'avvio arrivava all'estensione. Cura (0319): le API si agganciano al target
del Proxy, cioè all'oggetto vero che l'estensione usa; i cicli proseguono invece di uscire; il
log dice quale API, quale contesto e quale estensione. Collaudo sul POCO (motore aarch64
installato a mano): zero errori in un minuto, contro 15 API fallite per ogni aggiornamento
prima; via CDP le 15 API risultano agganciate nel service worker di Proton Pass.

Testo originale del piano:

Nel log c'era già con la 3.2-3. Lo stampa
`extensions/renderer/native_extension_bindings_system.cc` (~riga 713) quando non riesce a
creare l'accessor di un'API sull'oggetto `chrome`, e in quel ramo fa `return`: **tutte le API
successive (in ordine alfabetico) spariscono** da quel contesto. Possibile causa di guasti di
estensioni non ancora collegati. Da fare: capire per quale feature fallisce (log con il nome),
in quale contesto (pagina, content script, worker) e perché; correggere la causa o almeno
proseguire con le API successive invece di uscire.

## 2. `chrome.downloads` — ✅ FATTA 7 dic (patch 0320)

Versione utile più pause/resume/cancel/erase/removeFile; open/show/getFileIcon/acceptDanger
rispondono con un errore chiaro, setShelfEnabled/setUiOptions senza effetto,
onDeterminingFilename mai emesso. I download passano dall'app come gli altri (stessa cartella,
stessa pagina Download, anche quando l'estensione chiama dal service worker); delle
sottocartelle chieste con `filename` resta il nome del file. Collaudo sul POCO con
un'estensione di prova via CDP: download con il nome chiesto, search per id e per testo,
onCreated + 3 onChanged (filename, dimensione, stato) + onErased, removeFile, erase.

Testo originale del piano:

Nessuna delle 17 estensioni di prova si blocca all'avvio per questo: la usano a richiesta
(esportazione del portachiavi di Bitwarden/1Password, controllo dei file di Malwarebytes).
- Versione utile: `download()`, `search()`, eventi `onCreated`/`onChanged`, appoggiati al
  gestore download dell'app (stessa destinazione e stessa pagina Download dei download normali).
- Completa: `pause`/`resume`/`cancel`, `erase`, `open`, `show`, `getFileIcon`, conflitti sui
  nomi. Il codice di Chrome (`chrome/browser/extensions/api/downloads/`) dipende dalla sua UI:
  va riscritto quasi tutto, come per contextMenus.

## 3. `i18n.getAcceptLanguages` e `storage.managed` — ✅ FATTA 7 dic (patch 0320)

Collaudo sul POCO: getAcceptLanguages → `it-IT, it, en-US, en`; storage.managed.get → `{}` (o i
valori predefiniti passati), getKeys → `[]`, set → «This is a read-only store.».

Testo originale del piano:

Gli ultimi avvisi di Tampermonkey dopo la 0318: `getAcceptLanguages` restituisce undefined
(«accept-languages is empty»: probabilmente la preferenza delle lingue non arriva al profilo
delle estensioni; RooTitanium imposta già `httpAcceptLanguage`) e `"managed" is not available
in this instance of Chrome` (area `storage.managed` assente: basta una vuota, in sola lettura).

## 4. armv7hl della 0318, 0319 e 0320 — ✅ FATTA 7 dic

Motore armv7hl compilato in 9 minuti (cross-compilatore nativo di sb2, guardia VRM attiva, GN
a mano con `--threads=1`): `scratch/qt612/build-armv7hl-35.sh`. Le stringhe delle tre patch
sono nella libreria. Anche l'app armv7hl con QtSql compila. Non collaudato su un telefono a 32 bit.

Testo originale del piano:

Compilare il motore armv7hl con le nuove patch (sotto qemu; trappole note: patch 0305/0306,
GN a mano DENTRO `sb2 -t …-armv7hl-qt612` con `--threads=1`).

## 5. Importare SELETTIVAMENTE i dati da Sailfish Browser — ✅ FATTA 7 dic

Impostazioni → «Importa da Sailfish Browser» (solo se il profilo esiste) → pagina
`https://import.local/` con un interruttore e il conteggio per segnalibri, cronologia, cookie e
permessi, poi «Importa». C++ (`rtNative.sfb*`, QtSql): legge una COPIA dei file (con -wal/-shm)
in una cartella temporanea, mai i file veri; cookie non scaduti scritti nel profilo con
`QWebEngineCookieStore::setCookie`. QML: cronologia unita (visite sommate, data più recente),
segnalibri senza doppioni, permessi posizione/notifiche con `queryPermission`. Password escluse
(scelta mia, in attesa di una decisione dell'utente: RooTitanium non ha un gestore; la pagina
rimanda a Proton Pass/Bitwarden).

Collaudo sul POCO via CDP, con copia e ripristino dei dati dell'utente: cronologia 97 (95 nuove,
da 40 a 135 voci), cookie 78 tutti presenti dopo l'importazione (69 già c'erano e sono stati
sovrascritti, 9 nuovi), voce nelle Impostazioni presente. Sul POCO dell'utente: 0 segnalibri
(nessun bookmarks.json) e 0 permessi importabili (solo storageAccessAPI).
⚠️ Lezione del collaudo: per contare i cookie importati serve confrontare host/nome/percorso,
non il totale (all'avvio Chromium toglie gli scaduti; i doppioni si sovrascrivono). Ho perso
quattro build di diagnostica del motore per questo: alla fine non serviva nessuna modifica al motore.

Testo originale del piano:

Nelle Impostazioni una voce «Importa da Sailfish Browser» che mostra cosa c'è e lascia
scegliere, con una casella per tipo di dato, cosa importare. Nessuna importazione automatica,
nessuna modifica al profilo di Sailfish Browser (solo lettura, su una copia dei file).

Il profilo è in `~/.local/share/org.sailfishos/browser/` (motore Gecko); ci sono, verificato
sul POCO il 7 dic:
- **Segnalibri**: da cercare fra `sailfish-browser.sqlite` e `places.sqlite` (moz_bookmarks).
  Vanno nella tabella `bookmarks` del QML, senza doppioni (chiave = url).
- **Cronologia**: `history.json` / `places.sqlite` (moz_places + moz_historyvisits) → tabella
  `history` del QML.
- **Cookie**: `cookies.sqlite` (moz_cookies) → cookie store di Chromium
  (`QWebEngineCookieStore::setCookie`, con dominio, percorso, scadenza, secure, httpOnly,
  sameSite). Utile per non dover rifare tutti gli accessi.
- **Password salvate**: ⛔ DECISIONE DELL'UTENTE (7 dic): MAI importarle, né ora né in futuro.
  Un errore nella protezione dei dati esporrebbe le password degli utenti: meglio affidarsi a
  un gestore esterno (Proton Pass, Bitwarden, 1Password). Testo originale: `logins.json` cifrato con NSS (`key4.db`). Si può decifrare solo se
  l'utente non ha una password principale; RooTitanium oggi non ha un gestore di password:
  valutare se offrirle (esportazione verso un gestore come Proton Pass/Bitwarden) o lasciarle
  fuori. Dato sensibile: mai copie in chiaro su disco.
- **Permessi dei siti**: `permissions.sqlite` → `~/.rootitanium/permissions.json`
  (notifiche, posizione, microfono…).
- **Dati dei moduli** (`formhistory.sqlite`), **storage dei siti** (`webappsstore.sqlite`,
  `storage/`): probabilmente fuori, formati Gecko non trasferibili in modo affidabile.

Da decidere in fase di sviluppo: Sailfish Browser chiuso durante la lettura (i file sqlite
possono avere il WAL aperto → leggere una copia con anche `-wal`/`-shm`); cosa fare se il
profilo non c'è (voce nascosta); testi in italiano e inglese (`win.t`). Stima: ~1 giornata
(segnalibri, cronologia, cookie, permessi), più ~½ giornata se si fanno le password.

## 6. Rilascio — ✅ FATTO 7 dic: RPM 3.5-2 aarch64 + armv7hl (la 3.5-1 non è mai uscita)

3.5-2 = 3.5-1 + patch 0321 (Bitwarden e 1Password, verifica della sera): tabs.getCurrent,
tabs.remove, tabs.create che restituisce la scheda, commands.getAll, native messaging che
risponde «host not found». Pagina di benvenuto di 1Password e pannello di Bitwarden verificati
sul POCO senza account. Restano da fare (task 3.5B, Documentation/TASK-3.5B.md): chrome.privacy, chrome.dom, captureVisibleTab,
webNavigation.getFrame, commands.update, permissions.addHostAccessRequest; rigenerare la mappa
api-motore.json di tools/estensioni (ferma al 5 dic, sbagliava il quadro).

Prima:

In `RPMS/`, installata sul POCO (`rpm -V` pulito, avvio e Impostazioni verificati); cartelle di
lavoro del 6 e 7 dic tolte da `/home/debugging` (file piccoli archiviati sul PC). Contiene
0318, 0319, 0320, traduzione su GitHub, pannello di Proton Pass, importazione da Sailfish
Browser e i nuovi predefiniti privacy. Non pushata.

Testo originale del piano:

RPM aarch64 + armv7hl con tutto quanto sopra (pipeline `/rilascia_rootitanium`), versione in
DUE punti (spec + appVersion). Sul POCO sono installati a mano motore 0318, app e `pagina.js`
nuovi: originali in `/home/debugging/2026-12-06-estensioni-0318/` e
`/home/debugging/2026-12-06-traduzione-github/` e (motore 0318, sostituito dalla 0319 il 7 dic) `/home/debugging/2026-12-07-0319/`, da togliere dopo l'installazione dell'RPM.
