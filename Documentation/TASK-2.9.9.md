# RooTitanium 2.9.9 — task (aperte il 28 nov 2026 come «3.0»; l'utente ha deciso: si rilascia come 2.9.9)

## #1 Codec non liberi (richiesta di un utente) — ✅ GIÀ PRESENTI, nessun lavoro

Il motore 6.140 è compilato con `-DFEATURE_webengine_proprietary_codecs=ON` su entrambe le
arch (`configure-6.140.sh`, `configure-armv7hl.sh`). Verificato il 28 nov:

- `scratch/qt612/build-{aarch64,armv7hl}/qtwebengine/src/core/Release/*/args.gn`:
  `proprietary_codecs=true`, `ffmpeg_branding="Chrome"`, `rtc_use_h264=true`;
- `libQt6WebEngineCore.so.6.140.0` dentro `harbour-rootitanium-2.9.8-1.aarch64.rpm` contiene i
  decoder FFmpeg H.264, H.265/HEVC, AAC, MP3.

⚠️ **CORREZIONE 29 nov** (screenshot drmsense.netlify.app su POCO e XA2): **HEVC NON è
supportato.** La presenza del decoder HEVC dentro FFmpeg non conta: Chromium non lo usa mai in
software e accetta HEVC (`hvc1`/`hev1`) solo se `enable_platform_hevc` è acceso e c'è un decoder
di piattaforma che lo gestisce. Nel nostro motore non c'è né l'una né l'altra cosa. Utili davvero:
H.264, AAC, MP3 (software), VP9 (anche in hardware via droidmedia), AV1 (software).
Lavoro per averlo: `Documentation/TASK-hevc-droidmedia.md`.

Da fare: solo rispondere (testo sotto). Eventuale prova su device:
`MediaSource.isTypeSupported('video/mp4; codecs="avc1.42E01E"')` via CDP.

## #2 Strisce grigie diagonali con rasterizzazione GPU (segnalazione di un utente, Galaxy S7 edge, SFOS 5.2.0.22)

GPU Mali-T880 (Midgard, Exynos 8890). Con `--disable-gpu-rasterization` la pagina è perfetta.
La riga rosa verticale delle foto c'è anche sul terminale: è un difetto del pannello AMOLED,
non nostro.

Fatto e collaudato sul POCO (28 nov):

- `main.cpp`: `startup-flags.conf` diventa chiave=valore a più righe
  (`readStartupFlag`/`writeStartupFlag`; prima la scrittura troncava tutto e reggeva una
  sola chiave). Dopo `QGuiApplication` (prima del QML, cioè prima che Chromium legga i flag)
  si legge `GL_RENDERER` con un contesto offscreen, UNA volta, e si salva in
  `gpu-renderer=`. `gpu-raster=` (`1`/`0`/assente=automatico). Automatico = spenta se il
  renderer contiene `Mali-T`. Riga nel log: `[rt] GPU "…": rasterizzazione GPU …`.
- `test.qml`: interruttore «Disegna le pagine con la GPU» in Impostazioni → Pagine web,
  attivo al prossimo avvio; dice se è stato spento in automatico.

Collaudo POCO 28 nov: `gpu-renderer=Mali-G57 MC2` rilevato e salvato (avvio regolare, anche
senza cache); CDP `SystemInfo.getInfo` → `rasterization: enabled` in automatico,
`disabled_software` con `gpu-raster=0`; il link del toggle passato dal QML scrive
`gpu-raster=0` conservando le altre chiavi. Non provato su una Mali-T vera (nessuna in casa).
Nota: la GPU di Chromium gira nel processo dell'app, quindi il flag NON compare nella cmdline
dei figli: verificare con CDP.

## #3 Aspetto più bello e animazioni professionali

- ✅ (visto sul POCO 28 nov, tratto 11.5 per pareggiare il bold) logo della HOME: **R∞Titanium** — ∞ in SVG (lemniscata
  larga quanto le «oo», tratto pari al bold, `currentColor` come la R), «Titanium» col
  gradiente acciaio di sempre. `aria-label` resta «RooTitanium».
- ✅ animazioni (28 nov, collaudate sul POCO col dito sintetico rt-tap; fluidità da
  giudicare a mano), tutte solo con «Animazioni fluide» accesa:
  - `component InOut: Behavior`: entrata 340 ms (OutQuint, OutBack per menù e dialoghi),
    uscita 200 ms InCubic; la direzione si capisce da `targetValue` vs `rest`;
  - menù ⋮ da 0.55 dall'angolo della barra + voci in cascata da destra (24 ms l'una);
    menù contestuale da 0.6; dialoghi da 0.7 con rimbalzo;
  - switcher: si apre «uscendo» dalla pagina (1.14→1) e si chiude «entrando»; card dal
    basso in cascata con rimbalzo; ✕ = card che si rimpicciolisce e svanisce, poi closeTab;
  - cambio scheda: pagina 0→1 di opacità e 0.92→1 di scala;
  - fogli: tendine dal fondo, file picker da 1/3 di schermo, barra Trova scorre dalla barra;
  - toast sale e si allarga; `PressHalo` sui pulsanti tondi (alone che cresce, colore del
    tema: prima era bianco anche sul tema chiaro);
  - pagine interne: blocchi a cascata dal basso (35 ms l'uno, max 0,49 s), tessere della
    HOME che saltano fuori (`animCss`).
- ✅ aspetto: menù e menù contestuale arrotondati, `SoftShadow` (anelli semitrasparenti, z −1,
  niente effetti GPU) su menù, dialoghi, card; bordo della scheda attiva non più coperto
  dall'intestazione; tessere HOME con ombra e pressione elastica.
- ✅ pulsante Ricarica ridisegnato (arco di 3/4 + punta a V tracciata, stesso tratto di
  Home/Indietro) e giro di 360° quando lo tocchi.
- L'utente del Galaxy S7 edge (28 nov): «specifico di Google, altre pagine ok; serve più tempo; la decodifica
  hardware funziona». Lo spegnimento automatico su Mali-T resta (Google è la pagina più
  usata); se dalle sue prove esce una causa più stretta, si restringe.

## Risposte da mandare (inglese)

A chi ha chiesto dei codec: Proprietary codecs are already in: RooTitanium's engine (Chromium 140) has been built
with `proprietary_codecs` and the Chrome FFmpeg branding since the move to Qt WebEngine 6.140,
so H.264, AAC and MP3 play in software, on both aarch64 and armv7hl. (Correction, 29 Nov: HEVC/H.265 is NOT supported — Chromium only accepts it with a platform hardware decoder, which RooTitanium does not wire up yet.) VP9 is also
decoded by the phone's hardware where droidmedia supports it.

A chi ha segnalato le strisce: Thanks, not known before. Your S7 edge has a Mali-T880 (Midgard) and Chromium's GPU
rasterisation draws those stripes on it. In the next release RooTitanium turns GPU
rasterisation off by itself on Mali-T GPUs, and there's a new switch in Settings → Web pages
→ "Draw pages with the GPU" for any other phone that shows the same problem. (The pink
vertical line is in the terminal screenshot too, so that one is the panel, not the browser.)
