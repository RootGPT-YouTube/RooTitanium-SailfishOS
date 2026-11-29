# Task: tradurre le pagine web (in coda dal 29 nov 2026, richiesta di un utente)

Stato: **in coda**, niente fatto. Da riprendere dopo HEVC/powerEfficient.

## ⭐ Decisioni dell'utente (29 nov)
- Motore: **Bergamot** (traduzione locale).
- **Niente barra di traduzione.** Una voce nel menù ⋮: **«Traduci pagina»** (en: «Translate page»).
- Nelle **Impostazioni** una voce per scegliere la **lingua di destinazione** della traduzione
  (predefinita: lingua di sistema).
- Le sezioni sotto su barra e servizi in rete restano solo come storia della valutazione.

## Cosa si può prendere da RooTelegram (guardato il 29 nov)
- RooTelegram 4.1 traduce le chat con **`translateText` di TDLib**, cioè coi server di Telegram e
  un account Telegram: **non riusabile** per un browser (niente account, niente TDLib).
- Riusabile invece l'**interfaccia**: la barra «Traduci la chat» sul modello di Telegram per Android
  (commit `b975689`), con la scelta della lingua e l'interruttore per tornare all'originale.
  Stessa logica per una barra «Traduci la pagina».

## Chromium non aiuta
Il traduttore integrato di Chrome (`components/translate`) non è in QtWebEngine: va fatto da noi.

## Strade da valutare (prima una sonda, come sempre)
1. **Bergamot / Firefox Translations** (Mozilla, MPL-2.0): traduzione **sul telefono**, niente
   server, coerente con la linea privacy di RooTitanium. Motore WASM + modelli da ~15-40 MB per
   coppia di lingue, da scaricare a richiesta. Domanda da misurare sul POCO: quanti secondi per
   una pagina media (Wikipedia) e quanta RAM.
2. **Servizio in rete** (LibreTranslate su server scelto dall'utente, DeepL con chiave
   personale): leggero sul telefono, ma il testo della pagina esce dal dispositivo → solo a
   richiesta esplicita e mai di default.
3. Scartato in partenza: usare di nascosto gli endpoint web di Google Translate (termini d'uso,
   privacy).

## Forma probabile
User script che raccoglie i nodi di testo visibili, li manda al traduttore a blocchi e li
sostituisce (tenendo l'originale per il ritorno); barra QML in stile RooTelegram; lingua di
destinazione = lingua di sistema (già rilevata, vedi `win.t`). Attenzione ai siti che riscrivono
il DOM (lezione di `rtYtTapFix`: gli user script invecchiano coi siti).

## ✅ Prova sul PC del 29 nov (prima della sonda sul POCO)

**Motore**: `@browsermt/bergamot-translator` 0.4.9 da npm (MPL-2.0, fermo al 2022): `worker/`
con `bergamot-translator-worker.wasm` (5,2 MB) + glue JS; gira anche in Node (`worker_threads`).
⭐ **Legge i modelli Firefox di oggi**: non serve compilare un WASM nuovo.

**Modelli**: registro `https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json`
(generato ogni notte; `baseUrl` + `files.{model,lexicalShortlist,vocab}.path`).
- 118 coppie, 61 lingue, **tutte da/verso l'inglese** → tra due lingue non inglesi si passa
  dall'inglese (`translateViaPivoting`, due modelli, doppio tempo).
- it→en ed en→it: architettura `base-memory` (quella che Firefox usa su Android), «Release»,
  31,6 MB ciascuno non compressi, **26 MB compressi** (modello + shortlist + vocabolario).
- Formato `intgemm.alphas` → `gemm-precision: int8shiftAlphaAll` (il default del worker).

**Misure sul PC** (5950X, un thread WASM, gemm di ripiego):
| | it→en | en→it |
|---|---|---|
| avvio motore | 98 ms | 96 ms |
| caricamento modello | 251 ms | 249 ms |
| 40 paragrafi di ~25 parole | 1,0 s | 1,2 s |

Qualità buona (es. «Hardware video decoding reduces the battery consumption of the phone»).
⚠️ In modalità `html: true` il motore sposta i tag (`<b></b>` vuoto): tradurre **nodo di testo
per nodo di testo**, non HTML intero.

## Prossimi passi
1. Sonda sul POCO: lo stesso worker dentro RooTitanium (pagina locale), tempo e RAM del renderer
   su una pagina Wikipedia media. Atteso 5-10× più lento del PC → traduzione progressiva
   (prima i paragrafi visibili).
2. Dove tenere i modelli: scaricati alla prima traduzione in `~/.local/share/...` dell'app
   (non nel bundle: 26 MB per direzione), con verifica dello SHA-256 del registro.
3. Voce «Traduci pagina» nel menù ⋮ + «Lingua di traduzione» nelle Impostazioni.
4. Il worker va caricato dentro la pagina (user script) o in una pagina interna nostra: da decidere
   con la sonda (CSP dei siti può bloccare `wasm-eval` → meglio un contesto nostro).

## ✍️ Implementazione scritta il 29 nov (branch `traduzione`, worktree `scratch/wt-traduzione`, NON committata, NON provata sul telefono)

Tenuta fuori da master apposta: la 2.9.10 (codec) resta pulita.

- **C++ (`smoke-test/main.cpp`)**: schema `rtres://` registrato prima di
  `QtWebEngineQuick::initialize()` (Secure|Local|CorsEnabled|FetchApiAllowed|CSPIgnored);
  `RtResHandler` serve `rtres://translator/<file>` da `<bundle>/bergamot/` e
  `rtres://models/<coppia>/<file>` da `~/.local/share/harbour-rootitanium/translations/`
  (nomi filtrati da `rtNomeSicuro`); installato sul profilo in `setupProfile`.
  `rtNative.fetchTranslationFile(url, coppia, nome)` (solo `https://storage.googleapis.com`,
  `QSaveFile`), `translationFileExists`, `removeTranslationPair`, segnali
  `translationFileFetched` / `translationFetchProgress`. Link: `-lQt6Network` (build-smoke).
- **Motore (`smoke-test/bergamot/engine.html`)**: WebEngineView nascosta (Loader in test.qml);
  worker di Mozilla avviato da Blob con wasm e glue passati in memoria (due righe riscritte);
  modelli gunzip con `DecompressionStream`, SHA-256 del modello confrontato col registro;
  canale `console.log("RTTR …")`.
- **QML (`smoke-test/test.qml`)**: voce «Traduci pagina» nel menù ⋮ (icona nuova, pallino
  verde se la pagina è tradotta; ripremuta = pagina originale); sezione Impostazioni
  «Lingua di traduzione» (Lingua di sistema + 37 lingue); lingua della pagina da `<html lang>`
  (assente = inglese); raccolta nodi di testo (visibili prima, max 6000), blocchi da 40 nodi /
  1800 caratteri, sostituzione conservando gli spazi; stato azzerato a ogni caricamento.
- **Bundle**: `assembla-bundle-qt612.py` copia `smoke-test/bergamot/` (5,1 MB, licenza MPL
  inclusa); `NOTICE.md` aggiornato.
- **Verifiche fatte sul PC**: main.cpp compila e linka nel target aarch64; test.qml passa
  `qmlcachegen`; i 4 script iniettati nella pagina sono JS valido.

### Da provare sul POCO
1. `rtres://` funziona (engine.html si carica, «pronto» nel canale).
2. Worker da Blob + WASM nella vista nascosta; tempo di avvio e di caricamento del modello.
3. Scaricamento dei modelli (26 MB) e impronta SHA-256.
4. Wikipedia it → en e en → it: tempo per schermata, RAM del renderer del motore.
5. Pagina senza `lang`, pagina in lingua non supportata, chiusura della scheda a metà.

### Aggiunte del 29 nov sera
- **Lingua delle pagine senza `lang`**: `smoke-test/bergamot/lingua.js` (`rtLingua`, alfabeto +
  parole funzionali per 17 lingue latine; sul PC 14 frasi su 14). Regola in `translatePage`:
  `lang` dichiarato vince; se manca → testo; se è «en» ma il testo dice altro → testo.
- **main.cpp compila anche per armv7hl** (`scratch/qt612/build-armv7hl/smoke-traduzione/`).
- **Installazione di prova**: `scratch/sonde/collaudo-traduzione/installa.sh installa|ripristina|log`
  (copie degli originali in `/home/debugging/2026-11-29-traduzione/`).

## Esito (29 nov 2026, rilasciata nella 2.9.11-1)
⚠️ Corregge quanto scritto sopra su `html: true`: tradurre **nodo per nodo** sul telefono dava
una traduzione cattiva (frasi spezzate ai link: «Sailfish OS» in grassetto → «Os di pesce
vela»). La versione rilasciata traduce **un blocco intero alla volta in `html: true`**
(`smoke-test/bergamot/pagina.js`): al motore va un HTML ridotto a nome del tag + numero, al
ritorno si rimettono i nodi originali. Il tag fuori posto ogni tanto è un difetto estetico
molto minore del senso sbagliato.
- Nomi propri nei blocchi brevi (≤60 caratteri) sostituiti da un numero che il modello copia
  e poi rimessi; nomi = maiuscola a metà frase quasi mai in minuscolo, o 2-3 parole maiuscole
  ripetute (l'unico segnale in tedesco).
- Il bundle non aveva `plugins/tls`: senza, QtNetwork non apre https.
- Il WASM non restituisce memoria (renderer del motore fino a 765 MB con due coppie): il
  motore si distrugge dopo 90 s di quiete.
- Collaudo e numeri in `Documentation/NOTE-2.9.11.md`.
