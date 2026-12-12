# TASK 3.5B — le API delle estensioni che mancano ancora

Aperta dall'utente il 7 dic 2026, dopo la 3.5-2. Elenco ricavato dai dati, non a memoria:
- mappa delle API rigenerata dal motore installato (3.5-2, patch fino alla 0321) con
  `tools/estensioni/` (sonda + `mappa_api.py`): 691 voci esposte, 368 funzioni implementate;
  corretti a mano i falsi positivi verificati dal vivo (`commands.getAll`, `notifications.create`,
  `extension.getViews`, `runtime.connectNative`/`sendNativeMessage`);
- analisi statica delle 17 estensioni diffuse del 5 dic (`analizza.py`): quante usano ciascuna
  API mancante. Con la mappa nuova ne partono 15 su 17.

⚠️ Lezione del 7 dic: la mappa vecchia (5 dic) confondeva «esposta» con «implementata» e ci ha
fatto credere di avere più API di quante ne avessimo. Rigenerarla dopo ogni patch che tocca le API.

## A. Estensioni che si rompono all'avvio — ⚠️ verificato dal vivo il 7 dic: NON si rompono

Con il motore 3.5-2 Tampermonkey e DuckDuckGo partono, worker vivi e nessun errore (verifica.py).
L'analisi statica esagerava: entrambe controllano l'API prima di usarla.
- Tampermonkey: `declarativeContent` è solo una delle tre strade per iniettare gli script
  (declarativeContent / contentScripts.register / userScripts.register); quella che conta oggi
  è `userScripts` (punto 5). Senza nessuna, l'iniezione risulta «non supportata».
- DuckDuckGo: `omnibox` serve solo alla parola chiave «ddg» nella barra degli indirizzi.
Quindi il gruppo A scende di priorità: si fa solo se serve davvero (omnibox con la nostra barra).

✅ **8 dic: `chrome.omnibox` FATTA (patch 0323).** L'API c'è per le estensioni che dichiarano
«omnibox» nel manifest; nella barra degli indirizzi «parola chiave + spazio + testo» (es. «ddg gatti»)
passa il testo all'estensione accesa con quella parola chiave (`onInputStarted` + `onInputEntered`,
«currentTab») invece di cercarlo, tranne nelle schede anonime; il foglio Estensioni mostra la parola
chiave. Nessun menù dei suggerimenti: `sendSuggestions`/`setDefaultSuggestion` rispondono senza
effetto e `onInputChanged` non viene mai inviato. DuckDuckGo: il testo apre i suoi risultati nella
scheda corrente. Resta del gruppo A solo `declarativeContent`, che nessuna delle 17 richiede.

✅ **11 dic: `chrome.declarativeContent` FATTA in versione minima (patch 0324).** Gruppo A chiuso.
L'API c'è per le estensioni col permesso «declarativeContent»: il modello ufficiale
(`action.disable()` + `onPageChanged.addRules` con `PageStateMatcher` → `ShowAction`) non va più
in errore, e `getRules` restituisce le regole. Le azioni non hanno effetto, perché in RooTitanium
il pannello di un'estensione è sempre apribile, e le regole non sopravvivono al riavvio.
Collaudo sul POCO (solo aarch64) con un'estensione di prova e `verifica.py`: service worker vivo,
nessuna eccezione, `removeRules` → `addRules` → `getRules` completo.

Testo originale:

1. **`chrome.declarativeContent`** — Tampermonkey (secondo l'analisi statica; dopo la 0318 l'avevamo
   vista partire: verificare dal vivo). Mostra/nasconde l'azione in base alla pagina: si può fare
   come in Chrome senza interfaccia nuova (onPageChanged + regole su URL/CSS).
2. ✅ **FATTA 8 dic (patch 0323)** — **`chrome.omnibox`** — DuckDuckGo. Parola chiave nella barra degli indirizzi: almeno l'API
   con gli eventi, così il worker non cade; l'integrazione con la nostra barra è un di più.

## B. API intere usate da molte estensioni

✅ **12 dic: `chrome.privacy`, `chrome.dom` e `chrome.cookies` FATTE (patch 0325).** Collaudo sul
POCO (solo aarch64, motore BuildID 11e49ef6) con un'estensione di prova e `verifica.py`:
- `privacy`: get/set/clear e `onChange`. WebRTC, hyperlink auditing e Do Not Track arrivano davvero
  alle pagine (con Do Not Track acceso la pagina vede `navigator.doNotTrack = "1"`; tolto il valore
  torna quello di Qt). Le altre impostazioni riportano il valore vero di QtWebEngine con
  «not_controllable». Prova sul campo: Privacy Badger, già installato, all'avvio ha preso il
  controllo di `hyperlinkAuditingEnabled`.
- `dom`: da un content script `openOrClosedShadowRoot` restituisce lo shadow root chiuso, che la
  pagina non vede.
- `cookies`: set/get/getAll/remove/getAllCookieStores, `onChanged` per inserimento e rimozione,
  rifiuto degli host senza permesso. Come in Chrome, `getAll` e `onChanged` mostrano solo i cookie
  degli host coperti dai permessi (un cookie non `secure` vale per `http://`).
- 8 estensioni vere che le usano partono col service worker vivo: AdGuard, DuckDuckGo, Bitwarden,
  1Password, Dark Reader, Grammarly, LastPass, Malwarebytes. Errori rimasti, non di questa patch:
  il controllo aggiornamenti di AdGuard (HTTP 400 dal suo server) e un timeout di `storage.managed`
  in Grammarly (0320, da guardare).
- Limiti: niente valori solo per l'anonimo (scope `incognito_*` → errore; quelli normali valgono
  anche per le schede anonime); `doNotTrackEnabled` non vede l'intestazione DNT aggiunta dall'app.

✅ **12 dic: `chrome.browsingData`, `chrome.fontSettings` e `chrome.identity` FATTE (patch 0326).
Gruppo B chiuso.** Collaudo sul POCO (solo aarch64, motore BuildID a9266bf4):
- `browsingData`: `removeCookies` con `origins` cancella i cookie di example.com, `remove` con più
  tipi risponde, errori di Chrome per origins+excludeOrigins e per i tipi non filtrabili. Senza
  effetto: history e formData (la cronologia è nel database dell'app), passwords, appcache,
  pluginData, webSQL.
- `fontSettings`: `getFontList` dà i 31 font di sistema; font e dimensioni in uso letti da una
  scheda, `not_controllable`; set/clear senza effetto, nessun evento.
- `identity`: `getRedirectURL` → `https://<id>.chromiumapp.org/<percorso>`; `launchWebAuthFlow`
  interattiva apre la pagina in una scheda e, al ritorno su `<id>.chromiumapp.org`, restituisce l'URL
  completo (`…/cb?code=42`) e chiude la scheda; scheda chiusa dall'utente → «The user did not
  approve access.»; non interattiva → «User interaction required.»; `getAuthToken` → «The user is not
  signed in.» (nessun account Google nel browser). Il ritorno del servizio è stato simulato con
  `tabs.update` sulla scheda del flusso (httpbin.org e httpbingo.org non fanno più redirect esterni);
  un accesso OAuth vero resta da provare a mano.
- Estensioni vere col worker vivo: Grammarly, Malwarebytes, Return YouTube Dislike, DuckDuckGo,
  Dark Reader.
- Il «Manage storage timeout» di Grammarly NON è un guasto nostro: Grammarly mette in gara
  `storage.managed.get` con un timer di 3 s che non cancella mai, quindi l'errore compare sempre,
  anche in Chrome. Misurato: `storage.managed.get` risponde in 5 ms con `{}`, `set` è rifiutata
  (area in sola lettura).

3. **`chrome.privacy`** (7: 1Password, AdGuard, Bitwarden, LastPass, Malwarebytes, Privacy Badger,
   Ghostery…). Impostazioni del browser come `ChromeSetting` (get/set/clear/onChange):
   `services.passwordSavingEnabled`, `autofill*`, `network.webRTCIPHandlingPolicy`,
   `websites.*`. In QtWebEngine non c'è un gestore di password né l'autofill: valori veri
   («false», controllabile). La WebRTC policy invece ha senso davvero (Privacy Badger, uBO).
   Serve il binding `types.ChromeSetting` lato browser (in Chrome sta in chrome/browser/…/preference).
4. **`chrome.cookies`** (5: AdGuard, DuckDuckGo, Ghostery, Grammarly, Tampermonkey).
   get/getAll/set/remove/getAllCookieStores/onChanged sul cookie manager del profilo.
5. ✅ **FATTA 7 dic (patch 0322)** — interruttore «Consenti script utente» nel foglio Estensioni, spento di default; verificato sul POCO con Tampermonkey: API presente solo a interruttore acceso, script registrato che gira su example.com, stato che sopravvive al riavvio, a interruttore spento chiamate rifiutate e script fermi. **`chrome.userScripts`** (4: Tampermonkey, uBlock Origin Lite, AdGuard, Ghostery). È l'API MV3
   con cui Tampermonkey esegue gli script degli utenti: senza, Tampermonkey parte ma non fa il
   suo lavoro. In Chrome dipende dall'interruttore «Consenti script utente» per estensione:
   decidere come esporlo nelle Impostazioni.
6. **`chrome.dom`** (4: 1Password, Bitwarden, Dark Reader, uBO Lite). Solo
   `openOrClosedShadowRoot`: serve a compilare i moduli di login dentro shadow DOM. Piccola,
   lato renderer.
7. **`chrome.identity`** (3: Grammarly, Malwarebytes, Return YouTube Dislike).
   `launchWebAuthFlow` (accesso OAuth in una finestra), `getRedirectURL`; `getAuthToken` richiede
   un account Google nel browser e non si fa.
8. **`chrome.browsingData`** (2: DuckDuckGo, Ghostery). Cancellazione di cookie, cache, storage
   per origine: c'è già il BrowsingDataRemover che usa «Pulisci dati di navigazione».
9. **`chrome.fontSettings`** (1: Dark Reader). Opzionale.

## C. Membri mancanti di API che ci sono

✅ **12 dic: patch 0327 — n. 10, 12 e 13 chiusi.** Collaudo sul POCO (solo aarch64, motore BuildID
7f00eb45) con un'estensione di prova:
- `tabs.captureVisibleTab`: JPEG (predefinito, come Chrome) e PNG della scheda attiva, ~350 KB;
  errori di Chrome per formato e finestra sbagliati.
- `tabs.detectLanguage`: example.com → en, it.wikipedia → it, testo italiano senza `lang` → it (CLD3).
- `i18n.detectLanguage`: era «esposta» ma QtWebEngine aveva spento CLD3 nel renderer, quindi
  rispondeva sempre senza lingue; riacceso, italiano e tedesco riconosciuti al 100%.
- Bitwarden, 1Password e Google Traduttore partono senza errori.
- `RuleConditionKeys` (n. 13): NON si aggiunge. Privacy Badger la usa come controllo di funzionalità
  (`DNR_HAS_TOPDOMAINS`): se esiste scrive regole con `topDomains`, che il parser di Chromium 140 non
  conosce. Senza la costante usa la strada vecchia, che funziona.

10. ✅ (0327) **`tabs.captureVisibleTab`** (3: 1Password, Bitwarden, Ghostery) — screenshot della scheda
    visibile (Bitwarden lo usa per i QR del TOTP).
11. ✅ **`webNavigation.getFrame`** — c'è già dalla 0317: la mappa la dava per mancante per un
    errore di `mappa_api.py` (corretto il 12 dic).
12. ✅ (0327) **`i18n.detectLanguage`** e **`tabs.detectLanguage`** (2: Google Translate, Grammarly) — il
    motore ha CLD3 (lo usa già «Traduci pagina»?): da verificare.
13. ⛔ (non si fa, vedi sopra) **`declarativeNetRequest.RuleConditionKeys`** (Privacy Badger) — costante di Chrome più nuovo
    del 140: forse basta l'enum.
14. ✅ (0328, 12 dic) Minori — collaudati sul POCO (motore BuildID 27a17bb9), goBack/goForward,
    zoom e uninstallSelf anche con gesti veri via CDP. `commands.update` NON esiste in Chrome (solo
    Firefox: 1Password la usa nel ramo Firefox) e non si fa. `system.display.getInfo` era già
    registrata. `management.uninstall` restava senza risposta: ora «uninstall canceled by user»
    (niente dialogo di conferma; le estensioni si tolgono dal foglio Estensioni). Testo originale:
    Minori, una estensione ciascuna o nessuna delle 17: `commands.update`,
    `permissions.addHostAccessRequest`/`removeHostAccessRequest` (1Password),
    `management.uninstall` (registrata nel motore, comportamento da verificare: dovrebbe chiedere
    conferma all'utente), `tabs.discard`,
    `tabs.duplicate`, `tabs.goBack`/`goForward`, `tabs.getZoom`/`setZoom` (+ onZoomChange),
    `tabs.move`/`highlight` (+ eventi), `system.display.getInfo`.

**Gruppo C chiuso il 12 dic (0327 + 0328).**

## D. API che nessuna delle 17 usa ma che altre estensioni diffuse usano

15. `bookmarks` e `history` (gestori di segnalibri e cronologia): RooTitanium ha i suoi in QML,
    andrebbero collegati. `topSites`, `sessions`, `search`, `tts`, `pageCapture`, `proxy`
    (le VPN-estensione), `contentSettings`, `readingList`, `gcm`/`instanceID` (push delle
    estensioni). Da valutare una per una quando un utente chiede un'estensione che le usa.

## E. Fuori dal perimetro (non si fanno, con il motivo)

- **Manifest V2**: `browserAction`, `pageAction`, `tabs.executeScript`/`insertCSS`/`removeCSS`/
  `getSelected`/`getAllInWindow`, `extension.onRequest`/`sendRequest`/`getURL`,
  `extension.getBackgroundPage`: il motore carica solo estensioni MV3; le estensioni le usano
  solo nel loro ramo MV2 (Firefox o Chrome vecchio).
- **Solo Firefox**: `runtime.getBrowserInfo`, `chrome.contentScripts` (le estensioni li provano e
  poi usano la strada di Chrome).
- **Interfaccia di Chrome desktop**: `sidePanel` (Bitwarden, Grammarly: su un telefono non c'è
  un pannello laterale; valutare se aprirlo come foglio), `devtools` (1Password, AdGuard,
  DuckDuckGo: pannelli dentro gli Strumenti per sviluppatori), `tabGroups`, `debugger`.
- **Native messaging verso app desktop**: impossibile su Sailfish OS (nessuna app da avviare);
  dalla 0321 la risposta è «host not found» come Chrome senza l'app.
- **Solo ChromeOS**: `clipboard`, `idle.getAutoLockDelay`, `power.reportActivity`,
  `system.storage.getAvailableCapacity`, `accessibilityFeatures`, `virtualKeyboard` e simili.

## Ordine proposto

A (1-2) → B 3 (privacy), 6 (dom), 4 (cookies), 5 (userScripts) → C 10-12 → B 7-9 → C 13-14 → D a
richiesta. Ogni API: patch 03xx, build aarch64, collaudo sul POCO con `verifica.py` e con
l'estensione che la usa, poi `mappa_api.py` per aggiornare `api-motore.json`; armv7hl e RPM al
rilascio. Una patch per gruppo di API vicine, per non moltiplicare le build.
