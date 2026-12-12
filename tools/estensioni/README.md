# Perché un'estensione di Chrome non funziona in RooTitanium?

Strumenti per capirlo, anche per estensioni future. La causa è quasi sempre una sola:
**l'estensione usa un'API di Chrome che il motore (QtWebEngine 6.140 + patch 0313-0316)
non ha**. Nel service worker `chrome.X` è `undefined`; se l'estensione registra un evento
all'avvio (`chrome.X.onY.addListener(...)` in cima al file) lancia
`TypeError: Cannot read properties of undefined (reading 'onY')`, e da lì il worker non
fa più nulla. L'estensione sembra accesa ma è inerte.

Altre cause, più rare:
- **Manifest V2**: il motore carica solo MV3 (`extension_loader.cpp`).
- **Funzione esposta ma non implementata**: c'è in JS, ma fallisce alla chiamata.
- **Chiavi del manifest senza interfaccia** in RooTitanium (`options_ui`, `side_panel`…).

## Strumenti

| file | cosa fa |
|---|---|
| `analizza.py` | **analisi statica** (senza telefono): `analizza.py <ID Web Store|.crx|.zip|cartella>`. Legge manifest e codice (anche impacchettato con webpack: riconosce gli accessi indiretti `x.y.contextMenus.create`) e incrocia con la mappa del motore. `GRAVE` = evento di un'API assente registrato all'avvio → estensione rotta. |
| `classifica.py` | molte estensioni insieme → quali API mancanti ne rompono di più (per scegliere cosa portare nel motore). |
| `verifica.py` | **verifica dal vivo** sul telefono: installa, riavvia ogni estensione con DevTools agganciato prima che parta e riporta eccezioni, `console.error` e se il worker è vivo. `--pulisci` toglie tutto. |
| `sonda/` | estensione con quasi tutti i permessi che elenca le API esposte (`dump.js`). |
| `sonda_dump.py` | legge il dump della sonda via DevTools → `api-esposte.json`. |
| `mappa_api.py` | incrocia `api-esposte.json` con le funzioni registrate nel build → `api-motore.json` (la mappa usata da `analizza.py`). |
| `namespace-chrome.json`, `membri-chrome.json` | namespace e membri delle API di Chrome, dagli schemi dei sorgenti di Chromium (filtrano il rumore). |

## Rigenerare la mappa (dopo una patch che aggiunge API al motore)

1. Copiare `sonda/` in `~/.rootitanium/Extensions/rt-sonda-api` sul telefono ad app chiusa e
   aggiungere `pkcloohhfpnnnhkaibijpkbbhhmmdila` alla kv `ext_on` (oppure installarla dal foglio
   Estensioni come cartella/zip).
2. App lanciata con `QTWEBENGINE_REMOTE_DEBUGGING=9222`, tunnel `ssh -N -L 9222:localhost:9222`.
3. `sonda_dump.py api-esposte.json`
4. `mappa_api.py <build>/src/core/Release/aarch64/gen <sorgenti chromium> api-esposte.json > api-motore.json`

## Stato al 12 dicembre 2026, notte (motore con patch fino alla 0328)

1095 voci esposte, 449 implementate (gruppo C chiuso). Restano «senza implementazione» solo
`clipboard.setImageData` (ChromeOS) e `extension.getBackgroundPage` (MV2).

## Stato al 12 dicembre 2026, notte (motore con patch fino alla 0327)

1073 voci esposte, 437 implementate; «senza implementazione» solo `clipboard.setImageData` (ChromeOS)
e `extension.getBackgroundPage` (MV2). `i18n.detectLanguage` è nel renderer (nota in `mappa_api.py`).

## Stato al 12 dicembre 2026, sera (motore con patch fino alla 0326)

Mappa rigenerata dopo la 0326: 1071 voci esposte, 435 funzioni implementate; «senza
implementazione» restano solo `clipboard.setImageData` (solo ChromeOS), `extension.getBackgroundPage`
(MV2) e `i18n.detectLanguage` (gruppo C). `mappa_api.py` riconosce anche le classi dichiarate con le
nostre macro (`RT_…(Classe, "nome.api", ISTOGRAMMA)`, usate in browsingData e fontSettings) e
`identity.getRedirectURL` (binding JS nel renderer).

## Stato al 12 dicembre 2026 (motore con patch fino alla 0325)

Mappa rigenerata dopo la 0325: 858 voci esposte (prima 708: privacy, cookies, dom e, per la prima
volta, declarativeContent, ora fra i permessi della sonda), 400 funzioni implementate. Correzioni
a `mappa_api.py`:
- le note dei falsi positivi stanno nello script (`NOTE`), non più a mano nella mappa: non si
  perdono a ogni rigenerazione. Vale anche per `dom.openOrClosedShadowRoot` (renderer), le
  `privacy.*.get/set/clear` (`types.ChromeSetting`, registrate a mano) e `declarativeContent`
  (`events.*` del registro di base e costruttori nel renderer);
- la classe di ogni `DECLARE_EXTENSION_FUNCTION` è la più vicina prima della macro. La vecchia
  regex prendeva la prima classe del file e perdeva funzioni vere: `cookies.get`,
  `webNavigation.getFrame`, `management.uninstall` e `system.display.getInfo` risultavano mancanti.

## Stato all'8 dicembre 2026 (motore con patch fino alla 0323)

Mappa rigenerata dopo la 0323: 708 voci esposte, 370 funzioni implementate (+2:
`omnibox.sendSuggestions` e `omnibox.setDefaultSuggestion`); le note dei falsi positivi sono state
riportate a mano sulla mappa nuova (`mappa_api.py` riscrive il file da zero). La sonda dichiara
la chiave `omnibox` (parola chiave «rtsonda»), altrimenti `chrome.omnibox` non le compare.
DuckDuckGo ora parte senza problemi gravi. ⚠️ `chrome.userScripts` (0322) nella mappa non c'è:
compare solo a interruttore «Consenti script utente» acceso, e per la sonda è spento.

## Stato al 7 dicembre 2026 (motore 3.5-2, patch fino alla 0321)

Mappa rigenerata: 691 voci esposte, 368 funzioni implementate. Falsi positivi corretti a mano
in `api-motore.json` (campo `nota`): `commands.getAll` (registrata a mano), `notifications.create`,
`extension.getViews` (renderer), `runtime.connectNative`/`sendNativeMessage` («host not found»):
`mappa_api.py` vede solo le funzioni dei registri generati. Sulle stesse 17 estensioni ne partono
15; restano Tampermonkey (`declarativeContent`) e DuckDuckGo (`omnibox`). Le API mancanti e le
priorità sono in `Documentation/TASK-3.5B.md`.

## Stato al 5 dicembre 2026 (17 estensioni diffuse)

Rotte all'avvio 11 su 17. API mancanti che ne rompono di più: **contextMenus** (9),
**webNavigation** (8), poi downloads, notifications, alcuni membri di tabs (2 ciascuna).
Verificate dal vivo: Malwarebytes (contextMenus/downloads), Privacy Badger e Ghostery
(webNavigation) → stesso errore previsto dall'analisi statica.
