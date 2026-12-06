# RooTitanium 3.0 — task

Versione «memorabile» decisa dall'utente il 29 nov 2026. Si procede a piccoli passi.

## #1 — Estensioni di Chrome in RooTitanium

**Obiettivo finale (utente):** far funzionare **più estensioni possibili**. Primo caso d'uso: chi
vuole un adblocker installa l'estensione giusta e la mantiene il suo autore, non noi.
Se per arrivarci serve portare nel motore `chrome.scripting` e `chrome.tabs`, **si fa** (utente,
29 nov).

### Cosa c'è già (verificato il 29 nov sul nostro motore 6.140)
- Qt ≥ 6.10 ha l'API ufficiale `QWebEngineExtensionManager` (load/install/unload/uninstall/
  setExtensionEnabled, segnali *Finished), raggiungibile anche dal profilo QML
  (`WebEngineProfile.extensionManager`, REVISION 6.10). I simboli sono esportati dalla nostra
  `libQt6WebEngineCore.so.6.140.0`: **la sonda non richiede di ricompilare il motore**.
- API `chrome.*` compilate nel motore (da `gen/extensions/common/api/api_features.cc` della build
  aarch64): `declarativeNetRequest`, `webRequest` (non bloccante), `storage`, `runtime`, `i18n`,
  `alarms`, `offscreen`, `userScripts`. Aggiunte da Qt: `tabs` (solo la voce di feature),
  `pdfViewerPrivate`, `resourcesPrivate`, …
- Mancano (stanno in `chrome/browser/extensions`, che Qt non compila): `scripting`, `tabs`
  (implementazione), `webNavigation`, `contextMenus`, `webRequestBlocking`.

### Cosa NON è la strada
- **Cromite**: le estensioni le ha sul desktop (è Chrome); su Android la FAQ dice «Does Cromite
  support extensions in Android? No», c'è solo una patch sperimentale (nov 2025) spenta di
  default. Il suo adblock è integrato. Niente da riusare.
- **uBlock Origin classico (MV2)**: vuole `webRequestBlocking`, assente, e Chromium ha dismesso
  MV2. Bersaglio realistico: **uBlock Origin Lite (MV3, declarativeNetRequest)**.

### Piano a piccoli passi
1. **Sonda (in corso, 29 nov):** caricare uBO Lite scompattato con `loadExtension`, sul POCO:
   si carica? parte il service worker? quali API rispondono e quali no? blocca davvero
   (misura via CDP su un sito con pubblicità)?
2. Interfaccia mobile: elenco estensioni nelle Impostazioni, attiva/disattiva, rimuovi;
   pagina opzioni e popup dell'estensione aperti come pagina/foglio (`chrome-extension://`).
3. Installazione: da file `.crx`/`.zip` e, se possibile, dal Chrome Web Store (scarico del CRX
   dall'endpoint di aggiornamento di Google); aggiornamenti.
4. Motore: portare `chrome.scripting` (filtri cosmetici di uBO Lite e molte altre estensioni),
   poi `chrome.tabs`, `webNavigation`, `contextMenus`. Patch al Chromium + build di ore.
5. armv7hl e collaudo XA2.

### Collegate
- `Documentation/TASK-adblock.md` (piano precedente: blocklist di domini nell'interceptor). Se le
  estensioni funzionano, quella diventa al più un ripiego.

### Esito della sonda (29 nov 2026, POCO, motore 6.140, senza ricompilare)
Metodo: copia di prova di `test.qml` (`scratch/sonde/estensioni/test-sonda.qml`), uBlock Origin
Lite 2026.1127.1828 scompattato in `/home/debugging/2026-11-29-estensioni/`, log con DEBUG,
gdb sul telefono + `addr2line` sulla libreria non strippata della build, CDP.

1. ✅ **Caricamento**: `loadExtension` funziona (`loaded=true`, nessun errore).
2. 🔴 **Crash all'attivazione col profilo QML normale.** Stack: `setExtensionEnabled` →
   `ExtensionRegistrar::EnableExtension` → `blocklist_prefs::IsExtensionBlocklisted` →
   `ExtensionPrefs::GetExtensionPref` → `PrefService::GetDict` (SIGSEGV). Causa (letta nel codice):
   il profilo QML nasce in memoria e poi passa al disco; a ogni `setStorageName`/`setDataPath`
   Qt rifà il `PrefService` e **ricrea `ExtensionPrefs`** (`profile_qt.cpp`, SetInstanceForTesting),
   ma `ExtensionRegistrar` tiene il puntatore al vecchio, distrutto (`extension_registrar.cc:60`).
   ✅ Con un profilo creato già su disco (`WebEngineProfilePrototype`, Qt 6.9) l'attivazione
   riesce. Cura vera: patch al motore (il registrar rilegge `ExtensionPrefs`), perché il nostro
   profilo principale passa da memoria a disco apposta (push/notifiche su disco).
3. 🔴 **Il service worker di uBO Lite non parte**: «Uncaught TypeError: Cannot read properties
   of undefined (reading 'onRemoved')» a `background.js:897` = `chrome.permissions` assente.
4. API viste da una pagina dell'estensione: ci sono `runtime`, `storage`,
   `declarativeNetRequest`, `alarms`, `i18n`, `offscreen`, `management`, `tabs` (solo `update`);
   mancano `permissions`, `scripting`, `action`, `webNavigation`, `contextMenus`, `windows`,
   `extension`, `userScripts`.
5. 🔴 **declarativeNetRequest non blocca niente**: i ruleset statici del manifest non vengono
   attivati (`getEnabledRulesets` = `[]`), `updateEnabledRulesets` e `updateDynamicRules` non
   rispondono mai, le richieste a doubleclick/google-analytics passano. Causa probabile (letta nel
   codice, NON ancora provata): Qt non chiama mai
   `extensions::EnsureApiBrowserContextKeyedServiceFactoriesBuilt()`, quindi
   `declarative_net_request::RulesMonitorService` non esiste.

### Prossimi passi (motore, build di ore)
- P1: patch `ExtensionRegistrar`/`ExtensionPrefs` (crash all'attivazione).
- P2: creare i servizi delle API (almeno `RulesMonitorService`) e verificare che i ruleset
  statici si indicizzino al caricamento di un'estensione scompattata; prova con una mini
  estensione nostra a una regola, poi uBO Lite.
- P3: `chrome.permissions` (sblocca il service worker di uBO Lite), poi `scripting`, `action`,
  `tabs` completo.

### Prova con API finte (29 nov, motore attuale, profilo nato su disco)
Copia di prova di uBO Lite (`scratch/sonde/estensioni/ubol-shim/`, mai da distribuire) con un
modulo `rt-shim.js` importato per primo che sostituisce le API mancanti con oggetti finti e annota
cosa viene usato. Esito: **il service worker parte** (compare in DevTools). All'avvio usa
`permissions.onAdded/onRemoved`, `commands.onCommand`, `userScripts.configureWorld/getScripts`,
`declarativeNetRequest.onRuleMatchedDebug` (solo debug).

Inventario statico di tutto `js/` di uBO Lite, confrontato col motore:
- ❌ `scripting`: executeScript, insertCSS, removeCSS, register/unregister/getRegisteredContentScripts
- ⚠️ `tabs`: query, create, reload, sendMessage (c'è solo `update`)
- ❌ `permissions`: getAll, request, onAdded, onRemoved
- ❌ `action`: setIcon, getBadgeText
- ❌ `windows`: create, update
- ❌ `commands`: onCommand
- ⚠️ `userScripts`: compilata, nascosta (in Chrome va attivata dall'utente)
- ✅ runtime, storage, alarms, offscreen, declarativeNetRequest

→ P3 = `permissions` + `scripting` + `tabs` completo + `action` (anche solo icona/badge) +
`windows`/`commands` minimi. Il popup (`popup.html`) oggi resta vuoto: dipende da `tabs.query`.

### ✅ P1+P2 fatti: patch 0313 (29 nov sera, commit 327dff3)
Sei difetti di QtWebEngine, trovati uno dopo l'altro sul POCO (gdb + righe di diagnostica
temporanee, poi tolte):
1. `ExtensionPrefs` ricreato al cambio di PrefService → SIGSEGV all'attivazione (profilo QML).
2. `RulesMonitorService`/`WebRequestAPI` mai registrati (e registrarli PRIMA di
   `ExtensionsBrowserClient::Init()` = CHECK su `ExtensionsAPIClient`, SIGTRAP all'avvio).
3. Qt non chiama `CreateBrowserContextServices`: i servizi nascevano dopo il caricamento delle
   estensioni e non ne vedevano i ruleset → creati in `ProfileQt` insieme al profilo.
4. La rete non passava dal proxy di WebRequest → `WillCreateURLLoaderFactory` lo inserisce.
5. Il loader di Qt non indicizzava i ruleset → niente checksum → `kErrorChecksumNotFound`.
6. `ExtensionsClientQt::IsBlocklistUpdateURL` = sempre `true` → `HideRequest` nascondeva alle
   estensioni OGNI richiesta (`blk=1` nella diagnostica).

**Collaudo (POCO, profilo normale, aarch64):**
- mini estensione MV3 a una regola: doubleclick BLOCCATO, google-analytics e Wikipedia passano.
- **uBlock Origin Lite 2026.1127.1828 non modificato**: attivazione ~24 s la prima volta
  (indicizza 13,5 MB di regole in `_metadata/`); Facebook, Criteo, Taboola BLOCCATI;
  doubleclick/googlesyndication/google-analytics/googletagmanager REINDIRIZZATI ai suoi script
  sostitutivi (`web_accessible_resources/…`, visto via CDP), come in Chrome; Wikipedia passa.
  Il suo service worker cade ancora su `chrome.permissions` (P3), quindi niente popup né
  impostazioni, ma il blocco di rete con i ruleset di default funziona già.

### P3 in corso: patch 0314 (WIP, 29-30 nov) — `permissions`, `commands`, `scripting`, ID delle schede
(file: `0314-rootitanium-estensioni-api-WIP.patch`, rinominata il 30 nov da `…-permissions-WIP`)
Strada scelta: NON portare chrome/browser/extensions/api/* (trascina ExtensionService, Browser,
TabStripModel…) ma scrivere versioni ridotte nello strato di Qt, come Qt fa già per `tabs.update`:
schema in `qtwebengine/common/extensions/api/` (+ `schema.gni`), feature in
`extensions/common/api/_webengine_api_features.json`, funzioni in
`qtwebengine/browser/extensions/api/<api>/<api>_api.{h,cc}` (classi `<Api><Funzione>Function`,
registrate da sole da `function_registration`) + `source_set` e dep in quel BUILD.gn.
- Fatto: `permissions` (getAll/contains dai permessi attivi; request concede solo il già attivo;
  remove = false; eventi onAdded/onRemoved) e feature `commands` (schema già nel motore; tolta
  la dipendenza `manifest:commands`, le feature di manifest di Chrome non sono caricate).
  Build ok (5 min, con rigenerazione GN), simboli presenti.
- Collaudo a metà: uBO Lite vero si attiva SENZA errori dell'estensione (prima: onRemoved), app
  stabile 30 s. ⚠️ Aprendo `chrome-extension://…/dashboard.html` l'app si chiude (connessione
  DevTools resettata, processo sparito); sotto gdb invece NON crasha ma CDP non risponde più
  (thread principale fermo nel ciclo d'attesa, SIGINT). Da capire domani: guardare il processo
  renderer della pagina dell'estensione (crash del renderer? `type=renderer` con gdb attaccato a
  quello, non al browser), e se dipende da permissions.getAll o dal service worker che si sveglia.
- **30 nov — crash risolto.** Era il processo PRINCIPALE (audit: `ANOM_ABEND … sig=11`), non il
  renderer. Metodo: core dump (il `core_pattern` di sistema scrive in `/var/cache/core-dumps`, di
  root 700 → il core dell'app non si salva; puntato per la prova su `/home/debugging/…` e poi
  rimesso), frame pointer risaliti a mano in gdb sul telefono, `addr2line` sul PC con la lib non
  strippata. Pila: `DeclarativeNetRequestUpdateSessionRulesFunction::Run()` ← service worker.
  Causa: `ExtensionsBrowserClientQt::GetSafeBrowsingDelegate()` = `nullptr`, che Chromium usa
  senza controllo (anche `updateDynamicRules`, `executeScript`, webRequest). Cura: delegato base
  (non fa nulla) in un `base::NoDestructor`.
- **30 nov — `chrome.i18n` vuoto.** Dashboard aperta ma piena di «_»: `getMessage()` restituiva
  "" anche per `@@extension_id`. Qt non registra mai `mojom::RendererHost`
  (`RendererStartupHelper::BindForRenderer`), da cui passa `GetMessageBundle`: il renderer riceve
  una mappa vuota e la mette in cache per tutto il processo. Cura: registrarlo per processo
  (`ExposeInterfacesToRenderer`) e per frame, come fa app_shell. Il service worker intanto
  risponde bene (`getOptionsPageData`: 8 ruleset attivi, ita-0 compreso).
  ✅ Collaudato: `getMessage()` pieno, dashboard con 1429 caratteri di testo.
- **30 nov — «Extension context invalidated» un avvio sì e uno no.** Non è il motore: è uBO
  Lite. `start()` del suo service worker fallisce, lui salva `goodStart=false` e chiama
  `runtime.reload()` UNA volta (uBOL-home#199); all'avvio dopo fallisce di nuovo ma non ricarica.
  La ricarica invalida i contesti delle pagine aperte (le API privilegiate restano visibili,
  `runtime.id` = undefined, ogni chiamata lancia). Errore letto con
  `runtime.sendMessage({what:"getConsoleOutput"})` dalla dashboard in un giro «buono»:
  `TypeError: Cannot read properties of undefined (reading 'getRegisteredContentScripts')`
  → manca **`chrome.scripting`**: è il prossimo pezzo di P3.
- **30 nov — `chrome.scripting` ✅.** Lo `scripting_api` di Chrome
  (`chrome/browser/extensions/api/scripting/`) dipende SOLO da `//extensions`: copiato quasi
  identico in `qtwebengine/browser/extensions/api/scripting/` + `scripting.idl` nello schema Qt.
  Serve `schema_include_rules = "extensions/common/api:extensions::api::%(namespace)s"` nei tre
  target Qt (senza: `Cannot resolve type extensionTypes.RunAt`). Il permesso `scripting` era già
  registrato (Qt carica i permessi di Chrome). uBO Lite: console vuota, 4 content script
  registrati, dashboard stabile a ogni avvio (niente più ricarica a giorni alterni).
- **30 nov — ID delle schede ✅.** Qt non ha schede: `ExtensionWebContentsObserverQt` (già su ogni
  WebContents delle viste) ora dà un ID progressivo e tiene la mappa ID → WebContents + uno
  `ScriptExecutor`; sono «schede» le WebContents con view type `kInvalid`/`kTabContents` (non le
  pagine nascoste delle estensioni); finestra unica = 1. Collegati `IsValidTabId`,
  `GetScriptExecutorForTab`, `GetTabAndWindowIdForWebContents` (anche `tabId` di webRequest) e
  `MessagingDelegateQt::MaybeGetTabInfo`/`GetWebContentsByTabId` (= `sender.tab`, prima assente:
  uBO Lite passava `tabId=false`). Collaudo: `executeScript`/`insertCSS` sulla scheda 1 con
  ilmeteo.it ok; il content script di uBO Lite chiede `insertCSS` (80 caratteri) e va a buon fine.
- **30 nov — script registrati persistenti ✅.** `dynamic_user_scripts_store()` di Qt = nullptr →
  gli script di `registerContentScripts` vivevano in memoria: dopo ogni avvio NIENTE content
  script finché il service worker non si svegliava. Ora uno `StateStore` (SCRIPTS) in
  `<profilo>/Extension Scripts`, creato alla prima richiesta (il profilo QML nasce in memoria:
  percorso vuoto finché non passa su disco; in incognito niente store). Al riavvio i contesti
  isolated di uBO Lite ci sono subito. ⚠️ Collaudo: la preferenza `persistent_script_url_patterns`
  finisce in `user_prefs.json` con ~10 s di ritardo: chiudere l'app con un segnale subito dopo la
  registrazione la perde (in uso normale non succede; al più il worker la riscrive).
- Strumenti di collaudo (scratchpad, da rifare se serve): CDP a livello browser per il service
  worker (`Target.attachToTarget` flatten: `/json` non lo elenca), `Runtime.enable` sulla pagina
  per vedere i contesti isolated delle estensioni; il worker vive ~30 s dopo l'ultimo evento.
- **30 nov — `tabs` e `action` ✅.**
  - Registro delle schede nello strato Chromium (`qtwebengine/browser/extensions/api/tabs/
    tab_registry.{h,cc}`): `//content/browser` non è visibile da `//qtwebengine`, quindi niente
    `WebContentsImpl::GetAllWebContents()`; l'observer di Qt registra/toglie le WebContents.
    L'ID SOPRAVVIVE allo scarto della scheda (RooTitanium scarta dopo 60 s in background e Qt
    ricrea la WebContents in `WebContentsAdapter::discard()`: lì si riassegna l'ID). Collaudato.
  - `tabs.json` di Qt: `get/query/reload/sendMessage/connect/create/update` ed eventi
    `onCreated/onUpdated/onActivated/onRemoved` presi da Chrome (gli eventi NON sono ancora
    emessi); `Tab` resta quello ridotto di Qt. `query` filtra active/index/status/title/url/
    windowId (finestra unica = 1); url/title nascosti senza permesso `tabs` o sull'host (tranne
    le pagine dell'estensione stessa), come Chrome. `update` accetta `tabId` (prima: solo la
    scheda del mittente). `create` apre la scheda via `OpenURL(NEW_FOREGROUND_TAB)` →
    `createWindow` → QML; ⚠️ restituisce `undefined` perché RooTitanium crea la vista in modo
    asincrono (la scheda però si apre).
  - `tabs.sendMessage/connect`: in Chrome li fa il renderer con `TabsHooksDelegate`
    (`chrome/renderer`, non compilato in Qt) → copiato in `src/core/renderer/extensions/` e
    registrato in `ExtensionsRendererAPIProviderQt::AddBindingsSystemHooks`. Collaudato con un
    listener iniettato via executeScript.
  - `action`: schema di Chrome con `implemented_in` puntato su Qt; tutte le 16 funzioni (la
    registrazione automatica le vuole tutte) su `ExtensionAction` di `//extensions`: titolo,
    badge (testo/colori), popup, enable/disable/isEnabled per scheda; `setIcon` accettata
    senza effetto (niente barra), `openPopup` = errore (il popup lo aprirà l'interfaccia di
    RooTitanium da `QWebEngineExtensionInfo::actionPopupUrl`), `getUserSettings` = sul toolbar.
- **30 nov — interfaccia in RooTitanium ✅** (`smoke-test/test.qml`, decisione utente: voce nel
  menù ⋮ + foglio dal basso come i `<select>`).
  - Menù ⋮ → «Estensioni» (icona puzzle): elenco (componenti di Qt nascosti: visore PDF,
    Hangouts), interruttore acceso/spento, tocco = pannello dell'estensione, pressione lunga =
    rimuovi (con conferma), «＋ Aggiungi estensione (.zip)…» col selettore di file dell'app
    (ora anche a callback: `openFilePickerFor`). Installazione con `installExtension`: Qt la
    copia nella cartella del profilo (`~/.rootitanium/Extensions`), mai nella home.
  - Avvio: Qt cerca le installate nel costruttore di `ExtensionManager`, quando il profilo QML
    è ancora in memoria (percorso vuoto → elencava la CARTELLA CORRENTE, `/home/rootitanium`,
    provando a caricarne le sottocartelle): protetto nel motore; le carica il QML appena
    `installPath` è valido. ⚠️ `FolderListModel` con folder vuoto parte dalla cartella di lavoro.
  - Qt carica le estensioni sempre spente: quali accendere lo ricorda il QML (kv `ext_on`).
  - Pannello: `WebEngineView` sul profilo normale in un foglio al 75%, zoom come le schede
    (`wantZoom`), si chiude con `window.close()`, «Chiudi», tocco fuori o cambio di scheda; i suoi
    link «nuova scheda» aprono una scheda vera. Il motore NON lo conta come scheda (riconosciuto
    dall'URL = popup dell'azione) → `tabs.query({active})` del pannello trova la pagina.
  - Motore, nello stesso giro: `runtime.openOptionsPage` (Qt rispondeva sempre false) → apre le
    opzioni in una nuova scheda; lingua delle estensioni (`extension_l10n_util::SetProcessLocale`
    mai chiamato da Qt → tutto in inglese); ⭐ SIGSEGV ALLA CHIUSURA dell'app (c'era dalla 0313):
    `WebRequestAPI::Shutdown()` chiede `WebRequestEventRouter::Get()`, mai nato sul profilo senza
    uso (incognito) e non creabile durante lo spegnimento → nullptr. Ora il router nasce col
    profilo. Lo nascondeva il fatto che nei collaudi chiudevo l'app con un segnale.
  - Collaudo POCO (tocchi sintetici): installazione di uBO Lite da zip, pannello in italiano su
    ilmeteo.it con la scheda giusta, «Apri il cruscotto» → scheda nuova, riavvio = ancora
    installata e accesa, accesa: Facebook/Criteo BLOCCATI, spenta: passano; chiusura col gesto
    senza crash.
- **30 nov — ⭐ eventi dei service worker ✅.** Qt registrava per i worker solo
  `mojom::ServiceWorkerHost`; il worker chiede ANCHE `EventRouter` e `RendererHost` al suo
  registro (`ServiceWorkerData::GetEventRouter/GetRendererHost`) → NESSUN `addListener` di un
  service worker arrivava al browser (`ExtensionHasEventListener` = 0, visto con righe di log
  temporanee): `tabs.on*`, `alarms.onAlarm`, `runtime.onInstalled`, `storage.onChanged`… mai
  consegnati, e niente risveglio del worker per evento. Registrati in
  `RegisterAssociatedInterfaceBindersForServiceWorker`; anche `chrome.i18n` nel worker ora va.
- **30 nov — `tabs.on*` ✅** dal registro delle schede (`NotifyCreated/Updated/Activated/
  Removed`, per estensione con url/title secondo i permessi): l'observer di Qt li genera da
  `DidStartLoading/DidStopLoading/PrimaryPageChanged/TitleWasSet/OnVisibilityChanged` e alla
  distruzione; lo scarto della scheda NON manda onRemoved (`BeginReplace/EndReplace`). Ordine
  come Chrome (onCreated prima di tutto: onActivated posticipato, onUpdated trattenuti finché
  onCreated non è partito). Collaudato: crea → onCreated/onActivated/onUpdated(url,title,
  complete), chiusura dall'elenco schede → onActivated della rimasta + onRemoved.
- **30 nov — `windows` ✅** a finestra unica (id 1, schermo intero): get/getCurrent/
  getLastFocused/getAll (con `populate`), create = URL in nuove schede, update = nessun
  effetto, remove = errore.
- QML: la vista del pannello ora nasce solo a pannello aperto (`Loader`): chiusa, su
  about:blank, risultava una scheda in più a `tabs.query`.
- ✅ 30 nov 2026: RPM 3.0-1 (aarch64 + armv7hl) con 0313+0314 e la voce «Estensioni»; motore aarch64 nell'RPM identico a quello collaudato. Lacune note: tabs.create restituisce undefined, primo onUpdated «loading» soppresso, action.setIcon senza effetto, action.openPopup dà errore. armv7hl non ancora provata su un telefono.
- ✅ 30 nov 2026 sera: RPM 3.0-2 (stesso motore). Installazione dal Chrome Web Store: sulle
  pagine `/detail/…/<ID>` un pulsante «Aggiungi a RooTitanium» (user script `rtWebStore`,
  canale `__rtext:<ID>`); `rtNative.fetchStoreExtension` scarica il `.crx` dall'indirizzo
  degli aggiornamenti di Chrome e ne toglie l'intestazione CRX2/CRX3, perché l'installatore di
  Qt accetta solo `.zip` o cartelle (`extension_installer.cpp`). Stessa cosa per un `.crx`
  scelto dal selettore (`crxToZip`). Nel foglio: Apri il Chrome Web Store (in Versione
  desktop), Installa da un link del Web Store, Aggiungi da un file (.zip o .crx). L'ID
  dell'estensione installata è generato da Qt dal percorso, non è quello del Web Store.

## 5 dic 2026 — patch 0316: permessi di uBO Lite e Proton Pass sulle pagine interne

Due segnalazioni dell'utente, riprodotte sul POCO via CDP e corrette nel motore
(`patches-6.140/0316-rootitanium-estensioni-permessi-pagine-interne.patch`).

1. **uBO Lite: la modalità di filtraggio non cambia.** «Ottimale»/«Completa» (dashboard)
   e il cursore per sito (popup) chiedono `permissions.request({origins:[...]})`. La nostra
   `Contiene()` (0314) leggeva il pattern con tutti gli schemi di
   `kValidHostPermissionSchemes`, `chrome://` e `file://` compresi, mentre `<all_urls>`
   concesso non li ha → `false` anche a permesso attivo, e uBO Lite tornava a «Base».
   Ora si filtrano gli schemi come `UnpackOriginPermissions` di Chrome. Restano senza
   finestra di consenso le richieste di permessi davvero NON concessi (rispondono false).
2. **Proton Pass: Impostazioni non si aprono.** «Terminating extension renderer for bad
   IPC message, reason 16» (`EMF_INVALID_EXTENSION_ID_FOR_CONTENT_SCRIPT`). Le pagine
   interne nascono da `loadHtml` = URL `data:` con base `https://settings.local/`: il
   renderer inietta i content script che combaciano con la BASE, lo
   `ScriptInjectionTracker` guardava l'URL `data:` e non se li aspettava; al primo
   messaggio di Proton Pass il renderer veniva ucciso (2 volte, poi la ricarica si arrende).
   Ora il tracker usa `GetBaseURLForDataURL()` per le navigazioni `data:`.

Collaudo POCO (solo aarch64, libQt6WebEngineCore sostituita a mano): Impostazioni aperte e
reattive con Proton Pass acceso (content script di Proton e uBOL presenti, 0 bad IPC);
`request(<all_urls>)` e `request(*://*.example.com/*)` = true, «Ottimale» resta dopo la
ricarica; blocco intatto (Criteo, Taboola, Facebook bloccati; gpt.js reindirizzato).

## 5 dic 2026 — perché le estensioni non partono: strumenti in `tools/estensioni/`

Segnalazione utente: Malwarebytes, Privacy Badger, Ghostery non funzionano. Cercato il
pattern generale e costruito uno strumento riutilizzabile (vedi `tools/estensioni/README.md`):
sonda delle API esposte + mappa delle implementazioni + analisi statica + verifica dal vivo.
Causa comune: API assenti nel motore, con un evento registrato all'avvio del service worker.
Verificato dal vivo sul POCO: Malwarebytes `addListener` su `undefined` (contextMenus/
downloads), Privacy Badger e Ghostery `webNavigation` undefined (Ghostery: worker morto).
Su 17 estensioni diffuse ne partono 6; `contextMenus` (9) e `webNavigation` (8) sono le due
API che sbloccherebbero di più. Lacune trovate anche in `tabs`: `remove`, `captureVisibleTab`,
`onReplaced`, `getCurrent`, `detectLanguage`.

## 5 dic 2026 — patch 0317: webNavigation, contextMenus, storage.sync

Dalla classifica di `tools/estensioni/` (contextMenus 9, webNavigation 8 estensioni rotte).
- `webNavigation`: `chrome/browser/extensions/api/web_navigation` copiato in
  `qtwebengine/browser/extensions/api/web_navigation`, ID schede da `tab_registry`, router senza
  TabStripModel (onCreatedNavigationTarget al giro successivo), osservatore creato in
  `ExtensionWebContentsObserverQt::CreateForWebContents` che ignora le pagine nascoste delle
  estensioni; `WebNavigationAPI` registrato in browser_main_parts e creato in profile_qt.
- `contextMenus`: implementazione nostra (`context_menus_api.cc`): create/update/remove/removeAll
  con gli errori di Chrome, voci su disco (`~/.rootitanium/Extension Menus/<id>.json`, le MV3 le
  creano solo in onInstalled), menù disegnato dall'app: `rtmenus_query(json)` → voci adatte
  (contesti page/link/image/video/audio/selection/editable, documentUrlPatterns,
  targetUrlPatterns, %s) e `rtmenus_click` → `contextMenus.onClicked` (+ evento interno degli
  onclick MV2), checkbox/radio aggiornati. In test.qml: voci in fondo al menù della pressione
  lunga e, per la selezione touch, dopo aver chiesto il testo alla pagina.
- `storage.sync`: `LocalValueStoreCache` con namespace SYNC (quote di sync) registrata da
  `ExtensionsAPIClientQt::AddAdditionalValueStoreCaches`.
- `tabs.onReplaced` nello schema (mai inviato: lo scarto tiene l'ID).

Collaudo POCO (aarch64): eventi webNavigation in ordine con tabId/frameId, getAllFrames ok;
contextMenus create/duplicato/senza id come Chrome, file salvati (anche Ghostery e Malwarebytes
creano le loro voci); verifica dal vivo: Malwarebytes, Privacy Badger, Ghostery, Dark Reader,
Bitwarden col service worker vivo (prima 3 morte). Classifica statica 17 estensioni: 12 partono
(prima 6). Resta da provare A MANO il menù della pressione lunga. Mancano ancora: downloads,
notifications, extension, declarativeContent, omnibox.

## 6 dic 2026 — patch 0318: chrome.extension, chrome.notifications

La classifica statica dava omnibox e declarativeContent come bloccanti (DuckDuckGo, Tampermonkey):
falso allarme, entrambe controllano prima che l'API esista. Verifica dal vivo (`verifica.py`) sulle 5
rotte: Tampermonkey cadeva su `chrome.extension` (inIncognitoContext, isAllowedFileSchemeAccess),
1Password e Bitwarden su `chrome.notifications`; DuckDuckGo e Malwarebytes partivano già.
- `chrome.extension`: schema e feature copiati da Chrome; tre funzioni lato browser
  (`qtwebengine/browser/extensions/api/extension/`); il resto lo fa l'`ExtensionHooksDelegate` di
  Chrome, copiato in `src/core/renderer/extensions/` e registrato come quello di tabs.
- `chrome.notifications`: create/update/clear/getAll/getPermissionLevel nostre; la notifica è un
  `UserNotificationController` come quelle dei siti (`src/core/extensions/rt_extension_notifications.cpp`),
  l'app la riceve da presentNotification con origine `chrome-extension://<id>/` e mostra il nome
  dell'estensione. Tocco → onClicked; chiusura dell'utente → onClosed(true); clear → onClosed(false).
  Icona: PNG dell'estensione o data: base64; pulsanti, elenchi e avanzamento non hanno equivalente.
- In `main.cpp`: il tocco su una notifica di un'estensione non apre più l'origine
  `chrome-extension://…` (diventava una scheda d'errore), né subito né ad app riavviata.
- Crash trovato strada facendo: con Tampermonkey vivo (documenti `offscreen.html`) l'app moriva
  ~1 min dopo l'avvio, SIGSEGV in `RenderWidgetHostViewQt::Hide()` da
  `CreateSpeculativeRenderFrame`: Hide/IsShowing non controllavano il delegate (Show sì).
  Prova di controllo col motore 3.2-3: viva oltre 6 min (le estensioni morivano prima di arrivarci).

Collaudo POCO (aarch64): le 5 partono col worker vivo e senza eccezioni (Tampermonkey: solo log su
getAcceptLanguages e storage.managed); notifica in lipstick, `clear` → onClosed(false), tocco VERO sul
banner (rt-tap) → onClicked + onClosed(true), nessuna scheda d'errore; app viva 4,5 min con 12
estensioni. armv7hl da compilare al rilascio. Restano: `downloads` (nessuna delle 17 rotta per
questo), `i18n.getAcceptLanguages` undefined, `storage.managed`, «Failed to create API on Chrome
object» nel log (c'era già con la 3.2-3: quel ramo fa `return` e salta le API successive).
