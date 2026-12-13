/* RooTitanium — launcher ELF per SailfishOS (sailjail richiede un ELF come Exec,
 * non uno script). Equivalente compilato di run.sh: imposta l'env del bundle e
 * fa execv di webengine-smoke con argv[0] forgiato = path del launcher, cosi'
 * la cover di jolla-home combacia (cmdline == riga Exec) e main.cpp risolve
 * test.qml da dirname(argv[0]).  RILASCIO: niente remote-debugging ne' log verbosi.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <libgen.h>
#include <limits.h>

static char HERE[PATH_MAX];

/* setenv "name=HERE/suffix" (overwrite) */
static void set_here(const char *name, const char *suffix, int overwrite) {
    char buf[PATH_MAX * 2];
    snprintf(buf, sizeof(buf), "%s%s", HERE, suffix);
    setenv(name, buf, overwrite);
}

int main(int argc, char **argv) {
    /* Il launcher vive in /usr/bin/ (sailjail: "Legacy apps must be in /usr/bin/"),
     * ma il bundle e' installato dall'RPM in /home/rootitanium (path fisso). */
    strncpy(HERE, "/home/rootitanium", sizeof(HERE) - 1); HERE[sizeof(HERE)-1] = '\0';

    /* --- diagnostica sul campo, spenta per default ---
     * Se esiste /home/rootitanium/DEBUG, stdout+stderr vanno in
     * /tmp/rootitanium.log e i log Qt diventano verbosi. Il file lo crea
     * l'utente che segnala un problema:  touch /home/rootitanium/DEBUG
     * poi riavvia l'app e manda il log; per spegnere, rm del file.
     *
     * Perche' esiste: il redirect su /tmp/rootitanium.log vive solo nel run.sh
     * di SVILUPPO. Dai lanci veri (icona -> questo launcher -> execv) non c'e'
     * mai stato alcun log, quindi sul campo eravamo ciechi: la fascia nera su
     * X10 III e' stata inseguita per ipotesi, e tre ipotesi su tre sono cadute.
     * I descrittori aperti qui sopravvivono all'execv piu' sotto. */
    {
        char dbg[PATH_MAX];
        snprintf(dbg, sizeof(dbg), "%s/DEBUG", HERE);
        if (access(dbg, F_OK) == 0) {
            if (freopen("/tmp/rootitanium.log", "w", stdout) &&
                freopen("/tmp/rootitanium.log", "a", stderr)) {
                setvbuf(stdout, NULL, _IOLBF, 0);
                setvbuf(stderr, NULL, _IOLBF, 0);
                setenv("QT_LOGGING_RULES", "qt.webengine*=true;qt.qpa*=true", 1);
                /* senza questo i console.log/warning QML non arrivano a stderr
                 * quando stderr non e' una tty (qui e' un file) */
                setenv("QT_FORCE_STDERR_LOGGING", "1", 1);
                fprintf(stderr, "[rt] launcher: diagnostica attiva (%s presente)\n", dbg);
            }
        }
    }

    /* LD_LIBRARY_PATH = HERE/lib : path sistema/hybris : LD_LIBRARY_PATH esistente.
     * Il suffisso dei path di sistema segue l'architettura del pacchetto:
     * lib64 su aarch64, lib sul pacchetto armv7hl (userspace Sailfish a 32 bit,
     * HAL android a 32 bit in /system/lib, /vendor/lib...). */
#if defined(__aarch64__)
#define RT_LIB "lib64"
#else
#define RT_LIB "lib"
#endif
    {
        const char *old = getenv("LD_LIBRARY_PATH");
        char buf[PATH_MAX * 3];
        snprintf(buf, sizeof(buf),
                 "%s/lib:/usr/" RT_LIB ":/usr/libexec/droid-hybris/system/" RT_LIB
                 ":/system/" RT_LIB ":/vendor/" RT_LIB ":/odm/" RT_LIB "%s%s",
                 HERE, old && *old ? ":" : "", old ? old : "");
        setenv("LD_LIBRARY_PATH", buf, 1);
    }
    set_here("QT_PLUGIN_PATH", "/plugins", 1);
    set_here("QT_QPA_PLATFORM_PLUGIN_PATH", "/plugins/platforms", 1);
    set_here("QML2_IMPORT_PATH", "/qml", 1);
    set_here("QML_IMPORT_PATH", "/qml", 1);
    set_here("QTWEBENGINEPROCESS_PATH", "/libexec/QtWebEngineProcess", 1);
    set_here("QTWEBENGINE_RESOURCES_PATH", "/resources", 1);
    set_here("QTWEBENGINE_LOCALES_PATH", "/locales", 1);
    /* Modalita' Lettura: test.qml legge Readability.js dal bundle via XHR
     * file://, che Qt6 blocca di default senza questa variabile */
    setenv("QML_XHR_ALLOW_FILE_READ", "1", 1);

    /* Igiene dell'ambiente ereditato dalla sessione SFOS.
     * La sessione utente esporta variabili pensate per il Qt5 PATCHATO di
     * Sailfish, e il nostro Qt6 upstream le eredita e le legge davvero
     * (QT_WAYLAND_RESIZE_AFTER_SWAP e' presente in libQt6WaylandClient del
     * bundle). Verificato il 21 lug 2026 con `systemctl --user show-environment`
     * su due device: QT_QPA_PLATFORM=wayland, QT_WAYLAND_RESIZE_AFTER_SWAP=1,
     * QMLSCENE_DEVICE=customcontext, QT_WAYLAND_FORCE_DPI=96.
     *
     * - QT_QPA_PLATFORM: era setenv(...,0) = "non sovrascrivere". Intento
     *   dichiarato «rispettiamo quello che passa lipstick», effetto reale: dai
     *   lanci da ICONA il bundle usava il plugin wayland generico e mai il
     *   nostro wayland-egl. Ora si impone.
     * - QT_WAYLAND_RESIZE_AFTER_SWAP: fa seguire la geometria della finestra al
     *   buffer dopo lo swap; e' la stessa variabile che rinigus rimuove in
     *   qt-runner 0.4.0 perche' bloccava le app Qt. Fuori.
     * - QMLSCENE_DEVICE=customcontext: adaptation del scenegraph Qt5 di SFOS,
     *   inesistente in Qt6. Fuori per igiene.
     * NB: QT_WAYLAND_FORCE_DPI=96 resta: e' gia' compensato a valle da
     * --force-device-scale-factor (vedi flag Chromium piu' sotto). */
    setenv("QT_QPA_PLATFORM", "wayland-egl", 1);
    unsetenv("QT_WAYLAND_RESIZE_AFTER_SWAP");
    unsetenv("QMLSCENE_DEVICE");
    /* Nessuna decorazione client-side: l'app e' fullscreen e la decorazione le
     * MANGIA area utile. Oggi la variabile arriva dalla sessione SFOS, ma
     * dipendere da lei e' proprio l'errore che ci e' costato la geometria
     * (vedi sopra). Misurato il 21 lug lanciando senza: finestra 1074x2487 su
     * schermo 1080x2520, con la riga "[rt] geometria finestra ..." nel log. */
    setenv("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1", 1);
    {
        const char *xrd = getenv("XDG_RUNTIME_DIR");
        if (!xrd || !*xrd) {
            char buf[64];
            snprintf(buf, sizeof(buf), "/run/user/%u", (unsigned)getuid());
            setenv("XDG_RUNTIME_DIR", buf, 1);
            xrd = getenv("XDG_RUNTIME_DIR");
        }
        setenv("WAYLAND_DISPLAY", "wayland-0", 0);
        const char *dbus = getenv("DBUS_SESSION_BUS_ADDRESS");
        if (!dbus || !*dbus) {
            char buf[PATH_MAX];
            snprintf(buf, sizeof(buf), "unix:path=%s/dbus/user_bus_socket", xrd);
            setenv("DBUS_SESSION_BUS_ADDRESS", buf, 1);
        }
    }

    /* Tastiera: quella di SISTEMA (Maliit) quando si puo', la nostra
     * QtVirtualKeyboard come ripiego.
     *
     * La sessione SFOS esporta QT_IM_MODULE=Maliit, ma con quel valore Qt cerca
     * un plugin di nome "Maliit" e, se non lo trova, NON ripiega sul text-input
     * di Wayland: usa l'input context "compose", che tastiere non ne apre
     * (provato sul POCO M4 Pro il 6 set 2026: nessuna tastiera). Il plugin vero
     * e' `libmaliitplatforminputcontextplugin.so` (chiave "maliit"), che parla
     * con maliit-server via DBus: sta in chum:testing, cioe' NON su un device
     * pulito, quindi ce lo portiamo nel bundle e lo carichiamo dai NOSTRI path
     * (qt.conf resta com'e': i plugin di sistema restano fuori).
     *
     * Due condizioni, entrambe necessarie: il plugin nel bundle e maliit-server
     * sul device. Se manca una delle due si torna alla tastiera in-app, che per
     * questo resta imbarcata. */
    {
        char plug[PATH_MAX];
        snprintf(plug, sizeof(plug),
                 "%s/plugins/platforminputcontexts/libmaliitplatforminputcontextplugin.so",
                 HERE);
        if (access(plug, R_OK) == 0 && access("/usr/bin/maliit-server", X_OK) == 0) {
            setenv("QT_IM_MODULE", "maliit", 1);
        } else {
            setenv("QT_IM_MODULE", "qtvirtualkeyboard", 1);
            setenv("QT_VIRTUALKEYBOARD_STYLE", "rt", 0);
            set_here("QT_VIRTUALKEYBOARD_LAYOUT_PATH", "/kbd-layouts", 0);
        }
    }
    /* solo se la sessione non lo passa: fallback neutro, non italiano. LANG
     * pilota Qt.locale() e quindi l'Accept-Language dei profili: un default
     * italiano servirebbe pagine in italiano a utenti stranieri. */
    setenv("LANG", "en_US.UTF-8", 0);

    /* Chromium: no sandbox (bundle non installato di sistema), EGL, fix touch */
    setenv("QTWEBENGINE_DISABLE_SANDBOX", "1", 1);
    /* I flag che l'utente mette in QTWEBENGINE_CHROMIUM_FLAGS (es.
     * --widevine-path) si AGGIUNGONO ai nostri, in coda: prima li
     * sostituivano tutti e si perdevano sandbox, EGL, scala e tocco. */
    static const char rt_flags[] =
           "--no-sandbox --disable-gpu-sandbox --use-gl=egl --disable-seccomp-filter-sandbox "
           "--touch-events=enabled "
           "--blink-settings=availablePointerTypes=2,availableHoverTypes=1,primaryPointerType=2,primaryHoverType=1 "
           "--force-device-scale-factor=2.6214 --touch-slop-distance=28 "
           /* pinch zoom a due dita: pipeline page-scale mobile; non cambia le
            * metriche viste dalle pagine (innerWidth/dpr/screen.* invariati) */
           "--enable-viewport "
           /* task 1.3 §A — superficie d'attacco che non usiamo: sono API che su
            * questo device non servono a nulla e costano zero da spegnere
            * (non girano). Verificate presenti in Chromium 122. */
           "--disable-features=WebBluetooth,WebUSB,WebNFC,IdleDetection,FedCm,WebOTP "
           /* WebRTC non deve rivelare gli IP locali (LAN) ai siti */
           "--force-webrtc-ip-handling-policy=default_public_interface_only "
           /* una pagina pubblica non puo' sondare la rete locale */
           "--enable-features=BlockInsecurePrivateNetworkRequests"
#if defined(__arm__) && !defined(__aarch64__)
           /* Solo armv7hl: il compilatore ottimizzante di V8 (Turboshaft) va in
            * SIGSEGV sui 32 bit ARM ottimizzando il WebAssembly (segnalazione XA2
            * del 13/12/2026, portablemarkdown.com: crash in AddPredecessor e nel
            * GraphVisitor di DeadCodeEliminationReducer, thread ThreadPoolForeground;
            * verificato che con questo flag la pagina funziona). Il WebAssembly resta
            * sul compilatore di base Liftoff: più lento, ma la pagina non muore.
            * Un --js-flags dell'utente, accodato dopo, prende il posto di questo. */
           " --js-flags=--liftoff-only"
#endif
           ;
    {
        const char *user = getenv("QTWEBENGINE_CHROMIUM_FLAGS");
        if (user && *user) {
            size_t n = sizeof(rt_flags) + 1 + strlen(user);
            char *all = malloc(n);
            if (all) {
                snprintf(all, n, "%s %s", rt_flags, user);
                setenv("QTWEBENGINE_CHROMIUM_FLAGS", all, 1);
                free(all);
            }
        } else {
            setenv("QTWEBENGINE_CHROMIUM_FLAGS", rt_flags, 1);
        }
    }

    /* execv del binario webengine-smoke, ma con argv[0] FORGIATO =
     * /usr/bin/harbour-rootitanium, cioe' il PERCORSO COMPLETO del binario
     * della riga Exec del .desktop. Lipstick riconosce la finestra di un'app
     * confrontando la cmdline del processo client (/proc/PID) con la riga
     * Exec; se non combacia:
     *   - all'avvio resta una cover-segnaposto "in avvio" (doppia cover);
     *   - toccando l'icona con l'app gia' aperta, lipstick non trova la
     *     finestra, non la porta avanti e rilancia l'app (task 2.5 #3).
     * Il confronto e' sul percorso intero, non sul basename: misurato il
     * 10 ott sul POCO (/home/rootitanium/harbour-rootitanium = mai
     * riconosciuta; /usr/bin/harbour-rootitanium = riconosciuta).
     * main.cpp trova test.qml da /proc/self/exe, non da argv[0]. */
    char bin[PATH_MAX];
    snprintf(bin, sizeof(bin), "%s/webengine-smoke", HERE);
    char argv0[] = "/usr/bin/harbour-rootitanium";
    char **nargv = malloc(sizeof(char *) * (argc + 1));
    if (!nargv) return 1;
    nargv[0] = argv0;                  /* argv[0] = /usr/bin/harbour-rootitanium */
    for (int i = 1; i < argc; i++) nargv[i] = argv[i];
    nargv[argc] = NULL;
    execv(bin, nargv);
    fprintf(stderr, "rootitanium-launch: execv %s fallita\n", bin);
    return 1;
}
