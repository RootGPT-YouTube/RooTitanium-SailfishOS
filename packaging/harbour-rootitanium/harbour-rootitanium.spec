# harbour-rootitanium.spec — RPM self-contained per SailfishOS (DRAFT, non ancora usato)
# Metodo = come il repack qtwebengine gia' collaudato: si impacchetta uno STAGING
# gia' pronto (nessuna compilazione qui). Build: sb2 -t <target> rpmbuild -bb.
#
# Payload grosso -> /home/rootitanium (partizione /home, 63G liberi).
# File piccoli   -> /usr/bin (launcher ELF) + /usr/share (.desktop + icone), rootfs.
# Launcher /usr/bin/harbour-rootitanium: sailjail rifiuta gli script e vuole il
# binario in /usr/bin. Il launcher imposta l'env del bundle ed esegue
# /home/rootitanium/webengine-smoke (argv[0] = /usr/bin/harbour-rootitanium, per lipstick).
# .desktop: [X-Sailjail] Sandboxing=Disabled (l'app gira fuori dal firejail).

%global _apphome   /home/rootitanium
%global debug_package %{nil}
%define __os_install_post %{nil}
%define __brp_strip %{nil}
%define __brp_strip_static_archive %{nil}
%define __brp_strip_comment_note %{nil}

Name:       harbour-rootitanium
Version:    3.8.1
Release:    1
Summary:    RooTitanium — browser Qt6 WebEngine per SailfishOS
License:    GPLv3+ and LGPLv3 and BSD
# Codice app (GPL-3.0-or-later) + Qt6/QtWebEngine bundled (LGPLv3) + Chromium (BSD).
# Vedi LICENSE (GPL-3.0) e NOTICE.md (terze parti) nel repo.
Group:      Applications/Internet
# aarch64 e armv7hl (dall'8 ott 2026): l'arch la decide il target sb2 di rpmbuild
ExclusiveArch: aarch64 armv7hl
AutoReqProv: no
# Librerie di SISTEMA che il bundle non porta con se' (AutoReqProv e' spento,
# quindi vanno dichiarate a mano). Elenco ricavato il 12 ott 2026 leggendo i
# NEEDED di ogni ELF del bundle meno i soname che il bundle contiene (glibc
# esclusa). Per soname, cosi' vale qualunque pacchetto le fornisca. Sono tutte
# di serie su Sailfish OS 5.1 tranne libgbm: sull'X10 III mancava, arriva da
# mesa-llvmpipe-libgbm (Chromium 140 la vuole); openssl 3 serve a QtNetwork 6.12.
# libopenjp2 solo su armv7hl: li' il motore si linka all'openjpeg di sistema.
%ifarch aarch64
Requires: libgbm.so.1()(64bit)
Requires: libssl.so.3()(64bit)
Requires: libEGL.so.1()(64bit)
Requires: libGLESv2.so.2()(64bit)
Requires: libdrm.so.2()(64bit)
Requires: libwayland-client.so.0()(64bit)
Requires: libwayland-cursor.so.0()(64bit)
Requires: libwayland-egl.so.1()(64bit)
Requires: libmtdev.so.1()(64bit)
Requires: libudev.so.1()(64bit)
Requires: libsystemd.so.0()(64bit)
Requires: libsqlite3.so.0()(64bit)
Requires: libasound.so.2()(64bit)
Requires: libstdc++.so.6()(64bit)
Requires: libgcc_s.so.1()(64bit)
%else
Requires: libgbm.so.1
Requires: libssl.so.3
Requires: libEGL.so.1
Requires: libGLESv2.so.2
Requires: libdrm.so.2
Requires: libwayland-client.so.0
Requires: libwayland-cursor.so.0
Requires: libwayland-egl.so.1
Requires: libmtdev.so.1
Requires: libudev.so.1
Requires: libsystemd.so.0
Requires: libsqlite3.so.0
Requires: libasound.so.2
Requires: libstdc++.so.6
Requires: libgcc_s.so.1
Requires: libopenjp2.so.7
%endif

%description
Browser sperimentale basato su Qt 6.12 e Qt WebEngine 6.140 (Chromium 140)
accelerato via
libhybris/EGL su SailfishOS 5.1 (aarch64 e armv7hl). Bundle self-contained in /home/rootitanium;
nessuna dipendenza Qt6 di sistema richiesta. Studio di fattibilita'.

%prep
# nulla: lo staging viene passato via --define 'stagingdir ...'

%install
rm -rf %{buildroot}
# 1) payload -> /home/rootitanium (staging gia' TRIMMATO a monte)
mkdir -p %{buildroot}%{_apphome}
cp -a %{stagingdir}/bundle/. %{buildroot}%{_apphome}/
# 1b) qt.conf: SOSTITUISCE i path Qt compilati (qt_prfxpath=/usr) invece di
#     aggiungersi come fa QT_PLUGIN_PATH. Senza, il processo pesca anche in
#     /usr/lib64/qt6/plugins, che su chi ha (o ha avuto) Qt Runner e' pieno di
#     plugin Qt6 di sistema. Generato qui e non preso dallo staging: cosi' vale
#     anche per staging assemblati prima di questa modifica. Vedi
#     Documentation/TASK-2-isolamento-bundle.md e smoke-test/qt.conf.
cat > %{buildroot}%{_apphome}/qt.conf <<'RTQTCONF'
[Paths]
Prefix = .
Plugins = plugins
Imports = qml
Qml2Imports = qml
Libraries = lib
LibraryExecutables = libexec
RTQTCONF
chmod 0644 %{buildroot}%{_apphome}/qt.conf
# 2) launcher ELF -> /usr/bin (sailjail: Exec dev'essere un ELF in /usr/bin)
mkdir -p %{buildroot}%{_bindir}
install -m0755 %{stagingdir}/rootitanium-launch %{buildroot}%{_bindir}/harbour-rootitanium
# 3) .desktop -> /usr/share/applications
mkdir -p %{buildroot}%{_datadir}/applications
install -m0644 %{stagingdir}/harbour-rootitanium.desktop %{buildroot}%{_datadir}/applications/harbour-rootitanium.desktop
# 3) attivazione DBus: un link con l'app chiusa la fa partire (task 2.5 #3).
#    Con Sandboxing=Disabled sailjaild non lo genera da se': va spedito.
mkdir -p %{buildroot}%{_datadir}/dbus-1/services
install -m0644 %{stagingdir}/com.github.RootGPT_YouTube.rootitanium.service %{buildroot}%{_datadir}/dbus-1/services/com.github.RootGPT_YouTube.rootitanium.service
#    Web Push (task 2.8 #0): Foghorn sveglia l'app chiusa chiamando questo nome;
#    RT_PUSH_WAKE=1 = parti nascosta, recapita la push e richiuditi da sola.
#    Niente sailjail (Sandboxing=Disabled), quindi l'Exec e' libero.
install -m0644 %{stagingdir}/org.unifiedpush.Connector.rootitanium.service %{buildroot}%{_datadir}/dbus-1/services/org.unifiedpush.Connector.rootitanium.service
# 3) icone -> hicolor (le taglie disponibili nello staging)
for s in 86 108 128 172 256; do
  if [ -f %{stagingdir}/icons/${s}.png ]; then
    mkdir -p %{buildroot}%{_datadir}/icons/hicolor/${s}x${s}/apps
    install -m0644 %{stagingdir}/icons/${s}.png %{buildroot}%{_datadir}/icons/hicolor/${s}x${s}/apps/harbour-rootitanium.png
  fi
done
# 4) licenze -> accompagnano il binario (obbligo GPL/LGPL). LICENSE = GPL-3.0 app;
#    NOTICE.md = terze parti (Qt6/QtWebEngine LGPLv3, Chromium BSD) con puntatori ai sorgenti.
mkdir -p %{buildroot}%{_defaultlicensedir}/%{name}
install -m0644 %{stagingdir}/LICENSE   %{buildroot}%{_defaultlicensedir}/%{name}/LICENSE
install -m0644 %{stagingdir}/NOTICE.md %{buildroot}%{_defaultlicensedir}/%{name}/NOTICE.md

%files
%defattr(-,root,root,-)
%license %{_defaultlicensedir}/%{name}/LICENSE
%license %{_defaultlicensedir}/%{name}/NOTICE.md
%{_apphome}
%{_bindir}/harbour-rootitanium
%{_datadir}/applications/harbour-rootitanium.desktop
%{_datadir}/dbus-1/services/com.github.RootGPT_YouTube.rootitanium.service
%{_datadir}/dbus-1/services/org.unifiedpush.Connector.rootitanium.service
%{_datadir}/icons/hicolor/*/apps/harbour-rootitanium.png

%changelog
* Wed Dec 30 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.8.1-1
- Extensions: the "Copy" buttons in an extension's panel could do nothing,
  with no error (for example in password managers). They now copy to the
  clipboard. Web pages still ask for permission before using the clipboard

* Tue Dec 22 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.8-1
- Text selection: new "Search" entry that searches the selected text with the
  search engine chosen in Settings, in a new tab
- Text selection: the menu is now a small bar that never covers the
  selection handles, and the handles are much easier to grab: a touch near a
  handle takes it
- Text selection: a magnifier shows the text under your finger while you drag
  a handle (Settings, on by default)
- Optional tab bar under the address bar, optional tab groups with a name, and
  swipe on the address bar to switch tab. All three are off by default, in the
  new Settings section "Address bar and tabs"
- "Reopen tabs on startup" (off by default) now lives in the same section and
  also brings back the tab groups. It is the old "Close all tabs on exit"
  privacy option, so your choice is kept
- Closing a tab before the current one in the tab switcher no longer moves
  you to another tab

* Sun Dec 20 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.7.2-1
- Links opened from another app while the browser is closed: with extensions
  installed, the page could stay blank, loading forever. Extensions are
  switched on at startup, and this could block or cancel the first page. The
  browser now notices it and loads the page again by itself

* Sat Dec 19 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.7.1-1
- Privacy option "Don't send the referrer to external sites": it also
  removed the login credentials (Authorization header) from requests to
  other sites. With the option on, Bitwarden with a self-hosted server was
  logged out right after the password, and sites with their API on another
  domain could fail to log in. Only the referrer is removed now
- Extensions: the separate windows opened by extensions now work. Before,
  Bitwarden could not open its login window from the long-press menu
- Long-press menu: extensions with several submenus are now shown as real
  submenus. Before, all the entries were listed under the last submenu, so
  many of them had the same name. Long names use two lines, and the menu
  scrolls when it does not fit the screen

* Tue Dec 15 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.7-1
- Engine updated to the Qt WebEngine 6.140.1 branch: still Chromium 140, now
  with the security fixes backported by Qt up to Chromium 158.0.8127.89
  (3.6.1 stopped at 154.0.8037.93). More than 340 additional CVEs are covered
- Fullscreen video: portrait videos now stay upright also in players built
  as web components (for example Reddit and MSN). Before, the player's video
  was not found and the screen always rotated to landscape

* Sun Dec 13 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.6.1-1
- Extensions: chrome.runtime.reload() now really reloads the extension.
  Before, the extension was switched off and stayed off until the app was
  restarted, and its panel was left on a dead page
- Extensions: the extension panel now counts as the extension popup for
  chrome.runtime.getContexts(). Fixed: Bitwarden with a self-hosted
  (Vaultwarden) server went back to the email prompt after the second
  factor, because it reloaded itself while its panel was still open
- Extension panel: window.close() from the panel now closes it, as in Chrome
- Fullscreen video: players that lock the screen to landscape (Shaka Player,
  used by some Invidious instances) no longer leave fullscreen right away
  with portrait videos
- Extensions: fixed a crash of the whole app when an extension page that
  runs in the background (offscreen document, used for example by Ghostery)
  loaded a web page in a frame
- When a page closes twice in a row, the warning now says "closed
  unexpectedly" when it was not the system that closed it, instead of
  always blaming low memory; the log also records the exit code
- armv7hl only: WebAssembly now always uses the baseline compiler. The
  optimizing compiler crashed the page on 32-bit ARM on some sites (for
  example portablemarkdown.com). WebAssembly is slower there, but the
  page keeps working

* Sat Dec 12 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.6-1
- Fullscreen video now follows the video: landscape videos rotate the
  screen, portrait videos stay upright. If the video changes shape while in
  fullscreen, the screen follows
- Extensions: extension pages (panels, options, tabs) now receive browser
  events (storage.onChanged, alarms, tabs...). Before, only the background
  worker got them. Fixed: Bitwarden kept showing bitwarden.com after saving
  a self-hosted (Vaultwarden) server address
- Extensions sheet: the "Allow user scripts" switch is indented under its
  extension, with an arrow from the extension name

* Sat Dec 12 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.5-4
- Settings: new "Secure DNS" (DNS over HTTPS) section. Off, On (falls back
  to the phone's DNS if the service does not answer) or On with no
  exceptions; services: Cloudflare, Quad9, Mullvad, AdGuard DNS or a custom
  address. Takes effect immediately
- Extensions: chrome.privacy; WebRTC IP policy, hyperlink auditing and Do Not
  Track set by an extension apply to the pages, other settings report the
  real browser values
- Extensions: chrome.cookies, chrome.dom and chrome.browsingData (cookies,
  cache and site data, also per site)
- Extensions: chrome.identity sign-in flows open in a tab and close by
  themselves when done; chrome.fontSettings lists the system fonts
- Extensions: tabs.captureVisibleTab, tabs.detectLanguage and
  i18n.detectLanguage (it always answered "no language" before)
- Extensions: tabs.goBack, goForward, zoom and duplicate; host access
  requests; management.uninstall no longer hangs
- Fixed: extensions with the "privacy" or "cookies" permission (Privacy
  Badger, AdGuard, Ghostery, password managers...) can now use them

* Fri Dec 11 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.5-3
- Extensions: chrome.userScripts, with a new "Allow user scripts" switch in
  the Extensions sheet (off by default); userscript managers such as
  Tampermonkey can run their scripts when it is on
- Extensions: chrome.omnibox; type an extension keyword, a space and some
  text in the address bar (for example "ddg cats" with DuckDuckGo) to send
  the text to the extension; the Extensions sheet shows the keyword
- Extensions: chrome.declarativeContent is available; rules are accepted
  but have no visible effect, since the extension panel is always available

* Mon Dec 07 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.5-2
- 1Password: the welcome page that sets up the extension opens and works
  (it stopped on "Something went wrong")
- Bitwarden: no more errors in its panel
- Extensions: new chrome.tabs.getCurrent and chrome.tabs.remove;
  chrome.tabs.create now returns the new tab; chrome.commands.getAll lists
  the extension commands
- Extensions: native messaging answers "host not found" (there are no
  desktop helper apps on Sailfish OS) instead of "disabled by the system
  administrator"
- Pages and extensions can close a tab when the browser allows it (for
  example chrome.tabs.remove)

* Mon Dec 07 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.5-1
- Settings: new "Import from Sailfish Browser" page. Choose what to bring
  over (bookmarks, history, cookies, site permissions for location and
  notifications); Sailfish Browser itself is never changed, RooTitanium only
  reads a copy of its data. Passwords are not imported
- New privacy defaults for new installs: third-party cookies are allowed,
  fingerprinting protection is off, and camera and microphone are off in
  Settings > App Permissions until you turn them on. If you already changed
  these settings, your choice is kept
- Extensions: new chrome.downloads API (download, search, pause, resume,
  cancel, erase, removeFile and their events). Downloads started by an
  extension go to your download folder and appear in the Downloads page
- Extensions: new chrome.extension and chrome.notifications APIs; extension
  notifications appear as system notifications. Tampermonkey, 1Password and
  Bitwarden no longer stop at startup
- Extensions: chrome.i18n.getAcceptLanguages() returns your languages and
  chrome.storage.managed exists (empty and read-only, as in Chrome without
  company policies)
- Extensions that hide the chrome object behind a Proxy (Proton Pass) now
  also get the APIs granted after startup
- Fix: the app could close about a minute after start with some extensions
  (offscreen documents)
- Extensions panel: taller sheet and a usable search field for Proton Pass
- Translate page: the original text no longer comes back on pages built with
  React (for example GitHub)

* Sat Dec 05 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.2-3
- NOTICE: Widevine is not included; the author grants an additional
  permission (GPL-3.0 section 7) to use RooTitanium with a Widevine module
  that the user obtained and installed on their own

* Sat Dec 05 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.2-2
- Settings: the on-screen keyboard no longer covers the text field you are
  typing in (the field moves above the keyboard)
- Widevine: new "Browse..." button to pick libwidevinecdm.so from the phone
  storage, hidden folders included, instead of typing the path

* Sat Dec 05 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.2-1
- Many more Chrome extensions now start and work: Malwarebytes Browser Guard,
  Privacy Badger, Ghostery, Dark Reader and Bitwarden were tested on the phone.
  The engine adds the webNavigation and contextMenus APIs, storage.sync (kept
  on the phone) and the tabs.onReplaced event
- Extension items appear in the long-press menu (links, images, pages) and in
  the text selection menu, grouped under the extension name
- uBlock Origin Lite can now switch to the Optimal and Complete filtering
  modes (the permission request always answered "no")
- With Proton Pass enabled the Settings page opens again (the engine closed it
  by mistake)
- New "User agent" setting: Default (Android), Sailfish OS or a custom string.
  Some sites stop sending you to their Play Store app with a desktop one
- New "Widevine (DRM)" setting: if you installed libwidevinecdm.so yourself,
  enter its path and RooTitanium loads it at the next start. RooTitanium does
  not include Widevine
- Chromium flags set by the user in QTWEBENGINE_CHROMIUM_FLAGS are now added
  to the built-in ones instead of replacing them

* Tue Dec 01 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.0-3
- Fix a page crash when an extension sends a form while the page is still
  loading (Yahoo consent page with the uBlock Origin Lite cookie filter):
  the page went black and could not be opened
- A page crash is no longer reported as "low memory"

* Mon Nov 30 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.0-2
- Install extensions straight from the Chrome Web Store: on an extension page
  a blue "Add to RooTitanium" button downloads and installs it
- The Extensions panel can open the Chrome Web Store (in Desktop site mode),
  install from a Web Store link or ID, and add a .crx file as well as a .zip

* Mon Nov 30 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 3.0-1
- Chrome extensions (Manifest V3): new "Extensions" item in the menu to install
  an extension from a .zip or .crx file, turn it on or off, remove it, open its
  popup and its options page. Tested with uBlock Origin Lite, which now blocks
  ads and trackers
- The engine now supports the extension APIs used by most content blockers and
  simple extensions: declarativeNetRequest, scripting, tabs, action, windows,
  permissions, commands, storage, i18n, runtime and tab events
- Extensions follow the system language and stay installed and enabled
  after a restart

* Sun Nov 29 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.11-1
- New "Translate page" item in the menu: translates the page on the phone with
  the Bergamot engine (the same used by Firefox), the page text never leaves the
  phone. Tap it again to see the original page
- New "Translation language" section in Settings (system language by default)
- The translator for a language pair is downloaded once from Mozilla's servers
  (about 26 MB per direction); pages not in English go through English
- The visible part of the page is translated first; names of products and
  places in short titles are kept as they are
- The translation engine is closed after 90 seconds of inactivity to free memory

* Sun Nov 29 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.10-1
- HEVC/H.265 videos now play, decoded by the phone's hardware where droidmedia
  supports it (no software HEVC: phones without it still can't play HEVC)
- Websites are now told which codecs the phone decodes in hardware
  (MediaCapabilities powerEfficient): YouTube no longer picks AV1 in software
  over VP9 in hardware
- armv7hl: 10-bit and 12-bit VP9 (profiles 2 and 3) now supported in software
- Correction to 2.9.9: HEVC was not supported there, despite the release notes

* Sat Nov 28 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.9-1
- New smooth animations (Settings, Smooth animations): menus and dialogs pop in,
  menu items and tabs slide in one after another, closing a tab shrinks its card,
  switching tabs zooms in, internal pages fade in block by block
- Rounded menus with soft shadows, new Reload button that spins when tapped
- Home page logo now reads R-infinity-Titanium
- GPU rasterisation is turned off automatically on Mali-T GPUs (for example the
  Galaxy S7 edge), where it drew grey diagonal stripes on some pages; new switch
  in Settings, Web pages, "Draw pages with the GPU"

* Wed Nov 18 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.8-1
- Saved images keep their file extension (jpg, png, webp...) even when the link has none
- A second copy of the same image is saved as "name (1).jpg" instead of overwriting the first

* Sun Nov 08 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.7-1
- Sign-in popups from Google, Apple and Microsoft are no longer blocked and stay linked to the page that opened them
- Stop reloading a page forever when the system keeps closing it for lack of memory

* Sat Nov 07 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.6-1
- A page that went black because the system closed the browser process
  (low memory, for example with Android App Support running) reloads by
  itself. If the browser engine itself was closed, a message asks to
  restart the app.
- Failed downloads have a Retry button.

* Thu Nov 05 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.5-1
- A YouTube video sent by RooTheater goes fullscreen and plays by itself.

* Thu Nov 05 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.4-1
- The file picker for uploads shows the SD card and other external
  memory as a shortcut.
- YouTube: with the app in the cover or the display off, the video drops
  to the lowest quality after 10 seconds and comes back on return. The
  audio track stays the same.
- YouTube: 720p by default in the foreground. The player can still go
  lower on a slow link, and a quality picked by hand is left alone.

* Wed Nov 04 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.3-1
- Revoking a site's permission now removes its push subscription from
  Foghorn right away, even with the push switch off.
- No more generic notification from a site whose permission was revoked.
- Subscriptions unknown to the app are removed from Foghorn at the next
  push, instead of waking the app forever.
- New subscriptions show the site name in Foghorn.
- The push switch and the help page explain what switching off does and
  how to stop one site or all of them.

* Sun Nov 01 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.2-2
- La pagina Informazioni mostra la versione giusta (2.9.2; la 2.9.2-1
  diceva ancora 2.9.1).

* Sun Nov 01 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.2-1
- Menu in orizzontale: le voci che non entrano nello schermo ora
  scorrono (prima "Ruota in orizzontale", Impostazioni ed Esci
  restavano fuori schermo, irraggiungibili).
- "Nascondi scorrendo": sulle pagine appena piu' alte dello schermo
  la barra non lampeggia piu' e la pagina non torna in cima da sola.

* Sat Oct 31 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9.1-1
- Zoom su tutti i siti: il pinch funziona anche sulle pagine che lo
  vietano (user-scalable=no, maximum-scale=1), come in Safari su iOS.
- I siti pensati per il computer (senza viewport mobile, es.
  openrepos.net) si aprono a pagina intera e si possono rimpicciolire;
  prima restavano tagliati a destra senza modo di vederli interi.
- Nuovo interruttore in Impostazioni > Pagine web, acceso di default.
- "Blocca link nascosti e pubblicita' a sorpresa" ora e' acceso di
  default (chi lo aveva spento a mano lo ritrova spento).

* Sat Oct 24 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9-3
- "Blocca link nascosti e pubblicita' a sorpresa": il video coperto da
  uno strato invisibile ora parte al primo tocco anche quando il player
  sta in un riquadro di un altro sito (prima la pubblicita' era bloccata
  ma il video non partiva). Uno strato tolto viene segnalato una volta
  per pagina.

* Sat Oct 24 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9-2
- Notifiche push nel vecchio formato aesgcm (Firebase, per esempio
  avito.ru): RooTitanium le sa leggere, appena Foghorn inoltrera' le
  intestazioni di cifratura (richiesta fatta all'autore). Fino ad allora
  resta la notifica generica del sito.
- Iscrizione alle notifiche push piu' affidabile: se Foghorn in quel
  momento non e' collegato al server (rete appena cambiata, telefono
  appena svegliato) RooTitanium riprova invece di rinunciare, e non
  lascia registrazioni orfane in Foghorn.

* Sat Oct 24 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.9-1
- Download: accanto ad "Apri" c'e' "Apri con...", che elenca le app
  adatte al tipo di file (la predefinita e' segnata).
- Notifiche dei siti: su Jolla Home si possono espandere e hanno il
  pulsante "Elimina", che le toglie dalla vista Eventi.
- Se un sito riceve una notifica push ma non mostra niente (succede con
  avito.ru), RooTitanium mostra comunque una notifica generica del sito;
  toccandola si apre il sito.
- mail.rambler.ru: la pagina di accesso non si ricarica piu' da sola ogni
  30 secondi, si riesce a scrivere utente e password.
- Incognito col tema chiaro: barra in basso ed elenco schede leggibili.
- Nuova opzione "Blocca link nascosti e pubblicita' a sorpresa" (spenta):
  un tocco apre un altro sito solo se hai toccato un link visibile verso
  quel sito. Niente popup o pagine pubblicitarie quando premi play su un
  video; se una pagina vuole portarti altrove dopo un tocco, chiede.

* Tue Oct 20 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.8.1-1
- Toccando una notifica push ad app chiusa si apre la pagina che il
  sito voleva mostrare (prima si apriva la sua pagina principale), e
  RooTitanium resta aperto.
- La sveglia per una notifica push in arrivo dura pochi secondi invece
  di circa 25: l'app si richiude appena la notifica e' consegnata.

* Mon Oct 19 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.8-2
- Le pagine non passano piu' da sole alla versione desktop. Quando il
  telefono chiudeva il processo di una pagina (scheda in background da
  tempo, poca memoria, crash), alla ricarica la pagina tornava senza lo
  zoom mobile e il sito mostrava il layout desktop, anche con "Versione
  desktop" spenta. Ora lo zoom viene rimesso a ogni caricamento.
- Notifiche push dei siti ora anche su armv7hl (motore a 32 bit
  aggiornato).

* Mon Oct 19 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.8-1
- Notifiche push dei siti (BETA, spente di default): con Foghorn
  (UnifiedPush, OpenRepos) i siti mandano notifiche anche ad app chiusa,
  senza server Google. Il contenuto e' cifrato dal sito al telefono.
  Impostazioni → Notifiche push dei siti, con pagina Istruzioni. Solo
  aarch64: su armv7hl il motore non ha ancora il supporto.
- File picker: le cartelle non si aprivano piu' (Qt 6.12 ha cambiato il
  modello dei file) e non si potevano caricare file. Riparato.
- Segnalibri modificabili: nome e indirizzo (✎ nella pagina Segnalibri).
- Animazioni fluide per menu', dialoghi e pagine (Impostazioni → Tema,
  spente di default).
- Gli interruttori delle Impostazioni non riportano piu' la pagina in cima.
- Swipe Indietro/Avanti e protezioni privacy di nuovo attivi anche sulla
  prima pagina di ogni sito nuovo.

* Thu Oct 15 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.7-2
- Yandex Maps: "Let's go" → "Open" lasciava una scheda bianca (il sito
  prova ad aprire l'app Android). Ora la scheda vuota si chiude e compare
  un avviso: la navigazione guidata richiede l'app Android, usare Pure Maps.
- Ignorati in silenzio i link ad app Android aperti da un sito senza tocco
  dell'utente (Yandex Maps li tenta al caricamento del percorso).

* Thu Oct 15 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.7-1
- Notifiche dei siti: arrivano come notifiche di Sailfish (titolo, testo,
  icona e nome del sito, suono e vibrazione). Toccandole si torna alla
  scheda del sito; ad app chiusa RooTitanium si riapre sul sito.
- Le schede dei siti autorizzati alle notifiche restano attive in
  background (prima venivano congelate e non avrebbero potuto notificare).
- In incognito le notifiche sono negate, come in Chrome.
- L'interruttore Permessi App > Notifiche spento zittisce anche i siti
  gia' autorizzati.
- About: versione corretta (diceva ancora 2.5).

* Thu Oct 15 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.6-1
- Pulsante Ricarica nella barra, fra Indietro e l'indirizzo.
- Opzione: il pulsante HOME apre la pagina iniziale in una nuova scheda.
- User agent e Client Hints dicono la versione vera del motore
  (Chrome 140, prima 122), letta dal motore stesso.
- Google Maps: Indicazioni funziona (i link intent:// delle app Android
  aprono l'indirizzo di riserva, come fa Chrome); «Avvia» mostra un avviso
  invece di finire sul Play Store.
- Barra nascosta scorrendo: ricompare su ogni pagina nuova e sulle pagine
  interne (prima da Permessi siti non si tornava indietro).
- Nuova icona in stile acciaio.

* Mon Oct 12 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.5-1
- Nuovo motore: Chromium 140 (Qt WebEngine 6.140 su Qt 6.12), con le
  correzioni di sicurezza fino a Chromium 154. Prima era Chromium 122.
  Lo stack Qt e' compilato da noi e viaggia dentro l'app come prima.
- Accelerazione grafica: con Chromium 140 la pagina restava nera,
  perche' il motore non condivide piu' da solo la GPU con Qt. Ora la
  condivisione la fa l'app: provato su Mali (POCO M4 Pro) e Adreno
  (Xperia 10 III), con WebGL. Circa il 14%% di CPU in meno della 2.2
  sullo stesso video.
- Video con il decoder del telefono: niente piu' immagine a strisce
  diagonali. Alcuni chip dichiarano una larghezza di riga diversa da
  quella vera (sull'Xperia 10 III i WebM, su altri telefoni gli .mp4);
  ora la larghezza giusta si ricava dai pixel.
- Permessi: se l'interruttore generale «Permessi App» e' spento e un
  sito chiede il microfono o la posizione, un avviso lo dice invece di
  rifiutare in silenzio.
- Le Impostazioni non chiudono piu' l'app quando si tocca un
  interruttore.
- Cronologia: ora si puo' cancellare una voce sola (la X accanto a ogni
  riga), tutto un sito, o un periodo (ultima ora, oggi, ultimi 7 giorni,
  tutto). Ogni cancellazione di gruppo chiede conferma e dice quante voci
  spariranno. Con le voci se ne va anche il ricordo dei link visitati
  (il colore dei link gia' aperti).
- Barra degli indirizzi: sulle pagine interne (Cronologia, Segnalibri,
  Impostazioni...) mostrava ancora l'indirizzo del sito precedente; ora
  mostra quello della pagina aperta.
- Nuove dipendenze dichiarate: libgbm (mesa-llvmpipe-libgbm) e le altre
  librerie di sistema che il pacchetto usa; vengono installate da sole.

* Sat Oct 10 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.2-1
- Link da altre app: con RooTitanium in background il link si apre in
  una scheda nuova e l'app torna in primo piano. Le schede gia' aperte
  restano. Anche toccando l'icona con l'app aperta, ora l'app torna
  avanti invece di ripartire.
- Nuova voce «Esci» nel menu': chiude davvero l'app, compresi i processi
  del motore.
- Se un avvio precedente era rimasto bloccato senza finestra, l'app lo
  chiude da sola e parte: prima toccando l'icona non succedeva nulla.
- Posizione per i siti: ora funziona, con il GPS del telefono e la
  posizione dalle celle quando il GPS non ha ancora agganciato i satelliti.
- Motori di ricerca: aggiunti Yandex, Ecosia, Brave Search e Qwant, e si
  possono aggiungere motori propri (Impostazioni › Motore di ricerca).
- Barra degli indirizzi in basso, con l'opzione «Nascondi scorrendo»
  (Impostazioni › Barra degli indirizzi).
- Permessi: con un interruttore di «Permessi App» spento, i siti non
  restano bloccati per sempre; riacceso, tornano a chiedere.
- Il menu' ⋮ si apre sotto la barra invece di coprirla.

* Tue Sep 29 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.1-1
- x.com: scorrendo la timeline i post si caricano di nuovo, invece di
  fermarsi ai primi. La colpa era dell'opzione «Rifiuta cookie», che su
  ogni sito spostava lo scroll dalla finestra al corpo della pagina: i
  siti che caricano contenuti mentre si scorre non se ne accorgevano.
  Ora lo scroll viene sbloccato solo dove un banner dei cookie lo aveva
  davvero bloccato. Valeva per tutti i siti di questo tipo, non solo X.
- Dall'8 ottobre anche per telefoni a 32 bit (armv7hl): stesso browser,
  motore ricompilato per ARM a 32 bit, con lo stesso decoder video hardware
  droidmedia dell'aarch64. Dove il telefono non lo supporta, il video passa
  da solo alla decodifica software.

* Sat Sep 19 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 2.0-1
- Decodifica video in hardware: i video VP9, il formato di YouTube, li
  decodifica il chip del telefono invece del processore. Misurato sul
  POCO M4 Pro con un 1080p: il 43%% di CPU del browser in meno, circa
  2 gradi in meno e da 0,2 a 0,3 W in meno, senza perdere fotogrammi.
  Dove la decodifica hardware non c'e' o il formato non e' supportato,
  il browser torna da solo a quella normale. Il pezzo di droidmedia che
  lo rende possibile e' incluso nel pacchetto: nessuna dipendenza nuova.
- Swipe per Indietro e Avanti: trascinando dal centro della pagina verso
  destra si torna indietro, verso sinistra si va avanti. Una freccia
  segue il dito e si accende oltre la soglia; rilasciando prima si
  annulla. Il gesto resta al sito quando il sito lo usa (caroselli,
  mappe, zone che scorrono di lato, pagina ingrandita). Acceso di
  default, si spegne da Impostazioni -> Pagine web.
- Pagina Informazioni: crediti per droidmedia e libhybris, che
  permettono di usare il decoder video del telefono.
- Questa versione sostituisce la 1.9-9, preparata ma mai pubblicata.

* Fri Sep 18 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.9-4
- I video ora scorrono: il decoder leggeva il tempo di ogni fotogramma
  in un'unita' sbagliata (mille volte piu' grande), cosi' il video
  credeva di essere gia' finito e si fermava dopo pochi fotogrammi con
  l'immagine bloccata.

* Fri Sep 18 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.9-3
- Terzo e decisivo difetto della serie: il decoder passava un puntatore
  nullo a droidmedia quando le consegnava i dati da decodificare, e
  droidmedia ci finiva sopra. E' questo che faceva morire la pagina, non
  la libreria mancante di ieri. Riprodotto fuori dal browser, in venti
  righe: con il puntatore nullo si schianta subito, con un riferimento
  valido i fotogrammi escono.
- Lo stesso riferimento tiene ora in vita i dati finche' il decoder del
  telefono non ha finito di usarli, cosa che prima non era garantita.
- Tolto anche un secondo ciclo di lettura che facevamo noi in parallelo a
  quello gia' avviato da droidmedia: due lettori sullo stesso decoder.

* Fri Sep 18 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.9-2
- La 1.9-1 non riusciva a riprodurre i video: il decoder droidmedia si
  appoggiava a una libreria del produttore del telefono per convertire i
  fotogrammi, e su parecchi dispositivi (fra cui il POCO M4 Pro) quella
  libreria non esiste. Peggio: il decoder non se ne accorgeva e restava
  li' a non produrre nulla, senza lasciare che il browser tornasse al
  decoder normale. Da qui il video fermo.
- Ora la conversione la fa il browser stesso, con codice che ha gia'
  dentro: nessuna dipendenza dal produttore, quindi funziona uguale su
  tutti i telefoni. E se il formato dei fotogrammi non e' fra quelli che
  sappiamo trattare, il decoder si tira indietro subito e il video parte
  lo stesso, come prima, senza accelerazione.

* Fri Sep 18 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.9-1
- Motore ricostruito con il decoder video droidmedia innestato: e' il
  primo pacchetto che lo contiene. Sotto c'e' MediaCodec di Android,
  raggiunto via droidmedia e libhybris, e il decoder si mette PRIMA dei
  tre software di Chromium. Se rifiuta -- device senza droidmedia, codec
  non supportato dal vendor -- si ripiega da solo sul software.
- Il shim droidmedia e' linkato STATICO: nessuna dipendenza nuova, un
  pacchetto solo per tutti i device, come le versioni precedenti.
- ATTENZIONE: prima prova sul campo della decodifica hardware. Se un
  video non parte o l'app si chiude riaprendo una pagina con video,
  e' qui che bisogna guardare; la 1.8-1 resta installabile a ritroso.

* Thu Sep 17 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.8-1
- Selezione del testo: i due pallini ora si afferrano davvero. Non era
  colpa del motore: lo strato che chiude il menu' contestuale copre
  tutto lo schermo e si mangiava il tocco prima che Chromium lo
  vedesse. Il menu' inoltre stava 16 px sotto la selezione mentre i
  pallini ne sporgono 26, e ne copriva il 40%%.
- I pallini sono ora disegnati dall'app, a tema e con bordo chiaro per
  restare visibili su qualunque pagina. Serviva soprattutto per sapere
  dove sono: senza le loro coordinate, un tocco sul testo selezionato
  e' indistinguibile dalla presa di un pallino.
- Tocco fuori dalla selezione: un tocco solo per chiudere menu' e
  selezione, non piu' tre.
- Privacy, nuovi valori predefiniti: "Non tenere traccia" e "Blocca i
  cookie di terze parti" ora sono ACCESI di serie. Gli altri toggle
  della sezione Privacy non cambiano.

* Sat Sep 06 2026 RootGPT <166707820+RootGPT-YouTube@users.noreply.github.com> - 1.7-1
- Tastiera di sistema (Maliit) al posto della QtVirtualKeyboard in-app:
  il plugin input-context Qt6 e' imbarcato nel bundle (LGPLv2), la
  QtVirtualKeyboard resta come ripiego dove maliit-server manca.
- La tastiera ruota anche in orizzontale: la rotazione passa al
  compositor (contentOrientation) e l'angolo arriva al server maliit
  tramite un container D-Bus interno all'app.
- Corretti due difetti latenti di dimensionamento: zoom della pagina e
  unita' della UI ora si basano sullo schermo, non sulla finestra, che
  si accorcia quando compare la tastiera.
- Grazie a Cristoffer (Imperador) per la segnalazione e le prove.

* Sat Sep 05 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.6-1
- YouTube, controlli del video: il tocco sul video torna a farli comparire.
  Un accorgimento aggiunto a luglio serviva a impedire che quel tocco mettesse
  in pausa il video per sbaglio; da allora YouTube ha cambiato il proprio
  lettore e quell'accorgimento era diventato lui il problema, mangiandosi il
  tocco. Ora l'app non intercetta piu' nulla: si limita a correggere la pausa
  indesiderata se e quando ricompare.
- YouTube, barra di avanzamento: si puo' toccare un punto qualsiasi della barra
  per saltare li'. Il lettore di YouTube si sposta solo se si trascina il dito;
  toccando e basta non succedeva nulla.
- Menu' a tendina delle pagine (le liste «a discesa» dei moduli): tornano a
  rispondere al tocco.

* Fri Aug 14 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.5-1
- Motore aggiornato a QtWebEngine 6.8.4: comprende le correzioni di sicurezza
  di Chromium fino alla 138.0.7204.96.
- Crediti rifatti di conseguenza nella schermata «Informazioni» e nel NOTICE.
* Sun Aug 09 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.4.7-1
- Corretto un difetto introdotto dalla 1.4.6 su alcuni telefoni (per esempio i
  porting con la fotocamera dentro lo schermo, come lo Xiaomi POCO M4 Pro 4G):
  l'app vedeva una striscia in alto riservata dal sistema, la scambiava per la
  tastiera e cercava di riprendersela, finendo per sporgere oltre il bordo
  inferiore dello schermo. Il risultato era una fascia nera in alto e la tastiera
  dell'app tagliata in basso.
- Ora l'app distingue le due cose: si riprende lo schermo solo quando l'area
  sottratta e' grande quanto una tastiera. Dove la striscia riservata e' piccola
  la lascia al sistema e il contenuto resta tutto visibile.
- Sui telefoni gia' a posto e su quelli con la fascia nera della 1.4.6 (Xperia
  10 III e simili) non cambia nulla: verificato su entrambi.

* Tue Jul 28 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.4.6-1
- Risolta la fascia nera in fondo allo schermo (Xperia 10 III e altri): non era un
  difetto di visualizzazione dell'app ma dell'ambiente. Quando la tastiera di
  sistema viene ricaricata (cambio di layout, per esempio il passaggio a Emoji con
  una pressione lunga sulla barra spazio, oppure un riavvio del servizio), il
  compositore continua a tenere riservata l'area della tastiera e la toglie a ogni
  finestra aperta da quel momento in poi, finche' il telefono non viene riavviato.
- L'app ora se ne accorge e si riprende lo schermo intero, ripetendo la richiesta
  anche se l'area viene tolta di nuovo mentre si naviga. Su un dispositivo che non
  ha il problema non cambia assolutamente nulla: nessuna richiesta viene inviata al
  compositore, quindi l'Xperia 10 II non e' toccato.
- Rimedio immediato senza aggiornare, per chi ha la fascia nera adesso: dal
  terminale «systemctl --user restart lipstick» (l'interfaccia si ricarica in pochi
  secondi, non serve riavviare il telefono).
* Fri Jul 24 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.4.5-1
- Corretto lo schermo nero su Xperia 10 II (e possibili altri device): la 1.4
  forzava il fullscreen reale per rimediare alla fascia nera dell'Xperia 10 III,
  ma su altre GPU faceva sparire la pagina web (nera dopo un istante). Ripristinato
  il comportamento di visualizzazione della 1.3 su tutti i dispositivi.
- Restano attive le migliorie 1.4 alle Impostazioni (scheda dedicata, niente
  scroll in cima al cambio di un'opzione). Nota: su alcuni Xperia 10 III puo'
  ricomparire la fascia nera in fondo (cosmetica); e' il compromesso per avere il
  browser di nuovo utilizzabile ovunque.

* Wed Jul 22 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.4-1
- Impostazioni: ora si aprono in una scheda dedicata, senza sovrascrivere la
  pagina su cui ti trovavi (torni indietro e la ritrovi).
- Cambiare un'impostazione (interruttore, motore di ricerca, cartella dei
  download) non riporta piu' la pagina in cima: resti sull'opzione toccata.
- Corretta la fascia nera in fondo allo schermo su Xperia 10 III: la finestra
  ora occupa tutto lo schermo (forzato il fullscreen reale sul compositore).

* Tue Jul 21 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.3-1
- Privacy (task 1.3): tre nuovi interruttori in Impostazioni, TUTTI SPENTI di
  default perche' possono rompere siti: "Blocca i cookie di terze parti",
  "Non inviare il referrer ai siti esterni", "Isola lo storage di terze parti"
  (quest'ultimo agisce al riavvio dell'app: e' un flag di Chromium).
- "Non tenere traccia" ora manda davvero gli header DNT: 1 e Sec-GPC: 1; prima
  era solo JavaScript e nessun segnale partiva sul filo.
- Spente le API che questo browser non usa e che allargano la superficie
  d'attacco: WebBluetooth, WebUSB, WebNFC, IdleDetection, FedCM, WebOTP. WebRTC
  non rivela piu' gli indirizzi della rete locale; le pagine pubbliche non
  possono sondare la rete di casa.
- Il display non si spegne piu' da solo mentre un video e' in riproduzione
  (task #3), nemmeno se il video e' muto. A video fermo il timeout torna quello
  di sistema.
- Correzione: gli interruttori con una cifra nel nome venivano ignorati in
  silenzio dalla pagina Impostazioni.
- Fascia nera in basso alta quanto una tastiera (X10 III): la finestra impone
  ora la propria geometria e non subisce piu' quella del compositor; il bundle
  non pesca piu' plugin Qt6 di sistema (qt.conf) e non eredita variabili Qt5 di
  Sailfish che gli spostavano la geometria sotto i piedi.
- Diagnostica: `touch /home/rootitanium/DEBUG` fa scrivere /tmp/rootitanium.log
  anche ai lanci dall'icona; `rm` per spegnerla.

* Tue Jul 21 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.2-2
- Fascia nera in basso alta quanto una tastiera (Xperia X10 III / SFOS 5.1.0.11,
  segnalata da due utenti, entrambi con Qt Runner installato o rimosso di recente).
  Due cure, su strati diversi dello stesso sintomo:
- qt.conf accanto al binario: i path Qt del bundle SOSTITUISCONO quelli compilati
  (qt_prfxpath=/usr), cosi' i plugin Qt6 di sistema lasciati in /usr/lib64/qt6 da
  Qt Runner non entrano piu' nel nostro processo. QT_PLUGIN_PATH da solo non basta:
  e' additivo.
- Finestra: geometria imposta da Screen invece che subita dal compositor, con
  diagnostica in /tmp/rootitanium.log se viene comunque rimpicciolita.

* Mon Jul 20 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.2-1
- Versione 1.2: i link tappati in altre app (RooTelegram & co.) ora si aprono
  anche quando RooTitanium e' gia' in esecuzione, sempre in una scheda NUOVA.
- .desktop: riga invoker scritta per esteso, senza «--single-instance» (che
  lipstick aggiungeva da se'): con l'app viva quel flag faceva uscire il
  processo prima di consegnare l'URL di %u.
- webengine-smoke: servizio di sessione com.github.RootGPT_YouTube.rootitanium
  (org.freedesktop.Application.openUrl); il processo lanciato per il link passa
  l'URL all'istanza viva e termina, mai una seconda finestra.

* Sun Jul 19 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.1-1
- Versione 1.1: file picker mobile per upload (<input type=file>), Modalita'
  Lettura (Readability.js 0.6.0 bundled, Apache-2.0 in NOTICE), Accept-Language
  dal locale reale, pinch zoom a due dita, fix tasto spazio tastiera.
- Launcher: QML_XHR_ALLOW_FILE_READ=1 (lettura Readability.js dal bundle).
- Trim bundle (~19 MB): rimossi Widgets/LabsPlatform/Pdf(+plugin qpdf)/
  PositioningQuick/Test/QuickTest/WaylandCompositor e moduli QML morti
  (QtTest, Qt/test, QtSensors, QtLocation, QtPositioning, Qt/labs/platform,
  Controls/Imagine, QtQuick/Pdf, QtWayland); strip launcher+webengine-smoke.

* Thu Jul 16 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.0-2
- Includo LICENSE (GPL-3.0) e NOTICE.md (terze parti) sotto %{_defaultlicensedir}
  (obbligo GPL/LGPL: il testo di licenza accompagna il binario distribuito).

* Wed Jul 15 2026 RootGPT-YouTube <rootgpt@users.noreply.github.com> - 1.0-1
- Primo pacchetto: RPM self-contained (bundle Qt6 WebEngine in /home/rootitanium),
  launcher ELF /usr/bin/harbour-rootitanium, .desktop con [X-Sailjail] Sandboxing=Disabled.
