# Task 3.8 — selezione del testo e barra delle schede (22/12/2026)

Richieste degli utenti del 20-21 dicembre:

1. **Cerca sulla selezione** col motore scelto nelle Impostazioni.
2. **Pallini della selezione** difficili da riprendere; il menù non deve coprirli;
   una **lente** mentre si trascina, come in SailfishOS e RooTelegram.
3. **Barra delle schede** sotto la barra degli indirizzi, **gruppi di schede** con
   un nome, **swipe sulla barra degli indirizzi** per cambiare scheda (stile
   Vivaldi). Tutto **opzionale e spento di default** (decisione utente).

Nessuna patch del motore: QML (`smoke-test/test.qml`) più un filtro di eventi in
`smoke-test/main.cpp`. Il QML funziona anche col binario vecchio (tutte le chiamate
nuove a `rtNative` sono protette), ma l'aggancio allargato e la lente vogliono il
binario nuovo.

## 1. Cerca

Voce «Cerca» nel menù della selezione touch (quando Chromium offre Copia) e nel
menù di longpress quando c'è testo selezionato. Apre una scheda nuova, nello stesso
gruppo, con `searchUrl()` (motore delle Impostazioni). Il testo: quello del
longpress se c'è, altrimenti `runJavaScript` (anche dentro input e textarea, che
`getSelection()` non vede); se la pagina non risponde (iframe di un altro sito),
Copia e lettura degli appunti dopo 200 ms. Spazi compressi, al più 400 caratteri.

## 2. Pallini, menù, lente

**Perché i pallini sfuggono** (dai sorgenti, `ui/touch_selection/touch_handle.cc`):
Chromium aggancia il pallino se il dito cade nel rettangolo dell'immagine (24x24 px
della view, ~1,6 mm sul POCO) allargato di `clamp(touchMajor, 1, 36) / 2`, e
**rifiuta sempre** i tocchi sopra il bordo alto del pallino. `touchMajor` viene da
`QEventPoint::ellipseDiameters()`, mai misurato su SailfishOS: se vale 0 la
tolleranza è mezzo pixel.

**Cura: aggancio allargato** (`NativeHelper::eventFilter` in main.cpp, installato
sulla finestra). Il QML manda i rettangoli dei pallini visibili
(`setTouchHandleRects`, coordinate di finestra) con una zona di presa di `26*u` px
ai lati e sotto, 4 px sopra (lì c'è la riga di testo). Un dito che scende nella
zona viene spostato sul punto più vicino del pallino e **tutto il resto di quel
tocco** viene spostato dello stesso scarto: il pallino segue il dito senza salti
(Chromium calcola lui l'offset al press). I punti si staccano con
`QMutableEventPoint::detach` prima di cambiarli: lo stato persistente del
dispositivo resta quello vero. Non si sposta mai un tocco fuori dalla pagina o
sopra il menù della selezione (rettangoli `page` e `avoid` mandati dal QML).

Effetto collaterale accettato: un tocco secco vicino a un pallino diventa un tocco
sul pallino (Chromium mostra/nasconde il menù invece di sciogliere la selezione).

**Menù della selezione**: non più l'elenco verticale (5 × 58*u, finiva sui pallini)
ma una barra orizzontale compatta («Copia | Cerca | Taglia | Incolla | Seleziona
tutto»; le voci delle estensioni sotto «Altro ›», che apre l'elenco). Il posto si
sceglie fra: sopra la selezione, sotto i pallini, in cima alla pagina, in fondo; si
scarta ogni posto che copre un pallino o la sua zona di presa, usando i rettangoli
veri del `touchHandleDelegate`.

**Lente**: `handleDrag(active, x, y)` di main.cpp (solo quando il dito si muove,
così un tocco secco non la fa lampeggiare) → `ShaderEffectSource` della
WebEngineView, ingrandimento 1,8×, centrata alla x del dito sulla riga sopra il
pallino, disegnata sopra la riga (o sotto il dito se in cima non c'è posto).
Interruttore «Lente sulla selezione», acceso di default.

## 3. Schede e gruppi

Nelle Impostazioni stanno tutti in un'unica sezione, «Barra degli indirizzi e schede»
(richiesta utente 22 dic): barra in basso, nascondi scorrendo, swipe sulla barra,
barra delle schede, gruppi.

**Riapri le schede all'avvio** (spenta di default): è la vecchia «Chiudi tutte le
schede all'uscita» della sezione Privacy, spostata qui e detta in positivo (stessa
chiave `set_closetabs`, invertita: chi l'aveva cambiata non perde la scelta).
Accesa: tornano le schede http(s) non anonime, ognuna nel suo gruppo, coi nomi dei
gruppi. Spenta: si chiudono le schede e i gruppi ripartono dal solo «Generale»
(prima la scheda nuova finiva nel primo gruppo rimasto in elenco).

- **Barra delle schede** (`cfgTabStrip`, kv `set_tabstrip`, spenta): sempre subito
  sotto la barra degli indirizzi, che stia in alto o in basso; con la barra in
  basso l'auto-hide le porta giù insieme. Sparisce con la tastiera aperta.
  Tocco = passa, ✕ solo sulla scheda attiva (come Vivaldi), + = nuova scheda nel
  gruppo, long press = Chiudi / Sposta nel gruppo.
- **Gruppi** (`cfgTabGroups`, kv `set_tabgroups`, spenti; riga visibile solo con la
  barra accesa): seconda fila col nome e il numero di schede. Tocco = torna alla
  scheda del gruppo usata più di recente (ruolo `seen`), + = nuovo gruppo (chiede il
  nome), long press = Nuova scheda / Rinomina / Chiudi il gruppo e le sue schede.
  Dati: ruolo `grp` di ogni scheda, gruppi in kv `tab_groups`, gruppo delle schede
  della sessione in `session_tabgrp` accanto a `session_tabs`. I gruppi senza
  schede si tolgono da soli; ne resta sempre almeno uno («Generale»).
- **Swipe sulla barra degli indirizzi** (`cfgUrlSwipe`, kv `set_urlswipe`, spento):
  oltre 70*u px passa alla scheda accanto nell'ordine della barra delle schede
  (stesso gruppo se i gruppi sono accesi); la pillola segue il dito. Funziona anche
  senza la barra delle schede.

Correzione trovata strada facendo: chiudere una scheda **prima** di quella attiva
(dallo switcher) faceva passare in primo piano la vicina, perché l'indice non
scalava. Ora scala.

## Collaudo fatto (sul PC)

Il QML è stato caricato con PySide6 6.12.1 (QtWebEngine incluso) in offscreen:
compila senza errori, e una sequenza di prove ha verificato gruppi, cambio gruppo,
swipe, menù di gruppo, chiusura di un gruppo, «Cerca» (scheda nuova con l'URL di
DuckDuckGo), lente (la ShaderEffectSource cattura davvero la pagina) e posizione
della barra di selezione (sotto i pallini con la selezione in cima, sopra la
selezione altrove). Script di prova nello scratchpad della sessione, non conservati.

## Collaudo sul POCO (22 dic, tocchi veri con rt-tap)

Con la barra in basso e in alto: barra delle schede e gruppi compaiono nel posto
giusto, tocco, ✕, +, swipe sulla barra degli indirizzi (senza aprire la tastiera),
nuovo gruppo col nome scritto dalla tastiera di sistema, sposta nel gruppo,
rinomina, chiudi gruppo, ritorno all'ultima scheda del gruppo, menù sotto/sopra la
barra, nascondi scorrendo (barra e schede spariscono insieme), barra delle schede
nascosta a tastiera aperta. Riapri le schede: Esci + riavvio ritrova schede e
gruppi; spenta, si riparte dalla sola Home. Selezione e «Cerca» provati dall'utente.

## Da collaudare sul telefono

- compilare il binario (main.cpp) e verificare che l'aggancio allargato funzioni
  col dito vero, e che non disturbi lo scorrimento vicino ai pallini;
- la lente su GPU vera (sul PC era raster software);
- barra delle schede con la tastiera di sistema (maliit) e con la barra in basso +
  auto-hide.
