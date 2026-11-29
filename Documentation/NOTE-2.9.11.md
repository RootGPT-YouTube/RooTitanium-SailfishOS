# Changelog e note di rilascio 2.9.11-1

Collaudata sul POCO M4 Pro il 29 nov 2026 (tocchi sintetici + CDP, poi RPM installato):
- en→it e de→it (via inglese), primo paragrafo in ~9 s a motore freddo con i modelli già
  scaricati; Wikipedia «Sailfish OS» intera in ~2 min, la parte visibile per prima.
- Secondo tocco = pagina originale; cambio pagina a metà traduzione; sito React (The Verge)
  senza errori JavaScript dopo la traduzione.
- Motore chiuso dopo 90 s di quiete: il suo processo (~500 MB con una coppia) termina.
- armv7hl: compilato e impacchettato, **non provato su device**.

## Voce per `%changelog` dello spec
Vedi lo spec (2.9.11-1).

## Note della release GitHub (inglese PRIMA, italiano DOPO)

### English
**Translate page**
- **New "Translate page" item in the ⋮ menu.** The page is translated on the phone by
  Bergamot, the same engine Firefox uses: the text of the page never leaves the phone.
  Tap it again to go back to the original page.
- **New "Translation language" section in Settings** (system language by default, 37 languages).
- The translator for a language pair is downloaded once from Mozilla's servers (about
  26 MB per direction). Pages that are not in English are translated through English, so
  they need two translators.
- What you see on screen is translated first; whole paragraphs are translated together,
  links and formatting stay in place; names of products and places in short titles are
  kept as they are.
- The translation engine closes itself after 90 seconds of inactivity, to give the memory
  back to the phone.
- Translation quality is the one of Firefox's translations: good, not perfect.
- armv7hl: built and packaged, not yet tested on an armv7hl phone.

### Italiano
**Traduci pagina**
- **Nuova voce «Traduci pagina» nel menù ⋮.** La pagina viene tradotta sul telefono da
  Bergamot, lo stesso motore di Firefox: il testo della pagina non esce dal telefono.
  Un secondo tocco riporta la pagina originale.
- **Nuova sezione «Lingua di traduzione» nelle Impostazioni** (lingua di sistema di serie,
  37 lingue).
- Il traduttore di una coppia di lingue si scarica una volta sola dai server di Mozilla
  (circa 26 MB per direzione). Le pagine non in inglese passano dall'inglese, quindi ne
  servono due.
- Si traduce prima quello che si vede sullo schermo; i paragrafi vengono tradotti interi,
  link e formattazione restano al loro posto; i nomi di prodotti e luoghi nei titoli brevi
  restano come sono.
- Il motore di traduzione si chiude da solo dopo 90 secondi di inattività, per restituire
  la memoria al telefono.
- La qualità è quella delle traduzioni di Firefox: buona, non perfetta.
- armv7hl: compilato e impacchettato, non ancora provato su un telefono armv7hl.

## Da ricordare al rilascio
- Versione in DUE punti: spec + `appVersion`.
- Il bundle ora contiene `plugins/tls/libqopensslbackend.so` (prima mancava: QtNetwork senza
  https) e `bergamot/` (MPL-2.0, vedi NOTICE.md).
