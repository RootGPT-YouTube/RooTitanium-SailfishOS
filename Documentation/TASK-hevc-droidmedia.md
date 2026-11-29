# Task: HEVC/H.265 in hardware via droidmedia (aperta il 29 nov 2026)

Nata dal confronto su drmsense.netlify.app: Brave su Android decodifica HEVC in hardware,
RooTitanium non lo supporta affatto. La risposta della 2.9.9 («HEVC in software») era sbagliata:
correzione in `TASK-2.9.9.md`.

## 1. Il device sa farlo? — ✅ SÌ (sonda del 29 nov, POCO M4 Pro, Helio G96)

Sonda `scratch/sonde/probe_hevc.c` (derivata da `probe_h264.c`: MIME `video/hevc`, AU separate
dall'AUD HEVC di tipo NAL 35, `is_supported` e formati di uscita stampati prima di creare il
codec). Clip generati sul PC con
`ffmpeg -f lavfi -i testsrc2=size=WxH:rate=30 -t 2 -pix_fmt yuv420p -c:v libx265
 -x265-params aud=1:repeat-headers=1:keyint=30 -f hevc hevc_WxH.h265`.
Compilata con `sb2 -t SailfishOS-5.1.0.11-aarch64-qt612 gcc … -ldroidmedia`, eseguita in
`/home/debugging/2026-11-29-hevc-droidmedia/` (app chiusa).

| clip | `is_supported(HW_ONLY)` | uscita | frame decodificati |
|---|---|---|---|
| HEVC 1280×720 | 1 | `hal_format=19` (I420), buffer = crop, stride = larghezza | 42/60 nella finestra della sonda |
| HEVC 1920×1080 | 1 | `hal_format=19` (I420), 3.110.400 byte = w·h·1,5 | 43/60 |
| H.264 1280×720 (controllo) | — | `hal_format=19` | 36/60 |

Fotogramma 10 del 1080p convertito in PNG e guardato: barre, diagonale e scacchiera **corrette**
(nessuno stride sbagliato). L'uscita è la stessa di VP9: la conversione libyuv del nostro
decoder va bene così com'è.

## 2. Cosa blocca HEVC nel motore (codice Chromium 140, letto il 29 nov)

- ⭐ **Niente da cambiare nei flag GN**: `gen/media/media_buildflags.h` dell'aarch64 ha già
  `ENABLE_PLATFORM_HEVC=1`, `ENABLE_HEVC_PARSER_AND_HW_DECODER=1`,
  `PLATFORM_HAS_OPTIONAL_HEVC_DECODE_SUPPORT=1` (su Linux li accende `proprietary_codecs`).
  Il parser MP4/MSE per HEVC è quindi già compilato.
- Il blocco è a runtime: `media/base/supported_types.cc`, `IsDecoderHevcProfileSupported()` →
  `GetSupplementalDecoderVideoProfileCache()->IsProfileSupported()`. La cache la riempie
  `content/renderer/media/render_media_client.cc` (`OnGetSupportedVideoDecoderConfigs`), che
  chiede i profili al processo GPU via mojo. Da noi il processo GPU non ha decoder video →
  lista vuota → HEVC «non supportato» per `canPlayType`, `isTypeSupported` e `decodingInfo`.
- Il nostro `DroidVideoDecoder` è **già pronto**: `AndroidMimeForCodec(kHEVC)` = `video/hevc`,
  conversione AVCC→Annex-B già prevista per H.264/HEVC (`NeedsBitstreamConversion`).
- `MediaCapabilities`: HEVC non è un codec «builtin», quindi se `powerEfficient` è falso
  `supported` viene forzato a `false`. Serve **anche** la patch di
  `TASK-powerefficient-vp9.md`: le due task vanno costruite insieme.

## 3. Piano della patch

1. `DroidVideoDecoder::IsHardwareConfigSupported(codec, profilo, size)`: la stessa funzione
   della task `powerEfficient` (una sola implementazione per le due task).
2. `render_media_client.cc`: in `OnGetSupportedVideoDecoderConfigs` (e nel ramo di disconnessione,
   che oggi lascia la lista vuota) aggiungere `HEVCPROFILE_MAIN` se
   `IsHardwareConfigSupported(kHEVC, HEVCPROFILE_MAIN, 1920×1080)`.
   **Main 10 NO** per ora: il decoder converte solo uscite 8 bit; va prima provato con una sonda
   (`-pix_fmt yuv420p10le`) cosa restituisce il vendor.
3. Patch in `packaging/qt6-qtwebengine-sfos/patches-6.140/` (numero dopo l'ultima), applicata da
   `apply-droidmedia.sh` insieme a quella di `powerEfficient`.
4. Senza droidmedia (porting nativi, `RT_DROIDMEDIA=0`) non cambia nulla: la lista resta vuota e
   HEVC resta non supportato, come oggi. **Mai** promettere HEVC in software.

## 4. Build e collaudo

- Una sola build del motore per le due task, con `build-con-ripresa.sh` e guardia VRM
  (vedi memoria `vrm-thermal-build-limit`); aarch64 prima, armv7hl dopo.
- Collaudo sul POCO: drmsense (HEVC presente, badge «Hardware decode», fino a 1080p/1440p secondo
  quanto risponde `is_supported`); un `.mp4` HEVC locale (`file://`) e uno via MSE; thread
  `DroidMediaCodec` nel renderer; CPU del renderer a confronto con H.264 alla stessa risoluzione.
- XA2/armv7hl: droidmedia mai provato su un device a 32 bit; la sonda `probe_hevc` va ricompilata
  per armv7hl e fatta girare lì prima di promettere qualcosa.
- Da ricordare: lo Snapdragon 630 dello XA2 ha VP9 e HEVC in hardware, quindi lì il guadagno
  sarebbe ancora più evidente.

## 5. Da imbarcare nella stessa build: VP9 a 10/12 bit su armv7hl

Visto su drmsense con lo XA2 (armv7hl): VP9 Profile 2/3 barrati in RooTitanium, accettati dal
Sailfish Browser sullo stesso telefono. Causa verificata il 29 nov in
`third_party/libvpx/BUILD.gn:28-35`: per `current_cpu == "arm"` Chromium usa la variante
`arm-neon-highbd` (CONFIG_VP9_HIGHBITDEPTH 1) solo su ChromeOS, altrimenti `arm-neon` (0).
Configurazione e sorgenti `arm-neon-highbd` sono già nell'albero → patch di una riga
(`cpu_arch_full = "arm-neon-highbd"` per il ramo arm). Su aarch64 è già `arm64-highbd`.
Utilità pratica modesta (YouTube usa VP9 a 10 bit solo per l'HDR, in software su un telefono
a 32 bit sarebbe comunque pesante), ma toglie una differenza tra le due architetture.
