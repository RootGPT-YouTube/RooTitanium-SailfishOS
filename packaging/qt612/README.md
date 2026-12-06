# Stack Qt 6.12 per Chromium 140 (task 2.5 #6)

QtWebEngine 6.140 (Chromium 140) richiede Qt 6.12. Su SailfishOS 5.1 il
target di piggz ha Qt 6.8.3, quindi lo stack si compila qui.

## Come è fatto
- Target sb2 **clonati** (`sdk-manage target clone`):
  `SailfishOS-5.1.0.11-aarch64-qt612` e `SailfishOS-5.1.0.11-armv7hl-qt612`.
  Nei cloni i pacchetti `qt6-*` 6.8.3 sono rimossi (`rpm -e --nodeps`) e i
  moduli 6.12 si installano con `cmake --install` in `/usr`. I target
  originali restano intatti per la 2.x.
- Pacchetti aggiunti ai cloni: BuildRequires di qtbase (dallo spec chum),
  `wayland-egl-devel` (in 6.12 il client Wayland è dentro qtbase),
  `wayland-protocols-devel`.
- Sorgenti: tarball ufficiali 6.12.0 (SHA256 verificati) in
  `scratch/qt612-src/`. Patch qtbase: le 6 dello spec chum `qt6-qtbase`
  (6.8.4) + `0001-workaround-sb2-filecopy-bug` (non citata nello spec ma
  necessaria in sb2); tutte applicano su 6.12.0 senza ritocchi.

## Script
- `build-module.sh MODULO [cmake...]` (ARCH=aarch64|armv7hl): configure
  (`--fresh`), build `-j12 -k 0`, install. Percorsi di `%cmake_qt6`.
  ⚠️ Sotto sb2 `qmlcachegen`/`rcc`/copie `.qmltypes` creano file con
  permessi **000**: lo script tiene un sorvegliante che li corregge ogni 3 s e
  riprende la build (fino a 30 giri) se gli errori sono solo di permesso.
- `catena.sh MOD...`: moduli in fila, si ferma al primo che fallisce.
- `guardia-sessione.sh`: guardia VRM persistente (12 core, ≥85 °C → 2,
  ≤60 °C → 12); si ferma col file `STOP`. Non usarla insieme a
  `build-con-guardia.sh`, che ha la sua.
- `flags-qtbase.txt`: feature di qtbase (quelle dello spec chum,
  **libproxy spenta**: la libproxy di SFOS è troppo vecchia per 6.12).

Ordine (aarch64, 10 ott 2026, ~45 min in tutto): qtbase, qtshadertools,
qtsvg, qtdeclarative, qtwebsockets, qtwebchannel, qtpositioning,
qtvirtualkeyboard. qtwayland **non serve più** (il client è in qtbase).

Launcher: in 6.12 il plugin di piattaforma si chiama `libqwayland.so`, ma
accetta ancora la chiave `wayland-egl` (qwayland.json), quindi
`QT_QPA_PLATFORM=wayland-egl` del launcher resta valido.

## Plugin Maliit (tastiera di sistema)
Usa API private di Qt (`QPlatformInputContext`): quello di chum compilato per
6.8 non si carica su 6.12 e va ricompilato. Sorgente esatto del pacchetto in
uso: repo chum `qt-sfos-maliit-platforminputcontext` commit `9bb86e6`, il cui
sottomodulo `upstream` = `sailfishos-flatpak/maliit-framework` `f5aa5d6`.
Opzioni cmake quelle di `rpm/plugin.spec` (solo `enable-qt6-inputcontext`).
Su Qt >= 6.10 serve `../harbour-rootitanium/maliit-qt6.10-guiprivate.patch`
(richiede esplicitamente `Qt6::GuiPrivate`, altrimenti moc non trova
`qpa/*_p.h`). Licenza LGPL-2.1: la patch va pubblicata con il binario (è qui).
Si applica anche `../harbour-rootitanium/maliit-container-nullptr.patch`
(20 nov 2026): `containerConnectionInterface` non era inizializzato e fuori da
Flatpak (senza `FLATPAK_MALIIT_CONTAINER_DBUS`) `updateInputMethodArea()` lo
usava a caso: SIGSEGV su armv7hl al tocco di un campo. In RooTitanium il
container interno lo assegna sempre, ma il plugin del bundle è comunque quello
corretto (dalla 3.2-3, verificato confrontando la sezione `.text`).
