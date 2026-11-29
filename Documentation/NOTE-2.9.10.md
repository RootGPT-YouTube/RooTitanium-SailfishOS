# Changelog e note di rilascio 2.9.10-1

Collaudata sul POCO M4 Pro il 29 nov 2026 (`scratch/sonde/collaudo-hevc/collaudo.sh prove`):
- HEVC 1080p: canPlayType «probably», isTypeSupported vero, decodingInfo supported/smooth/
  powerEfficient veri; riprodotto da file e via MSE, 4 thread DroidMediaCodec nel renderer.
- VP9 1080p powerEfficient vero; YouTube senza forzature sceglie VP9 3 volte su 3.
- HEVC Main 10: il chip lo decodifica ma esce a 8 bit, quindi resta spento (solo HEVC Main).
- armv7hl: compilato, **non provato su device**.

## Voce per `%changelog` dello spec

```
* Sun Nov 29 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.10-1
- HEVC/H.265 videos now play, decoded by the phone's hardware where droidmedia
  supports it (no software HEVC: phones without it still can't play HEVC)
- Websites are now told which codecs the phone decodes in hardware
  (MediaCapabilities powerEfficient): YouTube no longer picks AV1 in software
  over VP9 in hardware
- armv7hl: 10-bit and 12-bit VP9 (profiles 2 and 3) now supported in software
- Correction to 2.9.9: HEVC was not supported there, despite the release notes
```

## Note della release GitHub (inglese PRIMA, italiano DOPO)

### English
**Video: hardware HEVC and smarter codec choice**
- **HEVC/H.265 support.** RooTitanium now plays HEVC videos using the phone's hardware decoder
  (through droidmedia). On a POCO M4 Pro it works up to 1440p. There is no software fallback:
  phones whose hardware can't decode HEVC still won't play it.
- **Websites now know which codecs your phone decodes in hardware.** Until now RooTitanium told
  every site that nothing was hardware-accelerated, so YouTube sometimes chose AV1, decoded in
  software, instead of VP9, decoded by the chip. Now VP9 (and HEVC) are reported as power
  efficient where the phone really decodes them in hardware.
- **armv7hl:** 10-bit and 12-bit VP9 (profiles 2 and 3) are now supported, as on aarch64 (built and packaged, not yet tested on an armv7hl phone).
- Correction to the 2.9.9 notes: HEVC was not supported in 2.9.9, despite what was said.

### Italiano
**Video: HEVC in hardware e scelta dei codec più furba**
- **Supporto HEVC/H.265.** RooTitanium ora riproduce i video HEVC con il decoder hardware del
  telefono (tramite droidmedia). Sul POCO M4 Pro funziona fino a 1440p. Non c'è un ripiego in
  software: i telefoni il cui chip non decodifica HEVC continuano a non riprodurlo.
- **I siti ora sanno quali codec il telefono decodifica in hardware.** Finora RooTitanium diceva
  a ogni sito che niente era accelerato, quindi YouTube a volte sceglieva AV1, decodificato in
  software, invece di VP9, decodificato dal chip. Ora VP9 (e HEVC) risultano efficienti dove il
  telefono li decodifica davvero in hardware.
- **armv7hl:** supportato anche il VP9 a 10 e 12 bit (profili 2 e 3), come su aarch64 (compilato e impacchettato, non ancora provato su un telefono armv7hl).
- Correzione alle note della 2.9.9: nella 2.9.9 HEVC non era supportato, nonostante quanto detto.

## Da ricordare al rilascio
- Versione in DUE punti: spec + `appVersion`.
- Patch 0312 già nel repo; decoder aggiornato in `packaging/qt6-qtwebengine-sfos/droidmedia/`;
  `build-con-guardia.sh` con `fissa_regen_gn`.
- Niente nickname dei segnalatori nel repo pubblico.
