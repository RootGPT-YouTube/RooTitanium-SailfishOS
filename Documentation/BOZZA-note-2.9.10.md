# Bozza: changelog e note di rilascio (versione proposta 2.9.10-1, da confermare)

⚠️ Bozza del 29 nov 2026, scritta PRIMA del collaudo sul POCO. Da correggere con i risultati
di `scratch/sonde/collaudo-hevc/collaudo.sh` (in particolare: HEVC davvero riprodotto da file e
via MSE, VP9 powerEfficient su YouTube). Le righe su armv7hl restano «non provato su device»
finché nessuno le prova.

## Voce per `%changelog` dello spec

```
* Xxx Nov XX 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.10-1
- HEVC/H.265 videos now play, decoded by the phone's hardware where droidmedia
  supports it (no software HEVC: phones without it still can't play HEVC)
- Websites are now told which codecs the phone decodes in hardware
  (MediaCapabilities powerEfficient): YouTube no longer picks AV1 in software
  over VP9 in hardware
- armv7hl: 10-bit and 12-bit VP9 (profiles 2 and 3) now supported in software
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
- **armv7hl:** 10-bit and 12-bit VP9 (profiles 2 and 3) are now supported, as on aarch64.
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
- **armv7hl:** supportato anche il VP9 a 10 e 12 bit (profili 2 e 3), come su aarch64.
- Correzione alle note della 2.9.9: nella 2.9.9 HEVC non era supportato, nonostante quanto detto.

## Da ricordare al rilascio
- Versione in DUE punti: spec + `appVersion`.
- Patch 0312 già nel repo; decoder aggiornato in `packaging/qt6-qtwebengine-sfos/droidmedia/`;
  `build-con-guardia.sh` con `fissa_regen_gn`.
- Niente nickname dei segnalatori nel repo pubblico.
