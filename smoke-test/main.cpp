// RooTitanium smoke test: mini launcher WebEngineView per verificare che
// qt6-qtwebengine 6.8.3 (build nativa) renderizzi sul device via GPU/hybris.
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#include <QtWebEngineCore/qwebengineglobalsettings.h>
#include <QUrl>
#include <QFileInfo>
#include <QFile>
#include <QString>
#include <QByteArray>
#include <QStandardPaths>
#include <QDir>
#include <QRegularExpression>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusServer>
#include <QDBusAbstractAdaptor>
#include <QThread>
#include <unistd.h>
#include <QSemaphore>
#include <QVariantMap>
#include <QVariantList>
#include <QProcess>
#include <QStringList>
#include <QTimer>
#include <QDebug>
#include <atomic>
#include <functional>
#include <utility>
#include <thread>
#include <chrono>
#include <signal.h>
#include <limits.h>
#include <sys/prctl.h>
#include <QDBusConnectionInterface>
#include <QWindow>
#include <QPointer>
#include <QScreen>
#include <QEventPoint>
#include <QInputDevice>
#include <QPointingDevice>
#include <QTouchEvent>
#include <QRectF>
#include <QtGui/private/qeventpoint_p.h>
#include <qpa/qwindowsysteminterface.h>
#include <QHash>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <algorithm>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSet>
#include <QTemporaryDir>
#include <QDateTime>
#include <QNetworkCookie>
#include <QtSql/QSqlDatabase>
#include <QtSql/QSqlQuery>
#include <QtSql/QSqlError>
#include <qpa/qplatformnativeinterface.h>
#include <wayland-client.h>
// interceptor header (QtWebEngineCore) + profilo QML (QQuickWebEngineProfile
// espone setUrlRequestInterceptor come metodo C++ pubblico, verificato in 6.8.3)
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QtWebEngineCore/qtwebenginecoreglobal.h>
#include <QtWebEngineCore/QWebEngineCookieStore>
// «Traduci pagina» (Bergamot): schema interno rtres:// + scaricamento dei modelli
#include <QtWebEngineCore/QWebEngineUrlScheme>
#include <QtWebEngineCore/QWebEngineUrlSchemeHandler>
#include <QtWebEngineCore/QWebEngineUrlRequestJob>
#include <QBuffer>
#include <QSaveFile>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QtWebEngineQuick/qquickwebengineprofile.h>
#include <QtWebEngineCore/qwebengineextensionmanager.h>
#include <QtWebEngineCore/qwebengineextensioninfo.h>
#include <QtWebEngineCore/QWebEngineNotification>
#include <QtWebEngineCore/QWebEnginePermission>
#include <QLocale>
#include <QQmlEngine>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDataStream>
#include <QImage>
#include <QPointer>
#include <QDBusArgument>
#include <QDBusMetaType>
#include <dlfcn.h>
#include <QDateTime>

// ⚠️ Link visitati (cancellazione selettiva della cronologia, 12 ott 2026).
// Chromium tiene la sua lista dei link visitati (il colore :visited) e Qt la
// espone SOLO su QWebEngineProfile C++ (clearVisitedLinks); il profilo QML non
// ha nulla di equivalente (verificato nei qmltypes e negli header 6.140).
// Ci arriviamo dagli interni: QQuickWebEngineProfile::d_ptr ->
// QQuickWebEngineProfilePrivate::m_profileAdapter -> ProfileAdapter::
// visitedLinksManager(). Le due classi del core sono esportate dalla libreria,
// solo i due membri sono privati: li leggiamo con il trucco standard e legale
// dell'istanza esplicita di template (l'accesso non viene controllato negli
// argomenti di un'istanza esplicita), senza toccare la memoria a mano.
// E' accettabile SOLO perche' portiamo con noi questo Qt esatto: la struttura
// non puo' cambiare sotto i piedi. Senza gli header (es. Qt 6.8) il blocco non
// si compila e le funzioni rispondono false: il QML resta com'era.
#if __has_include(<QtWebEngineQuick/private/qquickwebengineprofile_p.h>) && __has_include("profile_adapter.h") && __has_include("visited_links_manager_qt.h")
#define RT_VISITED_LINKS 1
#include <QtWebEngineQuick/private/qquickwebengineprofile_p.h>
#include "profile_adapter.h"
#include "visited_links_manager_qt.h"
namespace rtpriv {
template <typename Tag, typename Tag::type M>
struct Ruba { friend typename Tag::type prendi(Tag) { return M; } };
struct ProfiloD { using type = QScopedPointer<QQuickWebEngineProfilePrivate> QQuickWebEngineProfile::*; friend type prendi(ProfiloD); };
struct ProfiloAdapter { using type = QPointer<QtWebEngineCore::ProfileAdapter> QQuickWebEngineProfilePrivate::*; friend type prendi(ProfiloAdapter); };
template struct Ruba<ProfiloD, &QQuickWebEngineProfile::d_ptr>;
template struct Ruba<ProfiloAdapter, &QQuickWebEngineProfilePrivate::m_profileAdapter>;
static QtWebEngineCore::VisitedLinksManagerQt *visitati(QQuickWebEngineProfile *p)
{
    if (!p) return nullptr;
    QQuickWebEngineProfilePrivate *d = (p->*prendi(ProfiloD())).data();
    if (!d) return nullptr;
    QtWebEngineCore::ProfileAdapter *a = (d->*prendi(ProfiloAdapter())).data();
    return a ? a->visitedLinksManager() : nullptr;
}
} // namespace rtpriv
#endif

// Interceptor header HTTP: riscrive il terzetto Sec-CH-UA low-entropy che Qt
// NON espone al QML (WebEngineClientHints tocca solo la parte high-entropy JS).
// Brand "Google Chrome" invece di "Chromium" (gli anti-bot diffidano di
// Chromium). Verificato via CDP: setHttpHeader sovrascrive davvero i Sec-CH-UA.
// Stato dei toggle privacy (task 1.3 §E), condiviso fra QML, interceptor e
// cookie filter. atomic perché l'interceptor e il filtro cookie possono essere
// invocati da thread diversi da quello del QML.
// I valori iniziali rispecchiano i default del QML (loadCfg li sovrascrive con
// la kv prima che parta qualunque richiesta): tenerli allineati, altrimenti
// "default" vuol dire due cose diverse nei due file.
struct PrivacyFlags {
    std::atomic<bool> dnt{true};           // DNT: 1 + Sec-GPC: 1
    std::atomic<bool> noReferrer{false};   // niente Referer verso terze parti
    std::atomic<bool> block3pCookies{false};   // spento di default dalla 3.5 (scelta utente 7 dic), come il QML
};
static PrivacyFlags g_privacy;

// Identità dichiarata nei Sec-CH-UA low-entropy: segue lo user agent scelto
// nelle Impostazioni (5 dic 2026). Se lo UA dice Windows e gli header dicono
// Android, gli anti-bot lo notano. Il QML la aggiorna da applyClientHints().
// platform = indice in kUaPlatforms (atomic: niente QString fra thread).
static const char *const kUaPlatforms[] = { "\"Android\"", "\"Linux\"", "\"Windows\"",
                                            "\"macOS\"", "\"Chrome OS\"" };
struct UaHints {
    std::atomic<bool> chromium{true};   // false = UA non Chrome: header lasciati a Qt
    std::atomic<bool> mobile{true};
    std::atomic<int> platform{0};
};
static UaHints g_uaHints;

class HeaderInterceptor : public QWebEngineUrlRequestInterceptor
{
    Q_OBJECT
public:
    using QWebEngineUrlRequestInterceptor::QWebEngineUrlRequestInterceptor;
    void interceptRequest(QWebEngineUrlRequestInfo &info) override
    {
        // versione letta dal motore (task 2.6 #3): con la 122 scritta a mano
        // il passaggio a Chromium 140 lasciava l'header indietro
        static const QByteArray secChUa = [] {
            const QByteArray major = QByteArray(qWebEngineChromiumVersion()).split('.').value(0);
            return QByteArray("\"Google Chrome\";v=\"") + major + "\", \"Chromium\";v=\"" + major
                   + "\", \"Not:A-Brand\";v=\"24\"";
        }();
        if (g_uaHints.chromium.load(std::memory_order_relaxed)) {
            info.setHttpHeader("sec-ch-ua", secChUa);
            info.setHttpHeader("sec-ch-ua-mobile",
                               g_uaHints.mobile.load(std::memory_order_relaxed) ? "?1" : "?0");
            info.setHttpHeader("sec-ch-ua-platform",
                               kUaPlatforms[g_uaHints.platform.load(std::memory_order_relaxed)]);
        }

        // --- task 1.3 §B: segnali di preferenza, solo col toggle acceso ---
        // Finora "Non tenere traccia" era SOLO JS (navigator.doNotTrack): nessun
        // header partiva davvero. Ora è un segnale vero sul filo.
        if (g_privacy.dnt.load(std::memory_order_relaxed)) {
            info.setHttpHeader("DNT", "1");
            info.setHttpHeader("Sec-GPC", "1");
        }

        // --- task 1.3 §B: Referer cross-origin ---
        // Il valore non è nascondere quale pagina si stava leggendo (lo copre già
        // strict-origin-when-cross-origin): è che ogni terza parte incorporata
        // riceve "Referer: https://quel-sito/" a ogni pixel, font o script, e
        // impara che stai su quel sito ANCHE con i cookie di terze parti bloccati.
        // Verificato il 20 lug: setHttpHeader("Referer", "") azzera davvero
        // l'header, Chromium non lo reimposta a valle (4 casi di test in
        // Documentation/TASK-1.3-hardening.md).
        if (g_privacy.noReferrer.load(std::memory_order_relaxed) && isCrossSite(info)) {
            info.setHttpHeader("Referer", QByteArray());
            // 19 dic 2026: qui si svuotava anche Authorization. Toglieva le credenziali
            // a OGNI richiesta verso un altro sito, non solo ai redirect: l'estensione
            // Bitwarden riceveva 401 dal proprio server e disconnetteva subito dopo la
            // password; lo stesso per i siti con le API su un altro dominio.
        }
    }

private:
    // "Cross-site" approssimato per confronto di suffisso: Qt non espone il
    // registrable domain (eTLD+1). Il confronto host-contro-host puro, usato nel
    // test del 20 lug, tratta www.sito.it → cdn.sito.it come cross e toglie il
    // Referer anche ai CDN dello stesso proprietario: rompe siti veri. Qui si
    // confrontano le ultime due etichette (sito.it), che copre il caso comune;
    // resta impreciso sui suffissi a due livelli (.co.uk → "co.uk"), dove al
    // massimo si è più permissivi, mai più aggressivi. Scelta fra le due
    // lasciate aperte dal piano §B, presa in implementazione.
    static QString sameSiteKey(const QString &host)
    {
        const QStringList parts = host.split(QLatin1Char('.'), Qt::SkipEmptyParts);
        if (parts.size() <= 2) return host;
        return parts.mid(parts.size() - 2).join(QLatin1Char('.'));
    }

    static bool isCrossSite(const QWebEngineUrlRequestInfo &info)
    {
        const QString first = info.firstPartyUrl().host();
        const QString req   = info.requestUrl().host();
        if (first.isEmpty() || req.isEmpty()) return false;   // dato mancante: non si tocca
        return sameSiteKey(first).compare(sameSiteKey(req), Qt::CaseInsensitive) != 0;
    }
};

// ===================== primo piano su richiesta (task 2.5 #3) =====================
// Un link in arrivo deve portare avanti l'app anche se e' in cover. Il client
// Qt6 parla xdg-shell, che non ha alcuna richiesta di raise; lipstick pero'
// espone ancora qt_surface_extension, il protocollo con cui le app Qt5/Silica
// fanno QWindow::raise(): la sua richiesta `raise` finisce in
// LipstickCompositor::windowRaised, cioe' nel primo piano. Qt6 non lo usa
// piu', quindi lo parliamo a mano: interfacce scritte qui (niente scanner), con
// l'ordine dei messaggi letto dai metadati di libQt5Compositor sul device:
// richieste update_generic_property, set_content_orientation_mask,
// set_window_flags, raise, lower; eventi onscreen_visibility,
// set_generic_property, close.
extern "C" {
static const struct wl_interface *rt_null_types[] = { nullptr, nullptr };
static const struct wl_message rt_ext_requests[] = {
    { "update_generic_property", "sa", rt_null_types },
    { "set_content_orientation_mask", "i", rt_null_types },
    { "set_window_flags", "i", rt_null_types },
    { "raise", "", rt_null_types },
    { "lower", "", rt_null_types },
};
static const struct wl_message rt_ext_events[] = {
    { "onscreen_visibility", "i", rt_null_types },
    { "set_generic_property", "sa", rt_null_types },
    { "close", "", rt_null_types },
};
static const struct wl_interface rt_qt_extended_surface_interface = {
    "qt_extended_surface", 1, 5, rt_ext_requests, 3, rt_ext_events };
static const struct wl_interface *rt_getext_types[] = {
    &rt_qt_extended_surface_interface, &wl_surface_interface };
static const struct wl_message rt_surfext_requests[] = {
    { "get_extended_surface", "no", rt_getext_types },
};
static const struct wl_interface rt_qt_surface_extension_interface = {
    "qt_surface_extension", 1, 1, rt_surfext_requests, 0, nullptr };
}

class RtWindowRaiser
{
public:
    // true se la richiesta e' partita (non che lipstick l'abbia onorata)
    static bool raise()
    {
        QWindow *w = nullptr;
        for (QWindow *c : QGuiApplication::topLevelWindows())
            if (c->isVisible()) { w = c; break; }
        if (!w) return false;
        if (!ensure(w)) return false;
        wl_proxy_marshal(s_ext, 3 /* raise */);
        wl_display_flush(s_display);
        return true;
    }

private:
    static bool ensure(QWindow *w)
    {
        if (s_ext && s_window == w) return true;
        auto *wa = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>();
        QPlatformNativeInterface *ni = QGuiApplication::platformNativeInterface();
        if (!wa || !ni) return false;
        s_display = wa->display();
        auto *surface = static_cast<wl_surface *>(
            ni->nativeResourceForWindow(QByteArrayLiteral("surface"), w));
        if (!s_display || !surface) return false;
        if (!s_surfext && !bindExtension()) {
            qWarning("[rt] qt_surface_extension assente: niente primo piano automatico");
            return false;
        }
        if (s_ext) wl_proxy_destroy(s_ext);
        s_ext = wl_proxy_marshal_constructor(s_surfext, 0, &rt_qt_extended_surface_interface,
                                             nullptr, surface);
        if (!s_ext) return false;
        // la coda privata serviva solo al registry: gli eventi della superficie
        // (close compreso) li consegna il ciclo di Qt sul main thread
        wl_proxy_set_queue(s_ext, nullptr);
        wl_proxy_add_listener(s_ext, reinterpret_cast<void (**)(void)>(const_cast<Listener *>(&s_listener)), nullptr);
        s_window = w;
        return true;
    }

    // registry su una coda PRIVATA: un roundtrip sulla coda di Qt
    // consegnerebbe fuori tempo i suoi eventi
    static bool bindExtension()
    {
        wl_event_queue *q = wl_display_create_queue(s_display);
        auto *wrapped = static_cast<wl_display *>(wl_proxy_create_wrapper(s_display));
        wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrapped), q);
        wl_registry *reg = wl_display_get_registry(wrapped);
        static const wl_registry_listener rl = {
            [](void *, wl_registry *r, uint32_t name, const char *iface, uint32_t) {
                if (!s_surfext && strcmp(iface, "qt_surface_extension") == 0)
                    s_surfext = static_cast<wl_proxy *>(
                        wl_registry_bind(r, name, &rt_qt_surface_extension_interface, 1));
            },
            [](void *, wl_registry *, uint32_t) {}
        };
        wl_registry_add_listener(reg, &rl, nullptr);
        wl_display_roundtrip_queue(s_display, q);
        wl_registry_destroy(reg);
        wl_proxy_wrapper_destroy(wrapped);
        if (s_surfext) wl_proxy_set_queue(s_surfext, nullptr);
        wl_event_queue_destroy(q);
        return s_surfext != nullptr;
    }

    static inline wl_display *s_display = nullptr;
    static inline wl_proxy *s_surfext = nullptr;
    static inline wl_proxy *s_ext = nullptr;
    static inline QWindow *s_window = nullptr;

    // Eventi della superficie estesa. `close` va onorato: e' il gesto di
    // chiusura dalla cover, che con la superficie estesa lipstick potrebbe
    // mandare da qui invece che da xdg_toplevel.
    struct Listener {
        void (*onscreen_visibility)(void *, wl_proxy *, int32_t);
        void (*set_generic_property)(void *, wl_proxy *, const char *, wl_array *);
        void (*close)(void *, wl_proxy *);
    };
    static inline const Listener s_listener = {
        [](void *, wl_proxy *, int32_t) {},
        [](void *, wl_proxy *, const char *, wl_array *) {},
        [](void *, wl_proxy *) {
            qInfo("[rt] chiusura richiesta da lipstick (qt_extended_surface.close)");
            if (s_window) s_window->close();
        },
    };

};

// Link aperti da ALTRE app (task 1.2 #1, rivisto in 2.5 #3). Dalla 2.5 il
// .desktop dichiara X-Maemo-Service/Object-Path/Method: lipstick e
// libcontentaction chiamano openUrl QUI, sull'istanza viva, invece di eseguire
// la riga Exec; ad app chiusa la avvia il .service di attivazione DBus. Resta
// anche il vecchio inoltro: un secondo processo lanciato con un URL trova il
// nome occupato e lo passa qui prima di uscire (main()). Interfaccia standard
// org.freedesktop.Application, come in RooTheater.
// Sveglia da Foghorn ad app chiusa (task 2.8 #0): il processo parte nascosto,
// recapita la push al motore (che sveglia il service worker del sito, e la
// notifica esce da RtNotifier) e si richiude da solo se nessuno lo apre.
// g_wakeHidden = siamo una sveglia e la finestra non e' ancora stata mostrata.
static std::atomic<bool> g_wakeHidden{false};
static std::atomic<qint64> g_wakeActivity{0};   // ms dell'ultima push o notifica
static std::atomic<qint64> g_wakePush{0};       // ms dell'ultima push arrivata
static std::atomic<qint64> g_wakeNotif{0};      // ms dell'ultima notifica mostrata
static void wakeTouch() { g_wakeActivity = QDateTime::currentMSecsSinceEpoch(); }

// ===================== notifiche dei siti (task 2.7 #1) =====================
// Senza un ricevitore di presentNotification il permesso «Notifiche» si
// concedeva ma non compariva nulla. Qui ogni notifica del motore diventa una
// notifica di sistema (org.freedesktop.Notifications di lipstick).
// Tocco sulla notifica: lipstick chiama il nostro rtNotificationClicked (hint
// x-nemo-remote-action-default) → click() verso il sito + primo piano. Con
// l'app chiusa il .service di attivazione DBus la riavvia e si apre l'origine.
class RtNotifier : public QObject
{
    Q_OBJECT
public:
    RtNotifier(const QString &busName, const QString &objPath)
        : m_busName(busName), m_objPath(objPath)
    {
        QDBusConnection::sessionBus().connect(
            QString(), QStringLiteral("/org/freedesktop/Notifications"),
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("NotificationClosed"),
            this, SLOT(onSystemClosed(uint,uint)));
    }

    std::atomic<bool> enabled{true};   // interruttore «Permessi App › Notifiche»

    void attach(QQuickWebEngineProfile *p)
    {
        connect(p, &QQuickWebEngineProfile::presentNotification, this, &RtNotifier::present);
        m_profiles.append(p);
    }

    // Tocco su una notifica di un processo precedente (patch 0310 del motore):
    // il motore consegna il click al service worker del sito, che apre la sua
    // pagina come ad app aperta. false = motore senza la patch.
    bool clickPersistent(const QString &id, const QString &origin)
    {
        if (!m_click || id.isEmpty()) return false;
        m_click(id.toUtf8().constData(), origin.toUtf8().constData());
        return true;
    }

    // true = notifica ancora nostra: click() inoltrato al sito
    bool activate(const QString &key)
    {
        auto it = m_items.find(key);
        const bool ours = it != m_items.end() && it->n;
        qWarning("[rt] notifica %s toccata: %s", qPrintable(key), ours ? "click al sito" : "non piu' nostra");
        if (!ours) return false;
        it->n->click();
        return true;
    }

    // Push arrivata per un sito (richiesta utenti #3, avito). Se entro 10 s il
    // sito non mostra niente, una notifica nostra: Chrome fa lo stesso (dopo un
    // piccolo budget) con «sito aggiornato in background», QtWebEngine invece
    // tace (silent_push_allowed sempre vero). Casi misurati: service worker
    // senza gestore «push» (m.avito.ru) e payload aesgcm, che UnifiedPush non
    // puo' decifrare perche' Foghorn passa solo il corpo.
    void pushArrived(const QString &origin)
    {
        if (origin.isEmpty() || !enabled.load()) return;
        const QString o = bareOrigin(origin);
        const qint64 t = QDateTime::currentMSecsSinceEpoch();
        QTimer::singleShot(10000, this, [this, o, t]() {
            if (m_lastShown.value(o) >= t) return;
            // permesso revocato: il motore ha scartato la push di proposito, e
            // la notifica generica sarebbe proprio quella che l'utente ha tolto
            if (!notificationsGranted(o)) {
                qInfo("[rt] push di %s senza permesso: nessuna notifica", qPrintable(o));
                return;
            }
            qWarning("[rt] push di %s senza notifica del sito: mostro quella generica", qPrintable(o));
            presentGeneric(o);
        });
    }

private slots:
    void present(QWebEngineNotification *n)
    {
        if (!n) return;
        // il profilo QML la consegna con proprieta' JavaScript: nessun handler
        // QML la tiene, quindi la gestiamo noi (la cancelliamo noi alla chiusura)
        QQmlEngine::setObjectOwnership(n, QQmlEngine::CppOwnership);
        // incognito: niente notifiche (il QML nega gia' il permesso, come
        // Chrome; questo e' il paracadute). Si guarda qui e non all'attach
        // perche' il profilo normale nasce off-the-record e cambia dopo
        auto *prof = qobject_cast<QQuickWebEngineProfile *>(sender());
        if (!enabled.load() || (prof && prof->isOffTheRecord())) { n->deleteLater(); return; }
        wakeTouch();
        g_wakeNotif = QDateTime::currentMSecsSinceEpoch();

        // stesso tag dello stesso sito = sostituisce la precedente (come Chrome).
        // Senza tag mai: matches() confronta solo tag e origine, e due notifiche
        // senza tag dello stesso sito si sarebbero cancellate a vicenda
        uint replaces = 0;
        for (auto it = m_items.begin(); !n->tag().isEmpty() && it != m_items.end(); ++it) {
            if (it->n && it->n->matches(n)) {
                replaces = it->id;
                it->n->deleteLater();
                m_items.erase(it);
                break;
            }
        }
        // il pid nella chiave: dopo un riavvio la chiave di una notifica
        // vecchia non deve combaciare con una nuova del processo nuovo
        const QString key = QString::number(QCoreApplication::applicationPid()) + '-' + QString::number(++m_seq);
        const QString origin = n->origin().toString();
        QString host = n->origin().host();
        // notifica di un'estensione (chrome.notifications, patch 0318 del motore):
        // l'origine è chrome-extension://<id>, all'utente si mostra il nome
        if (n->origin().scheme() == QLatin1String("chrome-extension") && prof && prof->extensionManager()) {
            const auto exts = prof->extensionManager()->extensions();
            for (const QWebEngineExtensionInfo &e : exts)
                if (e.id() == host) { host = e.name(); break; }
        }
        // id persistente (notifica di un service worker): vale solo qui dentro,
        // il motore emette presentNotification in modo sincrono (patch 0310)
        const QString pid = m_currentId ? QString::fromUtf8(m_currentId()) : QString();

        QVariantMap hints;
        hints.insert(QStringLiteral("x-nemo-preview-summary"), n->title());
        hints.insert(QStringLiteral("x-nemo-preview-body"), n->message());
        hints.insert(QStringLiteral("x-nemo-feedback"), QStringLiteral("chat_exists"));
        hints.insert(QStringLiteral("x-nemo-priority"), 120);
        hints.insert(QStringLiteral("urgency"), QVariant::fromValue<uchar>(1));
        // con l'id persistente il tocco arriva al sito anche ad app riavviata
        hints.insert(QStringLiteral("x-nemo-remote-action-default"),
                     pid.isEmpty()
                     ? m_busName + ' ' + m_objPath + QStringLiteral(" org.freedesktop.Application rtNotificationClicked ")
                       + arg(key) + ' ' + arg(origin)
                     : m_busName + ' ' + m_objPath + QStringLiteral(" org.freedesktop.Application rtPersistentClicked ")
                       + arg(key) + ' ' + arg(origin) + ' ' + arg(pid));
        // «Elimina» (richiesta utenti): con la sola azione default lipstick
        // non offre la freccia per espandere, quindi nemmeno un modo di
        // togliere una singola notifica fuori dalla modalita' riordino. Il
        // remote action va al bus stesso (GetId, sempre presente, senza
        // argomenti): non sveglia l'app chiusa, e lipstick dopo l'azione
        // rimuove la notifica non residente, che ci torna come NotificationClosed
        hints.insert(QStringLiteral("x-nemo-remote-action-delete"),
                     QStringLiteral("org.freedesktop.DBus / org.freedesktop.DBus GetId"));
        const QString icon = saveIcon(n->icon(), host);
        if (!icon.isEmpty()) hints.insert(QStringLiteral("image-path"), icon);

        // il corpo dice anche DA DOVE arriva: titolo e testo li sceglie il sito
        QString body = n->message();
        if (!host.isEmpty()) body = body.isEmpty() ? host : body + QStringLiteral("\n") + host;

        QDBusMessage m = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
        m.setArguments({ QStringLiteral("RooTitanium"), replaces, appIcon(), n->title(), body,
                         QStringList{ QStringLiteral("default"), QString(),
                                      QStringLiteral("delete"), deleteLabel() }, hints, -1 });

        m_lastShown.insert(bareOrigin(origin), QDateTime::currentMSecsSinceEpoch());
        Item item; item.n = n; item.origin = origin;
        m_items.insert(key, item);
        connect(n, &QWebEngineNotification::closed, this, [this, key]() { closedBySite(key); });

        auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher *w) {
            QDBusPendingReply<uint> r = *w;
            w->deleteLater();
            auto it = m_items.find(key);
            if (r.isError()) {
                qWarning() << "[rt] notifica non consegnata:" << r.error().message();
                if (it != m_items.end()) { if (it->n) it->n->deleteLater(); m_items.erase(it); }
                return;
            }
            if (it == m_items.end()) {          // il sito l'ha gia' chiusa
                closeSystem(r.value());
                return;
            }
            it->id = r.value();
            qWarning("[rt] notifica %s mostrata (id %u)", qPrintable(key), it->id);
            if (it->n) it->n->show();           // evento «show» verso il sito
        });
    }

    // chiusa da lipstick (scorrimento, «cancella tutto» o dopo il tocco)
    void onSystemClosed(uint id, uint reason)
    {
        for (auto it = m_items.begin(); it != m_items.end(); ++it) {
            if (it->id != id) continue;
            const QString key = it.key();
            qWarning("[rt] notifica %s chiusa dal sistema (motivo %u)", qPrintable(key), reason);
            // dopo un tocco lipstick chiude la notifica e chiama il remote
            // action quasi insieme, in ordine non garantito: si aspetta un
            // attimo prima di dimenticarla, o il click arriverebbe a vuoto
            QTimer::singleShot(3000, this, [this, key]() {
                auto it = m_items.find(key);
                if (it == m_items.end()) return;
                QPointer<QWebEngineNotification> n = it->n;
                m_items.erase(it);
                if (n) { n->close(); n->deleteLater(); }
            });
            return;
        }
    }

private:
    struct Item { QPointer<QWebEngineNotification> n; QString origin; uint id = 0; };

    // permesso Notifiche dell'origine nel profilo su disco (quello normale:
    // l'incognito non riceve push). Si guarda al momento di mostrare, non
    // all'arrivo: una revoca nel frattempo deve valere
    bool notificationsGranted(const QString &origin) const
    {
        for (const QPointer<QQuickWebEngineProfile> &p : m_profiles)
            if (p && !p->isOffTheRecord())
                return p->queryPermission(QUrl(origin), QWebEnginePermission::PermissionType::Notifications).state()
                       == QWebEnginePermission::State::Granted;
        return false;
    }

    static QString bareOrigin(QString o)
    {
        while (o.endsWith(QLatin1Char('/'))) o.chop(1);
        return o;
    }

    // tocco: la chiave non e' di nessuna notifica viva, quindi il sito si apre
    // sulla sua origine (stessa strada delle notifiche di un processo morto)
    void presentGeneric(const QString &origin)
    {
        g_wakeNotif = QDateTime::currentMSecsSinceEpoch();
        m_lastShown.insert(origin, g_wakeNotif);
        const QString host = QUrl(origin).host().remove(QRegularExpression(QStringLiteral("^www\\.")));
        const bool it = QLocale().language() == QLocale::Italian;
        const QString body = it ? QStringLiteral("Nuova notifica dal sito (senza testo): toccala per aprirlo")
                                : QStringLiteral("New notification from the site (no text): tap to open it");
        QVariantMap hints;
        hints.insert(QStringLiteral("x-nemo-preview-summary"), host);
        hints.insert(QStringLiteral("x-nemo-preview-body"), body);
        hints.insert(QStringLiteral("x-nemo-feedback"), QStringLiteral("chat_exists"));
        hints.insert(QStringLiteral("x-nemo-priority"), 120);
        hints.insert(QStringLiteral("urgency"), QVariant::fromValue<uchar>(1));
        hints.insert(QStringLiteral("x-nemo-remote-action-default"),
                     m_busName + ' ' + m_objPath + QStringLiteral(" org.freedesktop.Application rtNotificationClicked ")
                     + arg(QStringLiteral("generic")) + ' ' + arg(origin));
        hints.insert(QStringLiteral("x-nemo-remote-action-delete"),
                     QStringLiteral("org.freedesktop.DBus / org.freedesktop.DBus GetId"));
        QDBusMessage m = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
        m.setArguments({ QStringLiteral("RooTitanium"), uint(0), appIcon(), host, body,
                         QStringList{ QStringLiteral("default"), QString(),
                                      QStringLiteral("delete"), deleteLabel() }, hints, -1 });
        QDBusConnection::sessionBus().send(m);
    }

    void closedBySite(const QString &key)
    {
        auto it = m_items.find(key);
        if (it == m_items.end()) return;
        const uint id = it->id;
        if (it->n) it->n->deleteLater();
        m_items.erase(it);
        if (id) closeSystem(id);
    }

    static void closeSystem(uint id)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
            QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("CloseNotification"));
        m.setArguments({ id });
        QDBusConnection::sessionBus().send(m);
    }

    // stessa scelta di lingua del QML (win.t): italiano o inglese
    static QString deleteLabel()
    {
        return QLocale().language() == QLocale::Italian ? QStringLiteral("Elimina") : QStringLiteral("Delete");
    }

    // argomento del remote action: QVariant serializzato e in base64, come lo
    // decodifica lipstick (Qt 5) → formato di stream fissato a Qt 5
    static QString arg(const QString &v)
    {
        QByteArray ba;
        QDataStream s(&ba, QIODevice::WriteOnly);
        s.setVersion(QDataStream::Qt_5_6);
        s << QVariant(v);
        return QString::fromLatin1(ba.toBase64());
    }

    static QString appIcon()
    {
        for (const char *sz : { "172x172", "128x128", "108x108", "86x86" }) {
            const QString p = QStringLiteral("/usr/share/icons/hicolor/%1/apps/harbour-rootitanium.png")
                                  .arg(QLatin1String(sz));
            if (QFileInfo::exists(p)) return p;
        }
        return QStringLiteral("harbour-rootitanium");
    }

    // icona del sito: un file per host nella cache (lipstick vuole un percorso)
    static QString saveIcon(const QImage &img, const QString &host)
    {
        if (img.isNull() || host.isEmpty()) return QString();
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
                            + QStringLiteral("/notifiche");
        QDir().mkpath(dir);
        QString safe = host;
        safe.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9.-]")), QStringLiteral("_"));
        const QString path = dir + '/' + safe + QStringLiteral(".png");
        const QImage scaled = img.width() > 128 || img.height() > 128
            ? img.scaled(128, 128, Qt::KeepAspectRatio, Qt::SmoothTransformation) : img;
        return scaled.save(path, "PNG") ? path : QString();
    }

    QString m_busName, m_objPath;
    QHash<QString, Item> m_items;
    QList<QPointer<QQuickWebEngineProfile>> m_profiles;
    QHash<QString, qint64> m_lastShown;   // origine (senza / finale) → ms dell'ultima notifica
    quint64 m_seq = 0;
    const char *(*m_currentId)() = (const char *(*)())dlsym(RTLD_DEFAULT, "rtpush_notification_current_id");
    void (*m_click)(const char *, const char *) =
        (void (*)(const char *, const char *))dlsym(RTLD_DEFAULT, "rtpush_notification_click");
};
static RtNotifier *g_notifier = nullptr;

// ===================== Web Push via UnifiedPush (task 2.8 #0) =====================
// Il motore (patch rt_push_driver.cpp in QtWebEngineCore) ha il Web Push di
// Chromium al completo, ma al posto dei server Google chiede A NOI di registrare
// un token presso il distributore UnifiedPush del telefono (Foghorn) e riceve da
// noi endpoint e messaggi. Decifratura e recapito al service worker del sito li
// fa Chromium; la notifica che il sito mostra passa poi da RtNotifier.
// Protocollo: UnifiedPush D-Bus v2 (Distributor2/Connector2), come RooTelegram.
// I simboli rtpush_* si cercano con dlsym: con un motore senza la patch l'app
// parte uguale e il Web Push resta spento (mai verso Google).
extern "C" {
typedef void (*RtPushRegisterCb)(const char *, const char *, const char *);
typedef void (*RtPushUnregisterCb)(const char *);
typedef void (*RtOpenUrlCb)(const char *);
}
class RtUnifiedPush;
class RtPushConnector : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.unifiedpush.Connector2")
public:
    explicit RtPushConnector(RtUnifiedPush *up);
public slots:
    QVariantMap NewEndpoint(const QVariantMap &args);
    QVariantMap Message(const QVariantMap &args);
    QVariantMap Unregistered(const QVariantMap &args);
private:
    RtUnifiedPush *m_up;
};

class RtUnifiedPush : public QObject
{
    Q_OBJECT
public:
    static constexpr const char *SERVICE = "org.unifiedpush.Connector.rootitanium";
    static constexpr const char *PATH = "/org/unifiedpush/Connector";

    RtUnifiedPush()
    {
        s_self = this;
        m_setHandlers = (void (*)(RtPushRegisterCb, RtPushUnregisterCb))dlsym(RTLD_DEFAULT, "rtpush_set_handlers");
        m_endpoint = (void (*)(const char *, const char *))dlsym(RTLD_DEFAULT, "rtpush_endpoint");
        m_failed = (void (*)(const char *))dlsym(RTLD_DEFAULT, "rtpush_failed");
        m_message = (void (*)(const char *, const char *, int))dlsym(RTLD_DEFAULT, "rtpush_message");
        // 0311: con le intestazioni aesgcm; un motore piu' vecchio non lo ha
        m_messageEx = (void (*)(const char *, const char *, int, const char *, const char *, const char *))
                dlsym(RTLD_DEFAULT, "rtpush_message_ex");
        m_unregistered = (void (*)(const char *))dlsym(RTLD_DEFAULT, "rtpush_unregistered");
        m_setOpen = (void (*)(RtOpenUrlCb))dlsym(RTLD_DEFAULT, "rtpush_set_open_handler");
        new RtPushConnector(this);
    }

    // Interruttore «Notifiche push dei siti», SPENTO di default (decisione
    // utente 18 ott). Sta in un file e non nella kv del QML perche' lo deve
    // leggere anche la sveglia, prima del QML. Spento: i siti non si iscrivono,
    // le push in arrivo si scartano, la sveglia esce subito. Le iscrizioni
    // restano: riaccendendo tornano buone.
    static QString onMarker()
    {
        return QDir::homePath() + QStringLiteral("/.local/share/harbour-rootitanium/push-on");
    }
    static QString goneFile()
    {
        return QDir::homePath() + QStringLiteral("/.local/share/harbour-rootitanium/push-gone");
    }
    Q_INVOKABLE bool isEnabled() const { return QFile::exists(onMarker()); }
    // deregistrazioni arrivate a interruttore spento → al motore, che le tiene in
    // coda finche' il suo driver non esiste (nasce con il servizio Push acceso)
    void replayGone()
    {
        if (!m_started || !isEnabled()) return;
        QFile f(goneFile());
        if (!f.open(QIODevice::ReadOnly)) return;
        const QList<QByteArray> tokens = f.readAll().split('\n');
        f.close();
        f.remove();
        for (const QByteArray &t : tokens)
            if (!t.trimmed().isEmpty()) {
                qInfo("[rtpush] deregistrazione rimasta in sospeso: %s", t.constData());
                m_unregistered(t.trimmed().constData());
            }
    }
    Q_INVOKABLE void setEnabled(bool on)
    {
        if (!on) {
            QFile::remove(onMarker());
        } else {
            QDir().mkpath(QFileInfo(onMarker()).absolutePath());
            QFile f(onMarker());
            if (f.open(QIODevice::WriteOnly)) f.write("1\n");
        }
        qInfo("[rtpush] notifiche push dei siti: %s", on ? "accese" : "spente");
        if (on) replayGone();
    }
    // per la riga di stato in Impostazioni: noengine | noname | nodistributor | ready:<nome>
    Q_INVOKABLE QString status() const
    {
        if (!engineSupport()) return QStringLiteral("noengine");
        if (!m_started) return QStringLiteral("noname");
        const QString d = findDistributor();
        if (d.isEmpty()) return QStringLiteral("nodistributor");
        return QStringLiteral("ready:") + d.mid(int(qstrlen("org.unifiedpush.Distributor.")));
    }

    // il motore ha la patch: si puo' accendere il servizio Push del profilo
    bool engineSupport() const
    {
        return m_setHandlers && m_endpoint && m_failed && m_message && m_unregistered;
    }

    // Prende il nome del connettore (Foghorn ci chiama li') e si offre al motore.
    bool start()
    {
        // openWindow dei siti e click delle notifiche (0310) anche a Push spento
        if (m_setOpen) m_setOpen(&RtUnifiedPush::onOpenUrl);
        if (!engineSupport()) {
            qWarning("[rtpush] motore senza ponte UnifiedPush: Web Push spento");
            return false;
        }
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (!bus.registerObject(QLatin1String(PATH), this, QDBusConnection::ExportAdaptors)
            || !bus.registerService(QLatin1String(SERVICE))) {
            qWarning("[rtpush] nome %s non disponibile: %s", SERVICE, qPrintable(bus.lastError().message()));
            bus.unregisterObject(QLatin1String(PATH));
            return false;
        }
        m_setHandlers(&RtUnifiedPush::onRegister, &RtUnifiedPush::onUnregister);
        m_started = true;
        replayGone();
        const QString d = findDistributor();
        qInfo("[rtpush] connettore %s pronto (distributore: %s)", SERVICE,
              d.isEmpty() ? "nessuno" : qPrintable(d));
        return true;
    }

    void newEndpoint(const QString &token, const QString &endpoint)
    {
        qInfo("[rtpush] endpoint per %s: %s", qPrintable(token), qPrintable(QUrl(endpoint).host()));
        m_endpoint(token.toUtf8().constData(), endpoint.toUtf8().constData());
    }
    void message(const QString &token, const QByteArray &body, const QString &encoding = QString(),
                 const QString &encryption = QString(), const QString &cryptoKey = QString())
    {
        // registrazione orfana: Foghorn la conosce e il motore no. Senza
        // togliela sveglierebbe l'app a ogni push, per sempre
        if (isOrphan(token)) {
            qInfo("[rtpush] push per %s, token sconosciuto: lo tolgo dal distributore", qPrintable(token));
            doUnregister(token);
            return;
        }
        if (!isEnabled()) {
            qInfo("[rtpush] push per %s scartata: interruttore spento", qPrintable(token));
            return;
        }
        qInfo("[rtpush] push di %d byte per %s%s", int(body.size()), qPrintable(token),
              encoding.isEmpty() ? "" : qPrintable(QStringLiteral(" (") + encoding + QLatin1Char(')')));
        emit activity();
        if (m_messageEx && !encoding.isEmpty())
            m_messageEx(token.toUtf8().constData(), body.constData(), int(body.size()),
                        encoding.toUtf8().constData(), encryption.toUtf8().constData(),
                        cryptoKey.toUtf8().constData());
        else
            m_message(token.toUtf8().constData(), body.constData(), int(body.size()));
        if (g_notifier) g_notifier->pushArrived(originOf(token));
    }
    // sito di una registrazione: il motore tiene token → app_id in rtpush.json,
    // e l'app_id di Chromium e' «wp:<origine>#<guid>»
    static QJsonObject registrations(bool *ok = nullptr)
    {
        QFile f(QDir::homePath() + QStringLiteral("/.rootitanium/GCM Store/rtpush.json"));
        const QJsonObject root = f.open(QIODevice::ReadOnly)
            ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
        if (ok) *ok = root.contains(QLatin1String("registrations"));
        return root.value(QLatin1String("registrations")).toObject();
    }
    static QString originOfApp(const QString &app)
    {
        if (!app.startsWith(QLatin1String("wp:"))) return QString();
        return app.mid(3).section(QLatin1Char('#'), 0, 0);
    }
    static QString originOf(const QString &token)
    {
        return originOfApp(registrations().value(token).toObject().value(QLatin1String("app_id")).toString());
    }
    // file illeggibile = non si sa: mai togliere una registrazione nel dubbio
    static bool isOrphan(const QString &token)
    {
        bool ok = false;
        const QJsonObject regs = registrations(&ok);
        return ok && !regs.contains(token);
    }
    static QString trimSlash(QString o)
    {
        while (o.endsWith(QLatin1Char('/'))) o.chop(1);
        return o;
    }

    // «Revoca» in Permessi siti: il motore se ne accorgerebbe solo alla push
    // successiva, e a interruttore spento mai. Si toglie subito da Foghorn; la
    // sua conferma (Unregistered) aggiorna il motore
    Q_INVOKABLE void revokeOrigin(const QString &origin)
    {
        if (!m_started) return;
        const QString wanted = trimSlash(origin);
        const QJsonObject regs = registrations();
        for (auto it = regs.constBegin(); it != regs.constEnd(); ++it)
            if (trimSlash(originOfApp(it.value().toObject().value(QLatin1String("app_id")).toString())) == wanted)
                doUnregister(it.key());
    }

    void unregistered(const QString &token)
    {
        qInfo("[rtpush] il distributore ha tolto %s", qPrintable(token));
        if (!isEnabled()) {
            // a interruttore spento il motore non ha il driver attivo e la
            // notizia andrebbe persa (misurato 19 ott): la si tiene da parte
            // e la si consegna alla riaccensione, altrimenti il sito si
            // crederebbe ancora iscritto senza ricevere piu' nulla
            QDir().mkpath(QFileInfo(goneFile()).absolutePath());
            QFile f(goneFile());
            if (f.open(QIODevice::Append)) f.write(token.toUtf8() + '\n');
            return;
        }
        m_unregistered(token.toUtf8().constData());
    }

signals:
    void noDistributor();   // → QML: avviso «installa Foghorn»
    void activity();        // push arrivata: la sveglia resta viva ancora un po'
    void openUrlRequested(const QString &url);   // clients.openWindow() del sito

private:
    static void onRegister(const char *token, const char *vapid, const char *description)
    {
        if (s_self) s_self->doRegister(QString::fromUtf8(token), QString::fromUtf8(vapid), QString::fromUtf8(description));
    }
    static void onUnregister(const char *token)
    {
        if (s_self) s_self->doUnregister(QString::fromUtf8(token));
    }
    static void onOpenUrl(const char *url)
    {
        qInfo("[rtpush] il sito apre %s", url);
        if (s_self) emit s_self->openUrlRequested(QString::fromUtf8(url));
    }

    void doRegister(const QString &token, const QString &vapid, const QString &description, int attempt = 1)
    {
        if (!isEnabled()) {
            qInfo("[rtpush] iscrizione %s rifiutata: interruttore spento", qPrintable(token));
            m_failed(token.toUtf8().constData());
            return;
        }
        const QString distributor = findDistributor();
        if (distributor.isEmpty()) {
            qWarning("[rtpush] nessun distributore UnifiedPush installato");
            m_failed(token.toUtf8().constData());
            emit noDistributor();
            return;
        }
        QVariantMap args;
        args.insert(QStringLiteral("service"), QLatin1String(SERVICE));
        args.insert(QStringLiteral("token"), token);
        // in Foghorn ogni iscrizione e' una voce: col solo «RooTitanium» non si
        // capirebbe di quale sito (il motore salva il file prima di chiamarci)
        const QString site = QUrl(originOf(token)).host();
        args.insert(QStringLiteral("description"), site.isEmpty() ? description : description + QStringLiteral(" - ") + site);
        // la chiave VAPID del sito: con Mozilla l'endpoint accetta solo lui
        if (!vapid.isEmpty()) args.insert(QStringLiteral("vapid"), vapid);
        QDBusMessage call = QDBusMessage::createMethodCall(distributor, QStringLiteral("/org/unifiedpush/Distributor"),
                                                           QStringLiteral("org.unifiedpush.Distributor2"),
                                                           QStringLiteral("Register"));
        call << args;
        // asincrona: prima di rispondere il distributore ci chiama NewEndpoint
        // 0311: 30 s e non 20, cioe' piu' dei 20 che Foghorn concede al server:
        // con lo stesso valore la nostra attesa scadeva un attimo prima della
        // sua risposta
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 30000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this,
                [this, token, vapid, description, attempt](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            const QDBusMessage r = w->reply();
            // a{sv} arriva come QDBusArgument: toMap() darebbe una mappa vuota
            const QVariantMap res = qdbus_cast<QVariantMap>(r.arguments().value(0));
            if (r.type() == QDBusMessage::ReplyMessage
                && res.value(QStringLiteral("success")).toString() == QLatin1String("REGISTRATION_SUCCEEDED")) {
                qInfo("[rtpush] registrazione %s accettata", qPrintable(token));
                return;
            }
            const QString reason = res.value(QStringLiteral("reason")).toString();
            qWarning("[rtpush] registrazione %s rifiutata (tentativo %d): %s %s", qPrintable(token), attempt,
                     qPrintable(r.errorMessage()), qPrintable(reason));
            // 0311: INTERNAL_ERROR (o nessuna risposta) = Foghorn non collegato
            // al server in quel momento, misurato il 24 ott: si ricollega da
            // solo pochi secondi dopo. Si riprova invece di rinunciare
            const bool transient = r.type() != QDBusMessage::ReplyMessage || reason == QLatin1String("INTERNAL_ERROR");
            if (transient && attempt < 3) {
                QTimer::singleShot(8000, this, [this, token, vapid, description, attempt]() {
                    doRegister(token, vapid, description, attempt + 1);
                });
                return;
            }
            m_failed(token.toUtf8().constData());
        });
    }

    void doUnregister(const QString &token)
    {
        const QString distributor = findDistributor();
        if (distributor.isEmpty()) return;
        QVariantMap args;
        args.insert(QStringLiteral("token"), token);
        QDBusMessage call = QDBusMessage::createMethodCall(distributor, QStringLiteral("/org/unifiedpush/Distributor"),
                                                           QStringLiteral("org.unifiedpush.Distributor2"),
                                                           QStringLiteral("Unregister"));
        call << args;
        QDBusConnection::sessionBus().send(call);
        qInfo("[rtpush] deregistrato %s", qPrintable(token));
    }

    // primo org.unifiedpush.Distributor.* attivo o attivabile (Foghorn)
    static QString findDistributor()
    {
        QDBusConnectionInterface *iface = QDBusConnection::sessionBus().interface();
        if (!iface) return QString();
        QStringList names = iface->registeredServiceNames().value();
        QDBusMessage la = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                                                         QStringLiteral("org.freedesktop.DBus"), QStringLiteral("ListActivatableNames"));
        const QDBusMessage r = QDBusConnection::sessionBus().call(la, QDBus::Block, 3000);
        if (r.type() == QDBusMessage::ReplyMessage) names += r.arguments().value(0).toStringList();
        for (const QString &n : names)
            if (n.startsWith(QLatin1String("org.unifiedpush.Distributor."))) return n;
        return QString();
    }

    static RtUnifiedPush *s_self;
    void (*m_setHandlers)(RtPushRegisterCb, RtPushUnregisterCb) = nullptr;
    void (*m_endpoint)(const char *, const char *) = nullptr;
    void (*m_failed)(const char *) = nullptr;
    void (*m_message)(const char *, const char *, int) = nullptr;
    void (*m_messageEx)(const char *, const char *, int, const char *, const char *, const char *) = nullptr;
    void (*m_unregistered)(const char *) = nullptr;
    void (*m_setOpen)(RtOpenUrlCb) = nullptr;
    bool m_started = false;
};
RtUnifiedPush *RtUnifiedPush::s_self = nullptr;

RtPushConnector::RtPushConnector(RtUnifiedPush *up) : QDBusAbstractAdaptor(up), m_up(up) {}

QVariantMap RtPushConnector::NewEndpoint(const QVariantMap &args)
{
    m_up->newEndpoint(args.value(QStringLiteral("token")).toString(), args.value(QStringLiteral("endpoint")).toString());
    return QVariantMap();
}

QVariantMap RtPushConnector::Message(const QVariantMap &args)
{
    const QVariant v = args.value(QStringLiteral("message"));
    const QByteArray body = v.canConvert<QDBusArgument>() ? qdbus_cast<QByteArray>(v) : v.toByteArray();
    // 0311: intestazioni di cifratura, se il distributore le inoltra (oggi
    // Foghorn no: richiesta all'autore). Accettati sia un dizionario «headers»
    // con i nomi di autopush, sia le chiavi piatte; trattino o trattino basso
    QVariantMap h = args;
    const QVariant hv = args.value(QStringLiteral("headers"));
    if (hv.canConvert<QDBusArgument>()) {
        // a{ss} oppure a{sv}: convertire un a{ss} in QVariantMap fa cadere
        // l'app (SIGSEGV, misurato 24 ott), quindi si guarda la firma
        const QDBusArgument a = hv.value<QDBusArgument>();
        if (a.currentSignature() == QLatin1String("a{ss}")) {
            QMap<QString, QString> m;
            a >> m;
            for (auto it = m.cbegin(); it != m.cend(); ++it) h.insert(it.key(), it.value());
        } else if (a.currentSignature() == QLatin1String("a{sv}")) {
            QVariantMap m;
            a >> m;
            h.insert(m);
        }
    } else if (hv.isValid()) {
        h.insert(hv.toMap());
    }
    auto pick = [&h](std::initializer_list<const char *> names) {
        for (const char *n : names) {
            const QString v = h.value(QLatin1String(n)).toString();
            if (!v.isEmpty()) return v;
        }
        return QString();
    };
    m_up->message(args.value(QStringLiteral("token")).toString(), body,
                  pick({ "encoding", "content-encoding", "content_encoding" }),
                  pick({ "encryption" }), pick({ "crypto_key", "crypto-key" }));
    // l'id conferma la consegna al distributore
    QVariantMap reply;
    reply.insert(QStringLiteral("id"), args.value(QStringLiteral("id")).toString());
    return reply;
}

QVariantMap RtPushConnector::Unregistered(const QVariantMap &args)
{
    m_up->unregistered(args.value(QStringLiteral("token")).toString());
    return QVariantMap();
}

class OpenHandler : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Application")
public slots:
    // due overload: "as" e' quello che usa libcontentaction, "s" i chiamanti
    // che passano un URI solo (la nostra riga di inoltro in main()).
    void openUrl(const QStringList &uris) { if (!uris.isEmpty()) handle(uris.first()); }
    void openUrl(const QString &url) { handle(url); }

    // «Sei viva?» chiesto dal processo nato da un nuovo lancio (task 2.5 #7).
    // Gli slot girano nel MAIN thread: un'istanza col ciclo eventi piantato non
    // risponde, ed e' proprio quello che si vuole scoprire (il Ping standard di
    // org.freedesktop.DBus.Peer no: lo serve il thread DBus anche a main thread
    // fermo). Valore = finestre visibili; 0 = istanza viva ma senza finestra.
    int rtAlive()
    {
        // sveglia nascosta: chi chiede e' un lancio dall'icona → ci mostriamo noi,
        // altrimenti ci chiuderebbe come fantasma (0 finestre) e ripartirebbe
        if (g_wakeHidden.exchange(false)) { emit wakeShow(); return 1; }
        int n = 0;
        for (QWindow *w : QGuiApplication::allWindows())
            if (w->isVisible()) ++n;
        return n;
    }

    // tocco su una notifica di un service worker (patch 0310): se la notifica
    // e' di un processo precedente il click va al sito tramite il suo id
    void rtPersistentClicked(const QString &key, const QString &origin, const QString &id)
    {
        if (!m_uiReady) { m_pending.append([this, key, origin, id] { rtPersistentClicked(key, origin, id); }); return; }
        if (g_wakeHidden.exchange(false)) emit wakeShow();
        if (g_notifier && g_notifier->activate(key)) emit notificationClicked(origin);
        else if (g_notifier && g_notifier->clickPersistent(id, origin)) emit persistentClicked(origin);
        else if (!origin.isEmpty()) emit openRequested(origin);
        if (!RtWindowRaiser::raise())
            qWarning("[rt] primo piano non richiesto: finestra o protocollo assenti");
    }

    // tocco su una notifica di un sito (remote action di lipstick, task 2.7 #1)
    void rtNotificationClicked(const QString &key, const QString &origin)
    {
        if (!m_uiReady) { m_pending.append([this, key, origin] { rtNotificationClicked(key, origin); }); return; }
        if (g_wakeHidden.exchange(false)) emit wakeShow();
        // notifica di un'estensione (chrome.notifications): il tocco va all'estensione
        // (onClicked), che apre da sé quello che vuole; la sua origine
        // chrome-extension://<id>/ non è una pagina da aprire (sarebbe una scheda d'errore)
        const bool ext = origin.startsWith(QLatin1String("chrome-extension:"));
        if (g_notifier && g_notifier->activate(key)) { if (!ext) emit notificationClicked(origin); }
        else if (!origin.isEmpty() && !ext) emit openRequested(origin);   // app riavviata: la notifica non e' piu' nostra
        if (!RtWindowRaiser::raise())
            qWarning("[rt] primo piano non richiesto: finestra o protocollo assenti");
    }

public:
    // Prudenza (20 dic 2026): il nome DBus e' registrato prima di engine.load(); una
    // richiesta servita prima che il QML ascolti andrebbe persa. Mai osservato: la pagina
    // bianca a freddo era il blocco da estensioni (extRelaunch in test.qml). Fino a
    // uiReady() le richieste si accodano. (Non e' uno slot: niente esportazione DBus.)
    void uiReady()
    {
        m_uiReady = true;
        const auto pending = std::exchange(m_pending, {});
        for (const auto &f : pending) f();
    }

signals:
    void openRequested(const QString &url);   // → QML: apri in NUOVA scheda
    void notificationClicked(const QString &origin);   // → QML: vai alla scheda del sito
    void persistentClicked(const QString &origin);     // → QML: idem, ma il sito parte da freddo
    void wakeShow();   // → QML: la sveglia diventa l'app vera (finestra + sessione)

private:
    bool m_uiReady = false;
    QList<std::function<void()>> m_pending;
    void handle(const QString &uri)
    {
        if (uri.isEmpty()) return;
        if (!m_uiReady) { m_pending.append([this, uri] { handle(uri); }); return; }
        if (g_wakeHidden.exchange(false)) emit wakeShow();
        emit openRequested(uri);
        // in cover l'utente non vedrebbe la scheda nuova (task 2.5 #3)
        if (!RtWindowRaiser::raise())
            qWarning("[rt] primo piano non richiesto: finestra o protocollo assenti");
    }
};

// Helper nativo esposto al QML come "rtNative": cose che il QML Qt6 puro non
// sa fare (DBus, filesystem). Niente dipendenze Silica.
// ===================== tastiera di sistema: orientamento =====================
// Il plugin input-context di Maliit NON manda piu' al server l'orientamento
// dell'app: la connessione a contentOrientationChanged e' COMMENTATA nel
// sorgente del pacchetto (righe 348/354 di minputcontext.cpp, dal commit di
// Rinigus del 2020 "follow Flatpak container window orientation"). Al suo posto
// il plugin interroga un "container" D-Bus, ma solo se trova il suo indirizzo in
// FLATPAK_MALIIT_CONTAINER_DBUS — pensato per le app Flatpak, dove il container
// e' il compositore annidato. Senza quella variabile l'angolo resta 0 per sempre
// e la tastiera non ruota mai: e' il motivo per cui in orizzontale esce dritta.
//
// Qui facciamo noi da container per il NOSTRO plugin: un server D-Bus
// peer-to-peer privato del processo (nessun bus di sessione, nessun servizio
// pubblicato) che espone org.container con le due proprieta' che il plugin
// legge — `orientation` (gradi) e `activeState` — e i due segnali che ascolta.
// Vedi Documentation/TASK-tastiera-sistema.md.
class RtMaliitContainer : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.container")
    Q_PROPERTY(int orientation READ orientation)
    Q_PROPERTY(bool activeState READ activeState)
public:
    explicit RtMaliitContainer(QObject *parent) : QDBusAbstractAdaptor(parent) {}
    int orientation() const { return m_angle; }
    // sempre attivo: il plugin inoltra l'angolo solo se il container si dichiara
    // tale (updateContainerOrientation: `if (containerActive && active)`)
    bool activeState() const { return true; }
public slots:
    // invocato dal main thread via QueuedConnection: l'oggetto vive nel thread
    // del container e il segnale deve partire da li'
    void setOrientation(int angle)
    {
        if (angle == m_angle) return;
        m_angle = angle;
        emit orientationChanged(angle);
    }
    // Ripete l'angolo ANCHE se non e' cambiato. Serve all'apertura della
    // tastiera: il plugin inoltra al server solo con un campo a fuoco
    // (`containerActive && active`), quindi la prima volta l'angolo arriva
    // insieme alla tastiera e lipstick puo' aver gia' calcolato l'area riservata
    // su una tastiera verticale (finestra alta 194 px invece di 480: i due esiti
    // alternati visti sul POCO). Ripetendolo, il calcolo viene rifatto.
    void reassertOrientation() { emit orientationChanged(m_angle); }
signals:
    void orientationChanged(int angle);
    void activeStateChanged(bool active);
private:
    int m_angle = 0;
};

// Il container DEVE vivere in un thread suo. Il plugin maliit si costruisce
// dentro l'init di QGuiApplication, sul MAIN thread, e li' legge le nostre
// proprieta' con una chiamata D-Bus SINCRONA: se a servirla fosse il main
// thread — fermo ad aspettare quella stessa risposta — l'app si pianta prima di
// mostrare la finestra. Successo verificato: senza thread il log si ferma su
// "Successfully created platform theme", con il thread l'app parte.
class RtMaliitContainerThread : public QThread
{
    Q_OBJECT
public:
    explicit RtMaliitContainerThread(const QString &address)
        : m_address(address) {}

    // indirizzo REALE del server (con guid), valido dopo waitReady()
    QString serverAddress() const { return m_realAddress; }
    RtMaliitContainer *adaptor() const { return m_adaptor; }
    bool waitReady(int ms) { return m_ready.tryAcquire(1, ms); }

protected:
    void run() override
    {
        QDBusServer server(m_address);
        QObject obj;
        m_adaptor = new RtMaliitContainer(&obj);
        if (server.isConnected()) {
            m_realAddress = server.address();
            QObject::connect(&server, &QDBusServer::newConnection, &obj,
                             [&obj](const QDBusConnection &c) {
                QDBusConnection conn(c);
                conn.registerObject(QStringLiteral("/"), &obj,
                                    QDBusConnection::ExportAdaptors);
            });
        }
        m_ready.release();
        if (!server.isConnected()) return;
        exec();
    }

private:
    QString m_address;
    QString m_realAddress;
    QSemaphore m_ready;
    RtMaliitContainer *m_adaptor = nullptr;
};

static void killTree(pid_t root);   // sotto, con gli helper /proc (task 2.5 #7)

// ===================== «Traduci pagina»: schema rtres:// =====================
// Serve al motore di traduzione (WebEngineView nascosta) i SUOI file:
//   rtres://translator/<file>  → <bundle>/bergamot/   (engine.html, worker, wasm)
//   rtres://models/<coppia>/<file> → cartella dati dell'app, translations/
// Uno schema nostro e non file:// perché il motore usa fetch() e un Worker, che
// Chromium nega alle pagine file://. Registrato «Local»: i siti non possono
// caricarlo né leggerlo, solo le pagine del nostro schema.
static QString rtTranslationsDir()
{
    // Path esplicito, come startupFlagsPath(): AppDataLocation dipende da argv[0]
    return QDir::homePath() + QStringLiteral("/.local/share/harbour-rootitanium/translations");
}

// Un nome di file o una coppia: solo lettere, cifre, '-', '_', '.' e niente
// «..». Tutto quello che arriva da QML o da un URL passa da qui.
static bool rtNomeSicuro(const QString &s)
{
    static const QRegularExpression ok(QStringLiteral("^[A-Za-z0-9_][A-Za-z0-9_.-]{0,80}$"));
    return ok.match(s).hasMatch() && !s.contains(QLatin1String(".."));
}

class RtResHandler : public QWebEngineUrlSchemeHandler
{
public:
    explicit RtResHandler(const QString &bundleDir, QObject *parent = nullptr)
        : QWebEngineUrlSchemeHandler(parent), m_bergamot(bundleDir + QStringLiteral("/bergamot")) {}

    void requestStarted(QWebEngineUrlRequestJob *job) override
    {
        const QUrl u = job->requestUrl();
        const QStringList parti = u.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString file;
        if (u.host() == QLatin1String("translator") && parti.size() == 1 && rtNomeSicuro(parti[0]))
            file = m_bergamot + QLatin1Char('/') + parti[0];
        else if (u.host() == QLatin1String("models") && parti.size() == 2
                 && rtNomeSicuro(parti[0]) && rtNomeSicuro(parti[1]))
            file = rtTranslationsDir() + QLatin1Char('/') + parti[0] + QLatin1Char('/') + parti[1];
        QFile f(file);
        if (file.isEmpty() || !f.open(QIODevice::ReadOnly)) {
            job->fail(QWebEngineUrlRequestJob::UrlNotFound);
            return;
        }
        auto *buf = new QBuffer(job);
        buf->setData(f.readAll());
        buf->open(QIODevice::ReadOnly);
        job->reply(tipo(file), buf);
    }

private:
    static QByteArray tipo(const QString &f)
    {
        if (f.endsWith(QLatin1String(".html"))) return "text/html";
        if (f.endsWith(QLatin1String(".js")))   return "text/javascript";
        if (f.endsWith(QLatin1String(".wasm"))) return "application/wasm";
        return "application/octet-stream";
    }
    QString m_bergamot;
};
static RtResHandler *g_rtres = nullptr;

class NativeHelper : public QObject
{
    Q_OBJECT
public:
    explicit NativeHelper(QObject *parent = nullptr) : QObject(parent)
    {
        // Rinnovo della pausa di blanking (task #3). MCE la fa scadere da sola
        // dopo ~60 s: 30 s di intervallo tengono il margine e, soprattutto, se
        // l'app muore o si blocca il display torna normale da solo entro un
        // minuto. Nessun rischio di lasciare il telefono acceso all'infinito.
        m_blankTimer.setInterval(30 * 1000);
        connect(&m_blankTimer, &QTimer::timeout, this, [this] { pauseBlanking(); });
    }

    // --- orientamento della tastiera di sistema (vedi RtMaliitContainer) ---
    void setMaliitContainer(RtMaliitContainer *c) { m_maliit = c; }
    // Chiamata dal QML a ogni cambio di orientamento della UI. L'angolo e' quello
    // di cui e' ruotato il CONTENUTO (0 o 90), non il telefono.
    // Un tocco vero sulla finestra, in coordinate di finestra. Solo un gesto dell'utente
    // apre il fullscreen di Chromium (requestFullscreen da runJavaScript: «Permissions
    // check failed», misurato sul POCO il 5 nov 2026), e un .click() da script non conta:
    // serve per il video che RooTheater manda qui perche' parta a tutto schermo.
    Q_INVOKABLE bool tapAt(qreal x, qreal y)
    {
        QWindow *w = QGuiApplication::focusWindow();
        if (!w) {
            const auto all = QGuiApplication::topLevelWindows();
            for (QWindow *c : all) if (c->isVisible()) { w = c; break; }
        }
        const QPointingDevice *dev = nullptr;
        const auto devices = QInputDevice::devices();
        for (const QInputDevice *d : devices)
            if (d->type() == QInputDevice::DeviceType::TouchScreen) {
                dev = static_cast<const QPointingDevice *>(d);
                break;
            }
        if (!w || !dev) return false;
        // Dalla porta dei tocchi veri: un QTouchEvent spedito alla finestra viene scartato
        // da Qt 6 («point is not in activePoints»), perche' nessuno ha registrato il punto.
        const QPointF global = w->mapToGlobal(QPointF(x, y));
        QWindowSystemInterface::TouchPoint tp;
        tp.id = 1;
        tp.pressure = 1;
        tp.area = QRectF(global.x() - 4, global.y() - 4, 8, 8);
        tp.normalPosition = QPointF(global.x() / w->screen()->geometry().width(),
                                    global.y() / w->screen()->geometry().height());
        tp.state = QEventPoint::Pressed;
        QWindowSystemInterface::handleTouchEvent(w, dev, { tp });
        QPointer<QWindow> win(w);
        QTimer::singleShot(60, this, [win, dev, tp]() mutable {
            if (!win) return;
            tp.state = QEventPoint::Released;
            tp.pressure = 0;
            QWindowSystemInterface::handleTouchEvent(win, dev, { tp });
        });
        return true;
    }

    Q_INVOKABLE void setKeyboardOrientation(int angle)
    {
        if (!m_maliit) return;
        QMetaObject::invokeMethod(m_maliit, "setOrientation", Qt::QueuedConnection,
                                  Q_ARG(int, angle));
    }
    // da chiamare quando la tastiera compare (vedi reassertOrientation)
    Q_INVOKABLE void reassertKeyboardOrientation()
    {
        if (!m_maliit) return;
        QMetaObject::invokeMethod(m_maliit, "reassertOrientation", Qt::QueuedConnection);
    }

    // Condivisione DI SISTEMA SailfishOS: apre il dialogo sailfish-share via
    // DBus session (org.sailfishos.share / share(a{sv})) — stesso protocollo
    // del ShareAction Qt5 di Sailfish.Share, ricostruito perché il plugin
    // Silica non esiste in Qt6. Formato risorsa URL come i browser SFOS:
    // { type: "text/x-url", status: url, linkTitle: titolo }.
    Q_INVOKABLE bool shareUrl(const QString &url, const QString &title)
    {
        QVariantMap resource{
            { QStringLiteral("type"),   QStringLiteral("text/x-url") },
            { QStringLiteral("status"), url },
        };
        if (!title.isEmpty())
            resource.insert(QStringLiteral("linkTitle"), title);
        QVariantMap config{
            { QStringLiteral("resources"), QVariantList{ resource } },
            { QStringLiteral("mimeType"),  QStringLiteral("text/x-url") },
        };
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.sailfishos.share"), QStringLiteral("/"),
            QStringLiteral("org.sailfishos.share"), QStringLiteral("share"));
        msg.setArguments({ config });
        return QDBusConnection::sessionBus().send(msg);
    }

    // Percorso per "Salva pagina come PDF": ~/Documents (o versione localizzata,
    // via xdg-user-dirs come QStandardPaths), nome file dal titolo pagina
    // sanificato; se esiste già aggiunge " (2)", " (3)", ...
    Q_INVOKABLE QString pdfPathForTitle(const QString &title)
    {
        QString dir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
        if (dir.isEmpty())
            dir = QDir::homePath() + QStringLiteral("/Documents");
        QDir().mkpath(dir);
        QString base = title;
        base.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|\\x00-\\x1f]")), QStringLiteral(" "));
        base = base.simplified();
        base.truncate(80);
        if (base.isEmpty())
            base = QStringLiteral("pagina");
        QString path = dir + QStringLiteral("/") + base + QStringLiteral(".pdf");
        for (int i = 2; QFileInfo::exists(path); ++i)
            path = dir + QStringLiteral("/") + base + QStringLiteral(" (%1).pdf").arg(i);
        return path;
    }

    // Cartella download: ~/Downloads (o localizzata, xdg-user-dirs), creata
    // se manca — così ogni download PARTE già con destinazione valida
    // versione completa del Chromium del motore (es. "140.0.7339.264"):
    // UA e Client Hints la prendono da qui (task 2.6 #3)
    Q_INVOKABLE QString chromiumVersion() { return QString::fromLatin1(qWebEngineChromiumVersion()); }

    Q_INVOKABLE QString downloadsPath()
    {
        QString dir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (dir.isEmpty())
            dir = QDir::homePath() + QStringLiteral("/Downloads");
        QDir().mkpath(dir);
        return dir;
    }

    // rimuovi un file parziale di un download annullato/fallito (il .download
    // di Chromium resta su disco: verificato, cancel() non lo pulisce qui)
    Q_INVOKABLE void removeFile(const QString &path) { QFile::remove(path); }

    // ===================== importazione da Sailfish Browser (task 3.5 #5) =====================
    // Il profilo di Sailfish Browser (Gecko) si legge SOLO da una copia temporanea dei
    // file sqlite (con -wal/-shm: il browser può essere aperto), mai dal file vero.
    // Cronologia e segnalibri li scrive il QML nelle sue tabelle; i cookie li scrive
    // qui il C++ nel profilo del motore; i permessi il QML con queryPermission.
    static QString sfbDir() { return QDir::homePath() + QStringLiteral("/.local/share/org.sailfishos/browser"); }

    // apre una copia di sola lettura; db vuoto (isValid false) se il file non c'è
    static QSqlDatabase sfbOpen(const QString &file, QTemporaryDir &tmp, const QString &conn)
    {
        const QString src = sfbDir() + QLatin1Char('/') + file;
        if (!QFile::exists(src) || !tmp.isValid()) return QSqlDatabase();
        const QString dst = tmp.filePath(QFileInfo(file).fileName());
        QFile::copy(src, dst);
        for (const char *suf : {"-wal", "-shm"})
            if (QFile::exists(src + QLatin1String(suf))) QFile::copy(src + QLatin1String(suf), dst + QLatin1String(suf));
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), conn);
        db.setDatabaseName(dst);
        if (!db.open()) { qWarning() << "[rt] import: non apro" << file << db.lastError().text(); return QSqlDatabase(); }
        return db;
    }
    static void sfbClose(const QString &conn)
    {
        { QSqlDatabase db = QSqlDatabase::database(conn, false); if (db.isOpen()) db.close(); }
        QSqlDatabase::removeDatabase(conn);
    }

    // segnalibri: bookmarks.json di Sailfish Browser (lista di {url,title,…}),
    // nelle due posizioni usate dalle versioni di SailfishOS, più quelli di Gecko
    // (moz_bookmarks type=1, di solito vuoti). Senza doppioni per url.
    static QVariantList sfbBookmarksList()
    {
        QVariantList out; QSet<QString> seen;
        auto add = [&](const QString &url, const QString &title) {
            if (!url.startsWith(QLatin1String("http://")) && !url.startsWith(QLatin1String("https://"))) return;
            if (seen.contains(url)) return;
            seen.insert(url);
            out.append(QVariantMap{{QStringLiteral("url"), url}, {QStringLiteral("title"), title}});
        };
        const QStringList jsons = {sfbDir() + QStringLiteral("/bookmarks.json"),
            QDir::homePath() + QStringLiteral("/.local/share/org.sailfishos/sailfish-browser/bookmarks.json")};
        for (const QString &j : jsons) {
            QFile f(j);
            if (!f.open(QIODevice::ReadOnly)) continue;
            const QJsonArray a = QJsonDocument::fromJson(f.readAll()).array();
            for (const QJsonValue &v : a)
                add(v.toObject().value(QStringLiteral("url")).toString(), v.toObject().value(QStringLiteral("title")).toString());
        }
        QTemporaryDir tmp; const QString conn = QStringLiteral("rt-sfb-places");
        {
            QSqlDatabase db = sfbOpen(QStringLiteral(".mozilla/places.sqlite"), tmp, conn);
            if (db.isValid()) {
                QSqlQuery q(db);
                if (q.exec(QStringLiteral("SELECT p.url, b.title FROM moz_bookmarks b JOIN moz_places p ON p.id = b.fk WHERE b.type = 1 ORDER BY b.dateAdded")))
                    while (q.next()) add(q.value(0).toString(), q.value(1).toString());
            }
        }
        sfbClose(conn);
        return out;
    }

    // cronologia: browser_history di sailfish-browser.sqlite (date in secondi)
    static QVariantList sfbHistoryList()
    {
        QVariantList out; QTemporaryDir tmp; const QString conn = QStringLiteral("rt-sfb-hist");
        {
            QSqlDatabase db = sfbOpen(QStringLiteral("sailfish-browser.sqlite"), tmp, conn);
            if (db.isValid()) {
                QSqlQuery q(db);
                if (q.exec(QStringLiteral("SELECT url, title, visited_count, date FROM browser_history ORDER BY date")))
                    while (q.next()) {
                        const QString url = q.value(0).toString();
                        if (!url.startsWith(QLatin1String("http://")) && !url.startsWith(QLatin1String("https://"))) continue;
                        out.append(QVariantMap{{QStringLiteral("url"), url}, {QStringLiteral("title"), q.value(1).toString()},
                            {QStringLiteral("visits"), qMax(1, q.value(2).toInt())},
                            {QStringLiteral("ts"), q.value(3).toLongLong() * 1000}});
                    }
            }
        }
        sfbClose(conn);
        return out;
    }

    // cookie di Gecko non scaduti e senza originAttributes (niente navigazione privata/contenitori)
    static QList<QNetworkCookie> sfbCookieList(QList<QUrl> *origins)
    {
        QList<QNetworkCookie> out; QTemporaryDir tmp; const QString conn = QStringLiteral("rt-sfb-cookies");
        const qint64 now = QDateTime::currentSecsSinceEpoch();
        {
            QSqlDatabase db = sfbOpen(QStringLiteral(".mozilla/cookies.sqlite"), tmp, conn);
            if (db.isValid()) {
                QSqlQuery q(db);
                if (q.exec(QStringLiteral("SELECT name, value, host, path, expiry, isSecure, isHttpOnly, sameSite FROM moz_cookies WHERE originAttributes = '' AND expiry > %1").arg(now)))
                    while (q.next()) {
                        QNetworkCookie c(q.value(0).toByteArray(), q.value(1).toByteArray());
                        const QString host = q.value(2).toString();
                        c.setDomain(host);   // «.esempio.it» = cookie di dominio, senza punto = solo quell'host (come Gecko)
                        c.setPath(q.value(3).toString().isEmpty() ? QStringLiteral("/") : q.value(3).toString());
                        c.setExpirationDate(QDateTime::fromSecsSinceEpoch(q.value(4).toLongLong()));
                        const bool secure = q.value(5).toInt() != 0;
                        c.setSecure(secure);
                        c.setHttpOnly(q.value(6).toInt() != 0);
                        // Gecko: 0 None, 1 Lax, 2 Strict. «None» senza Secure Chromium lo rifiuta:
                        // lì si lascia il default (Lax) come farebbe Chromium per un cookie nuovo
                        switch (q.value(7).toInt()) {
                        case 1: c.setSameSitePolicy(QNetworkCookie::SameSite::Lax); break;
                        case 2: c.setSameSitePolicy(QNetworkCookie::SameSite::Strict); break;
                        default: c.setSameSitePolicy(secure ? QNetworkCookie::SameSite::None : QNetworkCookie::SameSite::Default);
                        }
                        out.append(c);
                        QString h = host; if (h.startsWith(QLatin1Char('.'))) h.remove(0, 1);
                        origins->append(QUrl((secure ? QStringLiteral("https://") : QStringLiteral("http://")) + h + c.path()));
                    }
            }
        }
        sfbClose(conn);
        return out;
    }

    // permessi con un equivalente in RooTitanium: posizione e notifiche (1 = consenti, 2 = nega)
    static QVariantList sfbPermList()
    {
        QVariantList out; QTemporaryDir tmp; const QString conn = QStringLiteral("rt-sfb-perms");
        {
            QSqlDatabase db = sfbOpen(QStringLiteral(".mozilla/permissions.sqlite"), tmp, conn);
            if (db.isValid()) {
                QSqlQuery q(db);
                if (q.exec(QStringLiteral("SELECT origin, type, permission FROM moz_perms WHERE type IN ('geo','desktop-notification') AND permission IN (1,2)")))
                    while (q.next()) {
                        const QString origin = q.value(0).toString();
                        if (!origin.startsWith(QLatin1String("http"))) continue;
                        out.append(QVariantMap{{QStringLiteral("origin"), origin},
                            {QStringLiteral("type"), q.value(1).toString() == QLatin1String("geo") ? QStringLiteral("geo") : QStringLiteral("notif")},
                            {QStringLiteral("allow"), q.value(2).toInt() == 1}});
                    }
            }
        }
        sfbClose(conn);
        return out;
    }

    // conteggi per la pagina di importazione; found=false se Sailfish Browser non ha un profilo
    Q_INVOKABLE QVariantMap sfbScan()
    {
        QVariantMap m;
        m[QStringLiteral("found")] = QFileInfo(sfbDir()).isDir();
        if (!m[QStringLiteral("found")].toBool()) return m;
        QList<QUrl> o;
        m[QStringLiteral("history")] = sfbHistoryList().size();
        m[QStringLiteral("bookmarks")] = sfbBookmarksList().size();
        m[QStringLiteral("cookies")] = sfbCookieList(&o).size();
        m[QStringLiteral("perms")] = sfbPermList().size();
        return m;
    }
    Q_INVOKABLE bool sfbAvailable() { return QFileInfo(sfbDir()).isDir(); }
    Q_INVOKABLE QVariantList sfbHistory() { return sfbHistoryList(); }
    Q_INVOKABLE QVariantList sfbBookmarks() { return sfbBookmarksList(); }
    Q_INVOKABLE QVariantList sfbPermissions() { return sfbPermList(); }
    // scrive i cookie nel profilo del motore; ritorna quanti ne ha passati
    Q_INVOKABLE int sfbImportCookies(QObject *profileObj)
    {
        auto *p = qobject_cast<QQuickWebEngineProfile *>(profileObj);
        if (!p) return -1;
        QList<QUrl> origins;
        const QList<QNetworkCookie> cs = sfbCookieList(&origins);
        for (int i = 0; i < cs.size(); ++i)
            p->cookieStore()->setCookie(cs[i], origins[i]);
        qInfo() << "[rt] import da Sailfish Browser:" << cs.size() << "cookie";
        return cs.size();
    }

    // Apri file scaricato con l'app di sistema (libcontentaction: lca-tool
    // sceglie l'handler dal mime type, come il tap in Transfer/Impostazioni)
    Q_INVOKABLE bool openFile(const QString &path)
    {
        if (!QFileInfo::exists(path))
            return false;
        return QProcess::startDetached(QStringLiteral("/usr/bin/lca-tool"),
            { QStringLiteral("--triggerfile"), QUrl::fromLocalFile(path).toString() });
    }

    // «Apri con…» (richiesta utenti): le app che libcontentaction associa al
    // tipo del file, nell'ordine di lca-tool. Ogni voce: id = nome del .desktop
    // (quello che vuole --trigger), name = nome localizzato, def = predefinita
    Q_INVOKABLE QVariantList openWithActions(const QString &path)
    {
        QVariantList out;
        if (!QFileInfo::exists(path))
            return out;
        const QString url = QUrl::fromLocalFile(path).toString();
        auto run = [](const QStringList &args) {
            QProcess p;
            p.start(QStringLiteral("/usr/bin/lca-tool"), args);
            if (!p.waitForFinished(4000)) { p.kill(); p.waitForFinished(500); return QStringList(); }
            return QString::fromUtf8(p.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        };
        const QStringList ids = run({ QStringLiteral("--file"), QStringLiteral("--print"), url });
        const QStringList names = run({ QStringLiteral("--l10n"), QStringLiteral("--file"), QStringLiteral("--print"), url });
        const QStringList def = run({ QStringLiteral("--file"), QStringLiteral("--printdefault"), url });
        for (int i = 0; i < ids.size(); ++i) {
            const QString id = ids.at(i).trimmed();
            if (id.isEmpty())
                continue;
            out.append(QVariantMap{
                { QStringLiteral("id"), id },
                { QStringLiteral("name"), names.size() == ids.size() ? names.at(i).trimmed() : id },
                { QStringLiteral("def"), !def.isEmpty() && def.first().trimmed() == id },
            });
        }
        return out;
    }
    Q_INVOKABLE bool openFileWith(const QString &path, const QString &action)
    {
        if (!QFileInfo::exists(path) || action.isEmpty())
            return false;
        return QProcess::startDetached(QStringLiteral("/usr/bin/lca-tool"),
            { QStringLiteral("--file"), QStringLiteral("--trigger"), action, QUrl::fromLocalFile(path).toString() });
    }

    // Installa l'interceptor header sul profilo QML. I due WebEngineProfile sono
    // dichiarati in QML; QQuickWebEngineProfile espone setUrlRequestInterceptor
    // come metodo C++ pubblico (non Q_INVOKABLE) → lo chiamiamo qui passando
    // l'oggetto profilo da QML (Component.onCompleted: rtNative.setupProfile(this)).
    Q_INVOKABLE void setupProfile(QObject *profileObj)
    {
        auto *p = qobject_cast<QQuickWebEngineProfile *>(profileObj);
        if (!p) { qWarning() << "rtNative.setupProfile: non è un WebEngineProfile"; return; }
        p->setUrlRequestInterceptor(new HeaderInterceptor(p));
        // «Traduci pagina»: il motore vive su rtres:// (vedi RtResHandler)
        if (g_rtres && !p->urlSchemeHandler("rtres"))
            p->installUrlSchemeHandler("rtres", g_rtres);
        // notifiche dei siti (task 2.7 #1). L'incognito lo scarta present()
        if (g_notifier) g_notifier->attach(p);

        // task 1.3 §C — cookie di terze parti. Il filtro resta installato per
        // sempre e consulta il toggle a ogni richiesta: così accenderlo o
        // spegnerlo ha effetto subito, senza reinstallare nulla (QWebEngineCookieStore
        // ::FilterRequest::thirdParty, verificato in qwebenginecookiestore.h 6.8.3).
        p->cookieStore()->setCookieFilter([](const QWebEngineCookieStore::FilterRequest &r) {
            return !(g_privacy.block3pCookies.load(std::memory_order_relaxed) && r.thirdParty);
        });
    }

    // Link visitati di Chromium: vedi il blocco RT_VISITED_LINKS in cima.
    // urls vuota = tutti. Ritorna false se qui non si puo' (header assenti al
    // build): il QML tratta false come «niente da fare», non come errore.
    Q_INVOKABLE bool clearVisitedLinks(QObject *profileObj, const QStringList &urls)
    {
#ifdef RT_VISITED_LINKS
        auto *m = rtpriv::visitati(qobject_cast<QQuickWebEngineProfile *>(profileObj));
        if (!m) return false;
        if (urls.isEmpty()) { m->deleteAllVisitedLinkData(); return true; }
        QList<QUrl> l;
        for (const QString &u : urls) l.append(QUrl(u));
        m->deleteVisitedLinkDataForUrls(l);
        return true;
#else
        Q_UNUSED(profileObj); Q_UNUSED(urls);
        return false;
#endif
    }
    // Solo per il collaudo (il colore :visited non e' leggibile da JS, per scelta
    // di Chromium): dice se Chromium ricorda l'URL come visitato.
    Q_INVOKABLE bool visitedLinkKnown(QObject *profileObj, const QString &url)
    {
#ifdef RT_VISITED_LINKS
        auto *m = rtpriv::visitati(qobject_cast<QQuickWebEngineProfile *>(profileObj));
        return m && m->containsUrl(QUrl(url));
#else
        Q_UNUSED(profileObj); Q_UNUSED(url);
        return false;
#endif
    }

    // --- task 1.3 §E: i tre toggle, letti da interceptor e cookie filter ---
    // Chiamata dal QML a ogni cambio e una volta all'avvio dopo loadCfg().
    // interruttore «Permessi App › Notifiche»: spento, anche i siti gia'
    // autorizzati tacciono (il permesso salvato per sito resta com'e')
    Q_INVOKABLE void setNotificationsEnabled(bool on) { if (g_notifier) g_notifier->enabled = on; }

    // chrome.contextMenus delle estensioni (patch 0317 del motore): il motore tiene
    // le voci, l'app le disegna nel suo menù. Simboli cercati con dlsym come
    // rtpush_*: con un motore senza la patch le voci semplicemente non ci sono.
    Q_INVOKABLE bool extMenusAvailable() const { return menuQuery() && menuClick() && menuFree(); }
    Q_INVOKABLE QString extMenuQuery(const QString &json) const
    {
        if (!extMenusAvailable()) return QStringLiteral("[]");
        char *r = menuQuery()(json.toUtf8().constData());
        const QString out = r ? QString::fromUtf8(r) : QStringLiteral("[]");
        menuFree()(r);
        return out;
    }
    Q_INVOKABLE void extMenuClick(const QString &ext, const QString &key, const QString &json) const
    {
        if (extMenusAvailable())
            menuClick()(ext.toUtf8().constData(), key.toUtf8().constData(), json.toUtf8().constData());
    }
    using MenuQueryFn = char *(*)(const char *);
    using MenuClickFn = void (*)(const char *, const char *, const char *);
    using MenuFreeFn = void (*)(char *);
    static MenuQueryFn menuQuery() { static auto f = (MenuQueryFn)dlsym(RTLD_DEFAULT, "rtmenus_query"); return f; }
    static MenuClickFn menuClick() { static auto f = (MenuClickFn)dlsym(RTLD_DEFAULT, "rtmenus_click"); return f; }
    static MenuFreeFn menuFree() { static auto f = (MenuFreeFn)dlsym(RTLD_DEFAULT, "rtmenus_free"); return f; }

    // Sec-CH-UA allineati allo user agent in uso (vedi UaHints)
    Q_INVOKABLE void setUaHints(bool chromium, bool mobile, const QString &platform)
    {
        int idx = 1;   // Linux per tutto ciò che non è riconosciuto
        for (int i = 0; i < int(sizeof(kUaPlatforms) / sizeof(kUaPlatforms[0])); ++i)
            if (platform == QLatin1String(kUaPlatforms[i] + 1, qsizetype(strlen(kUaPlatforms[i])) - 2)) idx = i;
        g_uaHints.platform.store(idx, std::memory_order_relaxed);
        g_uaHints.mobile.store(mobile, std::memory_order_relaxed);
        g_uaHints.chromium.store(chromium, std::memory_order_relaxed);
    }

    // Widevine installato dall'utente (5 dic 2026): RooTitanium non lo
    // contiene, ma il motore è compilato con enable_widevine. Il percorso del
    // libwidevinecdm.so si salva qui e main() lo passa a Chromium come
    // --widevine-path al prossimo avvio (i flag si leggono solo all'avvio).
    Q_INVOKABLE void setStartupWidevinePath(const QString &path)
    {
        writeStartupFlag(QStringLiteral("widevine-path"), path.trimmed());
    }
    Q_INVOKABLE QString startupWidevinePath() const { return readStartupFlag(QStringLiteral("widevine-path")); }
    // stato in QUESTO processo: "" | "on:<path>" | "missing:<path>" | "space:<path>"
    Q_INVOKABLE QString widevineStatus() const { return g_widevineStatus; }
    static inline QString g_widevineStatus;

    // DNS sicuro (DNS over HTTPS), 12 dic 2026. mode: "off" = DNS del sistema, "auto" = DoH con
    // ripiego sul DNS del sistema se il servizio non risponde, "strict" = solo DoH. server =
    // indirizzo DoH (https://…/dns-query). Il motore lo applica subito, senza riavvio; il QML lo
    // richiama a ogni avvio. false = indirizzo non valido (la scelta precedente resta).
    Q_INVOKABLE bool setSecureDns(const QString &mode, const QString &server)
    {
        QWebEngineGlobalSettings::DnsMode dns;
        if (mode == QLatin1String("auto"))
            dns.secureMode = QWebEngineGlobalSettings::SecureDnsMode::SecureWithFallback;
        else if (mode == QLatin1String("strict"))
            dns.secureMode = QWebEngineGlobalSettings::SecureDnsMode::SecureOnly;
        else
            dns.secureMode = QWebEngineGlobalSettings::SecureDnsMode::SystemOnly;
        if (dns.secureMode != QWebEngineGlobalSettings::SecureDnsMode::SystemOnly) {
            const QString s = server.trimmed();
            if (!s.startsWith(QLatin1String("https://")))
                return false;
            dns.serverTemplates << s;
        }
        const bool ok = QWebEngineGlobalSettings::setDnsMode(dns);
        qInfo("[rt] DNS sicuro: %s %s → %s", qPrintable(mode), qPrintable(server.trimmed()),
              ok ? "applicato" : "rifiutato");
        return ok;
    }

    Q_INVOKABLE void setPrivacyFlags(bool dnt, bool noReferrer, bool block3pCookies)
    {
        g_privacy.dnt.store(dnt, std::memory_order_relaxed);
        g_privacy.noReferrer.store(noReferrer, std::memory_order_relaxed);
        g_privacy.block3pCookies.store(block3pCookies, std::memory_order_relaxed);
    }

    // Terzo toggle (isolamento storage di terze parti): è un FLAG di Chromium,
    // e i flag si leggono solo all'avvio del processo. Il QML salva qui la
    // preferenza; main() la rilegge al lancio successivo e la fonde nei flag
    // prima di QtWebEngineQuick::initialize(). La UI deve dire "al prossimo
    // avvio", altrimenti sembra rotto. File di testo di una riga invece della
    // kv SQLite: main() dovrebbe altrimenti aprire il DB QML LocalStorage, il
    // cui nome file è un hash — sproporzionato per un booleano.
    Q_INVOKABLE void setStartupStoragePartitioning(bool on)
    {
        writeStartupFlag(QStringLiteral("storage-partitioning"), on ? QStringLiteral("1") : QStringLiteral("0"));
    }

    // Rasterizzazione GPU (task 3.0 #2): "1" accesa, "0" spenta, "" = automatico
    // (spenta sulle GPU note per disegnare male, vedi gpuRasterDefault). Flag di
    // Chromium: vale dal prossimo avvio, come lo storage di terze parti.
    Q_INVOKABLE void setStartupGpuRaster(const QString &mode)
    {
        writeStartupFlag(QStringLiteral("gpu-raster"), mode);
    }
    // Stato in uso in QUESTO processo (quello scelto all'avvio)
    Q_INVOKABLE bool gpuRasterActive() const { return g_gpuRasterOn; }
    Q_INVOKABLE QString gpuRenderer() const { return readStartupFlag(QStringLiteral("gpu-renderer")); }
    Q_INVOKABLE bool gpuRasterAutoOff() const { return !gpuRasterDefault(gpuRenderer()); }

    // GPU che con la rasterizzazione di Chromium disegnano strisce grigie
    // diagonali sulle pagine (Mali-T880, Galaxy S7 edge, 28 nov 2026: senza
    // rasterizzazione GPU la stessa pagina e' perfetta). Le Mali-T* sono
    // Midgard: il blocklist di Chromium non le riconosce perche' sotto
    // libhybris il vendor arriva "Unknown".
    static bool gpuRasterDefault(const QString &renderer)
    {
        return !renderer.contains(QLatin1String("Mali-T"), Qt::CaseInsensitive);
    }

    static inline bool g_gpuRasterOn = true;

    // File chiave=valore, una riga per chiave: si riscrive intero conservando
    // le altre chiavi (prima conteneva una riga sola e la scrittura troncava).
    static QString readStartupFlag(const QString &key)
    {
        QFile f(startupFlagsPath());
        if (!f.open(QIODevice::ReadOnly)) return QString();
        const QString pre = key + QLatin1Char('=');
        for (const QString &l : QString::fromUtf8(f.readAll()).split(QLatin1Char('\n')))
            if (l.startsWith(pre)) return l.mid(pre.size()).trimmed();
        return QString();
    }
    static void writeStartupFlag(const QString &key, const QString &value)
    {
        const QString path = startupFlagsPath();
        QDir().mkpath(QFileInfo(path).absolutePath());
        QStringList lines;
        {
            QFile r(path);
            if (r.open(QIODevice::ReadOnly))
                lines = QString::fromUtf8(r.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        }
        const QString pre = key + QLatin1Char('=');
        lines.erase(std::remove_if(lines.begin(), lines.end(),
                                   [&](const QString &l) { return l.startsWith(pre); }),
                    lines.end());
        if (!value.isEmpty()) lines << pre + value;
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            qWarning() << "rtNative: non riesco a scrivere" << path;
            return;
        }
        f.write((lines.join(QLatin1Char('\n')) + QLatin1Char('\n')).toUtf8());
    }

    // Path ESPLICITO, non QStandardPaths::AppDataLocation: quello dipende da
    // applicationName, che deriva da basename(argv[0]) e quindi vale
    // "harbour-rootitanium" dal launcher ma "run.sh" dai lanci di sviluppo.
    // Fissare applicationName in main() sposterebbe anche il DB QML LocalStorage,
    // cioè segnalibri e cronologia degli utenti già installati: mai.
    static QString startupFlagsPath()
    {
        return QDir::homePath()
               + QStringLiteral("/.local/share/harbour-rootitanium/startup-flags.conf");
    }

    static bool startupStoragePartitioning()
    {
        return readStartupFlag(QStringLiteral("storage-partitioning")) == QLatin1String("1");
    }

    // --- task #3: il display non si spegne mentre un video è in play ---
    // Nemo.KeepAlive (DisplayBlanking) è Qt5/Silica e per noi non esiste, ma
    // sotto non fa che chiamare MCE: lo chiamiamo diretti sul SYSTEM bus. Il
    // .desktop ha Sandboxing=Disabled, quindi il bus è raggiungibile.
    Q_INVOKABLE void setKeepDisplayOn(bool on)
    {
        if (on == m_keepDisplayOn) return;
        m_keepDisplayOn = on;
        if (on) {
            pauseBlanking();          // subito, poi ogni 30 s
            m_blankTimer.start();
        } else {
            m_blankTimer.stop();
            mceCall(QStringLiteral("req_display_cancel_blanking_pause"));
        }
    }

    // Voce «Esci» del menu' (task 2.5 #7). Chiusura ordinata, con una rete di
    // sicurezza: se lo spegnimento di Chromium si pianta, fra 5 s il processo
    // chiude comunque se stesso e i suoi figli. Su SFOS chiudere la cover non
    // basta a sapere che l'app e' morta davvero: qui lo e'.
    // --- «Traduci pagina»: modelli Bergamot ---
    // I modelli (26 MB per direzione) si scaricano alla prima traduzione nella
    // cartella dati dell'app, MAI nel bundle e mai nella home visibile. Solo
    // dal bucket di Mozilla: è l'unico indirizzo che il QML ha motivo di darci.
    Q_INVOKABLE bool translationFileExists(const QString &pair, const QString &name) const
    {
        return rtNomeSicuro(pair) && rtNomeSicuro(name)
               && QFileInfo(rtTranslationsDir() + QLatin1Char('/') + pair + QLatin1Char('/') + name).size() > 0;
    }
    Q_INVOKABLE void removeTranslationPair(const QString &pair)
    {
        if (rtNomeSicuro(pair)) QDir(rtTranslationsDir() + QLatin1Char('/') + pair).removeRecursively();
    }
    Q_INVOKABLE void fetchTranslationFile(const QString &url, const QString &pair, const QString &name)
    {
        const QUrl u(url);
        if (u.scheme() != QLatin1String("https")
            || u.host() != QLatin1String("storage.googleapis.com")
            || !rtNomeSicuro(pair) || !rtNomeSicuro(name)) {
            emit translationFileFetched(pair, name, false, QStringLiteral("indirizzo non ammesso"));
            return;
        }
        if (!m_nam) m_nam = new QNetworkAccessManager(this);
        const QString dir = rtTranslationsDir() + QLatin1Char('/') + pair;
        QDir().mkpath(dir);
        auto *out = new QSaveFile(dir + QLatin1Char('/') + name);
        if (!out->open(QIODevice::WriteOnly)) {
            delete out;
            emit translationFileFetched(pair, name, false, QStringLiteral("non riesco a scrivere in ") + dir);
            return;
        }
        QNetworkRequest rq(u);
        rq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        QNetworkReply *r = m_nam->get(rq);
        out->setParent(r);
        connect(r, &QNetworkReply::readyRead, this, [r, out] { out->write(r->readAll()); });
        connect(r, &QNetworkReply::downloadProgress, this, [this, pair, name](qint64 got, qint64 tot) {
            emit translationFetchProgress(pair, name, got, tot);
        });
        connect(r, &QNetworkReply::finished, this, [this, r, out, pair, name] {
            out->write(r->readAll());
            const bool ok = r->error() == QNetworkReply::NoError && out->commit();
            if (!ok) out->cancelWriting();
            emit translationFileFetched(pair, name, ok, ok ? QString() : r->errorString());
            r->deleteLater();
        });
    }

    // --- Estensioni: i .crx del Chrome Web Store ---
    // L'installatore di Qt prende solo un .zip o una cartella. Un .crx è uno
    // zip con davanti un'intestazione firmata: CRX3 = "Cr24", versione 3,
    // lunghezza dell'intestazione (protobuf); CRX2 = "Cr24", versione 2,
    // lunghezza della chiave, lunghezza della firma. La togliamo e passiamo
    // all'installatore lo zip che resta, in una cartella nascosta dell'app (mai
    // nella home visibile); il QML lo cancella a installazione finita. La firma
    // non la verifichiamo: come per un .zip scelto dall'utente, conta la fonte.
    static qint64 crxZipOffset(const QByteArray &d)
    {
        auto u32 = [&d](int at) -> quint32 {
            const auto *p = reinterpret_cast<const uchar *>(d.constData() + at);
            return quint32(p[0]) | quint32(p[1]) << 8 | quint32(p[2]) << 16 | quint32(p[3]) << 24;
        };
        qint64 off = -1;
        if (d.startsWith("PK\x03\x04")) off = 0;                       // è già uno zip
        else if (d.size() >= 12 && d.startsWith("Cr24")) {
            const quint32 ver = u32(4);
            if (ver == 3) off = 12 + qint64(u32(8));
            else if (ver == 2 && d.size() >= 16) off = 16 + qint64(u32(8)) + qint64(u32(12));
        }
        if (off < 0 || off + 4 > d.size() || d.mid(off, 4) != QByteArray("PK\x03\x04", 4)) return -1;
        return off;
    }
    static QString rtExtCacheDir()
    {
        return QDir::homePath() + QStringLiteral("/.cache/harbour-rootitanium/estensioni");
    }
    static QString writeExtZip(const QByteArray &d, const QString &name, QString *err)
    {
        const qint64 off = crxZipOffset(d);
        if (off < 0) { *err = QStringLiteral("non è un file .crx o .zip valido"); return QString(); }
        QDir().mkpath(rtExtCacheDir());
        QSaveFile out(rtExtCacheDir() + QLatin1Char('/') + name + QStringLiteral(".zip"));
        if (!out.open(QIODevice::WriteOnly) || out.write(d.constData() + off, d.size() - off) != d.size() - off
            || !out.commit()) {
            *err = QStringLiteral("non riesco a scrivere in ") + rtExtCacheDir();
            return QString();
        }
        return out.fileName();
    }
    // .crx scelto dal selettore: restituisce lo zip da installare ("" = errore)
    Q_INVOKABLE QString crxToZip(const QString &path)
    {
        QFile f(path);
        if (f.size() > 128 * 1024 * 1024 || !f.open(QIODevice::ReadOnly)) return QString();
        QString err;
        return writeExtZip(f.readAll(), QStringLiteral("locale-") + QString::number(QDateTime::currentMSecsSinceEpoch()), &err);
    }
    // Scarica dal Web Store l'estensione con questo ID (32 lettere a-p), dallo
    // stesso indirizzo che usa Chrome per gli aggiornamenti. Solo da lì.
    Q_INVOKABLE void fetchStoreExtension(const QString &id)
    {
        static const QRegularExpression okId(QStringLiteral("^[a-p]{32}$"));
        if (!okId.match(id).hasMatch()) {
            emit storeExtensionFetched(id, false, QString(), QStringLiteral("ID non valido"));
            return;
        }
        if (!m_nam) m_nam = new QNetworkAccessManager(this);
        QUrl u(QStringLiteral("https://clients2.google.com/service/update2/crx?response=redirect&prodversion=")
               + QString::fromLatin1(qWebEngineChromiumVersion())
               + QStringLiteral("&acceptformat=crx2,crx3&x=id%3D") + id + QStringLiteral("%26uc"));
        QNetworkRequest rq(u);
        rq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        QNetworkReply *r = m_nam->get(rq);
        connect(r, &QNetworkReply::downloadProgress, this, [r](qint64 got, qint64) {
            if (got > 128 * 1024 * 1024) r->abort();
        });
        connect(r, &QNetworkReply::finished, this, [this, r, id] {
            r->deleteLater();
            const int http = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (r->error() != QNetworkReply::NoError || http != 200) {
                emit storeExtensionFetched(id, false, QString(),
                    http == 204 || http == 404 ? QStringLiteral("estensione non trovata nel Web Store")
                                               : r->errorString());
                return;
            }
            QString err;
            const QString zip = writeExtZip(r->readAll(), id, &err);
            emit storeExtensionFetched(id, !zip.isEmpty(), zip, err);
        });
    }

    // --- pallini di selezione più facili da prendere (task 3.8) ---
    // Chromium aggancia un pallino solo se il dito cade nel suo rettangolo di
    // 24x24 px della view (~1,6 mm sul POCO) più un raggio preso da
    // ellipseDiameters, che su SailfishOS non è mai stato misurato. Qui il
    // dito che scende VICINO a un pallino (zona larga «grab» px ai lati e sotto,
    // pochissimo sopra per non rubare la riga di testo) viene spostato sul
    // pallino, e tutto il resto di quel tocco viene spostato dello stesso
    // scarto: il pallino segue il dito senza salti. I rettangoli li manda il
    // QML (touchHandleDelegate) in coordinate di finestra.
    // page = rettangolo della pagina: fuori (barre, menù) il tocco non si sposta
    // mai; avoid = rettangoli sopra la pagina da lasciare stare (menù della selezione)
    Q_INVOKABLE void setTouchHandleRects(const QVariantList &r, qreal grab,
                                         const QRectF &page, const QVariantList &avoid)
    {
        m_handlePage = page;
        m_handleAvoid.clear();
        for (int i = 0; i + 3 < avoid.size(); i += 4)
            m_handleAvoid.append(QRectF(avoid.at(i).toReal(), avoid.at(i + 1).toReal(),
                                        avoid.at(i + 2).toReal(), avoid.at(i + 3).toReal()));
        m_handleRects.clear();
        for (int i = 0; i + 3 < r.size(); i += 4) {
            const QRectF rc(r.at(i).toReal(), r.at(i + 1).toReal(),
                            r.at(i + 2).toReal(), r.at(i + 3).toReal());
            if (rc.width() > 0 && rc.height() > 0) m_handleRects.append(rc);
        }
        m_handleGrab = std::max<qreal>(0, grab);
    }

    bool eventFilter(QObject *obj, QEvent *e) override
    {
        const QEvent::Type t = e->type();
        if (t != QEvent::TouchBegin && t != QEvent::TouchUpdate
            && t != QEvent::TouchEnd && t != QEvent::TouchCancel)
            return QObject::eventFilter(obj, e);
        auto *te = static_cast<QTouchEvent *>(e);
        if (t == QEvent::TouchBegin) {
            m_grabId = -1;
            if (te->pointCount() == 1 && !m_handleRects.isEmpty())
                startHandleGrab(te->point(0).scenePosition(), te->point(0).id());
        }
        if (m_grabId < 0) return QObject::eventFilter(obj, e);
        bool ended = (t == QEvent::TouchEnd || t == QEvent::TouchCancel);
        for (qsizetype i = 0; i < te->pointCount(); ++i) {
            QEventPoint &pt = te->point(i);
            if (pt.id() != m_grabId) continue;
            if (!m_grabDelta.isNull()) {
                // detach: il punto è condiviso con lo stato persistente del
                // dispositivo, che deve restare quello vero
                QMutableEventPoint::detach(pt);
                QMutableEventPoint::setPosition(pt, pt.position() + m_grabDelta);
                QMutableEventPoint::setScenePosition(pt, pt.scenePosition() + m_grabDelta);
                QMutableEventPoint::setGlobalPosition(pt, pt.globalPosition() + m_grabDelta);
                QMutableEventPoint::setGlobalPressPosition(pt, pt.globalPressPosition() + m_grabDelta);
                QMutableEventPoint::setGlobalGrabPosition(pt, pt.globalGrabPosition() + m_grabDelta);
                QMutableEventPoint::setGlobalLastPosition(pt, pt.globalLastPosition() + m_grabDelta);
            }
            if (pt.state() == QEventPoint::Released) ended = true;
            // la lente solo quando il dito si muove: un tocco secco non la fa lampeggiare
            else if (t == QEvent::TouchUpdate)
                emit handleDrag(true, pt.scenePosition().x(), pt.scenePosition().y());
        }
        if (ended) {
            m_grabId = -1;
            emit handleDrag(false, 0, 0);
        }
        return QObject::eventFilter(obj, e);
    }

    Q_INVOKABLE void quitApp()
    {
        std::thread([] {
            std::this_thread::sleep_for(std::chrono::seconds(5));
            killTree(getpid());
            _exit(0);
        }).detach();
        QCoreApplication::quit();
    }

signals:
    void translationFileFetched(const QString &pair, const QString &name, bool ok, const QString &error);
    void translationFetchProgress(const QString &pair, const QString &name, qint64 received, qint64 total);
    void storeExtensionFetched(const QString &id, bool ok, const QString &zipPath, const QString &error);
    // un dito sta trascinando un pallino di selezione: x,y = dove lo vede
    // Chromium (dito + scarto), in coordinate di finestra. active=false a fine tocco
    void handleDrag(bool active, qreal x, qreal y);

private:
    void startHandleGrab(const QPointF &p, int id)
    {
        // Sopra il pallino si concede pochissimo: lì c'è la riga di testo, e
        // Chromium stesso rifiuta i tocchi sopra il bordo alto del pallino.
        const qreal above = 4;
        if (!m_handlePage.contains(p)) return;
        for (const QRectF &a : std::as_const(m_handleAvoid))
            if (a.contains(p)) return;
        qreal best = -1;
        QPointF target;
        for (const QRectF &r : std::as_const(m_handleRects)) {
            const QRectF zone = r.adjusted(-m_handleGrab, -above, m_handleGrab, m_handleGrab);
            if (!zone.contains(p)) continue;
            // punto del pallino più vicino al dito (rientrato di 2 px):
            // lo scarto è il minimo indispensabile
            const QRectF in = r.adjusted(2, 2, -2, -2);
            const QPointF q(std::clamp(p.x(), in.left(), std::max(in.left(), in.right())),
                            std::clamp(p.y(), in.top(), std::max(in.top(), in.bottom())));
            const qreal d = (q - p).manhattanLength();
            if (best < 0 || d < best) { best = d; target = q; }
        }
        if (best < 0) return;
        // il bersaglio deve stare nella pagina anche lui
        if (!m_handlePage.contains(target)) return;
        m_grabId = id;
        m_grabDelta = target - p;
    }

    void pauseBlanking() { mceCall(QStringLiteral("req_display_blanking_pause")); }

    static void mceCall(const QString &method)
    {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("com.nokia.mce"),
            QStringLiteral("/com/nokia/mce/request"),
            QStringLiteral("com.nokia.mce.request"), method);
        QDBusConnection::systemBus().send(msg);   // fire-and-forget: nessuna risposta attesa
    }

    QTimer m_blankTimer;
    QNetworkAccessManager *m_nam = nullptr;
    RtMaliitContainer *m_maliit = nullptr;
    bool m_keepDisplayOn = false;
    QList<QRectF> m_handleRects;
    QList<QRectF> m_handleAvoid;
    QRectF m_handlePage;
    qreal m_handleGrab = 0;
    int m_grabId = -1;
    QPointF m_grabDelta;
};

// ===================== istanze fantasma (task 2.5 #7) =====================
// Caso reale (Moto Edge 30 Neo, port non ufficiale): un lancio rimasto vivo
// senza finestra tiene il nome DBus, e da li' ogni tocco sull'icona trova il
// nome occupato, crede di parlare con l'istanza buona ed esce muto. L'utente
// vede solo «l'app non parte». Questi helper leggono /proc per decidere se il
// proprietario del nome e' davvero un fantasma e, solo allora, chiuderlo con
// tutti i suoi processi Chromium.

static QString procExe(pid_t pid)
{
    char buf[PATH_MAX];
    const QByteArray link = QStringLiteral("/proc/%1/exe").arg(pid).toLatin1();
    const ssize_t n = readlink(link.constData(), buf, sizeof(buf) - 1);
    if (n <= 0) return QString();
    buf[n] = '\0';
    return QString::fromLocal8Bit(buf);
}

// campi di /proc/PID/stat DOPO il nome tra parentesi (che puo' contenere spazi):
// [0] = stato, [1] = ppid, [19] = starttime in tick
static QList<QByteArray> procStat(pid_t pid)
{
    QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
    if (!f.open(QIODevice::ReadOnly)) return {};
    const QByteArray all = f.readAll();
    const int close = all.lastIndexOf(')');
    if (close < 0) return {};
    return all.mid(close + 2).split(' ');
}

// secondi da quando il processo e' nato (-1 se non si sa)
static double procAgeSec(pid_t pid)
{
    const QList<QByteArray> st = procStat(pid);
    QFile up(QStringLiteral("/proc/uptime"));
    if (st.size() < 20 || !up.open(QIODevice::ReadOnly)) return -1;
    const double uptime = up.readAll().split(' ').value(0).toDouble();
    return uptime - st.at(19).toDouble() / sysconf(_SC_CLK_TCK);
}

// tutti i discendenti (zygote e renderer di Chromium sono nipoti, non figli)
static QList<pid_t> procDescendants(pid_t root)
{
    QHash<pid_t, QList<pid_t>> children;
    const QStringList dirs = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &d : dirs) {
        bool ok = false;
        const pid_t pid = d.toInt(&ok);
        if (!ok) continue;
        const QList<QByteArray> st = procStat(pid);
        if (st.size() > 1) children[(pid_t)st.at(1).toInt()].append(pid);
    }
    QList<pid_t> out, todo{root};
    while (!todo.isEmpty()) {
        const pid_t p = todo.takeFirst();
        for (pid_t c : children.value(p)) { out.append(c); todo.append(c); }
    }
    return out;
}

static void killTree(pid_t root)
{
    for (pid_t p : procDescendants(root)) kill(p, SIGKILL);
    if (root != getpid()) kill(root, SIGKILL);
}

// Il proprietario del nome e' un fantasma? Nel dubbio NO: chiudere un'istanza
// buona costa le schede aperte, lasciare un fantasma costa un altro tocco.
static bool ownerIsGhost(QDBusConnection &bus, const QString &busName,
                         const QString &objPath, pid_t pid)
{
    if (pid <= 0) return false;
    // mai uccidere un processo che non e' RooTitanium
    if (!procExe(pid).endsWith(QLatin1String("/webengine-smoke"))) return false;
    // ancora in avvio (QML in caricamento = main thread occupato): non e' un
    // fantasma, e' il doppio tocco sull'icona
    const double age = procAgeSec(pid);
    if (age >= 0 && age < 20) return false;
    for (int attempt = 0; attempt < 2; ++attempt) {
        QDBusMessage m = QDBusMessage::createMethodCall(
            busName, objPath, QStringLiteral("org.freedesktop.Application"),
            QStringLiteral("rtAlive"));
        const QDBusMessage r = bus.call(m, QDBus::Block, 5000);
        if (r.type() == QDBusMessage::ReplyMessage) {
            const int windows = r.arguments().value(0).toInt();
            if (windows > 0) return false;
            qWarning("[rt] istanza %d viva ma senza finestre", (int)pid);
            return true;
        }
        // versione vecchia senza rtAlive: ha risposto, quindi il ciclo eventi gira
        if (r.errorName() == QLatin1String("org.freedesktop.DBus.Error.UnknownMethod"))
            return false;
        qWarning("[rt] istanza %d non risponde (tentativo %d): %s", (int)pid,
                 attempt + 1, qPrintable(r.errorName()));
    }
    return true;
}

int main(int argc, char **argv)
{
    // comm del processo (/proc/PID/stat, /proc/PID/comm) = "harbour-rootita"
    // (troncato a 15 char): assicura che, oltre alla cmdline (argv[0] forgiato dal
    // launcher), anche il nome-processo che lipstick puo' leggere combaci col
    // launcher item. Insieme evitano la cover-segnaposto fantasma all'avvio.
    prctl(PR_SET_NAME, (unsigned long)"harbour-rootitanium", 0, 0, 0);

    // avvio da attivazione D-Bus di Foghorn (org.unifiedpush.Connector.rootitanium
    // .service): la variabile si toglie subito, non deve arrivare ai figli
    const bool pushWake = qgetenv("RT_PUSH_WAKE") == "1";
    qunsetenv("RT_PUSH_WAKE");
    g_wakeHidden = pushWake;
    wakeTouch();

    // Ripiego rendering software: se accanto al binario esiste il file NOGPU,
    // Chromium non usa la GPU. Serve col motore 6.140 sui driver senza
    // EGL_EXT_image_dma_buf_import (Mali/libhybris): la pagina via GPU esce
    // nera finche' il passaggio texture Chromium->Qt non e' risolto.
    if (QFile::exists(QFileInfo(QStringLiteral("/proc/self/exe")).canonicalPath()
                      + QStringLiteral("/NOGPU"))) {
        QByteArray flags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS");
        flags += " --disable-gpu --disable-gpu-compositing";
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS", flags);
        qInfo("[rt] NOGPU presente: rendering software");
    }

    // task 1.3 §E, terzo toggle: "Isola lo storage di terze parti" è un flag di
    // Chromium e i flag si leggono solo all'avvio. Qui si fonde nella variabile
    // che il launcher ha già composto, PRIMA di initialize(). Fusione e non
    // semplice append: due "--enable-features" separati sulla stessa riga di
    // comando non si sommano, l'ultimo vince e il primo si perderebbe.
    if (NativeHelper::startupStoragePartitioning()) {
        QString flags = QString::fromLocal8Bit(qgetenv("QTWEBENGINE_CHROMIUM_FLAGS"));
        const QRegularExpression re(QStringLiteral("--enable-features=([^\\s]*)"));
        const QRegularExpressionMatch m = re.match(flags);
        if (m.hasMatch())
            flags.replace(m.capturedStart(0), m.capturedLength(0),
                          QStringLiteral("--enable-features=%1,ThirdPartyStoragePartitioning")
                              .arg(m.captured(1)));
        else
            flags += QStringLiteral(" --enable-features=ThirdPartyStoragePartitioning");
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS", flags.toLocal8Bit());
    }

    // Widevine installato dall'utente: percorso da RT_WIDEVINE_PATH (comodo per
    // le prove da terminale) o dalle Impostazioni. Si AGGIUNGE ai flag che il
    // launcher ha composto, senza toccarli. Chromium divide i flag sugli spazi:
    // un percorso con spazi non si può passare, lo si dice nelle Impostazioni.
    {
        QString wv = QString::fromLocal8Bit(qgetenv("RT_WIDEVINE_PATH")).trimmed();
        if (wv.isEmpty()) wv = NativeHelper::readStartupFlag(QStringLiteral("widevine-path"));
        if (!wv.isEmpty()) {
            // una cartella va bene lo stesso: dentro si cerca il .so
            if (QFileInfo(wv).isDir()) wv = QDir(wv).filePath(QStringLiteral("libwidevinecdm.so"));
            QByteArray flags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS");
            if (wv.contains(QLatin1Char(' '))) {
                NativeHelper::g_widevineStatus = QStringLiteral("space:") + wv;
            } else if (!QFileInfo(wv).isFile()) {
                NativeHelper::g_widevineStatus = QStringLiteral("missing:") + wv;
            } else {
                NativeHelper::g_widevineStatus = QStringLiteral("on:") + wv;
                if (!flags.contains("--widevine-path")) {
                    flags += " --widevine-path=" + wv.toLocal8Bit();
                    qputenv("QTWEBENGINE_CHROMIUM_FLAGS", flags);
                }
            }
            qInfo("[rt] Widevine: %s", qPrintable(NativeHelper::g_widevineStatus));
        }
    }

    // Container Maliit (vedi RtMaliitContainer): il server dev'essere gia' in
    // ascolto e l'indirizzo gia' nell'ambiente PRIMA che nasca QGuiApplication,
    // perche' il plugin input-context si costruisce li' dentro e legge la
    // variabile una volta sola. Socket privato in XDG_RUNTIME_DIR, un nome per
    // processo: niente bus di sessione, nessun servizio visibile ad altri.
    RtMaliitContainerThread *maliitContainer = nullptr;
    {
        const QByteArray xrd = qgetenv("XDG_RUNTIME_DIR");
        if (!xrd.isEmpty()) {
            const QString sock = QStringLiteral("%1/rt-maliit-%2")
                                     .arg(QString::fromLocal8Bit(xrd))
                                     .arg((int)getpid());
            QFile::remove(sock);   // socket orfano di un'istanza morta male
            maliitContainer = new RtMaliitContainerThread(
                QStringLiteral("unix:path=%1").arg(sock));
            maliitContainer->start();
            // se il thread non e' pronto in fretta si prosegue SENZA container:
            // si perde la rotazione della tastiera, non l'avvio dell'app
            if (maliitContainer->waitReady(3000)
                && !maliitContainer->serverAddress().isEmpty()) {
                qputenv("FLATPAK_MALIIT_CONTAINER_DBUS",
                        maliitContainer->serverAddress().toLatin1());
                qInfo("[rt] container Maliit in ascolto su %s",
                      qPrintable(maliitContainer->serverAddress()));
            } else {
                qWarning("[rt] container Maliit non avviato: la tastiera di sistema"
                         " non ruotera' in orizzontale");
            }
        }
    }

    // Da Qt 6.12 initialize() e' vuota (deprecata): non accende piu' i contesti
    // GL condivisi. Senza, la texture che Chromium disegna non e' visibile dal
    // contesto di Qt e la pagina esce NERA (Mali senza dma_buf import, POCO).
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    // «Traduci pagina»: lo schema va registrato prima che nasca il motore
    {
        QWebEngineUrlScheme s("rtres");
        s.setSyntax(QWebEngineUrlScheme::Syntax::Host);
        s.setFlags(QWebEngineUrlScheme::SecureScheme | QWebEngineUrlScheme::LocalScheme
                   | QWebEngineUrlScheme::CorsEnabled | QWebEngineUrlScheme::FetchApiAllowed
                   | QWebEngineUrlScheme::ContentSecurityPolicyIgnored);
        QWebEngineUrlScheme::registerScheme(s);
    }
    QtWebEngineQuick::initialize();
    QGuiApplication app(argc, argv);

    // Rasterizzazione GPU (task 3.0 #2). Qui e non prima: serve un contesto GL
    // per leggere GL_RENDERER, e Chromium legge i flag solo quando nasce il
    // primo profilo (caricamento del QML, piu' sotto). Il nome della GPU si
    // chiede una volta sola e resta in startup-flags.conf.
    {
        QString renderer = NativeHelper::readStartupFlag(QStringLiteral("gpu-renderer"));
        if (renderer.isEmpty()) {
            QOffscreenSurface surf;
            surf.create();
            QOpenGLContext ctx;
            if (ctx.create() && ctx.makeCurrent(&surf)) {
                const char *r = reinterpret_cast<const char *>(ctx.functions()->glGetString(GL_RENDERER));
                renderer = r ? QString::fromLatin1(r).simplified() : QString();
                ctx.doneCurrent();
            }
            if (!renderer.isEmpty())
                NativeHelper::writeStartupFlag(QStringLiteral("gpu-renderer"), renderer);
        }
        const QString mode = NativeHelper::readStartupFlag(QStringLiteral("gpu-raster"));
        const bool on = mode == QLatin1String("1") ? true
                      : mode == QLatin1String("0") ? false
                      : NativeHelper::gpuRasterDefault(renderer);
        NativeHelper::g_gpuRasterOn = on;
        if (!on) {
            QByteArray flags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS");
            flags += " --disable-gpu-rasterization";
            qputenv("QTWEBENGINE_CHROMIUM_FLAGS", flags);
        }
        qInfo("[rt] GPU \"%s\": rasterizzazione GPU %s (%s)", qPrintable(renderer),
              on ? "accesa" : "spenta", mode.isEmpty() ? "automatico" : "scelta utente");
    }

    // app_id Wayland = basename del .desktop INSTALLATO (harbour-rootitanium.desktop):
    // deve combaciare col nome del .desktop da cui lipstick lancia, altrimenti non
    // aggancia la finestra alla cover del launcher e mostra una cover-segnaposto
    // "in avvio" che va in timeout e si chiude da sola (doppia cover all'avvio).
    app.setDesktopFileName(QStringLiteral("harbour-rootitanium"));

    // carica test.qml dalla stessa cartella dell'eseguibile. Dal VERO percorso
    // (/proc/self/exe), non da argv[0]: il launcher forgia argv[0] per farsi
    // riconoscere da lipstick, e cosi' il suo valore resta libero (task 2.5 #3).
    const QString base = QCoreApplication::applicationDirPath();
    g_rtres = new RtResHandler(base, &app);   // «Traduci pagina» (rtres://)

    // URL da aprire passato dal chooser di sistema (.desktop: Exec=... %u): il
    // primo argomento http(s)/file — lipstick/libcontentaction lancia l'app con
    // l'URL del link. Esposto al QML come rtOpenUrl; test.qml lo apre all'avvio.
    QString openUrl;
    for (int i = 1; i < argc; ++i) {
        const QString a = QString::fromLocal8Bit(argv[i]);
        if (a.startsWith(QLatin1String("http://"))  ||
            a.startsWith(QLatin1String("https://")) ||
            a.startsWith(QLatin1String("file://"))) { openUrl = a; break; }
    }

    // Servizio DBus per i link in arrivo da altre app (vedi OpenHandler).
    // Nome/oggetto derivati dall'identita' X-Sailjail del .desktop
    // (OrganizationName.ApplicationName), come per RooTheater.
    const QString busName  = QStringLiteral("com.github.RootGPT_YouTube.rootitanium");
    const QString objPath  = QStringLiteral("/com/github/RootGPT_YouTube/rootitanium");
    OpenHandler openHandler;
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.registerObject(objPath, &openHandler, QDBusConnection::ExportAllSlots);
    if (!bus.registerService(busName)) {
        // Nome gia' occupato = l'istanza viva e' un'altra. Prima pero' si
        // controlla che sia viva davvero (task 2.5 #7): se e' un fantasma la si
        // chiude e si parte noi, altrimenti l'app non si aprirebbe piu'.
        const pid_t owner = (pid_t)bus.interface()->servicePid(busName).value();
        if (!ownerIsGhost(bus, busName, objPath, owner)) {
            // Istanza buona: le passiamo l'URL (che aprira' in una scheda
            // nuova) e usciamo senza mai creare una seconda finestra. Senza URL
            // non c'e' niente da dire: il foreground lo fa lipstick.
            qInfo("[rt] istanza gia' attiva (pid %d): %s", (int)owner,
                  openUrl.isEmpty() ? "esco" : "le passo il link ed esco");
            if (!openUrl.isEmpty()) {
                QDBusMessage fwd = QDBusMessage::createMethodCall(
                    busName, objPath, QStringLiteral("org.freedesktop.Application"),
                    QStringLiteral("openUrl"));
                fwd.setArguments({ openUrl });
                bus.call(fwd, QDBus::Block);   // Block: il processo esce subito dopo
            }
            return 0;
        }
        qWarning("[rt] istanza fantasma (pid %d): la chiudo e parto io", (int)owner);
        killTree(owner);
        bool registered = false;
        for (int i = 0; i < 50 && !(registered = bus.registerService(busName)); ++i)
            QThread::msleep(100);   // il bus libera il nome appena muore il socket
        if (!registered) {
            qWarning("[rt] nome DBus ancora occupato dopo la chiusura del fantasma: esco");
            return 1;
        }
    }

    RtNotifier notifier(busName, objPath);
    g_notifier = &notifier;
    RtUnifiedPush unifiedPush;
    const bool pushReady = unifiedPush.start();
    QQmlApplicationEngine engine;
    // il QML accende il servizio Push del profilo SOLO se c'e' il ponte: con un
    // motore senza patch Chromium userebbe i server Google
    engine.rootContext()->setContextProperty(QStringLiteral("rtPushReady"), pushReady);
    engine.rootContext()->setContextProperty(QStringLiteral("rtPush"), &unifiedPush);
    engine.rootContext()->setContextProperty(QStringLiteral("rtWakeMode"), pushWake);
    QObject::connect(&unifiedPush, &RtUnifiedPush::activity, &app, []() {
        wakeTouch();
        g_wakePush = QDateTime::currentMSecsSinceEpoch();
    });
    // clients.openWindow() di un sito (tocco su una sua notifica): come un link
    QObject::connect(&unifiedPush, &RtUnifiedPush::openUrlRequested, &openHandler,
                     [&openHandler](const QString &url) { openHandler.openUrl(url); });
    NativeHelper native;
    engine.rootContext()->setContextProperty(QStringLiteral("rtNative"), &native);
    engine.rootContext()->setContextProperty(QStringLiteral("rtOpen"), &openHandler);
    engine.rootContext()->setContextProperty(QStringLiteral("rtOpenUrl"), openUrl);
    // Quale tastiera e' in uso: la sceglie il launcher (che sa se il plugin
    // maliit e' nel bundle e se il device ha maliit-server) e la comunica via
    // QT_IM_MODULE; il QML deve saperlo per NON istanziare anche l'InputPanel
    // di QtVirtualKeyboard, che altrimenti si affianca a quella di sistema.
    const bool useMaliit = (qgetenv("QT_IM_MODULE") == "maliit");
    engine.rootContext()->setContextProperty(QStringLiteral("rtMaliit"), useMaliit);
    // Diagnostica attiva: il launcher imposta questa variabile solo se trova il
    // file DEBUG. Il QML la usa per scrivere nel log anche i console.log dei siti.
    engine.rootContext()->setContextProperty(QStringLiteral("rtDiag"),
                                             qgetenv("QT_FORCE_STDERR_LOGGING") == "1");
    native.setMaliitContainer(maliitContainer ? maliitContainer->adaptor() : nullptr);
    engine.load(QUrl::fromLocalFile(base + "/test.qml"));
    if (engine.rootObjects().isEmpty())
        return -1;
    openHandler.uiReady();   // i link arrivati durante il caricamento del QML
    // pallini di selezione: il filtro vede i tocchi prima della consegna alla
    // scena (vedi NativeHelper::eventFilter)
    for (QObject *ro : engine.rootObjects())
        if (auto *w = qobject_cast<QWindow *>(ro)) w->installEventFilter(&native);
    // Il primo piano su un link lo chiede OpenHandler (RtWindowRaiser): lipstick
    // consegna l'URL via DBus (X-Maemo-* del .desktop) ma non porta avanti da
    // solo una finestra Qt6 in cover — misurato il 10 ott (task 2.5 #3).
    // La sveglia esce 3 s dopo la notifica della push (misurato 20 ott sul
    // POCO: ~200 MB di PSS, motore + renderer del service worker; tenerli 20 s
    // per niente era il lamento di un tester). Se la notifica non arriva vale
    // la regola di prima: almeno 20 s di vita e 10 s senza push ne' notifiche.
    // Mostrare la finestra spegne la sveglia per sempre (g_wakeHidden = latch:
    // in cover isVisible() torna false, misurato da RooTelegram). RooTelegram ha
    // misurato che quit() a finestra nascosta puo' restare appeso: paracadute.
    QTimer wakeExit;
    if (pushWake) {
        qInfo("[rtpush] avvio da sveglia: finestra nascosta");
        const qint64 born = QDateTime::currentMSecsSinceEpoch();
        // interruttore spento: la push si scarta, inutile restare 20 s
        const qint64 minLife = unifiedPush.isEnabled() ? 20000 : 2000;
        QObject::connect(&wakeExit, &QTimer::timeout, &app, [&wakeExit, born, minLife]() {
            bool shown = false;
            for (QWindow *w : QGuiApplication::allWindows())
                if (w->isVisible()) shown = true;
            if (shown || !g_wakeHidden) {
                g_wakeHidden = false;
                wakeExit.stop();
                qInfo("[rtpush] la sveglia ora e' l'app vera");
                return;
            }
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            const qint64 push = g_wakePush, notif = g_wakeNotif;
            const bool delivered = push > 0 && notif >= push && now - notif >= 3000;
            if (!delivered
                && (now - born < minLife || (minLife > 2000 && now - g_wakeActivity < 10000))) return;
            qInfo("[rtpush] sveglia %s dopo %lld ms: esco", delivered ? "consegnata" : "inattiva",
                  (long long)(now - born));
            wakeExit.stop();
            QTimer::singleShot(8000, []() { killTree(getpid()); _exit(0); });
            QCoreApplication::quit();
        });
        wakeExit.start(500);
    }
    const int rc = app.exec();
    // Esci dal menu' (task 2.5 #7): niente processi Chromium orfani dopo di noi
    killTree(getpid());
    return rc;
}

#include "main.moc"
