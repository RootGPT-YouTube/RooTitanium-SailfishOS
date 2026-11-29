# Task: `powerEfficient` vero per i codec decodificati da droidmedia (aperta il 29 nov 2026)

Nata dal confronto su drmsense.netlify.app (POCO M4 Pro e Xperia XA2 di un utente): RooTitanium non
mostra mai «Hardware decode», nemmeno per VP9, che sul POCO **è** decodificato dal chip.

## Da dove viene `powerEfficient` in Chromium 140 (letto nel codice, 29 nov)

`third_party/blink/renderer/modules/media_capabilities/media_capabilities.cc`:

- `UseGpuFactoriesForPowerEfficient()` → vero se la feature `kMediaCapabilitiesQueryGpuFactories`
  è accesa (lo è **di default**, `media/base/media_switches.cc:404`), il contesto non è un worker e
  non c'è EME.
- In quel caso `GetGpuFactoriesSupport()` chiede a `Platform::Current()->GetGpuFactories()`
  (`media::GpuVideoAcceleratorFactories`). In QtWebEngine su SailfishOS non c'è un decoder
  accelerato del processo GPU, quindi la risposta è **sempre `false`**.
  Il nostro `DroidVideoDecoder` vive nel renderer (`default_decoder_factory.cc`) e lì non viene
  interpellato.
- L'altra strada (storico `VideoDecodePerfHistory`, che conta i frame con
  `metadata().power_efficient`) serve solo a feature spenta: oggi non viene usata.
- ⚠️ Effetto collaterale da ricordare per HEVC: se `powerEfficient` è falso e il codec **non** è
  «builtin» (HEVC non lo è), `supported` viene forzato a `false`. Quindi per HEVC questo
  aggancio è **indispensabile**, non estetico (vedi `TASK-hevc-droidmedia.md`).

## Misura su YouTube via CDP (POCO, 29 nov, Big Buck Bunny 4K60 `aqz-KE-bpKQ`, m.youtube.com)

Script: `decodingInfo` avvolto da `Page.addScriptToEvaluateOnNewDocument`, registro di
`addSourceBuffer`, dati di YouTube cancellati (`Storage.clearDataForOrigin`) prima di ogni prova.

- YouTube chiama `decodingInfo` per **AV1 e VP9** a ogni risoluzione (18 chiamate); oggi risponde
  `powerEfficient=false` a tutto; `smooth` per VP9 720p60/1080p60 è `false` (storico), per AV1
  `true` (mai riprodotto, valore di default).
- **A (com'è oggi)**: alla 1ª prova YouTube ha scelto **AV1** (`av01.0.00M.08`, software dav1d);
  nelle 6 successive VP9. **B (VP9 forzato `powerEfficient=true`)**: VP9 in 5 prove su 5.
- Con VP9 la decodifica è davvero hardware: nel renderer ci sono i thread `DroidMediaCodec`,
  `CodecLooper` e `CCodecWatchdog`. Renderer al ~85-95% di un core a 720p60 sia in A sia in B
  (stesso codec, quindi nessuna differenza attesa).
- Conclusione: la scelta di AV1 è **occasionale** (sperimentazioni lato server di YouTube?), ma
  quando capita il video va in software. Dichiarare VP9 `powerEfficient` toglie a YouTube il
  motivo di preferire AV1. Guadagno atteso: piccolo nella media, grande nei casi AV1.
- Da rifare dopo la patch: il costo di AV1 in software (la prova «C» del 29 nov ha dato numeri
  sporchi: ~200% sommando due renderer).

## Piano della patch (motore, da costruire INSIEME a HEVC per fare una sola build)

1. `droid_video_decoder.{h,cc}`: nuovo `static bool IsHardwareConfigSupported(VideoCodec,
   VideoCodecProfile, gfx::Size)` = `PlatformSupported()` + `droid_media_codec_is_supported()`
   con `DROID_MEDIA_CODEC_HW_ONLY`, risultato in cache per (codec, profilo, lato lungo
   arrotondato). Nessun elenco cablato: risponde il device. Rispetta `RT_DROIDMEDIA=0`.
2. `media_capabilities.cc`, in `GetGpuFactoriesSupport()`: se `gpu_factories` è nullo, invece di
   `OnGpuFactoriesSupport(callback_id, false, …)` passare `IsHardwareConfigSupported(...)`.
   Patch nuova in `patches-6.140/` (numerazione dopo l'ultima), applicata da `apply-droidmedia.sh`.
3. Nel decoder, sui frame in uscita: `frame->metadata().power_efficient = true` (tiene coerente
   lo storico).
4. Solo VP8/VP9/H.264/HEVC; AV1 resta escluso come oggi.

## Collaudo
- drmsense: badge «Hardware decode» su VP9 (POCO) e, dove il device lo dichiara, su H.264.
- La stessa A/B via CDP senza forzature: `decodingInfo` VP9 deve dire `powerEfficient=true`.
- XA2/armv7hl: il badge comparirà solo se droidmedia funziona anche lì (mai collaudato).
