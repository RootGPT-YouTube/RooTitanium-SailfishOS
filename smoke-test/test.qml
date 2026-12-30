import QtQuick
import QtQuick.Window
import QtQuick.VirtualKeyboard
import QtWebEngine
import QtQuick.LocalStorage
import Qt.labs.folderlistmodel

Window {
    id: win
    // sveglia da Foghorn ad app chiusa (task 2.8 #0): finestra nascosta finche'
    // l'utente non la apre (icona, tocco sulla notifica, link). Nascosta la
    // tiene anche visibility: FullScreen da solo mostrerebbe la finestra.
    property bool wakeHidden: typeof rtWakeMode !== "undefined" && rtWakeMode === true
    visible: !wakeHidden
    visibility: wakeHidden ? Window.Hidden : Window.FullScreen
    color: win.pal.bg

    contentOrientation: win.orient === 90 ? Qt.InvertedLandscapeOrientation
                                          : Qt.PortraitOrientation
    // `contentOrientation` dice al compositor come e' girato il nostro contenuto:
    // lipstick RUOTA la superficie (configure 1080x2400 → 2274x1080) e sottrae
    // l'area della tastiera dal lato giusto. Il verso e' INVERTED: Landscape
    // gira dalla parte opposta a quella che ci serve (provato: pagina a testa in
    // giu'). Perche' funzioni serve pero' che anche la tastiera di sistema
    // ruoti, e quella non la vede il compositor: gliela ruotiamo noi dal
    // container D-Bus in main.cpp. Senza quel pezzo, dichiarare l'orientamento
    // qui PEGGIORA le cose (finestra coricata sotto una tastiera dritta = i 194
    // px che avanzano, schermo nero). I due pezzi vanno insieme.
    // Storia e misure: Documentation/TASK-tastiera-sistema.md

    // ⚠️ NIENTE binding di width/height su `Screen` qui (c'erano fino al 28 lug
    // 2026): non impedivano affatto al compositor di rimpicciolire la surface —
    // la rimpiccioliva lo stesso — e in più MASCHERAVANO il problema. Quando il
    // primo `xdg_toplevel.configure` arriva già clampato, il binding riportava
    // `height` al valore dello schermo mentre la surface restava ridotta: la
    // Window "credeva" di essere alta 2520, disegnava per 2520 e il compositor
    // ne mostrava 1860 → fascia nera, e nessun segnale per accorgersene.
    // Senza binding la geometria della Window è quella vera del compositor,
    // quindi `rtGeomCheck` la vede e può rinegoziarla.
    onWidthChanged: rtGeomCheck()
    onHeightChanged: rtGeomCheck()
    property int rtGeomFixes: 0
    property real rtGeomFixAt: 0
    property bool rtGeomSmallLogged: false
    function rtGeomCheck() {
        var sw = Math.min(Screen.width, Screen.height)
        var sh = Math.max(Screen.width, Screen.height)
        if (width === sw && height === sh) return
        // ⚠️ Con la tastiera di SISTEMA il clamp NON è il difetto: è il modo
        // normale in cui lipstick fa posto a Maliit, e la UI deve semplicemente
        // stare nello spazio che resta. Rinegoziare qui apre una guerra col
        // compositor che degenera — POCO M4 Pro, 6 set 2026: configure 1080x1421
        // (tastiera aperta) → showNormal+2400 → il compositor risponde
        // QSize(194, 2274), larghezza 194 px → schermo nero. La riserva "alta
        // quanto una tastiera" che questa funzione combatte, qui è letteralmente
        // una tastiera.
        if (win.useMaliit && (Qt.inputMethod.visible
                              || Qt.inputMethod.keyboardRectangle.height > 0)) return
        // Reagisco SOLO al clamp del compositor: larghezza giusta, altezza
        // ridotta ma plausibile (la riserva è alta quanto una tastiera). Così
        // restano fuori la geometria di default della Window prima della
        // mappatura (500x500) e qualunque stato transitorio.
        if (width !== sw || height >= sh || height < sh / 2) return
        // ⚠️ E solo se il pezzo mancante è grande quanto una tastiera. Su alcuni
        // porting il compositor riserva stabilmente una striscia piccola (cutout /
        // punch-hole): POCO M4 Pro 4G (fleur), 9 ago 2026 → configure 1080x2274 su
        // schermo 1080x2400, 126 px = 5%. Lì la rinegoziazione è dannosa: la
        // finestra torna alta 2400 ma resta ancorata sotto la striscia riservata,
        // quindi sfora in fondo allo schermo (tastiera in-app tagliata) e per di
        // più lipstick ri-clampa subito → ping-pong fino al tetto. La riserva
        // dell'input panel dell'X10 III era invece 660 px su 2520 = 26%: la soglia
        // al 15% separa i due casi. Sotto soglia si tiene la geometria del
        // compositor: si perde la striscia (nera), ma il contenuto resta integro.
        if (sh - height < sh * 0.15) {
            if (!rtGeomSmallLogged) {
                rtGeomSmallLogged = true
                console.warn("[rt] clamp piccolo del compositor: finestra " + width + "x"
                             + height + " su schermo " + sw + "x" + sh + " ("
                             + (sh - height) + " px, "
                             + Math.round((sh - height) * 100 / sh) + "%) — accettato,"
                             + " non è la riserva dell'input panel")
            }
            return
        }
        console.warn("[rt] geometria finestra " + width + "x" + height
                     + " diversa dallo schermo " + sw + "x" + sh)
        // Il compositor ci ha clampati: lipstick, dopo che maliit-server ha
        // (ri)creato la sua surface — restart del servizio, cambio di layout
        // (es. Emoji da long-press sulla barra spazio) — tiene riservata l'area
        // dell'input panel e la sottrae a OGNI finestra `Maximized`, per sempre
        // (solo il riavvio di lipstick o del telefono la libera).
        // Una finestra NON maximized decide invece da sé la propria size:
        // showNormal() + geometria esplicita da Screen. Riprodotto e verificato
        // sul device di sviluppo il 28 lug 2026 (X10 III, 5.1.0.11): 1080x1860
        // → 1080x2520, fascia nera azzerata.
        // ⚠️ SOLO su configure degradato: su un device sano questo ramo non
        // scatta mai (verificato) — è la garanzia che l'X10 II, dove la
        // riconfigurazione della surface fa perdere il buffer a QtWebEngine
        // (regressione 1.4), resti intoccato. Per lo stesso motivo qui NON si usa
        // showFullScreen(): lipstick non acka mai il fullscreen.
        // Più tentativi (non uno solo): lipstick ri-clampa anche durante l'uso,
        // p.es. quando la tastiera di sistema compare o l'app torna in primo
        // piano. Il tetto evita il ping-pong infinito se il compositor insiste.
        if (rtGeomFixes >= 8) return
        rtGeomFixes++
        rtGeomFixAt = Date.now()
        win.showNormal()
        win.width = sw
        win.height = sh
        console.warn("[rt] geometria rinegoziata (" + rtGeomFixes + "): "
                     + win.width + "x" + win.height + " visibility=" + win.visibility)
    }

    // Unita' di misura della UI, sul lato corto dello SCHERMO — non della
    // finestra. La finestra si accorcia quando il compositor le sottrae l'area
    // della tastiera di sistema: con il lato corto della finestra `u` passava da
    // 2 a 0.9 e tutta la UI (toolbar, barra indirizzi, testi) si rimpiccioliva
    // all'apertura della tastiera in orizzontale. Sullo schermo resta costante
    // in ogni orientamento e con qualsiasi ingombro della tastiera.
    readonly property real u: Math.min(Screen.width, Screen.height) / 540
    // Quanto scendono i pallini di selezione sotto il bordo inferiore della
    // selezione, in px della view: 24 (immagine) + 2 (offset verticale), valori
    // fissi di Chromium (touch_handle_drawable_qt.cpp) verificati sul device.
    readonly property int touchHandleClearance: 26
    // Chromium ci notifica il «mostra menù» (touchSelectionMenuRequested) ma MAI
    // il «nascondi»: hideTouchSelectionMenu() nasconde solo il menù interno di
    // Qt, al QML non arriva nulla. Conseguenza: dopo un tocco che congeda il
    // menù ne arriva comunque una richiesta, perché il touchUp precede la
    // risposta del renderer, e il menù rispuntava da solo. Ma quel tocco lo
    // vediamo passare noi: se non è sopra un pallino segniamo l'istante e la
    // richiesta che segue, riconoscibile perché porta i limiti VECCHI identici,
    // si butta.
    property double touchSelKillAt: 0
    property rect touchSelLastBounds: Qt.rect(0, 0, 0, 0)

    // Registro dei pallini veri. Il touchHandleDelegate riceve da Chromium
    // x/y/width/height esatti di ogni pallino (setBounds → QQuickWebEngineTouchHandle),
    // quindi non serve più stimare dove siano partendo dai limiti della selezione.
    property var touchHandles: []
    function regTouchHandle(it)   { var a = touchHandles; a.push(it); touchHandles = a }
    function unregTouchHandle(it) {
        var a = [], t = touchHandles
        for (var i = 0; i < t.length; i++) if (t[i] !== it) a.push(t[i])
        touchHandles = a
    }
    // x,y in coordinate di appRoot. Lo slop è necessario: il rettangolo di
    // aggancio è 24x24 px fisici, cioè ~1,6 mm su questo pannello.
    // Nessun pallino registrato = qualcosa non ha funzionato nel delegate:
    // rispondiamo «sì» così il menù si comporta come prima, mai peggio.
    function onTouchHandle(x, y) {
        if (!touchHandles.length) return true
        var slop = handleGrab
        for (var i = 0; i < touchHandles.length; i++) {
            var it = touchHandles[i]
            if (!it || !it.visible) continue
            var p = it.mapToItem(appRoot, 0, 0)
            if (x >= p.x - slop && x <= p.x + it.width + slop
             && y >= p.y - slop && y <= p.y + it.height + slop) return true
        }
        return false
    }

    // Zona di presa dei pallini (task 3.8): il dito che cade entro questa
    // distanza da un pallino (ai lati e sotto) lo aggancia. Il lavoro vero lo fa
    // NativeHelper::eventFilter in main.cpp, che sposta il tocco sul pallino;
    // qui gli mandiamo i rettangoli dei pallini visibili, in coordinate di finestra.
    readonly property real handleGrab: 26 * u
    property bool handleRectsQueued: false
    function queueHandleRects() {
        if (handleRectsQueued) return
        handleRectsQueued = true
        Qt.callLater(pushHandleRects)
    }
    function pushHandleRects() {
        handleRectsQueued = false
        if (typeof rtNative === "undefined" || !rtNative.setTouchHandleRects) return
        var a = []
        for (var i = 0; i < touchHandles.length; i++) {
            var it = touchHandles[i]
            // visible è quello effettivo: i pallini delle schede dietro non contano
            if (!it || !it.visible || it.opacity < 0.05 || it.width <= 0) continue
            var p = it.mapToItem(null, 0, 0)
            a.push(p.x, p.y, it.width, it.height)
        }
        var pg = pageArea.mapToItem(null, 0, 0)
        var avoid = []
        if (ctxMenu.open) { var m = ctxMenu.mapToItem(null, 0, 0); avoid.push(m.x, m.y, ctxMenu.width, ctxMenu.height) }
        rtNative.setTouchHandleRects(a, handleGrab, Qt.rect(pg.x, pg.y, pageArea.width, pageArea.height), avoid)
    }
    // Trascinamento di un pallino in corso (segnale handleDrag di main.cpp):
    // dragX/dragY = dove Chromium vede il dito, in coordinate di finestra.
    // Serve alla lente.
    property bool handleDragging: false
    property real dragX: 0
    property real dragY: 0
    // bordo alto del pallino più vicino al dito: la riga di testo sta lì sopra
    property real dragLineY: 0
    function onHandleDrag(active, x, y) {
        if (!active) { handleDragging = false; return }
        dragX = x; dragY = y
        var best = -1, top = y - 30 * u
        for (var i = 0; i < touchHandles.length; i++) {
            var it = touchHandles[i]
            if (!it || !it.visible) continue
            var p = it.mapToItem(null, it.width / 2, 0)
            var d = Math.abs(p.x - x) + Math.abs(p.y - y)
            if (best < 0 || d < best) { best = d; top = p.y }
        }
        dragLineY = top
        handleDragging = true
    }

    // --- lingua UI: italiano se il dispositivo è italiano, altrimenti inglese ---
    // Tutta la UI è bilingue via t(it, en). Rilevamento una-tantum dal locale di
    // sistema (Qt.locale() = LANG della sessione; il launcher forza it_IT solo se
    // LANG è vuoto, quindi su device non-italiano qui arriva la lingua reale).
    readonly property bool uiIt: ("" + Qt.locale().name).toLowerCase().indexOf("it") === 0
    function t(it, en) { return uiIt ? it : en }

    // versione mostrata nella pagina «Informazioni». ⚠️ Tenere allineata al campo
    // Version dello spec RPM (packaging/harbour-rootitanium/harbour-rootitanium.spec).
    readonly property string appVersion: "3.8.1"

    // --- Accept-Language dei profili: derivato dal locale reale ---
    // Era fisso su italiano: siccome pilota anche navigator.languages, i siti
    // (YouTube in testa) riportavano la lingua a italiano a ogni navigazione,
    // sovrascrivendo la scelta dell'utente. L'header non va MAI rimosso: la sua
    // assenza è un segnale bot (#7). Su device italiano il risultato è identico
    // alla vecchia stringa hardcoded.
    readonly property string acceptLang: {
        var full = ("" + Qt.locale().name).replace(/_/g, "-")   // it_IT → it-IT
        var lang = full.split("-")[0].toLowerCase()
        if (lang.length < 2 || lang.length > 3) return "en-US,en;q=0.9"  // locale "C" o non valido
        var out = [full]
        if (full !== lang) out.push(lang + ";q=0.9")
        if (lang !== "en") out.push("en-US;q=0.8", "en;q=0.7")
        return out.join(",")
    }

    // --- tema UI: Scuro (default) / Chiaro, scelto manualmente in Impostazioni ---
    // uiDark pilota sia la palette QML (pal) sia le variabili CSS delle pagine
    // interne (themeVars). Cambiando cfgUiTheme le property si riaggiornano da sole.
    property string cfgUiTheme: "dark"
    readonly property bool uiDark: cfgUiTheme !== "light"
    // palette per la chrome/dialoghi QML (i colori delle pagine HTML stanno in themeVars)
    readonly property var pal: uiDark ? ({
        bg: "#101014", surface: "#1c1c22", card: "#2c2c31", border: "#3a3a42",
        fg: "#e6e6ea", fg2: "#c8c8d0", muted: "#9aa0a6", muted2: "#8a8a92", faint: "#6a6a72", ok: "#4ea866",
        line: "#3a3a44", link: "#8ab4f8", accent: "#3a5fc0", accentPress: "#4a6fd0",
        neutralPress: "#3a3a44", focus: "#5a7fd0", incAccent: "#c9b8e0",
        incBar: "#2a2233", incPill: "#352b44", incBg: "#17121f", incTab: "#3a3050", incCard: "#2c2440"
    }) : ({
        bg: "#e9e9ec", surface: "#ffffff", card: "#ffffff", border: "#d6d6dc",
        fg: "#1b1b20", fg2: "#33333a", muted: "#5c5c66", muted2: "#6a6a74", faint: "#9a9aa4", ok: "#2e7d46",
        line: "#d0d0d6", link: "#1a56d0", accent: "#3a5fc0", accentPress: "#2f4fa8",
        neutralPress: "#e0e0e6", focus: "#5a7fd0", incAccent: "#6a3fc0",
        incBar: "#dcd2ec", incPill: "#f6f2fb", incBg: "#ece6f5", incTab: "#d6cae9", incCard: "#e4dcf0"
    })
    // variabili CSS iniettate in <head> di ogni pagina interna: le regole usano var(--x)
    // Pagine interne (HOME, Impostazioni, Segnalibri…): i blocchi entrano a
    // cascata dal basso, le tessere della HOME "saltano" fuori. Solo opacity e
    // transform: li fa il compositor di Chromium, niente layout ricalcolato.
    readonly property string animCss: {
        var c = '@keyframes rtIn{from{opacity:0;transform:translateY(22px)}to{opacity:1;transform:none}}'
              + '@keyframes rtPop{from{opacity:0;transform:scale(.6)}to{opacity:1;transform:none}}'
              + 'body>*:not(script):not(style){animation:rtIn .5s cubic-bezier(.16,1,.3,1) both}'
              + '.grid>.tile{animation:rtPop .5s cubic-bezier(.34,1.56,.64,1) both}'
        for (var i = 2; i <= 14; i++)
            c += 'body>*:nth-child(' + i + '){animation-delay:' + ((i - 1) * 0.035).toFixed(3) + 's}'
        c += 'body>*:nth-child(n+15){animation-delay:.49s}'
        for (var j = 1; j <= 12; j++)
            c += '.grid>.tile:nth-child(' + j + '){animation-delay:' + (0.08 + j * 0.04).toFixed(2) + 's}'
        return c
    }
    function themeVars() {
        return uiDark
          ? ':root{--bg:#16161c;--card:#2c2c31;--input:#1c1c22;--line:#24242c;--swoff:#3a3a44;'
            + '--fg:#e8eaed;--fg2:#c8c8d0;--muted:#9aa0a6;--muted2:#8a8a92;--faint:#6a6a72;'
            + '--accent:#3a5fc0;--link:#8ab4f8;--danger:#f28b82;--ok:#4ea866;--pill:#2e2e38;'
            + '--incbg:#202124;--inccard:#292a2d;--knob:#e8eaed}'
          : ':root{--bg:#f2f2f5;--card:#ffffff;--input:#ffffff;--line:#e2e2e8;--swoff:#cdced4;'
            + '--fg:#1b1b20;--fg2:#33333a;--muted:#5c5c66;--muted2:#6a6a74;--faint:#9a9aa4;'
            + '--accent:#3a5fc0;--link:#1a56d0;--danger:#c0392b;--ok:#2e7d46;--pill:#e6e6ec;'
            + '--incbg:#e9e9ec;--inccard:#ffffff;--knob:#ffffff}'
          + (cfgAnim ? animCss : '')
    }

    // --- rotazione landscape ---
    // La rotazione la esegue il COMPOSITOR (vedi contentOrientation in cima):
    // qui `orient` resta lo stato "siamo in orizzontale", che serve a dichiarare
    // l'orientamento, a dire il suo angolo alla tastiera di sistema e a
    // sincronizzare lo spoof di screen.*/orientation per il player YouTube.
    // Fino al 6 set 2026 ruotavamo invece `appRoot` dentro il QML: funzionava,
    // ma la tastiera di sistema non poteva seguirci e il compositor sottraeva
    // l'area della tastiera dal lato sbagliato.
    // Sensori non disponibili in Qt6 sul device → landscape manuale dal menù +
    // automatico per video a tutto schermo.
    // --- quale tastiera ---
    // La scelta la fa il launcher (rootitanium-launch.c / run.sh), che sa se il
    // plugin maliit e' nel bundle e se il device ha maliit-server, e la comunica
    // via QT_IM_MODULE; main.cpp ce la ripete in `rtMaliit`. Qui serve solo a
    // NON istanziare l'InputPanel di QtVirtualKeyboard quando la tastiera la
    // mette il sistema: altrimenti si aprono tutte e due (visto sul POCO).
    readonly property bool useMaliit: (typeof rtMaliit !== "undefined") && rtMaliit

    property bool videoFS: false
    property bool manualLandscape: false
    // diagnosi 11 lug: fullscreen+rotazione OK con <video> normali (probe);
    // il nero era solo su YouTube → auto-rotate riabilitato
    property bool autoRotateFS: true
    // 3.6: il video a tutto schermo ruota in orizzontale solo se è orizzontale.
    // All'ingresso si misurano le dimensioni del video (fsMeasureJs) e finché non c'è
    // la risposta non si ruota: un video verticale non fa avanti e indietro.
    // Senza un video misurabile (canvas, giochi, metadati che non arrivano)
    // resta il comportamento di prima: orizzontale.
    property bool fsDecided: false
    property bool fsPortrait: false
    property int fsTries: 0
    readonly property int orient: ((videoFS && autoRotateFS && fsDecided && !fsPortrait) || manualLandscape) ? 90 : 0
    // video più probabile: dentro l'elemento a tutto schermo (che all'inizio può non
    // esserci ancora), con le dimensioni note, prima quello in riproduzione e poi il
    // più grande. Si aggancia al suo evento resize: se a tutto schermo cambia formato
    // (video successivo, Shorts) o le dimensioni arrivano dopo (HLS che carica) lo
    // dice al QML con una riga di console.
    // 3.7: i player fatti come web component (Reddit shreddit-player, MSN) tengono il
    // <video> in uno Shadow DOM, dove querySelectorAll non arriva: nessun video
    // trovato → ripiego in orizzontale anche coi video verticali. Ora la ricerca
    // scende negli shadow root aperti, e l'elemento a tutto schermo si cerca anche
    // dentro di loro (document.fullscreenElement dà solo l'host).
    // 'wait' = c'è un video ma senza dimensioni: il QML aspetta di più invece di
    // decidere a caso.
    readonly property string fsMeasureJs:
        "(function(){" +
        "function fsEl(){var e=document.fullscreenElement||document.webkitFullscreenElement;" +
        "while(e&&e.shadowRoot&&e.shadowRoot.fullscreenElement)e=e.shadowRoot.fullscreenElement;return e}" +
        "function vids(root){var out=[];(function w(r){var v=r.querySelectorAll('video');" +
        "for(var i=0;i<v.length;i++)out.push(v[i]);if(r.shadowRoot)w(r.shadowRoot);" +
        "var a=r.querySelectorAll('*');for(var j=0;j<a.length;j++)if(a[j].shadowRoot)w(a[j].shadowRoot)})(root);return out}" +
        "function inside(fe,n){while(n){if(n===fe)return true;n=n.parentNode||n.host}return false}" +
        "var fe=fsEl();var l=fe?(fe.tagName==='VIDEO'?[fe]:vids(fe)):[];if(!l.length)l=vids(document);" +
        "var b=null,bs=-1,nodim=false;for(var i=0;i<l.length;i++){var v=l[i];" +
        "if(!v.__rtFsDim){v.__rtFsDim=1;v.addEventListener('resize',function(){var e=fsEl();" +
        "if(e&&inside(e,this)&&this.videoWidth&&this.videoHeight)" +
        "console.log('__rtfsdim:'+this.videoWidth+'x'+this.videoHeight)})}" +
        "if(!v.videoWidth||!v.videoHeight){nodim=true;continue}" +
        "var r=v.getBoundingClientRect(),sc=(v.paused?0:1e9)+r.width*r.height;if(sc>bs){bs=sc;b=v}}" +
        "if(!b)return nodim?'wait':'';" +
        "return b.videoWidth+'x'+b.videoHeight})()"
    function fsSetDims(wh) {
        var m = /^(\d+)x(\d+)$/.exec("" + wh)
        if (!m) return false
        fsPortrait = parseInt(m[2]) >= parseInt(m[1])   // quadrato: in verticale è più grande
        fsDecided = true
        // YouTube chiede lock('landscape') da solo: lo spoof della pagina va riallineato
        // all'orientamento vero anche quando `orient` non cambia
        pushOrientation()
        return true
    }
    function fsMeasure() {
        var view = currentView
        if (!videoFS || fsDecided || !view) return
        view.runJavaScript(fsMeasureJs, WebEngineScript.ApplicationWorld, function(res) {
            if (!win.videoFS || win.fsDecided) return
            if (win.fsSetDims(res)) return
            // 6 × 150 ms senza video; con un video che non ha ancora le dimensioni
            // fino a 20 × 150 ms (3 s), poi arriva comunque il suo resize
            if (++win.fsTries < (res === "wait" ? 20 : 6)) fsMeasureTimer.restart()
            else { win.fsPortrait = false; win.fsDecided = true }   // nessun video: come prima
        })
    }
    Timer { id: fsMeasureTimer; interval: 150; onTriggered: win.fsMeasure() }
    onVideoFSChanged: {
        fsMeasureTimer.stop()
        fsDecided = false; fsPortrait = false; fsTries = 0
        if (videoFS) fsMeasure()
    }

    // ===================== task #3: display sempre acceso durante i video =====================
    // Tre segnali, perché nessuno basta da solo:
    //  - recentlyAudible (nativo, gratis) non vede i video MUTI, che sono tanti;
    //  - il sondaggio JS li vede, ma costa una runJavaScript ogni 20 s;
    //  - videoFS è immediato e inequivocabile, ma copre solo il fullscreen.
    // La pausa di blanking va chiesta solo con l'app in primo piano: in background
    // il display deve poter spegnersi come sempre.
    property bool videoPollSaysPlaying: false
    readonly property bool videoPlaying: Qt.application.active
        && ((currentView && currentView.recentlyAudible) || videoPollSaysPlaying || videoFS)
    onVideoPlayingChanged: if (typeof rtNative !== "undefined") rtNative.setKeepDisplayOn(videoPlaying)
    Timer {
        id: videoPollTimer
        interval: 20000                 // ampiamente sotto il timeout di blanking più corto
        repeat: true
        running: Qt.application.active
        triggeredOnStart: true
        onTriggered: {
            if (!win.currentView) { win.videoPollSaysPlaying = false; return }
            win.currentView.runJavaScript(
                "(function(){var m=document.querySelectorAll('video,audio');" +
                "for(var i=0;i<m.length;i++)" +
                "if(!m[i].paused&&!m[i].ended&&m[i].readyState>2)return true;return false})()",
                function(res) { win.videoPollSaysPlaying = (res === true) })
        }
    }

    // --- YouTube in background: video al livello più basso, audio intatto ---
    // Con l'app in cover o a display spento la scheda resta attiva e il video si
    // decodifica per nessuno. L'audio è un flusso separato e non segue la qualità
    // del video. Stessa soluzione di RooTheater 1.1.0; usa solo le funzioni del
    // player, senza dipendere dal DOM: se YouTube le toglie, non succede nulla.
    readonly property string ytBgOutJs:
        "(function(){var p=document.getElementById('movie_player'),v=document.querySelector('video');" +
        "if(!p||!v||v.paused||typeof p.setPlaybackQualityRange!=='function')return;" +
        "var a=p.getAvailableQualityLevels().filter(function(x){return x!=='auto'});if(!a.length)return;" +
        "var low=a[a.length-1],q=p.getPlaybackQuality();" +
        "var s=window.__rtYtBg;" +
        "if(s){clearTimeout(s.timer);s.timer=0;s.back=false}" +
        "if(q===low)return;" +
        "if(!s)window.__rtYtBg={q:q,pref:p.getPreferredQuality(),back:false,timer:0};" +
        "p.setPlaybackQualityRange(low,low);p.setPlaybackQuality(low)})()"
    // Il solo «auto» lascerebbe l'immagine a 144p finché dura il buffer (misurato: oltre
    // 40 s): una qualità esplicita svuota il buffer e risale in pochi secondi, poi si
    // torna alla preferenza di prima, così il player riprende a scegliere da solo.
    readonly property string ytBgBackJs:
        "(function(){var s=window.__rtYtBg,p=document.getElementById('movie_player');" +
        "if(!s||s.back)return;" +
        "if(!p||typeof p.setPlaybackQualityRange!=='function'){window.__rtYtBg=null;return}" +
        "function set(q){p.setPlaybackQualityRange(q,q);p.setPlaybackQuality(q)}" +
        // preferenza nostra o «auto»: via libera e ytCapJs rimette il tetto; a mano: quella
        "function end(){window.__rtYtBg=null;" +
        "if(!s.pref||s.pref==='auto'||s.pref===window.__rtYtCapQ){set('auto');window.__rtYtCapId=''}else set(s.pref)}" +
        "if(p.getAvailableQualityLevels().indexOf(s.q)<0){end();return}" +
        "s.back=true;set(s.q);s.timer=setTimeout(end,5000)})()"
    readonly property bool ytOnCurrent: !!currentView
        && /^https?:\/\/([a-z0-9-]+\.)?youtube\.com\//i.test("" + currentView.url)
    property var ytBgView: null
    readonly property bool appIsActive: Qt.application.active
    onAppIsActiveChanged: {
        if (appIsActive && ytBgView) { ytBgView.runJavaScript(ytBgBackJs); ytBgView = null }
    }
    // niente calo per un'uscita di pochi secondi; poi ricontrolla, così vale anche per
    // il video successivo di una playlist e per quello ripreso da fermo
    Timer {
        interval: 10000
        repeat: true
        running: !Qt.application.active && win.ytOnCurrent
        onTriggered: { win.ytBgView = win.currentView; win.currentView.runJavaScript(win.ytBgOutJs) }
    }
    // --- YouTube: 720p come predefinito ---
    // Di suo il player resta a 360p, perché la pagina è larga solo 412 px CSS. Una volta
    // per video, come intervallo (minimo..720p) e mai come valore fisso: su RooTheater il
    // valore fisso impediva di scendere quando la rete calava, e l'immagine si bloccava.
    // Una qualità scelta a mano dal menù di YouTube non si tocca.
    readonly property string ytCapJs:
        "(function(){var p=document.getElementById('movie_player');" +
        "if(!p||window.__rtYtBg||typeof p.setPlaybackQualityRange!=='function'||typeof p.getVideoData!=='function')return;" +
        "var id=p.getVideoData().video_id;if(!id||id===window.__rtYtCapId)return;" +
        "var pref=p.getPreferredQuality();" +
        "if(pref!=='auto'&&pref!==window.__rtYtCapQ){window.__rtYtCapId=id;return}" +
        "var a=p.getAvailableQualityLevels().filter(function(x){return x!=='auto'});if(!a.length)return;" +
        "var l=['hd720','large','medium','small','tiny'],top='';" +
        "for(var i=0;i<l.length&&!top;i++)if(a.indexOf(l[i])>=0)top=l[i];if(!top)return;" +
        "window.__rtYtCapId=id;window.__rtYtCapQ=top;" +
        "p.setPlaybackQualityRange(a[a.length-1],top);p.setPlaybackQuality(top)})()"
    Timer {
        interval: 3000
        repeat: true
        running: Qt.application.active && win.ytOnCurrent
        onTriggered: win.currentView.runJavaScript(win.ytCapJs)
    }

    // --- Video aperto da RooTheater: a tutto schermo da solo ---
    // RooTheater apre il video con il segno #rt-autofullscreen, e l'utente si aspetta il
    // fullscreen come nel suo player. Chromium lo concede solo a un gesto vero, e YouTube
    // ha bisogno di passare dal SUO tasto per impaginarsi: quindi facciamo quello che
    // farebbe un dito, con rtNative.tapAt. Un tocco sul video fa comparire i controlli, il
    // successivo va sul tasto. Finisce appena arriva la richiesta di fullscreen.
    property bool ytAutoFs: false
    property int ytAutoFsTries: 0
    function takeAutoFs(url) {
        var s = "" + url
        var i = s.indexOf("#rt-autofullscreen")
        if (i < 0) return s
        ytAutoFs = true
        ytAutoFsTries = 0
        return s.substring(0, i)
    }
    readonly property string ytAutoFsJs:
        "(function(){var p=document.getElementById('movie_player');if(!p)return '';" +
        "var v=document.querySelector('video');" +
        "var b=document.querySelector('button.fullscreen-icon');" +
        "var c=document.querySelector('.player-controls-background');" +
        "var on=!!(b&&c&&getComputedStyle(c).opacity==='1');" +
        "var r=(on?b:p).getBoundingClientRect();" +
        "return JSON.stringify({started:!!(v&&v.videoWidth),on:on,x:r.left+r.width/2,y:r.top+r.height/2,w:innerWidth});})()"
    Timer {
        interval: 800
        repeat: true
        running: win.ytAutoFs && Qt.application.active && win.ytOnCurrent
        onTriggered: {
            var view = win.currentView
            if (win.videoFS) {
                // il tocco che ha fatto comparire i controlli puo' averlo lasciato fermo
                view.runJavaScript("(function(){var p=document.getElementById('movie_player');if(p&&p.playVideo)p.playVideo();})()")
                win.ytAutoFs = false
                return
            }
            if (++win.ytAutoFsTries > 30) { win.ytAutoFs = false; return }
            view.runJavaScript(win.ytAutoFsJs, function(res) {
                if (!res || !win.ytAutoFs || win.videoFS) return
                var o = JSON.parse(res)
                // aspetta il video, ma poco: su un'apertura a freddo non parte da solo, e
                // resterebbe fermo senza che succeda niente finche' non lo tocchiamo
                if (!o.started && win.ytAutoFsTries < 4) return
                var k = view.width / o.w
                var p = view.mapToItem(null, o.x * k, o.y * k)
                if (typeof rtNative !== "undefined" && rtNative.tapAt) rtNative.tapAt(p.x, p.y)
            })
        }
    }

    // --- schede ---
    property int currentTab: 0
    // stato "Cerca nella pagina" (la barra findBar vive dentro appRoot)
    property int findCur: 0
    property int findTot: 0
    // un solo handler per segnale: QML rifiuta i duplicati
    onCurrentTabChanged: { closeFind(); videoPollSaysPlaying = false; swipeF = 0; barShow()
                           if (currentTab >= 0 && currentTab < tabsModel.count) tabsModel.setProperty(currentTab, "seen", Date.now())
                           if (cfgAnim) tabSwitchAnim.restart() }
    ParallelAnimation {
        id: tabSwitchAnim
        NumberAnimation { target: pageArea; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
        NumberAnimation { target: pageArea; property: "scale"; from: 0.92; to: 1; duration: 380; easing.type: Easing.OutQuint }
        onStopped: { pageArea.opacity = 1; pageArea.scale = 1 }
    }
    function closeFind() {
        if (!findBar.open) return
        findBar.open = false
        findInput.focus = false
        findInput.text = ""
        findCur = 0; findTot = 0
        if (currentView) currentView.findText("")
    }
    function findNextMatch(back) {
        if (!currentView || !findInput.text.length) return
        currentView.findText(findInput.text, back ? WebEngineView.FindBackward : 0)
    }
    property var currentView: null
    property bool currentPrivate: currentView ? currentView.priv : false

    function refreshCurrent() { currentView = tabsRepeater.itemAt(currentTab) }
    function newTab(priv, gid) {
        menu.open = false
        tabsModel.append({ priv: priv, start: priv ? "incognito" : "home", murl: "", mtitle: priv ? "Incognito" : "Home", grp: gid || grpForNew(), seen: Date.now() })
        currentTab = tabsModel.count - 1
        switcher.open = false
        Qt.callLater(refreshCurrent)
    }
    function closeTab(i) {
        var g = tabsModel.get(i).grp, p = tabsModel.get(i).priv
        tabsModel.remove(i)
        // Chiusa la scheda attiva coi gruppi accesi: si resta nel suo gruppo, sulla
        // scheda usata più di recente. Chiusa una scheda PRIMA di quella attiva:
        // l'indice scala di uno, altrimenti in primo piano finiva la vicina.
        if (i === currentTab && cfgTabStrip && cfgTabGroups) {
            var best = -1, seen = -1
            for (var k = 0; k < tabsModel.count; k++) {
                var t = tabsModel.get(k)
                if (t.grp === g && t.priv === p && t.seen > seen) { seen = t.seen; best = k }
            }
            if (best >= 0) { currentTab = best; Qt.callLater(refreshCurrent) }
        } else if (i < currentTab) currentTab--
        pruneGroups()
        saveSession()
        if (tabsModel.count === 0) { newTab(false); return }   // ultima scheda chiusa → HOME
        if (currentTab >= tabsModel.count) currentTab = tabsModel.count - 1
        Qt.callLater(refreshCurrent)
    }
    function switchTab(i) { currentTab = i; switcher.open = false; Qt.callLater(refreshCurrent) }

    // ===================== BARRA DELLE SCHEDE E GRUPPI (task 3.8) =====================
    // Richiesta utenti (20 dic, stile Vivaldi): fila delle schede sotto la barra
    // degli indirizzi e, sotto, fila dei gruppi con un nome. Tutto opzionale e
    // SPENTO di default (scelta utente). Ogni scheda ha il ruolo grp (id del
    // gruppo) e seen (ultima volta in primo piano: toccando un gruppo si torna
    // alla sua scheda più recente). I gruppi stanno in kv «tab_groups»; quello
    // di ogni scheda della sessione in «session_tabgrp», accanto agli url.
    // Nome vuoto = nome predefinito tradotto («Generale» / «Gruppo N»).
    property var tabGroups: [{ id: 1, n: "" }]
    // ListModel.get() non è reattivo: tabRev sale a ogni cambio di ruolo
    property int tabRev: 0
    Connections { target: tabsModel; function onDataChanged() { win.tabRev++ } }
    readonly property int curGrp: (tabRev, tabsModel.count, currentTab < tabsModel.count && currentTab >= 0)
                                  ? (tabsModel.get(currentTab).grp || 0) : 0
    function groupById(id) {
        for (var i = 0; i < tabGroups.length; i++) if (tabGroups[i].id === id) return tabGroups[i]
        return null
    }
    function grpName(g) {
        if (!g) return ""
        if (g.n && g.n.length) return g.n
        return g.id === 1 ? win.t("Generale", "General") : win.t("Gruppo ", "Group ") + g.id
    }
    function grpForNew() {
        if (currentTab >= 0 && currentTab < tabsModel.count) {
            var g = tabsModel.get(currentTab).grp
            if (g && groupById(g)) return g
        }
        return tabGroups[0].id
    }
    function saveGroups() { kvSet("tab_groups", JSON.stringify(tabGroups)) }
    // via i gruppi rimasti senza schede; se ne resta sempre almeno uno
    function pruneGroups() {
        var used = {}
        for (var i = 0; i < tabsModel.count; i++) used[tabsModel.get(i).grp] = true
        var keep = tabGroups.filter(function(g) { return used[g.id] === true })
        if (!keep.length) keep = [tabGroups.length ? tabGroups[0] : { id: 1, n: "" }]
        if (keep.length !== tabGroups.length) { tabGroups = keep; saveGroups() }
    }
    // schede della fila: stesso modo (normale/anonimo) e, coi gruppi, stesso gruppo
    function stripShows(priv, grp) {
        return priv === currentPrivate && (!cfgTabGroups || grp === curGrp)
    }
    function stripOrder() {
        var a = []
        for (var i = 0; i < tabsModel.count; i++) { var t = tabsModel.get(i); if (stripShows(t.priv, t.grp)) a.push(i) }
        return a
    }
    // gruppi da mostrare: quelli con almeno una scheda nel modo corrente
    readonly property var stripGroups: {
        var dep = tabRev + tabsModel.count, pr = currentPrivate, n = {}
        for (var i = 0; i < tabsModel.count; i++) { var t = tabsModel.get(i); if (t.priv === pr) n[t.grp] = (n[t.grp] || 0) + 1 }
        var out = []
        for (var k = 0; k < tabGroups.length; k++) if (n[tabGroups[k].id]) out.push({ id: tabGroups[k].id, name: grpName(tabGroups[k]), count: n[tabGroups[k].id] })
        return out
    }
    function switchGroup(gid) {
        var best = -1, seen = -1
        for (var i = 0; i < tabsModel.count; i++) {
            var t = tabsModel.get(i)
            if (t.grp === gid && t.priv === currentPrivate && t.seen >= seen) { seen = t.seen; best = i }
        }
        if (best >= 0) switchTab(best)
    }
    function newGroup(moveTab) {
        var max = 0
        for (var i = 0; i < tabGroups.length; i++) max = Math.max(max, tabGroups[i].id)
        var id = max + 1
        askText(win.t("Nuovo gruppo", "New group"), win.t("Nome del gruppo", "Group name"),
                win.t("Gruppo ", "Group ") + id, function(name) {
            name = ("" + name).trim().slice(0, 40)
            tabGroups = tabGroups.concat([{ id: id, n: name }])
            saveGroups()
            if (moveTab !== undefined && moveTab >= 0 && moveTab < tabsModel.count) moveTabToGroup(moveTab, id)
            else newTab(currentPrivate, id)
        })
    }
    function renameGroup(gid) {
        var g = groupById(gid); if (!g) return
        askText(win.t("Rinomina gruppo", "Rename group"), win.t("Nome del gruppo", "Group name"), grpName(g), function(name) {
            name = ("" + name).trim().slice(0, 40)
            tabGroups = tabGroups.map(function(x) { return x.id === gid ? { id: x.id, n: name } : x })
            saveGroups()
        })
    }
    function closeGroup(gid) {
        for (var i = tabsModel.count - 1; i >= 0; i--) {
            var t = tabsModel.get(i)
            if (t.grp === gid && t.priv === currentPrivate) closeTab(i)
        }
    }
    function moveTabToGroup(i, gid) {
        tabsModel.setProperty(i, "grp", gid)
        pruneGroups()
        saveSession()
    }
    // swipe sulla barra degli indirizzi (dir +1 = scheda a destra)
    function swipeTab(dir) {
        var a = stripOrder(), p = a.indexOf(currentTab)
        if (p < 0 || p + dir < 0 || p + dir >= a.length) return
        switchTab(a[p + dir])
    }
    property real pillDx: 0
    // menù di una scheda o di un gruppo della fila (long press)
    function showStripMenu(items, x) {
        menu.open = false
        ctxView = null
        ctxModel = items
        var h = items.length * 58 * u + 16 * u
        ctxMenu.px = x - 40 * u
        ctxMenu.py = cfgBarBottom ? tabStrip.y - h - 4 * u : tabStrip.y + tabStrip.height + 4 * u
        ctxMenu.touchSel = false
        ctxMenu.open = true
    }
    function tabMenu(i, x) {
        var items = [{ l: win.t("Chiudi scheda", "Close tab"), a: "tab_close\t" + i }]
        if (cfgTabGroups) {
            var sub = []
            for (var k = 0; k < tabGroups.length; k++)
                if (tabGroups[k].id !== tabsModel.get(i).grp)
                    sub.push({ l: grpName(tabGroups[k]), a: "tab_mv\t" + i + "\t" + tabGroups[k].id })
            sub.push({ l: win.t("Nuovo gruppo…", "New group…"), a: "tab_mvnew\t" + i })
            items.push({ l: win.t("Sposta nel gruppo", "Move to group"), sub: sub })
        }
        showStripMenu(items, x)
    }
    function groupMenu(gid, x) {
        showStripMenu([
            { l: win.t("Nuova scheda nel gruppo", "New tab in group"), a: "grp_newtab\t" + gid },
            { l: win.t("Rinomina", "Rename"), a: "grp_ren\t" + gid },
            { l: win.t("Chiudi il gruppo e le sue schede", "Close group and its tabs"), a: "grp_close\t" + gid }
        ], x)
    }
    // false = non era un'azione della fila
    function stripAction(a) {
        var p = a.split("\t")
        if (p[0] === "tab_close")  { closeTab(+p[1]); return true }
        if (p[0] === "tab_mv")     { moveTabToGroup(+p[1], +p[2]); return true }
        if (p[0] === "tab_mvnew")  { newGroup(+p[1]); return true }
        if (p[0] === "grp_newtab") { newTab(currentPrivate, +p[1]); return true }
        if (p[0] === "grp_ren")    { renameGroup(+p[1]); return true }
        if (p[0] === "grp_close")  { closeGroup(+p[1]); return true }
        return false
    }
    // Renderer ucciso (segnalazione XA2 6/11: con AppSupport acceso il killer di
    // memoria di Android chiude i processi di Chromium): senza questo la scheda
    // restava nera per sempre, con la sola barra viva. Si ricarica da soli una
    // volta; se muore di nuovo entro 2 minuti (memoria che non basta, oppure zygote
    // morto: Chromium non sa più creare renderer) si avvisa e ci si ferma.
    // Le schede in secondo piano si curano quando tornano davanti.
    onCurrentViewChanged: if (currentView && currentView.renderDead) Qt.callLater(renderRecover, currentView)
    function onRenderDead(view, status, code) {
        // La causa si legge dal CODICE, non dallo stato: QtWebEngine converte lo stato di
        // Chromium due volte (WebContentsDelegateQt e poi QQuickWebEngineViewPrivate), e in
        // QML Crashed e Killed arrivano SCAMBIATI (XA2 13/12: «stato 3» = Killed, ma il log di
        // Chromium diceva ProcessGone 3 (139) = SIGSEGV; sul POCO chrome://kill = SIGTERM
        // arrivava come Crashed). Il codice è lo stato grezzo di waitpid: segnale nei 7 bit
        // bassi (139 = SIGSEGV + core, 15 = SIGTERM, 9 = SIGKILL), codice d'uscita in quelli alti.
        var sig = code & 0x7f
        var cause
        if (code > 0 && sig !== 0 && sig !== 0x7f)
            cause = (sig === 9 || sig === 15 || sig === 2) ? "killed" : "crash"
        else if (code > 0)
            cause = "other"      // uscito da sé con un codice d'errore
        else
            cause = "killed"     // codice 0: a zygote morto Chromium non legge l'uscita
        console.warn("[rt] renderer terminato, stato " + status + " codice " + code
                     + " (segnale " + (cause === "other" ? 0 : sig) + ", " + cause + ")"
                     + (view === currentView ? " (scheda attiva)" : ""))
        view.renderDead = true
        // crash = errore del motore (es. SIGSEGV su consent.yahoo.com, 1/12): dire
        // «mancanza di memoria» mandava l'utente a cercare un guasto che non c'era.
        // «memoria» resta solo per i processi uccisi (SIGKILL/SIGTERM) e per il codice 0
        view.renderCrashed = (cause === "crash")
        view.renderOther = (cause === "other")
        if (view === currentView) Qt.callLater(renderRecover, view)
    }
    function renderRecover(view) {
        if (!view || !view.renderDead) return
        // 20 s non bastavano: sullo XA2 il killer colpiva ogni 22-23 s = ricarica infinita
        if (Date.now() - view.renderRecoverAt < 120000) {
            if (view.renderCrashed)
                toast.show(win.t("La pagina si è bloccata di nuovo per un errore del motore del browser. Prova a disattivare le estensioni per questo sito.",
                                 "The page crashed again due to a browser engine error. Try disabling extensions for this site."))
            else if (view.renderOther)
                toast.show(win.t("La pagina si è chiusa di nuovo in modo inatteso.",
                                 "The page closed unexpectedly again."))
            else
                toast.show(win.t("La pagina si è chiusa di nuovo per mancanza di memoria. Chiudi altre app (es. Android) o riavvia RooTitanium.",
                                 "The page closed again due to low memory. Close other apps (e.g. Android) or restart RooTitanium."))
            return
        }
        view.renderRecoverAt = Date.now()
        view.renderDead = false
        if (view.renderCrashed)
            toast.show(win.t("Pagina ricaricata dopo un errore del motore del browser",
                             "Page reloaded after a browser engine error"))
        else if (view.renderOther)
            toast.show(win.t("Pagina ricaricata dopo una chiusura inattesa",
                             "Page reloaded after an unexpected close"))
        else
            toast.show(win.t("Pagina ricaricata: il sistema l'aveva chiusa per liberare memoria",
                             "Page reloaded: the system had closed it to free memory"))
        var k = view.localPage
        if (k === "home") goHome(view)
        else if (k === "incognito") loadInternal(view, "incognito", incognitoHtml(), "about:blank")
        else if (k === "settings" || k === "about") loadInternalStart(view, k)
        else if (k === "reader") view.goBack()
        else if (k !== "" && k !== "probe") internalNav(view, "https://" + k + ".local/")
        else view.reload()
        renderCheck.view = view
        renderCheck.restart()
    }
    // Zygote morto (il caso dello XA2: «Failed to send GetTerminationStatus
    // message to zygote» nel log): Chromium non crea più renderer, la ricarica
    // non parte e la pagina resta nera senza altri segnali. Lo si vede dal pid.
    Timer {
        id: renderCheck
        property var view: null
        interval: 6000
        onTriggered: {
            if (!view || view.renderProcessPid !== 0) return
            // pagina morta di nuovo dopo la ricarica: l'avviso «di nuovo» l'ha già dato
            // renderRecover, questo diceva a torto «memoria, riavvia» (XA2 13/12, SIGSEGV)
            if (view.renderDead) return
            console.warn("[rt] nessun renderer dopo la ricarica: motore da riavviare")
            toast.show(win.t("Il sistema ha chiuso una parte del browser per mancanza di memoria: riavvia RooTitanium per vedere di nuovo le pagine.",
                             "The system closed part of the browser due to low memory: restart RooTitanium to see pages again."))
        }
    }
    function tabCount(priv) { var n = 0; for (var i=0;i<tabsModel.count;i++) if (tabsModel.get(i).priv === priv) n++; return n }

    // --- user agent per toggle Versione desktop ---
    // #7 (login negato da x.com): lo UA vecchio ("Android 13; Mobile",
    // Chrome/124) CONTRADDICEVA i Client Hints veri (Sec-CH-UA: Chromium 122,
    // Platform "Linux", Mobile ?0, platformVersion = kernel 4.19) → fingerprint
    // da UA contraffatto, oro per l'anti-bot. Identità coerente scelta:
    // "Chromium 122 su Android, mobile" — UA nel formato RIDOTTO ufficiale di
    // Chrome Android (piattaforma congelata "Android 10; K", solo major
    // version) + Client Hints allineati in applyClientHints()
    // Versione dal motore (task 2.6 #3): la 122 scritta a mano era rimasta
    // anche col passaggio a Chromium 140. Lo UA ridotto porta solo la major
    // ("140.0.0.0"), come Chrome vero; la completa va nei Client Hints.
    property bool desktopMode: false
    readonly property string chromeFull: (typeof rtNative !== "undefined" && rtNative && rtNative.chromiumVersion) ? rtNative.chromiumVersion() : "140.0.0.0"
    readonly property string chromeMajor: chromeFull.split(".")[0]
    readonly property string uaMobile: "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + chromeMajor + ".0.0.0 Mobile Safari/537.36"
    readonly property string uaDesktop: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + chromeMajor + ".0.0.0 Safari/537.36"
    function setDesktop(on) { desktopMode = on; applyClientHints(); if (currentView) currentView.reload() }
    // User agent scelto dall'utente (Impostazioni › User agent, 5 dic 2026):
    // "android" = uaMobile (predefinito), "sailfish" = Chrome mobile che dice
    // Sailfish OS invece di Android (proposta di un utente: certi siti vedono
    // «Android» e rimandano al Play Store), "custom" = stringa libera (es. un
    // Chrome desktop per i siti di streaming con Widevine). «Versione desktop»
    // del menù ⋮ resta sopra a tutto: è una scelta temporanea, per pagina.
    property string cfgUaMode: "android"
    property string cfgUaCustom: ""
    readonly property string uaSailfish: "Mozilla/5.0 (Linux; Sailfish OS) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + chromeMajor + ".0.0.0 Mobile Safari/537.36"
    function chosenUA() {
        if (cfgUaMode === "sailfish") return uaSailfish
        if (cfgUaMode === "custom" && cfgUaCustom.length) return cfgUaCustom
        return uaMobile
    }
    // Ripulisce la stringa libera: diventa un header HTTP, quindi niente a capo
    // (iniezione di header) né caratteri fuori dall'ASCII stampabile
    function cleanUA(v) {
        return ("" + v).replace(/[^\x20-\x7e]/g, " ").replace(/\s+/g, " ").trim().substring(0, 400)
    }
    // Identità che i Client Hints devono raccontare per lo UA in uso: se lo UA
    // dice Windows e i Sec-CH-UA dicono Android, gli anti-bot lo notano
    function uaIdentity(ua) {
        var p = /Android/.test(ua) ? "Android"
              : /Windows/.test(ua) ? "Windows"
              : /CrOS/.test(ua) ? "Chrome OS"
              : /Macintosh|Mac OS X/.test(ua) ? "macOS"
              : "Linux"
        return { chromium: /Chrome\//.test(ua), mobile: /Mobile/.test(ua), platform: p }
    }
    function setUaMode(mode, custom) {
        if (custom !== undefined) { cfgUaCustom = cleanUA(custom); kvSet("set_uacustom", cfgUaCustom) }
        cfgUaMode = (mode === "sailfish" || mode === "custom") ? mode : "android"
        kvSet("set_uamode", cfgUaMode)
        applyClientHints()
    }
    // zoom voluto delle view: lato corto dello SCHERMO / 412 (viewport CSS
    // ~412px in portrait), 1.0 in modalità desktop
    function wantZoom() { return desktopMode ? 1.0 : Math.max(1.0, Math.min(Screen.width, Screen.height) / 412) }

    // ESPERIMENTO login X (#7) — ESITO NEGATIVO, toggle lasciato SPENTO.
    // Ipotesi: il browser NATIVO SailfishOS (Gecko/Firefox 91) accetta il login su
    // X dallo stesso device/IP, RooTitanium (Chromium) no → forse è l'identità.
    // firefoxMode ci fa presentare come il nativo: UA Firefox 91, niente API Chrome
    // lato JS (userAgentData/window.chrome rimossi). PROVATO 13 lug col login reale
    // dell'utente: STESSO blocco "non puoi accedere" su begin_login. Quindi
    // l'identità del browser NON è (da sola) il discriminante — anche perché con
    // username fittizio X procede sempre (il blocco è sul percorso account reale).
    // LIMITE tecnico emerso: da QML NON si può togliere l'header Sec-CH-UA
    // low-entropy (isAllClientHintsEnabled=false non basta) → la "Firefox" restava
    // un ibrido (UA Firefox + Sec-CH-UA Chromium). Codice tenuto come toggle per
    // futuri test; default false = identità Chromium coerente (giusta e onesta).
    property bool firefoxMode: false
    readonly property string uaFirefox: "Mozilla/5.0 (Mobile; rv:91.0) Gecko/91.0 Firefox/91.0"
    function effectiveUA() {
        if (firefoxMode) return uaFirefox
        return desktopMode ? uaDesktop : chosenUA()
    }

    // Client Hints (Sec-CH-UA-*/navigator.userAgentData) coerenti con lo UA:
    // Chrome Android vero manda arch/bitness VUOTI e la versione Android reale
    // in platformVersion (lo UA ridotto resta "10; K"). API REVISION(6,8):
    // guardia try, l'app deve partire anche su runtime più vecchi
    function applyClientHints() {
        var id = uaIdentity(effectiveUA())
        var m = id.mobile
        var android = id.platform === "Android"
        // anche l'interceptor C++ (Sec-CH-UA low-entropy) deve dire lo stesso
        try { if (typeof rtNative !== "undefined") rtNative.setUaHints(id.chromium && !firefoxMode, m, id.platform) } catch(e) {}
        var profs = [normalProfile, incognitoProfile]
        for (var i = 0; i < profs.length; i++) {
            try {
                var ch = profs[i].clientHints
                // firefoxMode: Gecko non manda ALCUN Client Hint → li spengo tutti
                // (niente header Sec-CH-UA*). isAllClientHintsEnabled è REV(6,8)
                // idem con uno UA personalizzato che non è Chrome (es. Firefox)
                if (firefoxMode || !id.chromium) { ch.isAllClientHintsEnabled = false; continue }
                ch.isAllClientHintsEnabled = true
                ch.mobile = m
                ch.platform = id.platform
                // Android vero: versione reale, modello, arch/bitness VUOTI.
                // Gli altri: valori plausibili per la piattaforma dichiarata
                ch.platformVersion = android ? "13.0.0"
                                   : id.platform === "Windows" ? "15.0.0"
                                   : id.platform === "macOS" ? "14.6.0"
                                   : id.platform === "Chrome OS" ? "16093.68.0" : "6.5.0"
                ch.model = android ? "Pixel 7" : ""
                ch.arch = (android || m) ? "" : (id.platform === "macOS" ? "arm" : "x86")
                ch.bitness = (android || m) ? "" : "64"
                ch.wow64 = false
                // Brand list allineata all'header sec-ch-ua dell'interceptor C++
                // (main.cpp): il low-entropy dice "Google Chrome";v="<major>", il JS
                // diceva solo "Chromium" → mismatch fra i due canali, segnale di
                // browser manipolato per gli anti-bot che li confrontano. Questo
                // setter alimenta l'header Sec-CH-UA-Full-Version-List e il campo
                // fullVersionList di getHighEntropyValues; SOSTITUISCE la lista
                // (profile_adapter fa clear() prima di riempirla, non la estende
                // come dice la doc Qt) → va passata intera, Not:A-Brand compreso.
                // LIMITE residuo: navigator.userAgentData.brands (low-entropy, JS,
                // senza getHighEntropyValues) resta "Chromium" — Qt espone solo
                // brand_full_version_list, non brand_version_list
                ch.fullVersionList = {
                    "Google Chrome": win.chromeFull,
                    "Chromium": win.chromeFull,
                    "Not:A-Brand": "24.0.0.0"
                }
            } catch(e) { console.warn("clientHints non disponibili: " + e) }
        }
    }

    // ===================== IMPOSTAZIONI (persistite nella kv della SQLite) =====================
    property bool cfgJs: true               // Attiva JavaScript
    property bool cfgCookies: true          // conserva i cookies alla chiusura (#5)
    property bool cfgPopups: true           // consenti ai siti di aprire nuove schede (#6)
    property bool cfgDnt: true              // Non tenere traccia (default dal 17 set)
    property bool cfgDark: false            // resa scura forzata (auto-dark Chromium)
    property bool cfgStartPrivate: false    // avvia in navigazione privata
    property bool cfgCloseTabs: true        // ON = chiudi tutte le schede all'uscita; OFF = ripristina sessione
    property bool cfgFarble: false          // anti-fingerprinting stile Brave/Cromite (rumore seedato); SPENTO di default dalla 3.5 (scelta utente 7 dic)
    property bool cfgNoCookieBanner: true   // rifiuta/nascondi i banner cookie automaticamente
    // #5 richiesta utenti (24 ott): link trasparenti sopra i player, popup e
    // salti a siti pubblicitari al tocco. Nato SPENTO («un toggle per
    // attivare»); ACCESO di default dalla 2.9.1 (decisione utente 31 ott)
    property bool cfgAntiHijack: true
    property bool cfgForceZoom: true        // pinch anche dove il sito lo vieta col <meta viewport> (come Safari iOS; acceso di default, 31 ott)
    property bool cfgLoupe: true            // lente mentre si trascina un pallino di selezione (task 3.8)
    property bool cfgTabStrip: false        // barra delle schede sotto la barra degli indirizzi (task 3.8, SPENTA di default: scelta utente 22 dic)
    property bool cfgTabGroups: false       // gruppi di schede nella barra delle schede (spenti di default)
    property bool cfgUrlSwipe: false        // scorri la barra degli indirizzi per cambiare scheda (spento di default)
    property bool cfgSwipeNav: true         // swipe orizzontale dal centro = Indietro/Avanti (acceso di default: scelta utente 19 set, dopo il collaudo)
    // --- task 1.3: hardening privacy. Erano tutti e tre spenti di default (20
    // lug): sono le misure che possono rompere siti. Il 17 set i cookie di terze
    // parti passano ACCESI di default (scelta dell'utente, collaudata sul POCO);
    // referrer e storage 3P restano spenti (noreferrer rompe i captcha).
    // Indipendenti fra loro, nessun toggle master.
    property bool cfg3pCookies: false       // blocca i cookie di terze parti; SPENTO di default dalla 3.5 (scelta utente 7 dic)
    property bool cfgNoReferrer: false      // niente Referer verso siti esterni
    property bool cfg3pStorage: false       // isola lo storage 3P (flag: al PROSSIMO avvio)
    // Permessi App: gate master di capacità, sopra i permessi per-sito. Se OFF,
    // RooTitanium nega quella capacità a TUTTI i siti (il sito non viene neppure
    // interpellato). Servono perché l'app gira Sandboxing=Disabled: i permessi OS
    // non sono applicati, quindi l'unico gate reale è qui dentro.
    property bool cfgPermCam: false         // fotocamera; SPENTO di default dalla 3.5 (scelta utente 7 dic)
    property bool cfgPermMic: false         // microfono; SPENTO di default dalla 3.5 (scelta utente 7 dic)
    property bool cfgPermLoc: true          // posizione
    property bool cfgPermNotif: true        // notifiche
    property bool cfgPermDownload: true     // download/salvataggio file
    property bool cfgFirstRunSeen: false    // pop-up una-tantum "primo avvio" già mostrato
    property string cfgHome: ""             // vuoto = HOME interna RooTitanium
    property bool cfgHomeNewTab: false      // ⌂ apre la HOME in una scheda nuova (task 2.6 #2)
    property string cfgSearch: "duckduckgo"
    // Barra degli indirizzi in basso + nascondi scorrendo (task 2.5 #2).
    // L'auto-hide vale solo con la barra in basso (scelta utente).
    property bool cfgBarBottom: false
    property bool cfgBarAutoHide: false
    // Animazioni di menù, dialoghi e fogli (task 2.8 #3, richiesta utenti).
    // Spente = tutto compare e sparisce di colpo come prima.
    property bool cfgAnim: false
    // Rasterizzazione GPU (task 3.0 #2): stato scelto all'avvio da main.cpp
    // (automatico = spenta sulle Mali-T, che disegnano strisce sulle pagine)
    property bool cfgGpuRaster: (typeof rtNative === "undefined") || rtNative.gpuRasterActive()
    // Notifiche push dei siti via UnifiedPush/Foghorn (task 2.8 #0), SPENTE di
    // default (decisione utente). Il valore vero sta nel file push-on di main.cpp
    // (lo legge anche la sveglia ad app chiusa): qui se ne tiene una copia.
    property bool cfgPushSites: false
    readonly property int animMs: cfgAnim ? 200 : 0
    // Animazioni 2.9.9: l'entrata è lunga e morbida (si deve vedere), l'uscita
    // più rapida, perché chi chiude qualcosa vuole tornare subito alla pagina
    readonly property int animIn: cfgAnim ? 340 : 0
    readonly property int animOut: cfgAnim ? 200 : 0
    readonly property bool barAutoHideOn: cfgBarBottom && cfgBarAutoHide
    // stato dell'auto-hide: barHide anima 0 (visibile) → 1 (nascosta)
    property bool barAutoHidden: false
    property real barLastScrollY: 0
    property real barHide: (barAutoHideOn && barAutoHidden && !barPinned) ? 1 : 0
    Behavior on barHide { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    // la barra non si nasconde mentre serve: scrittura, menù, ricerca nella pagina
    readonly property bool barPinned: urlbar.activeFocus || menu.open || findBar.open
                                      || switcher.open || (currentView !== null && currentView.loading === true)
    // Scroll della scheda attiva: giù oltre la soglia nasconde, su mostra, in
    // cima mostra sempre. scrollPosition è in px CSS; la soglia evita che il
    // tremolio del dito faccia lampeggiare la barra.
    function barOnScroll(y) {
        if (!barAutoHideOn) return
        if (y <= 4) { barAutoHidden = false; barLastScrollY = y; return }
        var d = y - barLastScrollY
        if (Math.abs(d) < 24) return
        if (d > 0 && !barAutoHidden && !barRoomToHide(y)) { barLastScrollY = y; return }
        barAutoHidden = d > 0
        barLastScrollY = y
    }
    // Pagina corta (tipico in orizzontale): nascondere la barra allunga la
    // pagina di un'altezza-barra, il massimo di scroll cala e Chromium riporta
    // indietro la posizione → «scroll in su» finto → la barra ricompare → la
    // pagina si riaccorcia… (barra che lampeggia), oppure la pagina ci sta
    // tutta e non si può più scorrere in su per riavere la barra. Si nasconde
    // solo se, a barra nascosta, la posizione attuale resta raggiungibile.
    // scrollPosition e contentsSize sono nelle stesse unità della pagina; la
    // scala verso i px QML si ricava dalle larghezze (pagina larga = stima
    // prudente: al più la barra resta su).
    function barRoomToHide(y) {
        var v = currentView
        if (!v || !(v.contentsSize.width > 0) || !(v.width > 0)) return true
        var k = v.contentsSize.width / v.width
        var maxAfter = v.contentsSize.height - (v.height + toolbar.height) * k
        return y + 8 * k <= maxAfter
    }
    function barShow() { barAutoHidden = false; barLastScrollY = 0 }
    property string cfgDlDir: "downloads"   // destinazione download (token in dlDirs)
    property string cfgTrLang: ""           // «Traduci pagina»: lingua di arrivo ("" = di sistema)
    // DNS sicuro (DNS over HTTPS), 12 dic 2026: "off" = DNS del telefono, "auto" = cifrato con
    // ripiego sul DNS del telefono, "strict" = solo cifrato. Servizio scelto e indirizzo
    // personalizzato. Applicato dal motore subito (rtNative.setSecureDns) e a ogni avvio.
    property string cfgDnsMode: "off"
    property string cfgDnsSrv: "cloudflare"
    property string cfgDnsCustom: ""
    readonly property var dnsServerOrder: ["cloudflare", "quad9", "mullvad", "adguard"]
    readonly property var dnsServers: ({
        cloudflare: { n: "Cloudflare (1.1.1.1)", u: "https://cloudflare-dns.com/dns-query",
                      it: "Di solito il più veloce. Nessun filtro.", en: "Usually the fastest. No filtering." },
        quad9:      { n: "Quad9", u: "https://dns.quad9.net/dns-query",
                      it: "Blocca i siti truffa e quelli con virus. Fondazione senza scopo di lucro, in Svizzera.",
                      en: "Blocks scam and malware sites. Non-profit foundation based in Switzerland." },
        mullvad:    { n: "Mullvad", u: "https://dns.mullvad.net/dns-query",
                      it: "Nessun filtro, non tiene un registro delle richieste. Svezia.",
                      en: "No filtering, keeps no log of requests. Sweden." },
        adguard:    { n: "AdGuard DNS", u: "https://dns.adguard-dns.com/dns-query",
                      it: "Blocca anche pubblicità e tracciatori su tutti i siti.",
                      en: "Also blocks ads and trackers on every site." }
    })
    // cartelle standard SFOS (inglesi anche con lingua italiana, verificato sul
    // device); scelta chiusa: niente path liberi = niente dir inesistenti
    readonly property var dlDirs: ({
        downloads: { n: win.t("Downloads", "Downloads"),  p: "/home/defaultuser/Downloads" },
        documents: { n: win.t("Documenti", "Documents"),  p: "/home/defaultuser/Documents" },
        pictures:  { n: win.t("Immagini", "Pictures"),   p: "/home/defaultuser/Pictures" },
        videos:    { n: win.t("Video", "Videos"),      p: "/home/defaultuser/Videos" },
        music:     { n: win.t("Musica", "Music"),     p: "/home/defaultuser/Music" }
    })
    function downloadDirPath() {
        // il default passa da rtNative: crea ~/Downloads se manca
        if (cfgDlDir === "downloads" && typeof rtNative !== "undefined") return rtNative.downloadsPath()
        return (dlDirs[cfgDlDir] || dlDirs.downloads).p
    }
    // Motori di ricerca (task 2.5 #1). q = URL con %s al posto del termine.
    // builtinEngineOrder = ordine in Impostazioni; customEngines = quelli
    // aggiunti dall'utente, in kv "set_customsearch" come [{id, n, q}].
    readonly property var builtinEngines: ({
        duckduckgo: { n: "DuckDuckGo",   q: "https://lite.duckduckgo.com/lite/?q=%s" },
        google:     { n: "Google",       q: "https://www.google.com/search?q=%s" },
        bing:       { n: "Bing",         q: "https://www.bing.com/search?q=%s" },
        startpage:  { n: "Startpage",    q: "https://www.startpage.com/sp/search?query=%s" },
        yandex:     { n: "Yandex",       q: "https://yandex.com/search/?text=%s" },
        ecosia:     { n: "Ecosia",       q: "https://www.ecosia.org/search?q=%s" },
        brave:      { n: "Brave Search", q: "https://search.brave.com/search?q=%s" },
        qwant:      { n: "Qwant",        q: "https://www.qwant.com/?q=%s" }
    })
    readonly property var builtinEngineOrder: ["duckduckgo", "google", "bing", "startpage", "yandex", "ecosia", "brave", "qwant"]
    property var customEngines: []
    function engineFor(k) {
        if (builtinEngines[k]) return builtinEngines[k]
        for (var i = 0; i < customEngines.length; i++) if (customEngines[i].id === k) return customEngines[i]
        return null
    }
    function searchUrl(text) {
        var e = engineFor(cfgSearch) || builtinEngines.duckduckgo
        var enc = encodeURIComponent(text)
        // senza %s (URL incollato a metà) il termine va in coda
        return e.q.indexOf("%s") >= 0 ? e.q.split("%s").join(enc) : e.q + enc
    }
    function saveCustomEngines() { kvSet("set_customsearch", JSON.stringify(customEngines)) }
    // false + motivo nel toast se non va: nome vuoto, URL non http(s), troppi
    function addCustomEngine(name, url) {
        name = ("" + name).trim().slice(0, 40); url = ("" + url).trim()
        if (url.length && !/^[a-z]+:\/\//i.test(url)) url = "https://" + url
        if (!name.length || !/^https?:\/\/[^\/\s]+/i.test(url)) {
            toast.show(win.t("Servono un nome e un indirizzo http(s)", "A name and an http(s) address are needed")); return false }
        if (customEngines.length >= 12) {
            toast.show(win.t("Massimo 12 motori personalizzati", "At most 12 custom engines")); return false }
        var list = customEngines.slice()
        var id = "c" + Date.now().toString(36)
        list.push({ id: id, n: name, q: url })
        customEngines = list; saveCustomEngines()
        cfgSearch = id; kvSet("set_search", id)
        toast.show(win.t("Motore aggiunto e scelto", "Engine added and selected"))
        return true
    }
    function removeCustomEngine(id) {
        customEngines = customEngines.filter(function(e) { return e.id !== id })
        saveCustomEngines()
        if (cfgSearch === id) { cfgSearch = "duckduckgo"; kvSet("set_search", cfgSearch) }
    }
    function kvEnsure(tx) { tx.executeSql("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT)") }
    function kvGet(k, def) {
        var v = def
        try { histDb().transaction(function(tx) { kvEnsure(tx)
            var rs = tx.executeSql("SELECT v FROM kv WHERE k=?", [k])
            if (rs.rows.length) v = rs.rows.item(0).v }) } catch(e) {}
        return v
    }
    function kvSet(k, v) {
        try { histDb().transaction(function(tx) { kvEnsure(tx)
            tx.executeSql("INSERT OR REPLACE INTO kv(k,v) VALUES(?,?)", [k, "" + v]) }) } catch(e) {}
    }
    function loadCfg() {
        cfgJs           = kvGet("set_js", "1") === "1"
        cfgCookies      = kvGet("set_cookies", "1") === "1"
        cfgPopups       = kvGet("set_popups", "1") === "1"
        cfgDnt          = kvGet("set_dnt", "1") === "1"
        cfgDark         = kvGet("set_dark", "0") === "1"
        cfgStartPrivate = kvGet("set_startprivate", "0") === "1"
        cfgCloseTabs    = kvGet("set_closetabs", "1") === "1"
        cfgFarble       = kvGet("set_farble", "0") === "1"
        cfgNoCookieBanner = kvGet("set_nocookie", "1") === "1"
        cfgSwipeNav     = kvGet("set_swipenav", "1") === "1"
        cfgLoupe        = kvGet("set_loupe", "1") === "1"
        cfgTabStrip     = kvGet("set_tabstrip", "0") === "1"
        cfgTabGroups    = kvGet("set_tabgroups", "0") === "1"
        cfgUrlSwipe     = kvGet("set_urlswipe", "0") === "1"
        try { var tg = JSON.parse(kvGet("tab_groups", "[]")); if (tg && tg.length) tabGroups = tg } catch(e) {}
        cfgForceZoom    = kvGet("set_forcezoom", "1") === "1"
        cfgAntiHijack   = kvGet("set_antihijack", "1") === "1"
        cfgPermCam      = kvGet("set_perm_cam", "0") === "1"
        cfgPermMic      = kvGet("set_perm_mic", "0") === "1"
        cfgPermLoc      = kvGet("set_perm_loc", "1") === "1"
        cfgPermNotif    = kvGet("set_perm_notif", "1") === "1"
        cfgPermDownload = kvGet("set_perm_dl", "1") === "1"
        cfgFirstRunSeen = kvGet("first_run_seen", "0") === "1"
        cfgUiTheme      = kvGet("set_uitheme", "dark") === "light" ? "light" : "dark"
        cfgHome         = kvGet("set_homepage", "")
        try { customEngines = JSON.parse(kvGet("set_customsearch", "[]")) || [] } catch(e) { customEngines = [] }
        cfgBarBottom    = kvGet("set_barbottom", "0") === "1"
        cfgBarAutoHide  = kvGet("set_barautohide", "0") === "1"
        cfgAnim         = kvGet("set_anim", "0") === "1"
        cfgPushSites    = (typeof rtPush !== "undefined") && rtPush.isEnabled()
        cfgHomeNewTab   = kvGet("set_homenewtab", "0") === "1"
        cfgSearch       = kvGet("set_search", "duckduckgo")
        if (!engineFor(cfgSearch)) cfgSearch = "duckduckgo"
        cfgDlDir        = kvGet("set_dldir", "downloads")
        cfgTrLang       = kvGet("set_trlang", "")
        cfgDnsMode      = kvGet("set_dnsmode", "off")
        if (["off", "auto", "strict"].indexOf(cfgDnsMode) < 0) cfgDnsMode = "off"
        cfgDnsCustom    = kvGet("set_dnscustom", "")
        cfgDnsSrv       = kvGet("set_dnssrv", "cloudflare")
        if (cfgDnsSrv !== "custom" && !dnsServers[cfgDnsSrv]) cfgDnsSrv = "cloudflare"
        if (cfgDnsSrv === "custom" && !cfgDnsCustom.length) cfgDnsSrv = "cloudflare"
        if (typeof rtNative !== "undefined") rtNative.setSecureDns(cfgDnsMode, dnsServerUrl())
        cfgUaCustom     = cleanUA(kvGet("set_uacustom", ""))
        cfgUaMode       = kvGet("set_uamode", "android")
        if (cfgUaMode !== "sailfish" && cfgUaMode !== "custom") cfgUaMode = "android"
        if (!dlDirs[cfgDlDir]) cfgDlDir = "downloads"
        cfgReaderPx     = parseInt(kvGet("set_readerpx", "19")) || 19
        cfg3pCookies    = kvGet("set_3pcookies", "0") === "1"
        cfgNoReferrer   = kvGet("set_noreferrer", "0") === "1"
        cfg3pStorage    = kvGet("set_3pstorage", "0") === "1"
        syncPrivacy()
    }

    // Porta i tre toggle (piu' il DNT, che ora e' anche un header vero e non solo
    // JS) al lato C++: l'interceptor e il filtro cookie li leggono a ogni
    // richiesta, quindi accendere o spegnere ha effetto immediato.
    function syncPrivacy() {
        if (typeof rtNative === "undefined") return
        rtNative.setPrivacyFlags(cfgDnt, cfgNoReferrer, cfg3pCookies)
        // interruttore Notifiche: spento = tacciono anche i siti gia' autorizzati
        try { rtNative.setNotificationsEnabled(cfgPermNotif) } catch(e) {}
    }
    // DNS sicuro: indirizzo e nome del servizio scelto
    function dnsServerUrl() { return cfgDnsSrv === "custom" ? cfgDnsCustom : dnsServers[cfgDnsSrv].u }
    function dnsServerName() { return cfgDnsSrv === "custom" ? t("il servizio personalizzato", "the custom service") : dnsServers[cfgDnsSrv].n }
    // Cambia modo/servizio/indirizzo e li applica al motore; se il motore rifiuta (indirizzo non
    // valido) torna alla scelta di prima, così la pagina mostra sempre quella in uso.
    function setDns(mode, srv, custom) {
        var prima = [cfgDnsMode, cfgDnsSrv, cfgDnsCustom]
        cfgDnsMode = mode; cfgDnsSrv = srv; cfgDnsCustom = custom
        var ok = (typeof rtNative === "undefined") || rtNative.setSecureDns(cfgDnsMode, dnsServerUrl())
        if (!ok) {
            cfgDnsMode = prima[0]; cfgDnsSrv = prima[1]; cfgDnsCustom = prima[2]
            if (typeof rtNative !== "undefined") rtNative.setSecureDns(cfgDnsMode, dnsServerUrl())
            toast.show(srv === "custom" && !custom.length
                ? t("Scrivi prima l'indirizzo del servizio personalizzato, qui sotto", "Enter the custom service address below first")
                : t("Indirizzo non valido: deve iniziare con https:// (es. https://dns.esempio.it/dns-query)", "Invalid address: it must start with https:// (e.g. https://dns.example.com/dns-query)"))
            return false
        }
        kvSet("set_dnsmode", cfgDnsMode); kvSet("set_dnssrv", cfgDnsSrv); kvSet("set_dnscustom", cfgDnsCustom)
        toast.show(cfgDnsMode === "off"
            ? t("DNS sicuro spento: si usa il DNS del telefono", "Secure DNS off: the phone's DNS is used")
            : cfgDnsMode === "auto"
            ? t("DNS sicuro acceso con ", "Secure DNS on with ") + dnsServerName()
            : t("DNS sicuro acceso senza eccezioni con ", "Secure DNS on, no exceptions, with ") + dnsServerName())
        return true
    }
    function applySetting(k, v) {
        if (k === "dns")           { setDns(v, cfgDnsSrv, cfgDnsCustom); return }
        if (k === "dnssrv")        { setDns(cfgDnsMode, v, cfgDnsCustom); return }
        if (k === "homepage") {
            v = v.trim()
            // senza schema: completa a https:// (come la barra indirizzi)
            if (v.length && !/^[a-z]+:\/\//i.test(v)) v = "https://" + v
            cfgHome = v; kvSet("set_homepage", cfgHome); return
        }
        if (k === "search")        { if (engineFor(v)) { cfgSearch = v; kvSet("set_search", v) } return }
        if (k === "dldir")         { if (dlDirs[v]) { cfgDlDir = v; kvSet("set_dldir", v) } return }
        if (k === "trlang")        { cfgTrLang = (v === "sys") ? "" : v; kvSet("set_trlang", cfgTrLang); return }
        if (k === "ua")            { setUaMode(v); return }
        var on = v === "1"
        if (k === "js")            { cfgJs = on;        kvSet("set_js", v) }
        else if (k === "cookies")  { cfgCookies = on;   kvSet("set_cookies", v) }
        else if (k === "barbottom"){ cfgBarBottom = on; kvSet("set_barbottom", v); barShow() }
        else if (k === "barautohide"){ cfgBarAutoHide = on; kvSet("set_barautohide", v); barShow() }
        else if (k === "homenewtab"){ cfgHomeNewTab = on; kvSet("set_homenewtab", v) }
        else if (k === "anim")     { cfgAnim = on;      kvSet("set_anim", v) }
        else if (k === "pushsites"){ cfgPushSites = on; if (typeof rtPush !== "undefined") rtPush.setEnabled(on) }
        else if (k === "popups")   { cfgPopups = on;    kvSet("set_popups", v) }
        else if (k === "dnt")      { cfgDnt = on;       kvSet("set_dnt", v); applyViewPrefs(); syncPrivacy() }
        else if (k === "cookies3p"){ cfg3pCookies = on; kvSet("set_3pcookies", v); syncPrivacy() }
        else if (k === "noreferrer"){ cfgNoReferrer = on; kvSet("set_noreferrer", v); syncPrivacy() }
        else if (k === "storage3p"){ cfg3pStorage = on;  kvSet("set_3pstorage", v)
                                     // flag di Chromium: si legge solo all'avvio del
                                     // processo, quindi qui si salva soltanto e il
                                     // testo del toggle avvisa "al prossimo avvio"
                                     if (typeof rtNative !== "undefined") rtNative.setStartupStoragePartitioning(on)
                                     toast.show(win.t("Attivo al prossimo avvio dell'app",
                                                      "Takes effect next time the app starts")) }
        else if (k === "gpuraster"){ // flag di Chromium (task 3.0 #2): vale dal prossimo avvio.
                                     // Si salva la scelta esplicita; il default resta
                                     // automatico finche' l'utente non tocca la riga
                                     cfgGpuRaster = on
                                     if (typeof rtNative !== "undefined") rtNative.setStartupGpuRaster(v)
                                     toast.show(win.t("Attivo al prossimo avvio dell'app",
                                                      "Takes effect next time the app starts")) }
        else if (k === "dark")     { cfgDark = on;      kvSet("set_dark", v); applyViewPrefs() }
        else if (k === "startprivate") { cfgStartPrivate = on; kvSet("set_startprivate", v) }
        else if (k === "closetabs")    { cfgCloseTabs = on;    kvSet("set_closetabs", v)
                                         if (on) kvSet("session_tabs", "[]"); else saveSession() }
        // la stessa impostazione detta in positivo, nella sezione «Barra degli
        // indirizzi e schede» (22 dic): acceso = riapri = NON chiudere
        else if (k === "restoretabs")  { cfgCloseTabs = !on;   kvSet("set_closetabs", on ? "0" : "1")
                                         if (!on) kvSet("session_tabs", "[]"); else saveSession() }
        else if (k === "farble")   { cfgFarble = on;   kvSet("set_farble", v); applyViewPrefs() }
        else if (k === "nocookie") { cfgNoCookieBanner = on; kvSet("set_nocookie", v); applyViewPrefs() }
        else if (k === "swipenav") { cfgSwipeNav = on; kvSet("set_swipenav", v); applyViewPrefs() }
        else if (k === "loupe")     { cfgLoupe = on;     kvSet("set_loupe", v) }
        else if (k === "tabstrip")  { cfgTabStrip = on;  kvSet("set_tabstrip", v) }
        else if (k === "tabgroups") { cfgTabGroups = on; kvSet("set_tabgroups", v) }
        else if (k === "urlswipe")  { cfgUrlSwipe = on;  kvSet("set_urlswipe", v) }
        else if (k === "forcezoom") { cfgForceZoom = on; kvSet("set_forcezoom", v); applyViewPrefs() }
        else if (k === "antihijack") { cfgAntiHijack = on; kvSet("set_antihijack", v); applyViewPrefs() }
        else if (k === "permcam")   { cfgPermCam = on;      kvSet("set_perm_cam", v) }
        else if (k === "permmic")   { cfgPermMic = on;      kvSet("set_perm_mic", v) }
        else if (k === "permloc")   { cfgPermLoc = on;      kvSet("set_perm_loc", v) }
        else if (k === "permnotif") { cfgPermNotif = on;    kvSet("set_perm_notif", v); syncPrivacy() }
        else if (k === "permdl")    { cfgPermDownload = on; kvSet("set_perm_dl", v) }
        else if (k === "uitheme")   { cfgUiTheme = (v === "light") ? "light" : "dark"; kvSet("set_uitheme", cfgUiTheme) }
    }
    // sessione (solo schede normali, mai incognito né pagine interne .local);
    // salvata a ogni navigazione/chiusura scheda: non esiste un "on exit"
    // affidabile (swipe-close di lipstick può uccidere il processo)
    function saveSession() {
        if (cfgCloseTabs) return
        var urls = [], grps = []
        for (var i = 0; i < tabsModel.count; i++) {
            var t = tabsModel.get(i)
            if (!t.priv && /^https?:\/\//i.test(t.murl) && !/^https?:\/\/[^\/]*\.local(\/|$)/i.test(t.murl)) { urls.push("" + t.murl); grps.push(t.grp || 0) }
        }
        kvSet("session_tabs", JSON.stringify(urls))
        kvSet("session_tabgrp", JSON.stringify(grps))
    }

    // intent://HOST/PATH#Intent;scheme=https;S.browser_fallback_url=…;end
    // (link Android). Come Chrome quando l'app non c'è: prima l'URL di riserva,
    // poi, se l'intent punta a una pagina web, la stessa pagina in https.
    // avviso al posto del Play Store: la funzione chiesta esiste solo nell'app
    // u = URL del Play Store (id=…) o pacchetto Android nudo; view = scheda da
    // chiudere se è rimasta vuota (popup aperto solo per raggiungere l'app)
    function androidAppOnly(u, view) {
        dropEmptyTab(view)
        if (/(^|[?&]id=)com\.google\.android\.apps\.maps(&|$)/.test(u))
            toast.show(win.t("La navigazione guidata richiede l'app Google Maps per Android. Per guidare usa Pure Maps.",
                             "Turn-by-turn navigation needs the Google Maps Android app. Use Pure Maps to drive."))
        else if (/(^|[?&]id=)ru\.yandex\.(yandexmaps|yandexnavi)(&|$)/.test(u))
            toast.show(win.t("La navigazione guidata richiede l'app Yandex Maps per Android. Per guidare usa Pure Maps.",
                             "Turn-by-turn navigation needs the Yandex Maps Android app. Use Pure Maps to drive."))
        else
            toast.show(win.t("Questa funzione richiede un'app Android", "This feature needs an Android app"))
    }

    // «Let's go» di Yandex Maps apre una scheda NUOVA che passa da un redirect
    // (appmetrica) a intent:// senza URL di riserva: rifiutato l'intent, la
    // scheda restava bianca e sembrava che il pulsante non facesse nulla.
    // Se la scheda non ha mai mostrato una pagina la chiudiamo e torniamo
    // a quella che l'ha aperta.
    property int popupOpener: -1
    // Popup di login adottato (openIn): resta legato alla pagina che l'ha aperto
    // e risponde via window.opener. Finché vive, quella pagina non va congelata
    property var adoptOpener: null
    property var adoptPopup: null
    function adoptLoginPopup(view, request, u) {
        tabsModel.append({ priv: view.priv, start: "adopt:", murl: u, mtitle: "…", grp: grpForNew(), seen: Date.now() })
        var v = tabsRepeater.itemAt(tabsModel.count - 1)
        if (!v) { tabsModel.remove(tabsModel.count - 1); return false }
        adoptOpener = view
        adoptPopup = v
        request.openIn(v)
        menu.open = false
        currentTab = tabsModel.count - 1
        switcher.open = false
        Qt.callLater(refreshCurrent)
        return true
    }
    function closeAdopted(view) {
        var back = adoptOpener
        adoptOpener = adoptPopup = null
        for (var i = 0; i < tabsModel.count; i++)
            if (tabsRepeater.itemAt(i) === view) { closeTab(i); break }
        for (var j = 0; back && j < tabsModel.count; j++)
            if (tabsRepeater.itemAt(j) === back) { switchTab(j); break }
    }
    function dropEmptyTab(view) {
        if (!view || view.canGoBack || view.localPage !== "" || tabsModel.count < 2) return
        for (var i = 0; i < tabsModel.count; i++) {
            if (tabsRepeater.itemAt(i) !== view) continue
            var cur = "" + view.url
            if (cur !== "" && cur !== "about:blank" && cur !== "" + tabsModel.get(i).start) return
            var back = popupOpener
            popupOpener = -1
            closeTab(i)
            if (back >= 0 && back < tabsModel.count) switchTab(back)
            return
        }
    }

    property string intentLastWeb: ""
    property real intentLastAt: 0
    function openIntent(view, u) {
        if (!view) return
        var hash = u.indexOf("#Intent;")
        var extra = hash >= 0 ? u.substring(hash + 8).split(";") : []
        var fallback = "", scheme = "", pkg = ""
        for (var i = 0; i < extra.length; i++) {
            if (extra[i].indexOf("S.browser_fallback_url=") === 0) {
                try { fallback = decodeURIComponent(extra[i].substring(23)) } catch(e) { fallback = extra[i].substring(23) }
            } else if (extra[i].indexOf("scheme=") === 0) scheme = extra[i].substring(7).toLowerCase()
            else if (extra[i].indexOf("package=") === 0) pkg = extra[i].substring(8)
        }
        if (/^https:\/\/play\.google\.com\/store\/apps\//i.test(fallback)) { androidAppOnly(fallback, view); return }
        if (/^https?:\/\//i.test(fallback)) { view.url = fallback; return }
        if (scheme === "https" || scheme === "http") {
            var web = scheme + "://" + u.substring(u.indexOf("://") + 3, hash >= 0 ? hash : u.length)
            // anti-loop: se quella pagina rimanda di nuovo a intent:// ci si ferma
            if (web !== intentLastWeb || Date.now() - intentLastAt > 5000) {
                intentLastWeb = web; intentLastAt = Date.now()
                view.url = web
                return
            }
        }
        if (pkg !== "") { androidAppOnly(pkg, view); return }
        dropEmptyTab(view)
        toast.show(win.t("Questo link apre un'app Android", "This link opens an Android app"))
    }

    // HOME della scheda: pagina interna, o l'URL scelto in Impostazioni
    function goHome(view) {
        if (!view) return
        if (cfgHome.length) view.url = cfgHome
        else loadInternal(view, "home", homeHtml(), "about:blank")
    }

    // DNT solo lato JS (navigator.doNotTrack): l'header DNT: 1 vero
    // richiederebbe un interceptor C++ in rtNative → rimandato
    readonly property string dntJs: `(function(){
        try { Object.defineProperty(Navigator.prototype, 'doNotTrack', { configurable: true, get: function(){ return '1' } }); } catch(e) {}
        try { Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { configurable: true, get: function(){ return true } }); } catch(e) {}
    })();`

    // fingerprint fix (bug login #7): QtWebEngine crea window.chrome VUOTO (nessuna
    // chiave, niente runtime/loadTimes/csi) → firma classica di browser non-Chrome
    // usata dagli anti-bot. Ricostruisco un window.chrome minimale plausibile come
    // fa Chrome vero su una pagina normale (loadTimes/csi funzioni, app/runtime
    // oggetti; runtime SENZA id, come nelle pagine non-extension)
    readonly property string chromeStubJs: `(function(){
        if (window.__rtChrome) return; window.__rtChrome = true;
        try {
            var c = window.chrome = window.chrome || {};
            if (!c.app)  c.app  = { isInstalled: false, InstallState: { DISABLED: 'disabled', INSTALLED: 'installed', NOT_INSTALLED: 'not_installed' }, RunningState: { CANNOT_RUN: 'cannot_run', READY_TO_RUN: 'ready_to_run', RUNNING: 'running' } };
            if (!c.csi) c.csi = function(){ return { startE: Date.now(), onloadT: Date.now(), pageT: performance.now(), tran: 15 }; };
            if (!c.loadTimes) c.loadTimes = function(){ var t = performance.timing || {}; return {
                requestTime: (t.navigationStart||Date.now())/1000, startLoadTime: (t.navigationStart||Date.now())/1000,
                commitLoadTime: (t.responseStart||Date.now())/1000, finishDocumentLoadTime: (t.domContentLoadedEventEnd||Date.now())/1000,
                finishLoadTime: (t.loadEventEnd||Date.now())/1000, firstPaintTime: performance.now()/1000, firstPaintAfterLoadTime: 0,
                navigationType: 'Other', wasFetchedViaSpdy: true, wasNpnNegotiated: true, npnNegotiatedProtocol: 'h2', wasAlternateProtocolAvailable: false, connectionInfo: 'h2' }; };
            if (!c.runtime) c.runtime = { OnInstalledReason: {}, OnRestartRequiredReason: {}, PlatformArch: {}, PlatformNaclArch: {}, PlatformOs: {}, RequestUpdateCheckStatus: {}, connect: function(){}, sendMessage: function(){} };
        } catch(e){}
    })();`

    // firefoxMode (ESPERIMENTO #7): fa sparire lato JS le API che tradiscono
    // Chromium sotto UA Firefox — un vero Firefox non le ha. userAgentData e
    // window.chrome rimossi; vendor "" e productSub "20100101" come Gecko
    readonly property string firefoxJs: `(function(){
        try { delete Navigator.prototype.userAgentData; } catch(e){}
        try { Object.defineProperty(Navigator.prototype, 'userAgentData', { configurable: true, get: function(){ return undefined; } }); } catch(e){}
        try { delete window.chrome; } catch(e){}
        try { window.chrome = undefined; } catch(e){}
        try { Object.defineProperty(Navigator.prototype, 'vendor',     { configurable: true, get: function(){ return ''; } }); } catch(e){}
        try { Object.defineProperty(Navigator.prototype, 'productSub',  { configurable: true, get: function(){ return '20100101'; } }); } catch(e){}
        try { Object.defineProperty(Navigator.prototype, 'oscpu',       { configurable: true, get: function(){ return 'Linux aarch64'; } }); } catch(e){}
        try { Object.defineProperty(Navigator.prototype, 'buildID',     { configurable: true, get: function(){ return '20181001000000'; } }); } catch(e){}
    })();`

    // Anti-fingerprinting stile Brave/Cromite ("farbling"): rumore DETERMINISTICO
    // per-origine (stabile entro la pagina, diverso tra siti/sessioni) sui vettori
    // di fingerprint — canvas, WebGL readPixels, audio. Valori restano PLAUSIBILI
    // (non falsi evidenti), per questo non rompe l'anti-bot: Brave/Cromite girano
    // su X.com. NON tocca gli userscript di coerenza-Chrome: ci si aggiunge sopra.
    // task 1.3 §D — sostituzioni STATICHE (nessun rumore per chiamata, quindi
    // nessun costo): valori plausibili di un Android mid-range invece di quelli
    // veri del device, che insieme fanno impronta. Agganciate al toggle farbling
    // e NON sempre attive come proponeva il piano: l'identità JS di questo
    // browser è stata calibrata a fatica per far passare il login di X
    // (interceptor Sec-CH-UA + cooldown), e cambiarla di default a scatola chiusa
    // rischierebbe di rompere quel risultato senza nessuno che se ne accorga.
    // Con il toggle acceso l'utente ha già accettato quel genere di compromesso.
    readonly property string staticSpoofJs: `(function(){
  function def(o,k,v){try{Object.defineProperty(o,k,{get:function(){return v},configurable:true})}catch(e){}}
  def(navigator,'deviceMemory',4);
  def(navigator,'hardwareConcurrency',8);
  def(navigator,'connection',{effectiveType:'4g',rtt:100,downlink:10,saveData:false});
  try{navigator.getBattery=function(){return Promise.resolve(
    {charging:true,chargingTime:0,dischargingTime:Infinity,level:1,
     addEventListener:function(){},removeEventListener:function(){}})}}catch(e){}
})();`

    // #5 link nascosti / pubblicità a sorpresa. Regola unica: un ALTRO sito si
    // apre solo se l'utente ha appena toccato un link VISIBILE verso quel sito.
    //  - tocco su un <a> trasparente o su un velo vuoto sopra il contenuto (il
    //    trucco dei player video): bloccato, il velo diventa trasparente al
    //    tocco e il tocco passa all'elemento sotto (il pulsante play);
    //  - window.open e click sintetici verso altri siti senza quel tocco:
    //    bloccati. window.open rende una finestra finta che inghiotte tutto, cosi'
    //    lo script non ripiega sul salto della scheda stessa;
    //  - al QML arriva «__rtah:tap <sito>» a ogni tocco (sito del link toccato,
    //    «-» se non era un link): con quello onNavigationRequested riconosce il
    //    salto della pagina principale fatto da uno script (anche da un iframe).
    // Eccezione: i provider di login. «Accedi con Google» è spesso un iframe del
    // provider: il tocco non arriva al pointerdown della pagina, ma l'attivazione
    // utente sì (navigator.userActivation). Host esatti, non il sito intero
    readonly property var loginHosts: ["accounts.google.com", "appleid.apple.com", "login.microsoftonline.com", "login.live.com"]
    function isLoginHost(h) { return loginHosts.indexOf(("" + h).toLowerCase()) >= 0 }
    readonly property string antiHijackJs: `(function(){
  if (window.__rtAH) return; window.__rtAH = true;
  var site = function(h){ h = (h || '').toLowerCase().replace(/^www\\./, ''); var p = h.split('.');
    return p.length > 2 && !/^\\d+$/.test(p[p.length-1]) ? p.slice(-2).join('.') : h; };
  var here = site(location.hostname);
  var last = { t: 0, site: '', el: null, x: 0, y: 0 };
  var urlOf = function(u){ try { return new URL(u, location.href); } catch(e) { return null; } };
  var foreign = function(U){ return U && /^https?:$/.test(U.protocol) && site(U.hostname) !== here; };
  var intent = function(U){ return Date.now() - last.t < 1500 && last.site === site(U.hostname); };
  var say = function(m){ try { console.log('__rtah:' + m); } catch(e) {} };
  var media = 'img,video,canvas,svg,picture,iframe';
  var invisible = function(el){
    var op = 1;
    for (var e = el; e && e.nodeType === 1; e = e.parentElement) {
      var cs = getComputedStyle(e);
      if (cs.visibility === 'hidden') return true;
      op *= parseFloat(cs.opacity || '1');
    }
    return op < 0.1;
  };
  // velo vuoto: grande, posizionato sopra il resto, senza testo ne' immagini vere
  var emptyVeil = function(el){
    if (!el || el.nodeType !== 1 || el === document.body || el === document.documentElement) return false;
    var cs = getComputedStyle(el); if (cs.position !== 'absolute' && cs.position !== 'fixed') return false;
    var r = el.getBoundingClientRect();
    if (r.width * r.height < 0.15 * innerWidth * innerHeight) return false;
    if ((el.innerText || '').trim().length) return false;
    var ms = el.querySelectorAll(media);
    for (var i = 0; i < ms.length; i++) { var m = ms[i].getBoundingClientRect(); if (m.width > 24 && m.height > 24) return false; }
    return true;
  };
  var passThrough = function(el, x, y){
    el.style.setProperty('pointer-events', 'none', 'important');
    var under = document.elementFromPoint(x, y);
    if (under && under !== el && !el.contains(under)) { last.el = null; under.click(); }
  };
  // velo che copre un player in un iframe di un altro sito: il click
  // sintetico di passThrough li' dentro non entra (e un <video> non parte con
  // un click finto). Lo si riconosce al primo contatto del dito e lo si rende
  // trasparente SUBITO: Chromium cerca il bersaglio del tap dopo, quindi il
  // tocco vero, con la sua attivazione utente, arriva direttamente al player
  var veilOverFrame = function(el, x, y){
    for (var v = el, i = 0; v && i < 4; v = v.parentElement, i++) {
      if (!emptyVeil(v)) continue;
      var pe = v.style.getPropertyValue('pointer-events'), pr = v.style.getPropertyPriority('pointer-events');
      v.style.setProperty('pointer-events', 'none', 'important');
      var under = document.elementFromPoint(x, y);
      v.style.setProperty('pointer-events', pe, pr);
      var F = under && under.tagName === 'IFRAME' && urlOf(under.src);
      if (F && foreign(F)) return v;
    }
    return null;
  };
  // ...ma il tap va comunque al bersaglio scelto all'inizio del tocco (misurato
  // su Chromium: col velo tolto al pointerdown parte solo il SECONDO tocco).
  // Allora i veli sopra gli iframe di altri siti si tolgono PRIMA: al
  // caricamento, nei primi secondi e dopo ogni scorrimento si guardano solo gli
  // iframe (pochi) e cosa c'e' sopra al loro centro
  var neutralize = function(v){
    v.style.setProperty('pointer-events', 'none', 'important');
    say('veil');
  };
  var scanFrames = function(){
    var fs = document.getElementsByTagName('iframe');
    for (var i = 0; i < fs.length; i++) {
      var f = fs[i], F = urlOf(f.src);
      if (!F || !foreign(F)) continue;
      var r = f.getBoundingClientRect();
      if (r.width < 80 || r.height < 60 || r.bottom < 0 || r.top > innerHeight) continue;
      var x = r.left + r.width / 2, y = Math.min(Math.max(r.top + r.height / 2, 1), innerHeight - 1);
      var el = document.elementFromPoint(x, y);
      if (!el || el === f || el.tagName === 'IFRAME') continue;
      var a = el.closest ? el.closest('a[href]') : null, U = a && urlOf(a.href);
      if (a && foreign(U) && (invisible(a) || emptyVeil(a))) { neutralize(a); continue; }
      var v = veilOverFrame(el, x, y);
      if (v) neutralize(v);
    }
  };
  var scanLater = (function(){ var t = 0; return function(){ clearTimeout(t); t = setTimeout(scanFrames, 300); }; })();
  document.addEventListener('DOMContentLoaded', scanLater);
  window.addEventListener('load', scanLater);
  window.addEventListener('scroll', scanLater, { passive: true });
  window.addEventListener('resize', scanLater);
  for (var k = 1; k <= 10; k++) setTimeout(scanFrames, k * 1500);
  window.addEventListener('pointerdown', function(e){
    if (!e.isTrusted) return;
    last.t = Date.now(); last.el = e.target; last.x = e.clientX; last.y = e.clientY;
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    var U = a && urlOf(a.href);
    var hostile = a && foreign(U) && (invisible(a) || emptyVeil(a));
    last.site = (U && /^https?:$/.test(U.protocol) && !hostile) ? site(U.hostname) : '-';
    var veil = hostile ? a : veilOverFrame(e.target, e.clientX, e.clientY);
    if (veil) {
      veil.style.setProperty('pointer-events', 'none', 'important');
      last.el = null;
      say(hostile ? 'blocked ' + U.hostname : 'veil');
    }
    say('tap ' + last.site);
  }, true);
  window.addEventListener('click', function(e){
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    var U = a && urlOf(a.href);
    if (!foreign(U)) return;
    if (e.isTrusted ? !(invisible(a) || emptyVeil(a)) : intent(U)) return;
    e.preventDefault(); e.stopImmediatePropagation();
    say('blocked ' + U.hostname);
    if (e.isTrusted) passThrough(a, e.clientX, e.clientY);
  }, true);
  var fake = new Proxy(function(){}, { get: function(t, k){ return k === 'closed' ? false : fake; }, set: function(){ return true; }, apply: function(){ return fake; } });
  var wopen = window.open;
  var loginHosts = ${JSON.stringify(win.loginHosts)};
  var loginTap = function(U){ return U.protocol === 'https:' && loginHosts.indexOf(U.hostname.toLowerCase()) >= 0
    && !!navigator.userActivation && navigator.userActivation.isActive; };
  window.open = function(u){
    var U = urlOf(u || 'about:blank');
    if (foreign(U) && !intent(U) && !loginTap(U)) {
      say('blocked ' + U.hostname);
      if (last.el && Date.now() - last.t < 1500 && emptyVeil(last.el)) passThrough(last.el, last.x, last.y);
      return fake;
    }
    return wopen.apply(this, arguments);
  };
  // <a> staccati dal documento e cliccati da script: il loro click non passa da window
  var aclick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function(){
    var U = urlOf(this.href);
    if (!this.isConnected && foreign(U) && !intent(U)) { say('blocked ' + U.hostname); return; }
    return aclick.apply(this, arguments);
  };
})();`

    // Correzioni per siti singoli, sempre attive (girano solo sul loro host).
    // mail.rambler.ru (#6 richieste utenti, 24 ott): sulla pagina di login il
    // client mobile interroga la casella ogni 30 s anche senza utente (manca
    // la flag «new-auth»), riceve «Missed rsid», fa logout e ricarica la
    // pagina: impossibile scrivere le credenziali. Su /auth quella richiesta
    // non parte (resta in sospeso, il ciclo si ferma); fuori da /auth nulla.
    readonly property string siteQuirksJs: `(function(){
  if (window.__rtQuirks) return; window.__rtQuirks = true;
  if (location.hostname !== 'mail.rambler.ru') return;
  var poll = function(u, body){ return location.pathname.indexOf('/auth') === 0
    && /\\/api\\/v2/.test(String(u)) && /get_mailbox_folders/.test(String(body || '')); };
  var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(m, u){ this.__rtUrl = u; return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function(b){ if (poll(this.__rtUrl, b)) return; return send.apply(this, arguments); };
  var f = window.fetch;
  window.fetch = function(u, o){ if (poll(u && u.url || u, o && o.body)) return new Promise(function(){}); return f.apply(this, arguments); };
})();`

    // Chrome Web Store (3.0): la pagina di un'estensione si vede anche da mobile, ma
    // «Aggiungi a Chrome» lì non c'è. Mettiamo noi un pulsante fisso «Aggiungi a
    // RooTitanium» sulle pagine /detail/…/<ID>; il tocco arriva al QML via
    // console.log, che scarica il .crx da Google e lo installa. Il sito è una
    // app a pagina unica: l'indirizzo cambia senza ricaricare, quindi si
    // ricontrolla ogni 800 ms (solo su chromewebstore.google.com).
    readonly property string webStoreJs: `(function(){
  if (window.__rtWs || location.hostname !== 'chromewebstore.google.com') return; window.__rtWs = true;
  var b = null;
  function id(){ var m = location.pathname.match(/^\\/detail\\/(?:[^\\/]+\\/)?([a-p]{32})(?:[\\/?#]|$)/); return m ? m[1] : ''; }
  function tick(){
    var x = id();
    if (!x) { if (b) b.style.display = 'none'; return; }
    if (!b) {
      b = document.createElement('button');
      b.textContent = '%LABEL%';
      b.style.cssText = 'position:fixed;left:50%;bottom:24px;transform:translateX(-50%);z-index:2147483647;'
        + 'padding:12px 22px;border:0;border-radius:24px;background:#1a73e8;color:#fff;font:500 16px sans-serif;white-space:nowrap;'
        + 'box-shadow:0 2px 8px rgba(0,0,0,.35)';
      b.addEventListener('click', function(e){ e.preventDefault(); e.stopPropagation();
        console.log('__rtext:' + b.dataset.id); });
      (document.body || document.documentElement).appendChild(b);
    }
    b.dataset.id = x; b.style.display = '';
  }
  tick(); setInterval(tick, 800);
})();`.replace("%LABEL%", t("＋ Aggiungi a RooTitanium", "＋ Add to RooTitanium"))

    // Zoom su tutti i siti (richiesta utenti 30 ott, m.gpnbonus.ru): il pinch
    // va sulla page scale di Chromium (--enable-viewport), che rispetta il
    // <meta viewport> del sito; user-scalable=no o maximum-scale=1 la
    // bloccano. Chrome Android ha «Forza zoom» (prefs.force_enable_zoom), ma
    // in Blink è sotto IS_ANDROID: niente da accendere senza patch al motore.
    // Qui facciamo come Safari su iOS: togliamo dal meta solo i due divieti
    // (e un minimum-scale > 1), larghezza e scala iniziale restano quelle del
    // sito, quindi l'impaginazione non cambia. Blink rilegge il meta quando
    // cambia l'attributo content, quindi basta correggerlo a pagina parsata:
    // nessun costo durante il parsing; dopo si osserva solo <head> (figli
    // diretti), per i siti che riscrivono il viewport da JS. Stessa cosa per
    // touch-action su html/body se esclude solo il pinch (pan-x pan-y):
    // «none» resta (giochi, mappe a tutta pagina gestiscono da sé i gesti).
    // Senza nessun <meta viewport> (siti desktop da 960-980 px, es.
    // openrepos.net) Blink tiene la scala minima a 1: la pagina più larga
    // dello schermo non si rimpicciolisce mai. Gli diamo «width=device-width»,
    // come un sito mobile: il layout si allarga al contenuto e il minimo
    // scende fino a tutta la larghezza nello schermo (0,43 su openrepos,
    // misurato 31 ott). Va messo al DOMContentLoaded: aggiunto a pagina già
    // caricata Blink non ricalcola il minimo. E si aprono a pagina intera,
    // come Chrome Android coi siti desktop: initial-scale = schermo/pagina
    // (Blink riapplica la scala iniziale quando cambia nel meta); ricalcolato
    // al load se intanto la pagina si è allargata e l'utente non ha zoomato.
    // Solo per i siti SENZA meta: un sito mobile che sfora di pochi px resta 1.
    // Le pagine interne (*.local) restano non zoomabili.
    readonly property string forceZoomJs: `(function(){
  if (window.__rtZoom) return; window.__rtZoom = true;
  var h = location.hostname;
  if (h.slice(-6) === '.local') return;
  function fixMeta(m){
    if (!m || m.nodeName !== 'META' || String(m.getAttribute('name') || '').toLowerCase() !== 'viewport') return;
    var c = m.getAttribute('content') || '';
    var out = c.split(/[,;]/).filter(function(p){
      var kv = p.split('='), k = kv[0].trim().toLowerCase();
      if (!k) return false;
      if (k === 'user-scalable' || k === 'maximum-scale') return false;
      if (k === 'minimum-scale' && parseFloat(kv[1]) > 1) return false;
      return true;
    }).map(function(p){ return p.trim(); }).join(', ');
    if (out !== c) m.setAttribute('content', out);
    if (!m.__rtZoomObs) { m.__rtZoomObs = true;
      new MutationObserver(function(){ fixMeta(m); }).observe(m, { attributes: true, attributeFilter: ['content', 'name'] }); }
  }
  function fixTouch(el){
    if (!el) return;
    var ta = getComputedStyle(el).touchAction || 'auto';
    if (ta === 'auto' || ta === 'manipulation' || ta === 'none' || ta.indexOf('pinch-zoom') >= 0) return;
    el.style.setProperty('touch-action', ta + ' pinch-zoom', 'important');
  }
  function run(){
    var ms = document.getElementsByTagName('meta'), vp = false;
    for (var i = 0; i < ms.length; i++) { fixMeta(ms[i]);
      if (String(ms[i].getAttribute('name') || '').toLowerCase() === 'viewport') vp = true; }
    if (!vp && document.head) { var m = document.createElement('meta'), set = 0, tries = 0;
      m.setAttribute('name', 'viewport'); m.setAttribute('content', 'width=device-width');
      document.head.appendChild(m);
      // larghezza schermo in px CSS = larghezza visibile × scala (vale a ogni
      // layout); sulle pagine piccole e veloci al DOMContentLoaded la finestra
      // non ha ancora dimensioni (innerWidth = 0, misurato): si riprova
      var fit = function(){
        var vv = window.visualViewport, w = vv ? vv.width * vv.scale : 0;
        if (!w || !document.documentElement.scrollWidth) { if (tries++ < 30) requestAnimationFrame(fit); return; }
        if (set && Math.abs(vv.scale - set) > 0.01) return;   // l'utente ha già zoomato
        var r = Math.floor(w / document.documentElement.scrollWidth * 1000) / 1000;
        if (!(r < 0.98) || r === set) return;
        set = Math.max(r, 0.25); m.setAttribute('content', 'width=device-width, initial-scale=' + set);
      };
      requestAnimationFrame(fit);
      window.addEventListener('load', fit, { once: true }); }
    fixTouch(document.documentElement); fixTouch(document.body);
    if (document.head && !document.head.__rtZoomObs) { document.head.__rtZoomObs = true;
      new MutationObserver(function(rs){
        for (var i = 0; i < rs.length; i++) for (var j = 0; j < rs[i].addedNodes.length; j++) fixMeta(rs[i].addedNodes[j]);
      }).observe(document.head, { childList: true }); }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run, { once: true });
  else run();
  window.addEventListener('load', function(){ fixTouch(document.documentElement); fixTouch(document.body); }, { once: true });
})();`

    readonly property string farbleJs: `(function(){
  if (window.__rtFarble) return; window.__rtFarble = true;
  function h(s){var x=2166136261>>>0;for(var i=0;i<s.length;i++){x^=s.charCodeAt(i);x=Math.imul(x,16777619);}return x>>>0;}
  var seed=h((location.origin||'null')+'|rtfarble1');
  function mk(s){return function(){s|=0;s=s+0x6D2B79F5|0;var t=Math.imul(s^s>>>15,1|s);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296;};}
  try{
    var gID=CanvasRenderingContext2D.prototype.getImageData;
    var pID=CanvasRenderingContext2D.prototype.putImageData;
    // rumore DETERMINISTICO (seed fisso per-origine): due letture dello stesso
    // canvas danno lo STESSO risultato → stabile entro la pagina, non rilevabile
    function fb(img){var r=mk(seed^img.width^(img.height<<16));var d=img.data;for(var i=0;i<d.length;i+=4){if(r()<0.045){var n=(r()*3|0)-1;d[i]=(d[i]+n)&255;d[i+1]=(d[i+1]+n)&255;d[i+2]=(d[i+2]+n)&255;}}return img;}
    CanvasRenderingContext2D.prototype.getImageData=function(){var img=gID.apply(this,arguments);try{fb(img);}catch(e){}return img;};
    var tDU=HTMLCanvasElement.prototype.toDataURL;
    // legge i pixel PULITI (gID originale), farbla una COPIA su canvas temporaneo
    // e serializza quello — NON muta mai il canvas sorgente (evita drift cumulativo)
    HTMLCanvasElement.prototype.toDataURL=function(){try{var c=this.getContext('2d');if(c&&this.width&&this.height){var im=gID.call(c,0,0,this.width,this.height);fb(im);var t=document.createElement('canvas');t.width=this.width;t.height=this.height;pID.call(t.getContext('2d'),im,0,0);return tDU.apply(t,arguments);}}catch(e){}return tDU.apply(this,arguments);};
  }catch(e){}
  try{
    function pgl(P){if(!P)return;var rp=P.prototype.readPixels;P.prototype.readPixels=function(){var ret=rp.apply(this,arguments);try{var px=arguments[6];if(px&&px.length){var r=mk(seed^7);for(var i=0;i<px.length;i+=97){px[i]=(px[i]+(r()*2|0))&255;}}}catch(e){}return ret;};}
    pgl(window.WebGLRenderingContext);pgl(window.WebGL2RenderingContext);
  }catch(e){}
  try{
    var AN=window.AnalyserNode&&AnalyserNode.prototype;
    if(AN){var gf=AN.getFloatFrequencyData;AN.getFloatFrequencyData=function(a){gf.apply(this,arguments);try{var r=mk(seed^13);for(var i=0;i<a.length;i++)a[i]+=(r()-0.5)*0.002;}catch(e){}};}
  }catch(e){}
})();`

    // Rifiuta/nascondi i banner cookie automaticamente (stile "I don't care about
    // cookies"): nasconde i contenitori dei CMP più diffusi via CSS, clicca i
    // bottoni "rifiuta/solo necessari" noti (OneTrust/Cookiebot/Didomi/…) e per
    // testo, ripristina lo scroll. Best-effort e limitato: non copre ogni sito.
    readonly property string cookieBannerJs: `(function(){
  if (window.__rtNoCookie) return; window.__rtNoCookie = true;
  var HIDE=['#onetrust-banner-sdk','#onetrust-consent-sdk','#CybotCookiebotDialog','#didomi-host','#usercentrics-root','.qc-cmp2-container','#cmpbox','.cc-window','#cookie-banner','#cookieConsent','.cookie-consent','.cookie-notice','.fc-consent-root','.truste_overlay','#truste-consent-track','.osano-cm-window','.iubenda-cs-container','#iubenda-cs-banner'];
  var RIDS=['onetrust-reject-all-handler','CybotCookiebotDialogBodyButtonDecline','didomi-notice-disagree-button','truste-consent-required'];
  // bottoni "rifiuta" identificati per SELETTORE-classe nei vari CMP (anche <a>,
  // che il match per testo — solo button/[role=button] — non prenderebbe)
  var RSEL=['.iubenda-cs-reject-btn','.cc-btn.cc-deny','.osano-cm-denyAll','.cmp-reject-all','.fc-cta-do-not-consent','[data-role=reject-all]','[aria-label*="Rifiuta"]','[aria-label*="Reject"]'];
  function css(){try{if(document.getElementById('__rtNoCookieCss'))return;var s=document.createElement('style');s.id='__rtNoCookieCss';s.textContent=HIDE.join(',')+'{display:none!important;visibility:hidden!important;}';(document.head||document.documentElement).appendChild(s);}catch(e){}}
  // sblocca lo scroll SOLO se un banner c'e' stato e l'ha bloccato (overflow
  // hidden), e con 'visible': un overflow:auto forzato su html E body fa del body
  // un contenitore di scroll a se', la finestra non scrolla piu' (scrollY=0) e i
  // siti che caricano allo scroll della finestra si fermano (x.com: 4 post e basta)
  var seen=false;
  function unlock(){try{
    if(!seen){for(var h=0;h<HIDE.length;h++){if(document.querySelector(HIDE[h])){seen=true;break;}}}
    if(!seen)return;
    [document.documentElement,document.body].forEach(function(el){if(el&&getComputedStyle(el).overflowY==='hidden')el.style.setProperty('overflow','visible','important');});
  }catch(e){}}
  var RE=/^(rifiuta|rifiuta tutto|rifiuta tutti|solo (i )?necessari|reject|reject all|decline|necessary only|only necessary|continua senza accettare|non accetto|no thanks)$/i;
  // clicca TUTTI i bottoni "rifiuta" non ancora gestiti (marcati con __rtDone,
  // così non si ri-cliccano e non bloccano la gestione di altri banner)
  function rej(){try{
    for(var i=0;i<RIDS.length;i++){var el=document.getElementById(RIDS[i]);if(el&&!el.__rtDone){el.__rtDone=1;el.click();seen=true;}}
    for(var k=0;k<RSEL.length;k++){document.querySelectorAll(RSEL[k]).forEach(function(e){if(!e.__rtDone){e.__rtDone=1;e.click();seen=true;}});}
    var b=document.querySelectorAll('button,a[role=button],[role=button]');
    for(var j=0;j<b.length;j++){var e2=b[j];if(e2.__rtDone)continue;var t=(e2.textContent||'').trim();if(t&&t.length<40&&RE.test(t)){e2.__rtDone=1;e2.click();seen=true;}}
  }catch(e){}}
  css();
  var n=0;var iv=setInterval(function(){css();rej();unlock();if(++n>20)clearInterval(iv);},500);
  try{var mo=new MutationObserver(function(){css();rej();unlock();});mo.observe(document.documentElement,{childList:true,subtree:true});setTimeout(function(){try{mo.disconnect();}catch(e){}},12000);}catch(e){}
})();`

    // Menù a tendina: il popup nativo dei <select> finisce in una QQuickWindow
    // top-level separata (Qt::Tool, non accetta focus) che su lipstick si VEDE ma
    // non riceve il touch — il dito attraversa la voce. Non esiste un segnale QML
    // per dirottarlo (niente selectPopupRequested), quindi lo preveniamo qui e
    // mostriamo un foglio QML nostro. Cfr. Documentation/TASK-select-popup.md.
    readonly property string selectMenuJs: `(function(){
  if (window.__rtSel) return; window.__rtSel = 1;
  var TOP = (window.top === window);
  var last = 0, srcFrame = null;
  function target(el){
    if (!el || el.tagName !== 'SELECT') return null;
    // <select multiple> e size>1 sono liste INLINE, non popup: si usano già bene
    if (el.disabled || el.multiple || (el.size|0) > 1) return null;
    return el;
  }
  function ser(sel){
    var a = [];
    for (var i = 0; i < sel.options.length; i++){
      var o = sel.options[i];
      var g = (o.parentNode && o.parentNode.tagName === 'OPTGROUP') ? (o.parentNode.label || '') : '';
      a.push({ i: i, l: (o.label || o.text || ''), d: !!o.disabled, g: g });
    }
    return a;
  }
  // Titolo del foglio. I siti raramente etichettano i <select> come si deve
  // (cerchigomme.it: niente aria-label, niente <label>, niente title), quindi in
  // ultima istanza si ripiega sul name reso leggibile — "auto_brand" -> "Auto
  // brand" — scartando pero' i nomi che sono identificatori generati. Se non
  // resta nulla di sensato il foglio scrive "Scegli".
  function lbl(sel){
    var t = sel.getAttribute('aria-label') || '';
    if (!t && sel.id) {
      try {
        var l = document.querySelector('label[for="' + ((window.CSS && CSS.escape) ? CSS.escape(sel.id) : sel.id) + '"]');
        if (l) t = l.textContent;
      } catch(e){}
    }
    if (!t && sel.closest) { var p = sel.closest('label'); if (p) t = p.textContent; }
    if (!t) t = sel.getAttribute('title') || '';
    t = t.replace(/\\s+/g, ' ').trim();
    if (!t) {
      var n = (sel.name || '').replace(/[_\\-.\\[\\]]+/g, ' ').replace(/\\s+/g, ' ').trim();
      if (n.length >= 2 && n.length <= 40 && !/^\\d+$/.test(n) && !/\\$|ctl\\d|^select2/i.test(n))
        t = n.charAt(0).toUpperCase() + n.slice(1);
    }
    return t.length > 40 ? t.slice(0, 40) : t;
  }
  // runJavaScript da QML raggiunge solo il MAIN frame: se il <select> sta in un
  // iframe il payload viaggia al top con postMessage, e il top ricorda il frame
  // di origine per rispedirgli la scelta
  function announce(sel){
    var pl = { t: lbl(sel), idx: sel.selectedIndex, o: ser(sel) };
    window.__rtSelEl = sel;
    if (TOP) { srcFrame = null; window.__rtSelData = JSON.stringify(pl); console.log('__rtsel:open'); }
    else { try { window.top.postMessage({ __rtsel: 'open', pl: pl }, '*'); } catch(e){} }
  }
  function onDown(ev){
    var el = (ev.target && ev.target.closest) ? target(ev.target.closest('select')) : null;
    if (!el) return;
    ev.preventDefault(); ev.stopPropagation();   // niente popup nativo di Chromium
    var now = Date.now();
    if (now - last < 600) return;                // mousedown + click: una sola apertura
    last = now;
    announce(el);
  }
  ['mousedown','click'].forEach(function(t){ document.addEventListener(t, onDown, true); });
  function apply(sel, i){
    if (sel && i >= 0 && i < sel.options.length && sel.selectedIndex !== i) {
      sel.selectedIndex = i;
      // molti siti filtrano a cascata sull'evento change (es. larghezza→serie→
      // diametro): senza questi due la pagina resterebbe ferma
      sel.dispatchEvent(new Event('input',  { bubbles: true }));
      sel.dispatchEvent(new Event('change', { bubbles: true }));
    }
    window.__rtSelEl = null;
  }
  window.addEventListener('message', function(ev){
    var d = ev.data;
    if (!d || !d.__rtsel) return;
    if (TOP && d.__rtsel === 'open') {
      srcFrame = ev.source;
      window.__rtSelData = JSON.stringify(d.pl);
      console.log('__rtsel:open');
    } else if (d.__rtsel === 'apply') {
      apply(window.__rtSelEl, d.i);
    }
  });
  // chiamata dal QML sul main frame; -1 = annullato
  window.__rtSelApply = function(i){
    var f = srcFrame; srcFrame = null;
    if (f) { try { f.postMessage({ __rtsel: 'apply', i: i }, '*'); } catch(e){} return; }
    apply(window.__rtSelEl, i);
  };
})();`

    function buildScripts() {
        var s = [{
            name: "rtSelectMenu",
            sourceCode: selectMenuJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        }, {
            name: "rtScreenSpoof",
            sourceCode: screenSpoofJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        }, {
            name: "rtYtTapFix",
            sourceCode: ytTapFixJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        }]
        // identità JS: Firefox (rimuove API Chrome) OPPURE stub Chrome
        s.push(firefoxMode ? {
            name: "rtFirefox",
            sourceCode: firefoxJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        } : {
            name: "rtChromeStub",
            sourceCode: chromeStubJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        })
        if (cfgDnt) s.push({
            name: "rtDnt",
            sourceCode: dntJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        })
        if (cfgFarble) s.push({
            name: "rtFarble",
            sourceCode: farbleJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        }, {
            // task 1.3 §D: statiche, stesso toggle del farbling (vedi staticSpoofJs)
            name: "rtStaticSpoof",
            sourceCode: staticSpoofJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true
        })
        if (cfgSwipeNav) s.push({
            name: "rtSwipeNav",
            sourceCode: swipeNavJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false   // solo il frame principale: è lui che ha la cronologia
        })
        if (cfgForceZoom) s.push({
            name: "rtForceZoom",
            sourceCode: forceZoomJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false   // la page scale è del frame principale
        })
        s.push({
            name: "rtWebStore",
            sourceCode: webStoreJs,
            injectionPoint: WebEngineScript.DocumentReady,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false
        })
        s.push({
            name: "rtSiteQuirks",
            sourceCode: siteQuirksJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false
        })
        if (cfgAntiHijack) s.push({
            name: "rtAntiHijack",
            sourceCode: antiHijackJs,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true    // i player stanno quasi sempre in un iframe
        })
        if (cfgNoCookieBanner) s.push({
            name: "rtCookieBanner",
            sourceCode: cookieBannerJs,
            injectionPoint: WebEngineScript.DocumentReady,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false
        })
        // Rete per gli script a DocumentCreation (misurato 18 ott, Chromium 140):
        // sulla PRIMA pagina di un sito diverso (HOME → sito, sito A → sito B) il
        // frame nuovo riceve gli script da QtWebEngine dopo che il documento è già
        // nato, e quelli a DocumentCreation saltano tutti; i DocumentReady no.
        // Ogni script ha quindi un gemello a DocumentReady, e il segnalino
        // __rtDC_<nome> lo fa girare una volta sola per documento: se il primo è
        // già partito il gemello non fa niente, altrimenti arriva lui (tardi, ma
        // meglio che mai: swipe e menù a tendina vanno lo stesso).
        var late = []
        for (var i = 0; i < s.length; i++) {
            if (s[i].injectionPoint !== WebEngineScript.DocumentCreation) continue
            var flag = "window.__rtDC_" + s[i].name
            late.push({
                name: s[i].name + "Late",
                sourceCode: "if (!" + flag + ") { " + flag + " = true;\n" + s[i].sourceCode + "\n}",
                injectionPoint: WebEngineScript.DocumentReady,
                worldId: s[i].worldId,
                runsOnSubFrames: s[i].runsOnSubFrames
            })
            s[i].sourceCode = flag + " = true;\n" + s[i].sourceCode
        }
        return s.concat(late)
    }
    // riallinea le view esistenti dopo un cambio impostazione (dark subito,
    // DNT dal prossimo load). forceDarkMode è REVISION(6,7): assegnazione
    // imperativa con guardia, mai binding dichiarativo (se il runtime QML non
    // la espone, un binding romperebbe la creazione dell'intera view)
    function applyViewPrefs() {
        for (var i = 0; i < tabsRepeater.count; i++) {
            var v = tabsRepeater.itemAt(i)
            if (!v) continue
            try { v.settings.forceDarkMode = cfgDark && v.localPage === "" } catch(e) {}
            v.userScripts.collection = buildScripts()
        }
    }

    // Pulisci dati navigazione: cronologia + download + cache HTTP + sessione.
    // I cookie NON si toccano da QML (niente cookie store): li governa il
    // toggle "conserva i cookies" via persistentCookiesPolicy (#5)
    function clearBrowsingData() {
        histClear()
        dlClear()
        kvSet("session_tabs", "[]")
        try { normalProfile.clearHttpCache() } catch(e) {}
        toast.show(win.t("Dati di navigazione puliti", "Browsing data cleared"))
    }

    // carica una pagina interna su una view marcandola (localPage): loadHtml
    // non tocca la proprietà url, quindi timer/refresh Download e guardia
    // Condividi devono basarsi su questo, non su view.url
    // link sentinella delle pagine interne (*.local), chiamata da onNavigationRequested
    // DOPO il reject(): vedi il commento la'.
    function internalNav(view, u) {
        if (!view) return
        if (u.indexOf("https://history.local/") === 0) {
            // del?u= = togli una voce (poi si offre il resto del sito);
            // delhost?h= = tutto il sito; ask?r= = chiede conferma per un
            // periodo, delrange?r= lo cancella. clear resta per compatibilita'.
            var hDel = u.match(/^https:\/\/history\.local\/del\?u=(.*)$/)
            var hHost = u.match(/^https:\/\/history\.local\/delhost\?h=(.*)$/)
            var hAsk = u.match(/^https:\/\/history\.local\/ask\?r=(1h|today|7d|all)$/)
            var hRange = u.match(/^https:\/\/history\.local\/delrange\?r=(1h|today|7d|all)$/)
            var avviso = null
            if (u === "https://history.local/clear") win.histClear()
            else if (hDel) {
                var gone = decodeURIComponent(hDel[1])
                win.histRemove(gone)
                var host = win.histHost(gone)
                var resto = win.histHostUrls(host).length
                if (resto > 0) avviso = { kind: "host", host: host, n: resto }
            } else if (hHost) win.histRemoveHost(decodeURIComponent(hHost[1]))
            else if (hAsk) avviso = { kind: "range", r: hAsk[1], n: win.histRangeCount(hAsk[1]) }
            else if (hRange) win.histRemoveRange(hRange[1])
            win.loadInternal(view, "history", win.historyHtml(avviso), "https://history.local/")
        } else if (u.indexOf("https://bookmarks.local/") === 0) {
            // delhome = togli dalla HOME (il segnalibro resta);
            // del = cancella dalla raccolta (solo pagina Segnalibri);
            // home?v= = toggle presenza in HOME dalla pagina Segnalibri
            var mDel = u.match(/^https:\/\/bookmarks\.local\/(del|delhome)\?u=(.*)$/)
            var mHome = u.match(/^https:\/\/bookmarks\.local\/home\?v=([01])&u=(.*)$/)
            var mMove = u.match(/^https:\/\/bookmarks\.local\/move\?d=(up|dn)&u=(.*)$/)
            // edit = riga in modifica; save = salva nome e indirizzo (o = url vecchio)
            var mEdit = u.match(/^https:\/\/bookmarks\.local\/edit\?u=(.*)$/)
            var mSave = u.match(/^https:\/\/bookmarks\.local\/save\?o=([^&]*)&u=([^&]*)&t=(.*)$/)
            if (mDel && mDel[1] === "delhome") {
                win.bmSetHome(decodeURIComponent(mDel[2]), 0)
                win.loadInternal(view, "home", win.homeHtml(), "about:blank")
            } else {
                if (mDel) win.bmRemove(decodeURIComponent(mDel[2]))
                else if (mHome) win.bmSetHome(decodeURIComponent(mHome[2]), mHome[1] === "1")
                else if (mMove) win.bmMove(decodeURIComponent(mMove[2]), mMove[1] === "up")
                var editing = ""
                if (mEdit) editing = decodeURIComponent(mEdit[1])
                else if (mSave && !win.bmUpdate(decodeURIComponent(mSave[1]), decodeURIComponent(mSave[2]), decodeURIComponent(mSave[3])))
                    editing = decodeURIComponent(mSave[1])   // indirizzo rifiutato: la riga resta aperta
                win.loadInternal(view, "bookmarks", win.bookmarksHtml(editing), "https://bookmarks.local/")
            }
        } else if (u.indexOf("https://downloads.local/") === 0) {
            var mOpen = u.match(/^https:\/\/downloads\.local\/open\?id=(.*)$/)
            var mWith = u.match(/^https:\/\/downloads\.local\/openwith\?id=(.*)$/)
            var mCanc = u.match(/^https:\/\/downloads\.local\/cancel\?id=(.*)$/)
            var mRetry = u.match(/^https:\/\/downloads\.local\/retry\?id=(.*)$/)
            if (mOpen) {
                // niente reload: l'app handler si apre sopra la pagina
                var de = win.dlFind(mOpen[1])
                if (!(de && typeof rtNative !== "undefined" && rtNative.openFile(de.path)))
                    toast.show(win.t("File non trovato (spostato o cancellato?)", "File not found (moved or deleted?)"))
            } else if (mWith) {
                win.openWith(win.dlFind(mWith[1]))
            } else if (mRetry) {
                win.dlRetry(view, mRetry[1])
            } else {
                if (mCanc) win.dlCancel(mCanc[1])
                else if (u === "https://downloads.local/clear") win.dlClear()
                win.loadInternal(view, "downloads", win.downloadsHtml(), "https://downloads.local/")
            }
        } else if (u.indexOf("https://settings.local/") === 0) {
            // set?k=&v= dai toggle/radio; sethome?u= dal form GET
            // (spazi codificati come +); cleardata → conferma
            // inline → cleardata2 esegue
            // [a-z0-9]+ e non [a-z]+: le chiavi dei toggle privacy contengono cifre
            // (cookies3p, storage3p) e con la vecchia regex l'impostazione
            // veniva ignorata IN SILENZIO — trovato al collaudo del 21 lug
            var mSet   = u.match(/^https:\/\/settings\.local\/set\?k=([a-z0-9]+)&v=([a-z0-9]*)$/)
            var mSHome = u.match(/^https:\/\/settings\.local\/sethome\?u=(.*)$/)
            // motori personalizzati (task 2.5 #1): form GET name+url, ✕ per id
            var mAddS  = u.match(/^https:\/\/settings\.local\/addsearch\?n=([^&]*)&u=(.*)$/)
            var mDelS  = u.match(/^https:\/\/settings\.local\/delsearch\?id=(c[a-z0-9]+)$/)
            // User agent personalizzato e percorso di Widevine (5 dic 2026)
            var mSUa   = u.match(/^https:\/\/settings\.local\/setua\?u=(.*)$/)
            var mSWv   = u.match(/^https:\/\/settings\.local\/setwv\?p=(.*)$/)
            var mSDns  = u.match(/^https:\/\/settings\.local\/setdns\?u=(.*)$/)   // DNS sicuro personalizzato
            var formDec = function(x) { try { return decodeURIComponent(x.replace(/\+/g, "%20")) } catch(e) { return "" } }
            win.settingsClearArm = (u === "https://settings.local/cleardata")
            if (mSet) {
                win.applySetting(mSet[1], mSet[2])
                // task 1.4: se la riga sa aggiornarsi da sola, niente
                // reload → la vista resta ferma sull'impostazione toccata
                var liveJs = win.settingsLiveJs(mSet[1], mSet[2])
                if (liveJs.length) { view.runJavaScript(liveJs); return }
            }
            else if (mSHome) {
                win.applySetting("homepage", decodeURIComponent(mSHome[1].replace(/\+/g, "%20")))
                toast.show(win.cfgHome.length ? "Pagina iniziale salvata" : "Pagina iniziale: HOME di RooTitanium")
            }
            else if (mAddS) win.addCustomEngine(formDec(mAddS[1]), formDec(mAddS[2]))
            else if (mSDns) {
                // indirizzo scritto = lo si vuole usare: se il DNS sicuro era spento lo accende
                // («Acceso», con ripiego); vuoto = toglie il personalizzato
                var dnsU = formDec(mSDns[1]).trim()
                if (dnsU.length)
                    win.setDns(win.cfgDnsMode === "off" ? "auto" : win.cfgDnsMode, "custom", dnsU)
                else
                    win.setDns(win.cfgDnsMode, win.cfgDnsSrv === "custom" ? "cloudflare" : win.cfgDnsSrv, "")
            }
            else if (mSUa) {
                var ua = win.cleanUA(formDec(mSUa[1]))
                win.setUaMode(ua.length ? "custom" : "android", ua)
                toast.show(ua.length ? win.t("User agent personalizzato salvato: vale dalle pagine caricate adesso", "Custom user agent saved: it applies to pages loaded from now on")
                                     : win.t("User agent: torna il predefinito", "User agent: back to the default"))
            }
            else if (u === "https://settings.local/pickwv") {
                // selettore di file dell'app: dalla home, cartelle nascoste
                // visibili (Widevine si mette spesso in ~/.local), solo .so
                win.openFilePickerFor(function(url) {
                    if (!url) return
                    var path = decodeURIComponent(("" + url).replace(/^file:\/\//, ""))
                    if (typeof rtNative !== "undefined") rtNative.setStartupWidevinePath(path)
                    toast.show(win.t("Percorso di Widevine salvato: vale dal prossimo avvio dell'app", "Widevine path saved: it takes effect next time the app starts"))
                    win.loadInternal(view, "settings", win.settingsHtml(), "https://settings.local/")
                }, { start: "file:///home/defaultuser", hidden: true, filters: ["*.so", "*.so.*"] })
                return
            }
            else if (mSWv) {
                var wv = formDec(mSWv[1]).trim()
                if (typeof rtNative !== "undefined") rtNative.setStartupWidevinePath(wv)
                toast.show(wv.length ? win.t("Percorso di Widevine salvato: vale dal prossimo avvio dell'app", "Widevine path saved: it takes effect next time the app starts")
                                     : win.t("Widevine: percorso tolto, vale dal prossimo avvio", "Widevine: path removed, takes effect on next start"))
            }
            else if (mDelS) win.removeCustomEngine(mDelS[1])
            else if (u === "https://settings.local/cleardata2") win.clearBrowsingData()
            win.loadInternal(view, "settings", win.settingsHtml(), "https://settings.local/")
        } else if (u.indexOf("https://permissions.local/") === 0) {
            // reset?o=<origin>&t=<type>: revoca (reset → il sito richiederà)
            var mPerm = u.match(/^https:\/\/permissions\.local\/reset\?o=([^&]*)&t=(\d+)$/)
            if (mPerm) win.permReset(decodeURIComponent(mPerm[1]), parseInt(mPerm[2]))
            win.loadInternal(view, "permissions", win.permissionsHtml(), "https://permissions.local/")
        } else if (u.indexOf("https://reader.local/") === 0) {
            // font?d= cambia il corpo LIVE (niente reload: history pulita
            // e scroll intatto) e lo persiste; close torna all'articolo
            var mFont = u.match(/^https:\/\/reader\.local\/font\?d=(up|dn)$/)
            if (view.localPage !== "reader") {
                // sentinelle valide solo DENTRO il reader: un sito
                // esterno che navigasse qui non deve toccare nulla
            } else if (mFont) {
                win.cfgReaderPx = Math.max(15, Math.min(27, win.cfgReaderPx + (mFont[1] === "up" ? 2 : -2)))
                win.kvSet("set_readerpx", "" + win.cfgReaderPx)
                view.runJavaScript("document.documentElement.style.fontSize='" + win.cfgReaderPx + "px'")
            } else if (u === "https://reader.local/close") {
                view.goBack()
            }
        } else if (u.indexOf("https://permsapp.local/") === 0) {
            var mAp = u.match(/^https:\/\/permsapp\.local\/set\?k=([a-z0-9]+)&v=([a-z0-9]*)$/)
            if (mAp) win.applySetting(mAp[1], mAp[2])
            win.loadInternal(view, "permsapp", win.permsAppHtml(), "https://permsapp.local/")
        } else if (u.indexOf("https://about.local/") === 0) {
            win.loadInternal(view, "about", win.aboutHtml(), "https://about.local/")
        } else if (u.indexOf("https://pushhelp.local/") === 0) {
            win.loadInternal(view, "pushhelp", win.pushHelpHtml(), "https://pushhelp.local/")
        } else if (u.indexOf("https://import.local/") === 0) {
            // importazione da Sailfish Browser (task 3.5 #5): set?k= accende/spegne
            // un tipo di dato, run importa quelli accesi; la pagina nuda rilegge i conteggi
            var mImp = u.match(/^https:\/\/import\.local\/set\?k=([hbcp])$/)
            if (mImp) {
                var sel = Object.assign({}, win.sfbSel); sel[mImp[1]] = !sel[mImp[1]]; win.sfbSel = sel
            } else if (u === "https://import.local/run") {
                win.sfbRun()
            } else {
                win.sfbCounts = null; win.sfbMsg = ""
            }
            win.loadInternal(view, "import", win.importHtml(), "https://import.local/")
        }
    }

    function loadInternal(view, kind, html, base) {
        if (!view) return
        view.localPage = kind
        // le pagine interne (già a tema nostro) NON vanno force-darkate da Chromium
        try { view.settings.forceDarkMode = false } catch(e) {}
        // auto-hide (task 2.6 #5): loadHtml non emette urlChanged, quindi la
        // barra nascosta restava giù; e le pagine interne corte non scorrono,
        // l'unico modo di farla tornare → senza Indietro né menù
        if (view === currentView) barShow()
        view.loadHtml(html, base)
    }

    function go(t) {
        t = t.trim()
        if (t.length === 0 || !currentView) return
        if (t === "probe") { loadInternal(currentView, "probe", probeHtml(), "https://probe.local/"); return }   // pagina diagnostica
        if (extOmnibox(t)) return   // «ddg gatti»: il testo va all'estensione (chrome.omnibox, patch 0323)
        if (/^[a-z]+:\/\//i.test(t)) currentView.url = t
        else if (/^[^ ]+\.[^ ]+$/.test(t)) currentView.url = "https://" + t
        else currentView.url = searchUrl(t)
    }

    function colorizeUrl(u) {
        u = "" + u
        var m = u.match(/^([a-z][a-z0-9+.-]*):\/\/([^\/]*)(.*)$/i)
        // Text QML in RichText: le var(--x) CSS non vengono risolte da Qt → usare pal
        if (!m) return '<span style="color:' + win.pal.fg + '">' + u + '</span>'
        return '<span style="color:' + win.pal.ok + '">' + m[1] + '</span>'
             + '<span style="color:' + win.pal.faint + '">://</span>'
             + '<span style="color:' + win.pal.fg + '">' + m[2] + '</span>'
             + '<span style="color:' + win.pal.muted2 + '">' + m[3] + '</span>'
    }

    readonly property var menuModel: [
        { t: "item", ic: "newtab",   l: win.t("Nuova scheda", "New tab"),           a: "newtab" },
        { t: "item", ic: "private",  l: win.t("Scheda anonima", "Private tab"),      a: "private" },
        { t: "sep" },
        { t: "item", ic: "search",   l: win.t("Cerca nella pagina", "Find in page"), a: "find" },
        { t: "item", ic: "share",    l: win.t("Condividi", "Share"),                a: "share" },
        { t: "item", ic: "pdf",      l: win.t("Salva pagina come PDF", "Save page as PDF"), a: "pdf" },
        { t: "item", ic: "reader",   l: win.t("Modalità Lettura", "Reader Mode"),   a: "reader" },
        { t: "item", ic: "translate", l: win.t("Traduci pagina", "Translate page"), a: "translate", toggle: true },
        { t: "item", ic: "puzzle",   l: win.t("Estensioni", "Extensions"),          a: "extensions" },
        { t: "sep" },
        { t: "item", ic: "desktop",  l: win.t("Versione desktop", "Desktop site"),   a: "desktop", toggle: true },
        { t: "item", ic: "rotate",   l: win.t("Ruota in orizzontale", "Rotate to landscape"), a: "rotate",  toggle: true },
        { t: "sep" },
        { t: "item", ic: "staradd",  l: win.t("Aggiungi ai segnalibri", "Add bookmark"), a: "addbookmark" },
        { t: "item", ic: "star",     l: win.t("Segnalibri", "Bookmarks"),           a: "bookmarks" },
        { t: "item", ic: "history",  l: win.t("Cronologia", "History"),             a: "history" },
        { t: "item", ic: "download", l: win.t("Download", "Downloads"),             a: "downloads" },
        { t: "item", ic: "settings", l: win.t("Impostazioni", "Settings"),          a: "settings" },
        { t: "sep" },
        { t: "item", ic: "exit",     l: win.t("Esci", "Exit"),                      a: "exit" }
    ]

    function doAction(a) {
        menu.open = false
        if (a === "newtab") newTab(false)
        else if (a === "private") newTab(true)
        else if (a === "desktop") setDesktop(!win.desktopMode)
        else if (a === "rotate") manualLandscape = !manualLandscape
        else if (a === "pdf") savePdf()
        else if (a === "reader") openReaderMode()
        else if (a === "translate") translatePage()
        else if (a === "extensions") extOpenSheet()
        else if (a === "share") shareUrl()
        else if (a === "history") loadInternal(currentView, "history", historyHtml(), "https://history.local/")
        else if (a === "addbookmark") { if (currentView) bmAdd(currentView.url, currentView.title) }
        else if (a === "bookmarks") loadInternal(currentView, "bookmarks", bookmarksHtml(), "https://bookmarks.local/")
        else if (a === "downloads") loadInternal(currentView, "downloads", downloadsHtml(), "https://downloads.local/")
        else if (a === "settings") openSettings(currentView)
        else if (a === "exit") quitApp()
        else if (a === "find") { if (currentView) { findBar.open = true; Qt.callLater(function(){ findInput.forceActiveFocus() }) } }
        else console.log("menu action (placeholder): " + a)
    }

    // Esci (task 2.5 #7): chiude DAVVERO l'app, processi Chromium compresi.
    // La sessione si salva prima (se «chiudi schede all'uscita» è spento) così
    // al prossimo avvio le schede tornano. rtNative.quitApp ha una rete di
    // sicurezza di 5 s; Qt.quit solo se il binario è più vecchio del test.qml.
    function quitApp() {
        saveSession()
        if (typeof rtNative !== "undefined" && rtNative.quitApp) rtNative.quitApp()
        else Qt.quit()
    }

    // Condividi = dialogo di condivisione DI SISTEMA (sailfish-share via DBus
    // org.sailfishos.share, helper rtNative in main.cpp — il plugin Qt5
    // Sailfish.Share non esiste in Qt6). Solo la scheda ATTIVA; pagine interne
    // (about:blank, *.local) escluse. Fallback: copia negli appunti se
    // l'helper manca (binario webengine-smoke vecchio).
    function shareUrl() {
        if (!currentView) return
        var u = "" + currentView.url
        // su pagina interna view.url resta quello della pagina PRECEDENTE
        // (loadHtml non lo aggiorna): localPage decide, mai condividerlo
        if (currentView.localPage !== "" || u === "" || u === "about:blank" || /^https?:\/\/[^\/]*\.local(\/|$)/i.test(u)) {
            toast.show(win.t("Questa pagina non si può condividere", "This page can't be shared")); return
        }
        if (typeof rtNative !== "undefined" && rtNative.shareUrl(u, "" + currentView.title)) return
        clipHelper.text = u
        clipHelper.selectAll()
        clipHelper.copy()
        toast.show(win.t("Link copiato negli appunti", "Link copied to clipboard"))
    }
    TextInput { id: clipHelper; visible: false }

    // Salva pagina come PDF in ~/Documents (xdg-user-dirs), nome file dal
    // titolo pagina (sanificato + dedupe in rtNative); esito nel toast di
    // onPdfPrintingFinished della view
    function savePdf() {
        if (!currentView) return
        var p = (typeof rtNative !== "undefined")
            ? rtNative.pdfPathForTitle("" + currentView.title)
            : "/home/defaultuser/pagina.pdf"
        currentView.printToPdf(p)
        toast.show(win.t("Creazione PDF…", "Creating PDF…"))
    }

    // ===================== CONTEXT MENU (longpress) =====================
    // apre una scheda su un URL specifico (per "apri link in nuova scheda")
    function newTabUrl(priv, u) {
        menu.open = false
        tabsModel.append({ priv: priv, start: "" + u, murl: "" + u, mtitle: "…", grp: grpForNew(), seen: Date.now() })
        currentTab = tabsModel.count - 1
        switcher.open = false
        Qt.callLater(refreshCurrent)
    }

    // Apre una PAGINA INTERNA in una scheda NUOVA (non-incognito) senza
    // distruggere la scheda di partenza (task 1.4). La view nasce asincrona dal
    // Repeater: il "kind" viaggia in model.start ("internal:<kind>") e viene
    // risolto in Component.onCompleted della delegate via loadInternalStart.
    // Generico: oggi lo usano solo le Impostazioni, riusabile per
    // Cronologia/Segnalibri/Download se in futuro vorremo lo stesso comportamento.
    function openInternalInNewTab(kind, title) {
        menu.open = false
        switcher.open = false
        tabsModel.append({ priv: false, start: "internal:" + kind, murl: "", mtitle: title, grp: grpForNew(), seen: Date.now() })
        currentTab = tabsModel.count - 1
        Qt.callLater(refreshCurrent)
    }
    function loadInternalStart(view, kind) {
        if (kind === "settings") { settingsClearArm = false; loadInternal(view, "settings", settingsHtml(), "https://settings.local/") }
        else if (kind === "about") loadInternal(view, "about", aboutHtml(), "https://about.local/")
    }

    property var ctxView: null
    property string ctxLink: ""
    // testo selezionato del menù di longpress («Cerca»); vuoto = va chiesto alla pagina
    property string ctxSelText: ""
    property string ctxImg: ""
    property var ctxModel: []

    // Voci chrome.contextMenus delle estensioni (patch 0317 del motore): il motore
    // dice quali voci valgono per il punto toccato (rtmenus_query), qui si
    // disegnano nel menù e il tocco torna al motore (rtmenus_click), che manda
    // contextMenus.onClicked all'estensione. Più voci della stessa estensione
    // stanno in un sottomenù col suo nome, come in Chrome.
    property string ctxExtInfo: "{}"
    function extMenuItems(info) {
        if (typeof rtNative === "undefined" || !rtNative.extMenusAvailable()) return []
        ctxExtInfo = JSON.stringify(info)
        var l = []
        try { l = JSON.parse(rtNative.extMenuQuery(ctxExtInfo) || "[]") } catch (e) { return [] }
        // Dall'elenco piatto (figli subito dopo il padre, con «depth») all'albero:
        // una voce con figli apre un sottomenù, come in Chrome, e non manda clic.
        var radici = [], perExt = {}, ordine = []
        for (var i = 0; i < l.length; i++) {
            var v = l[i]
            if (!perExt[v.ext]) { perExt[v.ext] = { nome: v.extName, voci: [], pila: [] }; ordine.push(v.ext) }
            var g = perExt[v.ext], it
            if (v.type === "separator") it = { sep: true }
            else {
                var segno = v.type === "checkbox" ? (v.checked ? "☑ " : "☐ ")
                          : v.type === "radio" ? (v.checked ? "◉ " : "○ ") : ""
                it = { l: segno + v.title, a: "ext\t" + v.ext + "\t" + v.key, dis: !v.enabled, ext: true, sub: [] }
            }
            g.pila.length = Math.min(g.pila.length, v.depth)
            if (g.pila.length) g.pila[g.pila.length - 1].sub.push(it); else g.voci.push(it)
            if (!it.sep) g.pila.push(it)
        }
        for (var k = 0; k < ordine.length; k++) {
            var e = perExt[ordine[k]], voci = ctxTidy(e.voci)
            // come Chrome: più voci di primo livello stanno sotto il nome
            // dell'estensione, una sola va direttamente nel menù
            if (voci.length > 1) radici.push({ l: e.nome, ext: true, sub: voci })
            else radici = radici.concat(voci)
        }
        return radici
    }
    // niente separatori in testa, in coda o doppi (restano quando le voci vicine
    // non valgono per il punto toccato); lo stesso nei sottomenù
    function ctxTidy(voci) {
        var out = []
        for (var i = 0; i < voci.length; i++) {
            if (voci[i].sep && (!out.length || out[out.length - 1].sep)) continue
            if (voci[i].sub) voci[i].sub = ctxTidy(voci[i].sub)
            out.push(voci[i])
        }
        if (out.length && out[out.length - 1].sep) out.pop()
        return out
    }
    // Sottomenù: stesso riquadro, con in cima la riga che torna indietro.
    property var ctxPrev: []
    function ctxOpenSub(entry) {
        ctxPrev = ctxPrev.concat([ctxModel])
        ctxModel = [{ l: entry.l, back: true }, { sep: true }].concat(entry.sub)
    }
    function ctxBack() {
        var p = ctxPrev.slice()
        var m = p.pop()
        ctxPrev = p
        if (m) ctxModel = m
    }

    function showContext(view, req) {
        menu.open = false
        ctxView = view
        ctxLink = "" + (req.linkUrl || "")
        ctxImg  = (req.mediaType === ContextMenuRequest.MediaTypeImage) ? ("" + req.mediaUrl) : ""
        var sel = "" + (req.selectedText || "")
        ctxSelText = sel
        var editable = req.isContentEditable === true

        var items = []
        if (ctxLink !== "") {
            items.push({ l: win.t("Apri in nuova scheda", "Open in new tab"),   a: "link_newtab" })
            items.push({ l: win.t("Apri in scheda anonima", "Open in private tab"),  a: "link_private" })
            items.push({ l: win.t("Copia indirizzo link", "Copy link address"),    a: "link_copy" })
            items.push({ l: win.t("Salva link", "Save link"),              a: "link_save" })
        }
        if (ctxImg !== "") {
            if (items.length) items.push({ sep: true })
            items.push({ l: win.t("Apri immagine in nuova scheda", "Open image in new tab"), a: "img_newtab" })
            items.push({ l: win.t("Copia immagine", "Copy image"),                a: "img_copy" })
            items.push({ l: win.t("Salva immagine", "Save image"),                a: "img_save" })
        }
        if (sel !== "") {
            if (items.length) items.push({ sep: true })
            items.push({ l: win.t("Copia", "Copy"), a: "copy" })
            items.push({ l: win.t("Cerca", "Search"), a: "search" })
            if (editable) items.push({ l: win.t("Taglia", "Cut"), a: "cut" })
        }
        if (editable) {
            if (items.length) items.push({ sep: true })
            items.push({ l: win.t("Incolla", "Paste"), a: "paste" })
            items.push({ l: win.t("Seleziona tutto", "Select all"), a: "selall" })
        }
        var media = req.mediaType === ContextMenuRequest.MediaTypeImage ? "image"
                  : req.mediaType === ContextMenuRequest.MediaTypeVideo ? "video"
                  : req.mediaType === ContextMenuRequest.MediaTypeAudio ? "audio" : ""
        var ext = extMenuItems({ pageUrl: "" + view.url, linkUrl: ctxLink,
                                 srcUrl: media ? "" + req.mediaUrl : "", mediaType: media,
                                 selectionText: sel, editable: editable })
        if (ext.length) { if (items.length) items.push({ sep: true }); items = items.concat(ext) }
        if (items.length) items.push({ sep: true })
        items.push({ l: win.t("Indietro", "Back"), a: "back",    dis: !view.canGoBack })
        items.push({ l: win.t("Avanti", "Forward"),   a: "forward", dis: !view.canGoForward })
        items.push({ l: win.t("Ricarica", "Reload"), a: "reload" })
        ctxModel = items

        // req.position è relativo alla WebEngineView (che sta sotto la toolbar)
        ctxMenu.px = req.position.x
        ctxMenu.py = req.position.y + pageArea.y
        ctxMenu.touchSel = false
        ctxMenu.open = true
    }

    // menù di selezione touch (sostituisce il quick-menu "Copy | …" di Chromium)
    function showTouchSelection(view, req) {
        // Chromium ci notifica il «mostra menù» ma MAI il «nascondi»
        // (hideTouchSelectionMenu() tocca solo il menù interno di Qt): dopo un
        // tocco che congeda la selezione arriva comunque una richiesta di menù,
        // perché il touchUp precede la risposta del renderer. Quella richiesta
        // porta i limiti VECCHI, identici: è la firma che la riconosce.
        // Misurato sul POCO il 17 set: arriva ~1,6 s dopo il tocco (finestra
        // larga), e dopo un trascinamento vero i limiti cambiano sempre.
        if (Date.now() - win.touchSelKillAt < 4000
            && req.selectionBounds.x === win.touchSelLastBounds.x
            && req.selectionBounds.y === win.touchSelLastBounds.y
            && req.selectionBounds.width === win.touchSelLastBounds.width
            && req.selectionBounds.height === win.touchSelLastBounds.height) {
            win.touchSelKillAt = 0
            return
        }
        win.touchSelKillAt = 0
        win.touchSelLastBounds = Qt.rect(req.selectionBounds.x, req.selectionBounds.y,
                                         req.selectionBounds.width, req.selectionBounds.height)

        menu.open = false
        ctxView = view
        ctxLink = ""; ctxImg = ""; ctxSelText = ""
        var f = req.touchSelectionCommandFlags
        var items = []
        if (f & TouchSelectionMenuRequest.Copy)  items.push({ l: win.t("Copia", "Copy"),   a: "copy" })
        // «Cerca» col motore scelto nelle Impostazioni (richiesta utenti 21 dic):
        // c'è testo selezionato esattamente quando Chromium offre Copia
        if (f & TouchSelectionMenuRequest.Copy)  items.push({ l: win.t("Cerca", "Search"), a: "search" })
        if (f & TouchSelectionMenuRequest.Cut)   items.push({ l: win.t("Taglia", "Cut"),  a: "cut" })
        if (f & TouchSelectionMenuRequest.Paste) items.push({ l: win.t("Incolla", "Paste"), a: "paste" })
        items.push({ l: win.t("Seleziona tutto", "Select all"), a: "selall" })
        ctxModel = items
        // voci delle estensioni per la selezione: il testo selezionato va chiesto
        // alla pagina (la richiesta del menù touch non lo porta). Nella barra
        // orizzontale stanno tutte sotto «Altro», che apre il menù a elenco.
        if (typeof rtNative !== "undefined" && rtNative.extMenusAvailable()) {
            var editabile = (f & TouchSelectionMenuRequest.Paste) !== 0
            view.runJavaScript("String(window.getSelection())", function(testo) {
                if (!ctxMenu.open || !ctxMenu.touchSel || ctxView !== view || !testo) return
                var ext = win.extMenuItems({ pageUrl: "" + view.url, selectionText: "" + testo,
                                             editable: editabile })
                if (ext.length) ctxModel = ctxModel.concat([{ l: win.t("Altro", "More"), sub: ext }])
            })
        }

        // Barra orizzontale compatta (task 3.8): il vecchio elenco verticale era
        // alto 5 x 58*u e finiva spesso sopra i pallini o sulla selezione.
        // Posto: prima SOPRA la selezione (lassù i pallini non ci sono mai: stanno
        // sotto la riga), poi sotto i pallini, poi in cima o in fondo alla pagina;
        // si scarta ogni posto che copre un pallino o la sua zona di presa.
        // selectionBounds è relativo alla WebEngineView e NON comprende i pallini.
        var topOff = pageArea.y
        var barH = ctxMenu.barH, gap = 10 * u
        var sb = req.selectionBounds
        var selTop = sb.y + topOff, selBot = sb.y + sb.height + topOff
        var hs = []
        var handlesBot = selBot + win.touchHandleClearance
        for (var i = 0; i < win.touchHandles.length; i++) {
            var it = win.touchHandles[i]
            if (!it || !it.visible) continue
            var p = it.mapToItem(appRoot, 0, 0)
            hs.push({ t: p.y - 4 * u, b: p.y + it.height + win.handleGrab })
            handlesBot = Math.max(handlesBot, p.y + it.height)
        }
        var pTop = pageArea.y + 4 * u, pBot = pageArea.y + pageArea.height - 4 * u
        var cands = [selTop - gap - barH, handlesBot + gap, pTop + 4 * u, pBot - barH - 4 * u]
        var pick = -1
        for (var c = 0; c < cands.length && pick < 0; c++) {
            var y0 = cands[c], y1 = y0 + barH
            if (y0 < pTop || y1 > pBot) continue
            var hit = false
            for (var h = 0; h < hs.length; h++) if (y1 > hs[h].t && y0 < hs[h].b) hit = true
            if (!hit) pick = y0
        }
        if (pick < 0) pick = pTop + 4 * u
        ctxMenu.cx = sb.x + sb.width / 2
        ctxMenu.px = sb.x
        ctxMenu.py = pick
        ctxMenu.touchSel = true
        ctxMenu.open = true
    }

    // «Cerca» sulla selezione: scheda nuova accanto, col motore delle Impostazioni.
    // Il testo: quello del longpress se c'è, altrimenti lo si chiede alla pagina
    // (anche dentro input e textarea, che getSelection() non vede). Se la pagina
    // non risponde (iframe di un altro sito) si passa dagli appunti.
    function searchSelection(v) {
        var go = function(txt) {
            txt = ("" + (txt || "")).replace(/\s+/g, " ").trim()
            if (!txt.length) { toast.show(win.t("Nessun testo selezionato", "No text selected")); return }
            if (txt.length > 400) txt = txt.slice(0, 400)
            newTabUrl(v.priv, searchUrl(txt))
        }
        if (ctxSelText.length) { go(ctxSelText); return }
        v.runJavaScript("(function(){var a=document.activeElement;"
            + "if(a&&(a.tagName==='INPUT'||a.tagName==='TEXTAREA')&&a.selectionStart!=null&&a.selectionEnd>a.selectionStart)"
            + "return a.value.substring(a.selectionStart,a.selectionEnd);"
            + "return String(window.getSelection())})()", function(r) {
            if (r && ("" + r).trim().length) { go(r); return }
            v.triggerWebAction(WebEngineView.Copy)
            searchClipTimer.view = v
            searchClipTimer.restart()
        })
    }
    Timer {
        id: searchClipTimer
        property var view: null
        interval: 200
        onTriggered: {
            clipHelper.text = ""
            clipHelper.paste()
            var txt = ("" + clipHelper.text).replace(/\s+/g, " ").trim()
            clipHelper.text = ""
            if (!txt.length || !view) { toast.show(win.t("Nessun testo selezionato", "No text selected")); return }
            win.newTabUrl(view.priv, win.searchUrl(txt.slice(0, 400)))
        }
    }

    // ===================== MENÙ A TENDINA (<select>) =====================
    // Lo user script rtSelectMenu blocca il popup nativo e ci avvisa con una riga
    // di console; qui tiriamo su i dati e mostriamo il foglio QML. Il valore si
    // riscrive con __rtSelApply, che spara anche input/change.
    property var selView: null
    // foglio usato da QML (es. «Apri con…»): la scelta va a questa funzione
    // invece che alla pagina
    property var selDoneCb: null
    property var selModel: []
    property string selTitle: ""
    property int selCur: -1
    function openSelectMenu(view) {
        view.runJavaScript("window.__rtSelData || ''", function(res) {
            var d
            try { d = JSON.parse("" + res) } catch(e) { return }
            if (!d || !d.o || !d.o.length) return
            selView = view
            selTitle = d.t || ""
            selCur = (d.idx === undefined ? -1 : d.idx)
            selModel = d.o
            selMenu.open = true
            selList.positionViewAtIndex(Math.max(0, selCur), ListView.Center)
        })
    }
    function openChooser(title, labels, cur, cb) {
        selView = null
        selDoneCb = cb
        selTitle = title
        selCur = cur
        selModel = labels.map(function(l, i) { return { l: l, i: i } })
        selMenu.open = true
        selList.positionViewAtIndex(0, ListView.Beginning)
    }
    function selectMenuDone(i) {
        selMenu.open = false
        var cb = selDoneCb
        selDoneCb = null
        if (cb) { if (i >= 0) cb(i) }
        else if (selView) selView.runJavaScript("window.__rtSelApply && window.__rtSelApply(" + i + ")")
        selView = null
        selModel = []
    }

    // dialoghi JS (alert/confirm/prompt/beforeunload) con UI scalata
    property var jsReq: null
    function showJsDialog(req) {
        jsReq = req
        jsDlg.dtype = req.type
        jsDlg.host = ("" + req.securityOrigin).replace(/^[a-z]+:\/\//i, "").replace(/\/.*$/, "")
        jsDlg.msg = req.type === JavaScriptDialogRequest.DialogTypeBeforeUnload
            ? "Uscire da questa pagina? Le modifiche potrebbero non essere salvate."
            : ("" + req.message)
        jsDlg.input = "" + (req.defaultText || "")
        jsDlg.open = true
    }
    // stesso dialogo per una domanda nostra (es. nome di un gruppo di schede):
    // cb(testo) solo con OK
    property var jsCb: null
    function askText(title, msg, def, cb) {
        jsReq = null
        jsCb = cb
        jsDlg.dtype = JavaScriptDialogRequest.DialogTypePrompt
        jsDlg.host = title
        jsDlg.msg = msg
        jsDlg.input = def
        jsDlg.open = true
    }
    function jsDialogDone(ok) {
        jsDlg.open = false
        if (jsCb) { var cb = jsCb; jsCb = null; if (ok) cb("" + jsDlg.input); return }
        if (!jsReq) return
        if (ok) jsReq.dialogAccept(jsDlg.dtype === JavaScriptDialogRequest.DialogTypePrompt ? jsDlg.input : "")
        else jsReq.dialogReject()
        jsReq = null
    }

    // ===================== FILE PICKER (<input type=file>) =====================
    // QtWebEngine altrimenti cadrebbe sul FileDialog desktop di serie (minuscolo,
    // non scalato). Prendiamo il controllo con onFileDialogRequested e mostriamo un
    // overlay QML nativo che naviga il filesystem con FolderListModel. Versione
    // snella: gestiamo la selezione di un singolo file (apre/carica); save e
    // upload-cartella (rari nel browsing reale) vengono rifiutati.
    property var fileReq: null
    function openFilePicker(req) {
        // solo modalità "apri file": gli altri mode non hanno una UI sensata qui
        if (req.mode === FileDialogRequest.FileModeSave
                || req.mode === FileDialogRequest.FileModeUploadFolder) {
            req.dialogReject()
            return
        }
        fileReq = req
        filePicker.multi = (req.mode === FileDialogRequest.FileModeOpenMultiple)
        filePicker.chosen = []
        fileModel.showHidden = false
        fileModel.nameFilters = []
        // rileggi le memorie esterne: se la cartella non esisteva quando il modello è
        // nato, una scheda inserita dopo non genererebbe nessun avviso
        sdModel.folder = "file:///run/media"
        sdModel.folder = sdModel.base
        // riparti sempre dai Download: è la cartella di sbarco tipica degli upload
        fileModel.folder = "file:///home/defaultuser/Downloads"
        filePicker.open = true
    }
    // accetta: la selezione multipla accumula, quella singola chiude subito
    // RooTitanium 3.0: lo stesso selettore anche per l'app (es. «Aggiungi estensione»):
    // fileCb riceve l'URL file:// scelto, oppure "" se annullato
    property var fileCb: null
    // opts (facoltativo): { start: cartella iniziale, hidden: mostra le cartelle
    // nascoste, filters: nameFilters dei file } — usato da «Sfoglia…» di Widevine
    function openFilePickerFor(cb, opts) {
        opts = opts || {}
        fileReq = null
        fileCb = cb
        filePicker.multi = false
        filePicker.chosen = []
        sdModel.folder = "file:///run/media"
        sdModel.folder = sdModel.base
        fileModel.showHidden = opts.hidden === true
        fileModel.nameFilters = opts.filters || []
        fileModel.folder = opts.start || "file:///home/defaultuser/Downloads"
        filePicker.open = true
    }
    function filePickerPick(url) {
        if (fileCb) { var cb = fileCb; fileCb = null; filePicker.open = false; cb("" + url); return }
        if (!fileReq) { filePicker.open = false; return }
        if (filePicker.multi) {
            var a = filePicker.chosen.slice()
            var s = "" + url, i = a.indexOf(s)
            if (i >= 0) a.splice(i, 1); else a.push(s)
            filePicker.chosen = a
        } else {
            fileReq.dialogAccept(["" + url])   // file:// URL: QtWebEngine lo converte in path locale
            fileReq = null
            filePicker.open = false
        }
    }
    function filePickerConfirm() {   // solo modalità multipla
        if (!fileReq) { filePicker.open = false; return }
        if (filePicker.chosen.length > 0) fileReq.dialogAccept(filePicker.chosen)
        else fileReq.dialogReject()
        fileReq = null
        filePicker.open = false
    }
    function filePickerCancel() {
        if (fileCb) { var cb = fileCb; fileCb = null; cb("") }
        if (fileReq) { fileReq.dialogReject(); fileReq = null }
        filePicker.open = false
    }
    // ===================== ESTENSIONI (RooTitanium 3.0, task #1) =====================
    // Estensioni di Chrome (solo Manifest V3) sul profilo normale; in incognito Qt non le
    // supporta. Il motore 0313/0314 fornisce le API (declarativeNetRequest, scripting, tabs,
    // action, permissions…). Qui: elenco, acceso/spento, aggiungi da .zip, rimuovi, popup.
    // - Qt cerca le installate quando nasce il profilo, ma il profilo QML nasce in memoria
    //   (percorso vuoto): le carichiamo noi da installPath (extDirModel).
    // - Qt le carica SEMPRE spente: quali accendere lo ricordiamo noi (kv "ext_on").
    // - Mai copie nella home: Qt installa nella cartella del profilo (~/.rootitanium/Extensions).
    property var extMgr: null
    readonly property color extDanger: uiDark ? "#f28b82" : "#c5221f"
    property var extList: []              // [{id, name, desc, on, popup, err, info}]
    property var extOn: []                // id accesi dall'utente
    readonly property var extBuiltin: ["mhjfbmdgcfjbbpaeojofohoefgiehjai",   // visore PDF di Chromium
                                       "nkeimhogjdpnpccoofpliimaahmaaome"]   // Google Hangouts (componente di Qt)
    function extInit(profile) {
        var em = profile.extensionManager
        if (!em) return                      // motore senza API estensioni
        extMgr = em
        try { extOn = JSON.parse(kvGet("ext_on", "[]")) } catch (e) { extOn = [] }
        em.loadFinished.connect(function(e) {
            if (e.error) console.log("[ext] caricamento fallito: " + e.path + " → " + e.error)
            if (e.isLoaded && !e.isEnabled && extOn.indexOf(e.id) >= 0) em.setExtensionEnabled(e, true)
            if (extPending > 0) { extPending--; extStall.restart() }
            // 3.6.1: estensione ricaricata (chrome.runtime.reload, patch 0330) col suo pannello
            // aperto: la pagina ha perso il contesto (Extension context invalidated) e in
            // Chrome il popup si chiude. Lo stesso qui
            if (extPopupBox.open && e.id && ("" + extPopupBox.url).indexOf("chrome-extension://" + e.id + "/") === 0)
                extPopupBox.open = false
            extRefresh()
        })
        em.installFinished.connect(function(e) {
            // lo zip temporaneo (da .crx o dal Web Store) non serve più: è già scompattato
            for (var z = 0; z < extTmpZips.length; z++) rtNative.removeFile(extTmpZips[z])
            extTmpZips = []
            if (e.error) {
                toast.show(win.t("Estensione non aggiunta: ", "Extension not added: ") + e.error)
            } else {
                extSetOn(e.id, true)          // appena aggiunta = accesa
                if (e.isLoaded && !e.isEnabled) em.setExtensionEnabled(e, true)
                toast.show(win.t("Estensione aggiunta: ", "Extension added: ") + e.name)
            }
            extRefresh()
        })
        em.uninstallFinished.connect(function(e) {
            if (e.error) toast.show(win.t("Non rimossa: ", "Not removed: ") + e.error)
            else extSetOn(e.id, false)
            extRefresh()
        })
        // le installate: installPath è valido solo quando il profilo è passato su disco
        // (all'avvio è vuoto → "file://" diventerebbe la cartella corrente!)
        extPathTimer.tries = 0
        extPathTimer.start()
        extRefresh()
    }
    function extTryScan() {
        var p = extMgr ? "" + extMgr.installPath : ""
        if (p.charAt(0) === "/" && p.indexOf("/.rootitanium") >= 0) {
            extPathTimer.stop()
            extScanDir = p
            extDirModel.folder = "file://" + p
        } else if (++extPathTimer.tries > 40) {
            extPathTimer.stop()
            console.log("[ext] installPath non valido: '" + p + "'")
        }
    }
    property bool extScanned: false
    // Accendere un'estensione mentre la prima pagina sta partendo puo' bloccarla
    // (loading per sempre, avanzamento 0) o annullarla (ERR_ABORTED al primo redirect:
    // google.it → google.com). Misurato sul POCO il 20 dic 2026: senza estensioni non
    // succede. Finche' si caricano (circa 5 s all'avvio) la pagina si rilancia.
    property int extPending: 0            // estensioni installate ancora da caricare
    property bool extStarting: false      // dalla scansione a poco dopo l'ultima accensione
    Timer {
        id: extStall
        interval: 1000
        onTriggered: {
            var v = win.currentView
            if (v && v.loading && v.localPage === "" && v.loadProgress < 20 && v.startNav !== "")
                win.extRelaunch(v)
            if (win.extPending <= 0) win.extStarting = false
        }
    }
    // un attimo di attesa: se l'annullamento era un download, un rifiuto nostro o
    // una navigazione nuova, startNav e' gia' stato azzerato o la pagina riparte da se'
    Timer {
        id: extAbort
        property var view: null
        interval: 300
        onTriggered: { if (view && !view.loading) win.extRelaunch(view); view = null }
    }
    function extRelaunch(v) {
        if (!v || v.startNav === "" || v.startTries >= 3) return
        v.startTries++
        var u = v.startNav
        console.warn("[rt] pagina ferma durante l'avvio delle estensioni: la rilancio")
        v.relaunching = true
        v.stop()
        v.relaunching = false
        v.url = u
    }
    property string extScanDir: ""
    function extLoadInstalled() {
        if (!extMgr || extScanned) return
        extScanned = true                     // solo all'avvio: le nuove le carica l'installer
        var loaded = extMgr.extensions.map(function(e) { return "" + e.path })
        for (var i = 0; i < extDirModel.count; i++) {
            var dir = "" + extDirModel.get(i, "filePath")
            if (loaded.indexOf(dir) < 0) { extPending++; extStarting = true; extMgr.loadExtension(dir) }
        }
    }
    function extSetOn(id, on) {
        var l = extOn.filter(function(x) { return x !== id })
        if (on) l.push(id)
        extOn = l
        kvSet("ext_on", JSON.stringify(l))
    }
    function extRefresh() {
        if (!extMgr) { extList = []; return }
        var out = []
        var l = extMgr.extensions
        for (var i = 0; i < l.length; i++) {
            var e = l[i]
            if (extBuiltin.indexOf(e.id) >= 0) continue
            // us: «Consenti script utente» (chrome.userScripts, patch 0322): -1 = non pertinente
            var us = -1
            try { if (typeof extMgr.userScriptsState === "function") us = extMgr.userScriptsState(e) } catch(err) {}
            // kw: parola chiave nella barra degli indirizzi (chrome.omnibox, patch 0323), "" se nessuna
            var kw = ""
            try { if (typeof extMgr.omniboxKeyword === "function") kw = ("" + extMgr.omniboxKeyword(e)).toLowerCase() } catch(err) {}
            out.push({ id: e.id, name: e.name, desc: e.description, on: e.isEnabled,
                       popup: "" + e.actionPopupUrl, err: e.error, info: e, us: us, kw: kw })
        }
        out.sort(function(a, b) { return a.name.localeCompare(b.name) })
        extList = out
    }
    function extToggle(x) {
        if (!extMgr) return
        extMgr.setExtensionEnabled(x.info, !x.on)
        extSetOn(x.id, !x.on)
        extRefresh()
    }
    // come Chrome: le estensioni con userScripts (Tampermonkey…) eseguono gli script solo se
    // l'utente lo consente per quell'estensione; spento di default
    function extToggleUserScripts(x) {
        if (!extMgr || x.us < 0) return
        extMgr.setUserScriptsAllowed(x.info, x.us !== 1)
        extRefresh()
        if (x.us !== 1)
            toast.show(win.t("Script utente consentiti per ", "User scripts allowed for ") + x.name)
    }
    // chrome.omnibox (patch 0323): «parola chiave + spazio + testo» nella barra degli indirizzi
    // (es. «ddg gatti» con DuckDuckGo) passa il testo all'estensione accesa che ha dichiarato quella
    // parola chiave, invece di cercarlo: decide lei (DuckDuckGo apre i suoi risultati nella scheda
    // corrente). Come Chrome: maiuscole indifferenti, la sola parola chiave senza testo resta una
    // ricerca normale. Nelle schede anonime no: lì le estensioni non girano.
    function extOmnibox(t) {
        if (!extMgr || currentPrivate || typeof extMgr.omniboxInputEntered !== "function") return false
        var m = t.match(/^(\S+)\s+([\s\S]+)$/)
        if (!m) return false
        var kw = m[1].toLowerCase()
        for (var i = 0; i < extList.length; i++) {
            var x = extList[i]
            if (x.on && x.kw && x.kw === kw) return extMgr.omniboxInputEntered(x.info, m[2])
        }
        return false
    }
    function extOpenSheet() {
        extRefresh()
        extSheetBox.open = true
    }
    function extAdd() {
        extSheetBox.open = false
        openFilePickerFor(function(url) {
            if (!url) { extSheetBox.open = true; return }
            var path = decodeURIComponent(url.replace(/^file:\/\//, ""))
            if (!/\.(zip|crx)$/i.test(path)) {
                toast.show(win.t("Scegli il file .zip o .crx dell'estensione (Manifest V3)",
                                 "Choose the extension's .zip or .crx file (Manifest V3)"))
                extSheetBox.open = true; return
            }
            // il motore installa solo .zip: del .crx si tiene lo zip che ha dentro
            if (/\.crx$/i.test(path)) {
                var zip = rtNative.crxToZip(path)
                if (!zip) {
                    toast.show(win.t("Questo .crx non è leggibile", "This .crx can't be read"))
                    extSheetBox.open = true; return
                }
                extTmpZips = extTmpZips.concat([zip])
                path = zip
            }
            extMgr.installExtension(path)
            extSheetBox.open = true
        })
    }
    // Chrome Web Store: dal link della pagina di un'estensione (o dal solo ID)
    property var extTmpZips: []           // zip temporanei da cancellare a installazione finita
    property bool extFetching: false
    readonly property string extStoreUrl: "https://chromewebstore.google.com/category/extensions"
    function extStoreId(s) {
        var m = ("" + s).match(/(?:^|[\/=])([a-p]{32})(?:[\/?#&]|$)/)
        return m ? m[1] : ""
    }
    function extFromStore(s) {
        if (!extMgr) return
        var id = extStoreId(s)
        if (!id) {
            toast.show(win.t("Non trovo l'ID dell'estensione in questo link", "No extension ID found in this link"))
            return
        }
        if (extFetching) return
        extFetching = true
        toast.show(win.t("Scarico l'estensione dal Chrome Web Store…", "Downloading the extension from the Chrome Web Store…"))
        rtNative.fetchStoreExtension(id)
    }
    function extOpenStore() {
        extSheetBox.open = false
        // come dice la riga: lo store si apre in Versione desktop (resta accesa,
        // si spegne dal menù come sempre)
        if (!desktopMode) setDesktop(true)
        newTabUrl(false, extStoreUrl)
    }
    Connections {
        target: typeof rtNative !== "undefined" ? rtNative : null
        ignoreUnknownSignals: true
        function onStoreExtensionFetched(id, ok, zip, err) {
            win.extFetching = false
            if (!ok) { toast.show(win.t("Download non riuscito: ", "Download failed: ") + err); return }
            win.extTmpZips = win.extTmpZips.concat([zip])
            win.extMgr.installExtension(zip)
        }
    }
    function extRemove(x) {
        if (!extMgr) return
        if (x.info.isInstalled) extMgr.uninstallExtension(x.info)
        else { extMgr.unloadExtension(x.info); extSetOn(x.id, false); extRefresh() }
    }
    function extOpenPopup(x) {
        if (!x.on) { toast.show(win.t("Prima accendi l'estensione", "Turn the extension on first")); return }
        if (!x.popup || x.popup === "") {
            toast.show(win.t("Questa estensione non ha un pannello", "This extension has no panel")); return
        }
        extSheetBox.open = false
        extPopupBox.title = x.name
        extPopupBox.url = x.popup
        extPopupBox.open = true
    }

    function fmtFileSize(b) {
        if (b < 1024) return b + " B"
        if (b < 1048576) return Math.round(b / 1024) + " KB"
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " MB"
        return (b / 1073741824).toFixed(1) + " GB"
    }

    // ===================== MODALITÀ LETTURA (Readability.js) =====================
    // DOM Distiller di Chromium non è compilato in QtWebEngine → iniettiamo
    // Readability.js (Mozilla, Apache-2.0, bundled accanto a test.qml) via
    // runJavaScript e rendiamo l'articolo in una pagina interna reader.local.
    // Uscita = goBack() (la loadHtml è un'entry di history, l'articolo resta in
    // cache con lo scroll); il corpo A−/A+ cambia font-size live senza reload.
    property int cfgReaderPx: 19
    property var readerArt: null          // { t: titolo, b: byline, s: siteName, c: HTML }
    property string readerUrl: ""
    property string readabilitySrc: ""    // sorgente Readability.js, letta una volta
    function loadReadability(cb) {
        if (readabilitySrc.length) { cb(true); return }
        var xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("Readability.js"))
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.responseText && xhr.responseText.length > 1000) { readabilitySrc = xhr.responseText; cb(true) }
            else cb(false)
        }
        xhr.send()
    }
    function openReaderMode() {
        var v = currentView
        if (!v) return
        var u = "" + v.url
        if (v.localPage !== "" || !/^https?:\/\//i.test(u) || /^https?:\/\/[^\/]*\.local(\/|$)/i.test(u)) {
            toast.show(t("Modalità Lettura non disponibile qui", "Reader Mode not available here"))
            return
        }
        loadReadability(function(ok) {
            if (!ok) { toast.show(win.t("Readability.js non trovato nel bundle", "Readability.js missing from bundle")); return }
            // tutto in un'unica IIFE: Readability resta locale, niente globali sporcati
            var js = "(function(){try{" + win.readabilitySrc
                   + "\nvar a=new Readability(document.cloneNode(true),{}).parse();"
                   + "if(!a||!a.content)return '';"
                   + "return JSON.stringify({t:a.title||'',b:a.byline||'',s:a.siteName||'',c:a.content})"
                   + "}catch(e){return ''}})()"
            v.runJavaScript(js, function(res) {
                var art = null
                try { art = JSON.parse(res) } catch(e) {}
                if (!art || !art.c) {
                    toast.show(win.t("Nessun articolo leggibile in questa pagina", "No readable article on this page"))
                    return
                }
                win.readerArt = art
                win.readerUrl = u
                win.loadInternal(v, "reader", win.readerHtml(), "https://reader.local/")
            })
        })
    }
    // ===================== TRADUCI PAGINA (Bergamot, sul telefono) =====================
    // Traduzione LOCALE con i modelli di Firefox Translations (Mozilla, MPL-2.0):
    // il testo della pagina non esce dal telefono. Pezzi:
    //  - registro dei modelli di Mozilla (models.json), letto una volta per sessione;
    //  - modelli (26 MB per direzione) scaricati da rtNative alla prima traduzione,
    //    nella cartella dati dell'app;
    //  - motore in una WebEngineView NASCOSTA su rtres://translator/engine.html
    //    (trEngineLoader), mai dentro i siti;
    //  - nella pagina solo raccolta e sostituzione dei nodi di testo, uno per uno
    //    (Bergamot in modalità HTML sposta i tag: misurato sul PC il 29 nov).
    // Tutti i modelli passano dall'inglese: it→de = it→en + en→de.
    readonly property string trRegistryUrl: "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json"
    readonly property var trLangs: [
        ["it", "Italiano"], ["en", "English"], ["de", "Deutsch"], ["fr", "Français"],
        ["es", "Español"], ["pt", "Português"], ["nl", "Nederlands"], ["pl", "Polski"],
        ["cs", "Čeština"], ["sk", "Slovenčina"], ["sl", "Slovenščina"], ["hr", "Hrvatski"],
        ["ro", "Română"], ["hu", "Magyar"], ["el", "Ελληνικά"], ["bg", "Български"],
        ["ru", "Русский"], ["uk", "Українська"], ["sv", "Svenska"], ["da", "Dansk"],
        ["nb", "Norsk bokmål"], ["fi", "Suomi"], ["et", "Eesti"], ["lt", "Lietuvių"],
        ["lv", "Latviešu"], ["ca", "Català"], ["tr", "Türkçe"], ["ar", "العربية"],
        ["he", "עברית"], ["fa", "فارسی"], ["hi", "हिन्दी"], ["id", "Bahasa Indonesia"],
        ["vi", "Tiếng Việt"], ["th", "ไทย"], ["ja", "日本語"], ["ko", "한국어"],
        ["zh", "中文（简体）"]
    ]
    property var trReg: null            // models.json di Mozilla
    property bool trBusy: false
    // generazione della traduzione in corso: cambiata pagina, il lavoro vecchio si
    // abbandona subito e le sue risposte in ritardo non toccano più niente
    property int trGen: 0
    property var trBusyView: null
    property bool trEngineReady: false
    property int trSeq: 0
    property var trPend: ({})           // id richiesta → callback
    property var trCoda: []             // richieste arrivate prima che il motore fosse pronto
    property var trDl: ({})             // "coppia/file" → callback dello scaricamento

    function trLangName(c) {
        for (var i = 0; i < trLangs.length; i++) if (trLangs[i][0] === c) return trLangs[i][1]
        return c
    }
    // lingua di arrivo: quella scelta nelle Impostazioni, altrimenti quella di sistema
    function trTarget() {
        if (cfgTrLang) return cfgTrLang
        var s = ("" + Qt.locale().name).split("_")[0].toLowerCase()
        for (var i = 0; i < trLangs.length; i++) if (trLangs[i][0] === s) return s
        return "en"
    }
    function trRegistry(cb) {
        if (trReg) { cb(true); return }
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return
            try { trReg = JSON.parse(x.responseText).models; cb(true) } catch (e) { cb(false) }
        }
        x.open("GET", trRegistryUrl); x.send()
    }
    // la variante pubblicata per Android se c'è (più leggera), altrimenti una «Release»
    function trPick(pair) {
        var vs = (trReg && trReg[pair]) || [], best = null
        for (var i = 0; i < vs.length; i++) {
            var st = "" + (vs[i].releaseStatus || "")
            if (st.indexOf("Release") !== 0) continue
            if (st.indexOf("Android") >= 0) { best = vs[i]; break }
            if (!best || st === "Release") best = vs[i]
        }
        if (!best) return null
        var base = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/"
        var f = best.files, files = [], vocabs = []
        files.push([base + f.model.path, "model.bin.gz"])
        files.push([base + f.lexicalShortlist.path, "lex.bin.gz"])
        if (f.vocab) { files.push([base + f.vocab.path, "vocab.spm.gz"]); vocabs.push("vocab.spm.gz") }
        else {
            files.push([base + f.srcVocab.path, "srcvocab.spm.gz"]); vocabs.push("srcvocab.spm.gz")
            files.push([base + f.trgVocab.path, "trgvocab.spm.gz"]); vocabs.push("trgvocab.spm.gz")
        }
        return { pair: pair, hash: f.model.uncompressedHash || "", files: files, vocabs: vocabs,
                 mb: Math.round((f.model.uncompressedSize || 0) / 1e6) }
    }
    // scarica i file mancanti (o tutti, se Mozilla ha pubblicato un modello nuovo)
    function trEnsureModels(specs, cb) {
        var todo = []
        specs.forEach(function(s) {
            var nuovo = kvGet("tr_hash_" + s.pair, "") !== s.hash
            s.files.forEach(function(fl) {
                if (nuovo || !rtNative.translationFileExists(s.pair, fl[1])) todo.push([s, fl[0], fl[1]])
            })
        })
        if (!todo.length) { cb(true, ""); return }
        var nomi = specs.filter(function(s) { return todo.some(function(t) { return t[0] === s }) })
                        .map(function(s) { return s.pair.replace("-", "→") }).join(", ")
        toast.show(win.t("Scarico il traduttore " + nomi + " (una volta sola, ~26 MB per direzione)…",
                         "Downloading the translator " + nomi + " (once, ~26 MB per direction)…"))
        function passo(i) {
            if (i >= todo.length) {
                specs.forEach(function(s) { kvSet("tr_hash_" + s.pair, s.hash) })
                cb(true, ""); return
            }
            var t = todo[i]
            var d = trDl; d[t[0].pair + "/" + t[2]] = function(ok, err) {
                if (!ok) { rtNative.removeTranslationPair(t[0].pair); kvSet("tr_hash_" + t[0].pair, ""); cb(false, err); return }
                passo(i + 1)
            }
            trDl = d
            rtNative.fetchTranslationFile(t[1], t[0].pair, t[2])
        }
        passo(0)
    }
    // richiesta al motore nascosto (lo crea alla prima)
    function trEngine(req, cb) {
        req.id = ++trSeq
        var p = trPend; p[req.id] = cb; trPend = p
        trSpegni.restart()
        if (!trEngineReady) {
            var c = trCoda; c.push(req); trCoda = c
            trEngineLoader.active = true
            return
        }
        trEngineLoader.item.runJavaScript("rtTr.req(" + JSON.stringify(req) + ")")
    }
    function trEngineMsg(m) {
        var o = null
        try { o = JSON.parse(m) } catch (e) { return }
        if (o.ev === "pronto") {
            trEngineReady = true
            var c = trCoda; trCoda = []
            c.forEach(function(r) { trEngineLoader.item.runJavaScript("rtTr.req(" + JSON.stringify(r) + ")") })
            return
        }
        if (o.ev === "worker-error") { console.warn("[tr] worker: " + o.msg); return }
        trSpegni.restart()
        var cb = trPend[o.id]
        if (!cb) return
        var p = trPend; delete p[o.id]; trPend = p
        cb(o)
    }

    // --- lato pagina: raccolta, blocchi, sostituzione, ripristino ---
    // Nodi visibili per primi, poi quelli sotto, poi quelli sopra: chi legge vede
    // tradotto subito lo schermo che ha davanti.
    property string trLinguaSrc: ""      // bergamot/lingua.js, letto una volta
    property string trPaginaSrc: ""      // bergamot/pagina.js (raccolta per blocchi, sostituzione, ripristino)
    function trLoadLingua(cb) {
        if (trLinguaSrc.length && trPaginaSrc.length) { cb(); return }
        function leggi(nome, segno, ripiego, fatto) {
            var x = new XMLHttpRequest()
            x.open("GET", Qt.resolvedUrl("bergamot/" + nome))
            x.onreadystatechange = function() {
                if (x.readyState !== XMLHttpRequest.DONE) return
                fatto((x.responseText && x.responseText.indexOf(segno) >= 0) ? x.responseText : ripiego)
            }
            x.send()
        }
        // senza lingua.js si traduce lo stesso, fidandosi di <html lang>
        leggi("lingua.js", "function rtLingua", "function rtLingua(){return ''}", function(t) {
            trLinguaSrc = t
            leggi("pagina.js", "__rtTrLib", "", function(t2) { trPaginaSrc = t2; cb() })
        })
    }
    // La parte dentro la pagina sta in bergamot/pagina.js (window.__rtTrLib): si traduce
    // un blocco intero alla volta (paragrafo, voce, titolo) in modalità HTML, perché nodo
    // per nodo le frasi si spezzavano ai link e la traduzione veniva male.
    function trCollectJs() { return "(function(){" + trLinguaSrc + "\n" + trPaginaSrc + "\n"
        + "return window.__rtTrLib?window.__rtTrLib.collect(typeof rtLingua==='function'?rtLingua:null):'{}';})()" }
    function trBatchJs(i) { return "window.__rtTrLib?window.__rtTrLib.batch(" + i + ",12,2000):'[]'" }
    function trApplyJs(i, texts) { return "window.__rtTrLib&&window.__rtTrLib.apply(" + i + "," + JSON.stringify(texts) + ")" }
    readonly property string trRestoreJs: "window.__rtTrLib&&window.__rtTrLib.restore()"

    function translatePage() {
        var v = currentView
        if (!v || v.localPage) { toast.show(win.t("Qui non c'è niente da tradurre", "Nothing to translate here")); return }
        if (v.rtTranslated) {
            v.rtTranslated = false
            v.runJavaScript(trRestoreJs)
            toast.show(win.t("Pagina originale", "Original page"))
            return
        }
        if (trBusy) { toast.show(win.t("Sto già traducendo una pagina", "Already translating a page")); return }
        if (typeof rtNative === "undefined" || !rtNative.fetchTranslationFile) {
            toast.show(win.t("Traduzione non disponibile in questa versione", "Translation not available in this version")); return
        }
        trBusy = true
        var gen = ++trGen
        trBusyView = v
        var url0 = "" + v.url
        trLoadLingua(function() { v.runJavaScript(trCollectJs(), function(res) {
            var info = {}
            try { info = JSON.parse(res || "{}") } catch (e) {}
            if (!info.n) { trBusy = false; toast.show(win.t("Nessun testo da tradurre", "No text to translate")); return }
            var tgt = trTarget()
            // lingua dichiarata dalla pagina (<html lang>); se manca la si riconosce
            // dal testo, e il testo vince anche su un «en» messo per abitudine
            // dal modello del sito. Senza indizi si prova dall'inglese.
            var src = info.lang
            if (!src) src = info.det || "en"
            else if (src === "en" && info.det && info.det !== "en") src = info.det
            if (src === "nn" || src === "no") src = "nb"
            if (src === tgt) {
                trBusy = false; v.runJavaScript(trRestoreJs)
                toast.show(win.t("La pagina è già in " + trLangName(tgt), "The page is already in " + trLangName(tgt)))
                return
            }
            trRegistry(function(ok) {
                if (!ok) { trBusy = false; toast.show(win.t("Elenco dei traduttori non raggiungibile: serve la rete la prima volta", "Translator list unreachable: a connection is needed the first time")); return }
                var pairs = []
                if (src !== "en") pairs.push(src + "-en")
                if (tgt !== "en") pairs.push("en-" + tgt)
                var specs = pairs.map(trPick)
                if (specs.some(function(s) { return !s })) {
                    trBusy = false
                    toast.show(win.t("Traduzione " + trLangName(src) + " → " + trLangName(tgt) + " non disponibile",
                                     "Translation " + trLangName(src) + " → " + trLangName(tgt) + " not available"))
                    return
                }
                trEnsureModels(specs, function(ok2, err) {
                    if (!ok2) { trBusy = false; toast.show(win.t("Scaricamento del traduttore non riuscito: ", "Translator download failed: ") + err); return }
                    // cambiata pagina mentre si preparava (raccolta, scaricamento): niente da fare
                    if (gen !== trGen || ("" + v.url) !== url0) { if (gen === trGen) trBusy = false; return }
                    v.rtTranslated = true
                    toast.show(win.t("Traduco la pagina (" + trLangName(src) + " → " + trLangName(tgt) + ")…",
                                     "Translating the page (" + trLangName(src) + " → " + trLangName(tgt) + ")…"))
                    trRun(v, specs.map(function(s) { return { pair: s.pair, hash: s.hash, vocabs: s.vocabs } }), 0, info.n, gen)
                })
            })
        }) })
    }
    function trRun(v, pairs, i, n, gen) {
        if (gen !== trGen) return
        try { if (!v || !v.rtTranslated || i >= n) { trBusy = false; return } } catch (e) { trBusy = false; return }
        v.runJavaScript(trBatchJs(i), function(res) {
            if (gen !== trGen) return
            var texts = []
            try { texts = JSON.parse(res || "[]") } catch (e) {}
            if (!texts.length) { trBusy = false; return }
            trEngine({ op: "translate", html: true, pairs: pairs, texts: texts }, function(r) {
                if (gen !== trGen) return
                if (!r.ok) {
                    trBusy = false
                    toast.show(win.t("Traduzione interrotta: ", "Translation stopped: ") + r.err)
                    return
                }
                try {
                    if (!v.rtTranslated) { trBusy = false; return }
                    v.runJavaScript(trApplyJs(i, r.out.texts))
                } catch (e) { trBusy = false; return }
                trRun(v, pairs, i + texts.length, n, gen)
            })
        })
    }

    function readerHtml() {
        var a = readerArt || { t: "", b: "", s: "", c: "" }
        var host = ("" + readerUrl).replace(/^[a-z]+:\/\//i, "").replace(/\/.*$/, "")
        var sub = [a.b, a.s || host].filter(function(x){ return x && x.length }).join(" · ")
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${htmlEsc(a.t || host)}</title><style>${win.themeVars()}
html{font-size:${cfgReaderPx}px}
body{margin:0;background:var(--bg);color:var(--fg);font-family:serif;line-height:1.65}
.bar{position:sticky;top:0;z-index:9;background:var(--card);border-bottom:1px solid var(--line);display:flex;align-items:center;gap:8px;padding:9px 12px;font-family:sans-serif}
.bar .host{flex:1;color:var(--muted);font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;text-align:center}
.bar a{display:inline-block;min-width:40px;padding:7px 10px;border-radius:20px;background:var(--pill);color:var(--fg);text-decoration:none;font-size:16px;text-align:center}
article{padding:16px 20px 48px;max-width:42em;margin:0 auto;font-size:1rem;overflow-wrap:break-word}
article h1.rtitle{font-size:1.5em;line-height:1.25;margin:.4em 0 .2em}
.rbyline{color:var(--muted);font-family:sans-serif;font-size:.78em;margin:0 0 1.6em}
article img,article video,article iframe{max-width:100%;height:auto}
article figure{margin:1.2em 0}article figcaption{color:var(--muted);font-size:.82em;font-family:sans-serif}
article a{color:var(--link)}
article pre{overflow-x:auto;background:var(--card);padding:10px 12px;border-radius:8px;font-size:.82em}
article code{background:var(--card);border-radius:4px;padding:1px 4px;font-size:.9em}
article blockquote{border-left:3px solid var(--line);margin:1em 0;padding-left:1em;color:var(--fg2)}
article table{display:block;overflow-x:auto;border-collapse:collapse;font-size:.9em}
article td,article th{border:1px solid var(--line);padding:4px 8px}
article hr{border:none;border-top:1px solid var(--line)}
</style></head><body>
<div class="bar"><a href="https://reader.local/font?d=dn">A−</a><a href="https://reader.local/font?d=up">A+</a><span class="host">${htmlEsc(host)}</span><a href="https://reader.local/close">✕</a></div>
<article><h1 class="rtitle">${htmlEsc(a.t || host)}</h1>${sub.length ? '<p class="rbyline">' + htmlEsc(sub) + '</p>' : ''}
${a.c}
</article></body></html>`
    }

    // menù longpress della barra indirizzi (TextInput QML, non WebEngine)
    function showUrlbarMenu() {
        menu.open = false
        ctxView = null
        ctxModel = [
            { l: win.t("Seleziona tutto", "Select all"), a: "ub_selall" },
            { l: win.t("Copia", "Copy"),           a: "ub_copy",  dis: urlbar.text.length === 0 },
            { l: win.t("Incolla", "Paste"),         a: "ub_paste", dis: !urlbar.canPaste }
        ]
        ctxMenu.px = 60 * u
        ctxMenu.py = win.cfgBarBottom ? toolbar.y - (ctxModel.length * 58 * u + 16 * u) - 4 * u
                                      : toolbar.height + 4 * u
        ctxMenu.touchSel = false
        ctxMenu.open = true
    }

    function ctxAction(a) {
        ctxMenu.open = false
        if (a === "ub_selall") { urlbar.forceActiveFocus(); urlbar.selectAll(); return }
        if (a === "ub_copy")   { if (urlbar.selectedText.length === 0) urlbar.selectAll(); urlbar.copy(); toast.show(win.t("Copiato negli appunti", "Copied to clipboard")); return }
        if (a === "ub_paste")  { urlbar.forceActiveFocus(); urlbar.paste(); return }
        if (/^(tab|grp)_/.test(a) && stripAction(a)) return
        if (a.indexOf("ext\t") === 0) {
            var parti = a.split("\t")
            rtNative.extMenuClick(parti[1], parti[2], ctxExtInfo)
            return
        }
        var v = ctxView
        if (!v) return
        if (a === "link_newtab")      newTabUrl(false, ctxLink)
        else if (a === "link_private") newTabUrl(true, ctxLink)
        else if (a === "link_copy")   { clipHelper.text = ctxLink; clipHelper.selectAll(); clipHelper.copy(); toast.show(win.t("Link copiato negli appunti", "Link copied to clipboard")) }
        else if (a === "link_save")   v.triggerWebAction(WebEngineView.DownloadLinkToDisk)
        else if (a === "img_newtab")  newTabUrl(v.priv, ctxImg)
        else if (a === "img_copy")    v.triggerWebAction(WebEngineView.CopyImageToClipboard)
        else if (a === "img_save")    v.triggerWebAction(WebEngineView.DownloadImageToDisk)
        else if (a === "copy")        v.triggerWebAction(WebEngineView.Copy)
        else if (a === "search")      searchSelection(v)
        else if (a === "cut")         v.triggerWebAction(WebEngineView.Cut)
        else if (a === "paste")       v.triggerWebAction(WebEngineView.Paste)
        else if (a === "selall")      v.triggerWebAction(WebEngineView.SelectAll)
        else if (a === "back")        v.goBack()
        else if (a === "forward")     v.goForward()
        else if (a === "reload")      v.reload()
    }

    // profilo NORMALE: persistente (cookie/login/cronologia salvati su disco).
    // ⚠️ CAUSA del bug #5 "cookie non conservati": in QML il profilo nasce
    // off-the-record e storageName da solo NON lo commuta (ProfileAdapter:
    // setStorageName non tocca m_offTheRecord, verificato nei sorgenti 6.8.3)
    // → senza offTheRecord:false esplicito su disco esisteva solo OffTheRecord/
    WebEngineProfile {
        id: normalProfile
        storageName: "rootitanium"
        // NB: all'avvio QML applica offTheRecord prima di storageName → nel log
        // compare "Storage name is empty…" seguito da "Switching to disk-based
        // behavior": è il fallback previsto dal setter (SingleShotConnection su
        // storageNameChanged), benigno
        offTheRecord: false
        persistentStoragePath: "/home/defaultuser/.rootitanium"
        // toggle Impostazioni→Privacy (#5): OFF = cookie di sessione, spariscono
        // alla chiusura; il cambio vale da subito, non serve riavviare
        persistentCookiesPolicy: win.cfgCookies ? WebEngineProfile.AllowPersistentCookies
                                                : WebEngineProfile.NoPersistentCookies
        // permessi (#4 sezione Permessi): decisioni consenti/blocca salvate su
        // disco così sopravvivono al riavvio (REV 6,8). listAllPermissions()
        // alimenta la pagina di gestione permissions.local
        persistentPermissionsPolicy: WebEngineProfile.StoreOnDisk
        // Web Push dei siti via UnifiedPush/Foghorn (task 2.8 #0). rtPushReady =
        // il motore ha il ponte: senza, Chromium userebbe i server Google
        isPushServiceEnabled: typeof rtPushReady !== "undefined" && rtPushReady === true && win.cfgPushSites
        httpUserAgent: win.firefoxMode ? win.uaFirefox : (win.desktopMode ? win.uaDesktop : win.chosenUA())
        // senza, l'header Accept-Language MANCAVA del tutto (nessun browser
        // vero fa così: altro segnale bot per #7); pilota anche navigator.languages
        httpAcceptLanguage: win.acceptLang
        onDownloadRequested: function(download) {
            // un link che diventa download annulla la pagina: non e' un guasto da rilanciare
            if (win.currentView) win.currentView.startNav = ""
            win.handleDownload(download, false)
        }
        // installa (dal C++) l'interceptor header Sec-CH-UA. QQuickWebEngineProfile
        // espone setUrlRequestInterceptor come metodo C++ pubblico → rtNative lo
        // chiama passando questo profilo (non è raggiungibile da QML puro).
        Component.onCompleted: { rtNative.setupProfile(this); win.extInit(this) }
    }
    // profilo INCOGNITO: niente storageName → off-the-record (in memoria, isolato dal normale)
    WebEngineProfile {
        id: incognitoProfile
        // incognito: permessi solo in memoria, nessuna traccia su disco
        persistentPermissionsPolicy: WebEngineProfile.StoreInMemory
        httpUserAgent: win.firefoxMode ? win.uaFirefox : (win.desktopMode ? win.uaDesktop : win.chosenUA())
        httpAcceptLanguage: win.acceptLang
        onDownloadRequested: function(download) { win.handleDownload(download, true) }
        // stesso interceptor header Sec-CH-UA anche in incognito
        Component.onCompleted: rtNative.setupProfile(this)
    }

    // ===================== DOWNLOAD =====================
    // dlItems = download della SESSIONE (array JS, nessun binding: la pagina
    // downloads.local si ri-renderizza a eventi + timer 1s per il progresso).
    // I download finiti (solo profilo normale, mai incognito) vanno anche
    // nella tabella downloads della SQLite → la pagina mostra pure lo storico.
    property var dlItems: []
    property int dlSeq: 0

    // senza accept() i download (Salva link/immagine, Content-Disposition,
    // blob/data) muoiono in silenzio: il profilo emette downloadRequested e
    // nessuno risponde. Qui: destinazione FORZATA alla cartella scelta in
    // Impostazioni (default ~/Downloads) per ogni tipo di download + tracking.
    function handleDownload(download, priv) {
        // gate master "Permessi App": se i download sono revocati a livello app,
        // annulla senza salvare nulla.
        if (!cfgPermDownload) {
            try { download.cancel() } catch(e) {}
            toast.show(win.t("Download bloccato — riattivalo in Impostazioni › Permessi App", "Download blocked — re-enable it in Settings › App Permissions"))
            return
        }
        download.downloadDirectory = downloadDirPath()
        dlFixImageExt(download)
        download.accept()
        // nome definitivo DOPO accept (Chromium deduplica "file (1).ext")
        var e = {
            did: Date.now() + "-" + (++dlSeq),
            item: download, priv: priv === true,
            name: "" + download.downloadFileName,
            path: download.downloadDirectory + "/" + download.downloadFileName,
            url: "" + download.url,
            state: "run", received: 0, total: download.totalBytes, ts: Date.now()
        }
        dlItems.unshift(e)
        toast.show(win.t("Download avviato: ", "Download started: ") + e.name)
        if (dlRetryView) {
            var rv = dlRetryView
            dlRetryView = null
            Qt.callLater(function() { win.loadInternal(rv, "downloads", win.downloadsHtml(), "https://downloads.local/") })
        }
        download.receivedBytesChanged.connect(function() { e.received = download.receivedBytes })
        download.totalBytesChanged.connect(function() { e.total = download.totalBytes })
        download.stateChanged.connect(function() {
            if (download.state === WebEngineDownloadRequest.DownloadCompleted) {
                e.state = "done"
                if (e.total > 0) e.received = e.total
                // cartella da e.path (quella vera del download, non la config
                // corrente: potrebbe essere cambiata a download in corso)
                toast.show(win.t("Scaricato in ", "Saved to ") + e.path.replace(/\/[^\/]*$/, "").replace(/^.*\//, "") + ": " + e.name)
            } else if (download.state === WebEngineDownloadRequest.DownloadCancelled) {
                e.state = "cancel"
            } else if (download.state === WebEngineDownloadRequest.DownloadInterrupted) {
                e.state = "fail"
                toast.show(win.t("Download fallito: ", "Download failed: ") + e.name)
            } else if (download.state === WebEngineDownloadRequest.DownloadInProgress && e.state === "fail") {
                // ripreso con Riprova (resume): torna in corso
                // (su disco resta «fail» fino all'esito: se l'app muore a metà,
                // al riavvio la voce offre di nuovo Riprova)
                e.state = "run"
                win.dlRefreshPage()
                return
            } else return
            if (e.state === "cancel" && typeof rtNative !== "undefined") {
                // Chromium lascia il parziale su disco (verificato): via anche il .download
                rtNative.removeFile(e.path)
                rtNative.removeFile(e.path + ".download")
            }
            // fallito: parziale e oggetto restano, Riprova riparte da dove si era fermato
            if (e.state !== "fail") e.item = null
            win.dlPersist(e)
            win.dlRefreshPage()
        })
        dlRefreshPage()
    }

    // Salva immagine: Qt prende il nome dall'ultimo pezzo dell'URL e NON aggiunge
    // l'estensione (…/media/abc?format=jpg → «abc»). Qui la si ricava dal MIME.
    // Col nome dato a mano Qt non deduplica più («file (1).ext»): lo facciamo noi,
    // controllando l'esistenza con un GET sincrono su file:// (il launcher
    // abilita QML_XHR_ALLOW_FILE_READ; HEAD su file locale = «Invalid state»,
    // misurato 18/11: esiste → status 200 / Content-Length, manca → 0 e vuoto) e i download della sessione ancora in corso.
    readonly property var dlImageExts: ({
        "image/jpeg": ["jpg", "jpeg", "jpe", "jfif"], "image/pjpeg": ["jpg", "jpeg"],
        "image/png": ["png"], "image/apng": ["png", "apng"], "image/gif": ["gif"],
        "image/webp": ["webp"], "image/bmp": ["bmp"], "image/x-ms-bmp": ["bmp"],
        "image/x-bmp": ["bmp"], "image/svg+xml": ["svg", "svgz"], "image/avif": ["avif"],
        "image/x-icon": ["ico"], "image/vnd.microsoft.icon": ["ico"],
        "image/tiff": ["tif", "tiff"], "image/heic": ["heic"], "image/heif": ["heif"],
        "image/jxl": ["jxl"]
    })
    function dlPathTaken(path) {
        for (var i = 0; i < dlItems.length; i++)
            if (dlItems[i].path === path && dlItems[i].state === "run") return true
        try {
            var x = new XMLHttpRequest()
            x.open("GET", "file://" + path.split("/").map(encodeURIComponent).join("/"), false)
            x.send()
            return x.status === 200 || !!x.getResponseHeader("Content-Length")
        } catch (err) { return false }
    }
    function dlFixImageExt(download) {
        var mime = ("" + download.mimeType).toLowerCase().split(";")[0].trim()
        var exts = dlImageExts[mime]
        if (!exts) return
        var name = "" + download.downloadFileName
        var m = name.match(/\.([A-Za-z0-9]{1,5})$/)
        if (m && exts.indexOf(m[1].toLowerCase()) >= 0) return   // estensione già giusta
        // il nome che arriva può già avere « (1)» di Qt: ripartiamo dal suggerito
        var base = ("" + download.suggestedFileName) || name
        var mb = base.match(/\.([A-Za-z0-9]{1,5})$/)
        if (mb && exts.indexOf(mb[1].toLowerCase()) >= 0) return
        var dir = "" + download.downloadDirectory
        var cand = base + "." + exts[0]
        for (var n = 1; n < 1000 && dlPathTaken(dir + "/" + cand); n++)
            cand = base + " (" + n + ")." + exts[0]
        download.downloadFileName = cand
    }

    function dlEnsure(tx) { tx.executeSql("CREATE TABLE IF NOT EXISTS downloads(did TEXT PRIMARY KEY, name TEXT, path TEXT, url TEXT, state TEXT, size INTEGER, ts INTEGER)") }
    function dlPersist(e) {
        if (e.priv) return   // incognito: mai tracce su disco
        try { histDb().transaction(function(tx) { dlEnsure(tx)
            tx.executeSql("INSERT OR REPLACE INTO downloads(did,name,path,url,state,size,ts) VALUES(?,?,?,?,?,?,?)",
                          [e.did, e.name, e.path, e.url, e.state, e.received, e.ts]) }) } catch(err) {}
    }
    function dlHistory() {
        var out = []
        try { histDb().transaction(function(tx) { dlEnsure(tx)
            var rs = tx.executeSql("SELECT did,name,path,url,state,size,ts FROM downloads ORDER BY ts DESC LIMIT 100")
            for (var i = 0; i < rs.rows.length; i++) { var r = rs.rows.item(i)
                out.push({ did: r.did, name: r.name, path: r.path, url: r.url, state: r.state,
                           received: r.size, total: r.size, ts: r.ts, item: null, priv: false }) } }) } catch(err) {}
        return out
    }
    function dlFind(did) {
        for (var i = 0; i < dlItems.length; i++) if (dlItems[i].did === did) return dlItems[i]
        var hist = dlHistory()
        for (var j = 0; j < hist.length; j++) if (hist[j].did === did) return hist[j]
        return null
    }
    function dlCancel(did) {
        var e = dlFind(did)
        if (e && e.item) e.item.cancel()   // stateChanged fa persist+refresh
    }
    // Riprova (segnalazione XA2 6/11): con l'oggetto ancora vivo resume() riprende
    // dal parziale (Chromium chiede al server il resto; se non può, riparte da
    // zero da solo). Dopo un riavvio dell'app l'oggetto non c'è più: si toglie
    // il parziale e si riscarica dall'URL, la voce vecchia lascia il posto alla nuova.
    function dlRetry(view, did) {
        var e = dlFind(did)
        if (!e || e.state !== "fail") return
        if (e.item && e.item.state === WebEngineDownloadRequest.DownloadInterrupted) {
            e.item.resume()
            toast.show(win.t("Download ripreso: ", "Download resumed: ") + e.name)
            return
        }
        if (!/^https?:\/\//i.test(e.url)) {
            toast.show(win.t("Questo download non si può riprendere: riscaricalo dalla pagina", "This download can't be resumed: download it again from the page"))
            return
        }
        dlForget(e)
        // la navigazione verso il file azzera localPage: la pagina Download
        // si ridisegna a mano quando il download riparte (handleDownload)
        dlRetryView = view
        view.url = e.url
    }
    property var dlRetryView: null
    // via voce e parziale di un download fallito
    function dlForget(e) {
        if (typeof rtNative !== "undefined") {
            rtNative.removeFile(e.path)
            rtNative.removeFile(e.path + ".download")
        }
        e.item = null
        try { histDb().transaction(function(tx) { dlEnsure(tx); tx.executeSql("DELETE FROM downloads WHERE did=?", [e.did]) }) } catch(err) {}
        dlItems = dlItems.filter(function(x) { return x.did !== e.did })
    }
    function dlClear() {
        // i falliti tengono il parziale per Riprova: con l'elenco se ne vanno anche quelli
        var all = dlItems.concat(dlHistory())
        for (var i = 0; i < all.length; i++)
            if (all[i].state === "fail" && typeof rtNative !== "undefined") {
                rtNative.removeFile(all[i].path)
                rtNative.removeFile(all[i].path + ".download")
                all[i].item = null
            }
        try { histDb().transaction(function(tx) { dlEnsure(tx); tx.executeSql("DELETE FROM downloads") }) } catch(err) {}
        dlItems = dlItems.filter(function(e) { return e.state === "run" })
    }
    function dlRefreshPage() {
        if (currentView && currentView.localPage === "downloads")
            loadInternal(currentView, "downloads", downloadsHtml(), "https://downloads.local/")
    }

    function fmtBytes(n) {
        n = Number(n) || 0
        if (n < 1024) return n + " B"
        if (n < 1048576) return (n / 1024).toFixed(1) + " KB"
        if (n < 1073741824) return (n / 1048576).toFixed(1) + " MB"
        return (n / 1073741824).toFixed(2) + " GB"
    }
    function dlProgressText(e) {
        return e.total > 0 ? fmtBytes(e.received) + win.t(" di ", " of ") + fmtBytes(e.total)
                           : fmtBytes(e.received)
    }

    // progresso live: aggiorna testo (#t<did>) e barra (#b<did>) via JS,
    // SENZA ricaricare la pagina (niente flicker/perdita scroll)
    function dlPushProgress() {
        if (!currentView) return
        var js = ""
        for (var i = 0; i < dlItems.length; i++) {
            var e = dlItems[i]
            if (e.state !== "run") continue
            var pct = e.total > 0 ? Math.round(e.received * 100 / e.total) : 0
            js += "(function(){var t=document.getElementById('t" + e.did + "');if(t)t.textContent=" + JSON.stringify(dlProgressText(e))
                + ";var b=document.getElementById('b" + e.did + "');if(b)b.style.width='" + pct + "%';})();"
        }
        if (js.length) currentView.runJavaScript(js)
    }
    Timer {
        interval: 1000; repeat: true
        running: (win.currentView ? win.currentView.localPage : "") === "downloads"
        onTriggered: win.dlPushProgress()
    }

    // pagina di gestione (menù ⋮ → Download): sessione + storico dalla SQLite,
    // dedupe per did. Azioni via link sentinella downloads.local/{open,cancel,clear}
    // ===================== #5 LINK NASCOSTI / PUBBLICITÀ A SORPRESA =====================
    function ahSite(h) {
        h = ("" + h).toLowerCase().replace(/^www\./, "")
        var p = h.split(".")
        return p.length > 2 && !/^\d+$/.test(p[p.length - 1]) ? p.slice(-2).join(".") : h
    }
    function onAntiHijackMsg(view, m) {
        if (m.indexOf("tap ") === 0) view.ahTap = { t: Date.now(), site: m.substring(4) }
        else if (m.indexOf("blocked ") === 0 && view === currentView)
            toast.show(t("Bloccato: ", "Blocked: ") + m.substring(8).replace(/^www\./, ""))
        else if (m === "veil" && view === currentView && !view.ahVeilSaid) {
            // una volta per pagina: un sito ne puo' avere parecchi
            view.ahVeilSaid = true
            toast.show(t("Tolto uno strato invisibile sopra un video", "Removed an invisible layer over a video"))
        }
    }
    // salto della pagina principale verso un altro sito, fatto da uno script
    // subito dopo un tocco che NON era un link verso quel sito
    function antiHijackStop(view, request, u) {
        if (!cfgAntiHijack || !/^https?:/i.test(u)) return false
        if (view.ahAllow === u) { view.ahAllow = ""; return false }
        if (request.isMainFrame === false) return false
        if (isLoginHost(histHost(u))) return false
        var nt = request.navigationType
        if (nt !== WebEngineNavigationRequest.OtherNavigation && nt !== WebEngineNavigationRequest.LinkClickedNavigation) return false
        var tap = view.ahTap
        if (!tap || Date.now() - tap.t > 2500) return false
        var to = ahSite(histHost(u)), from = ahSite(histHost("" + view.url))
        return to !== from && tap.site !== to
    }
    function antiHijackAsk(view, u) {
        var host = histHost(u)
        openChooser(t("La pagina vuole aprire ", "The page wants to open ") + host,
                    [t("Resta qui", "Stay here"), t("Apri ", "Open ") + host], 0, function(i) {
            if (i === 1) { view.ahAllow = u; view.url = u }
        })
    }

    // «Apri con…»: le app adatte al tipo del file (libcontentaction), la
    // predefinita segnata; il file si apre con quella scelta
    function openWith(de) {
        var acts = (de && typeof rtNative !== "undefined" && rtNative.openWithActions) ? rtNative.openWithActions(de.path) : []
        if (!de || !acts.length) {
            toast.show(de ? win.t("Nessuna app sa aprire questo file", "No app can open this file")
                          : win.t("File non trovato (spostato o cancellato?)", "File not found (moved or deleted?)"))
            return
        }
        var cur = -1
        var labels = acts.map(function(a, i) {
            if (a.def) cur = i
            return a.def ? a.name + win.t(" (predefinita)", " (default)") : a.name
        })
        openChooser(win.t("Apri con…", "Open with…") + " " + de.name, labels, cur, function(i) {
            if (!rtNative.openFileWith(de.path, acts[i].id))
                toast.show(win.t("File non trovato (spostato o cancellato?)", "File not found (moved or deleted?)"))
        })
    }

    function downloadsHtml() {
        var rows = [], seen = {}
        for (var i = 0; i < dlItems.length; i++) { rows.push(dlItems[i]); seen[dlItems[i].did] = true }
        var hist = dlHistory()
        for (var j = 0; j < hist.length; j++) if (!seen[hist[j].did]) rows.push(hist[j])
        rows.sort(function(a, b) { return b.ts - a.ts })
        var body = rows.length ? rows.map(function(e) {
            var ico = e.state === "run" ? ["#3a5fc0", "↓"] : e.state === "done" ? ["#4ea866", "✓"] : ["#7a4a4a", "✕"]
            var when = Qt.formatDateTime(new Date(e.ts), "dd/MM hh:mm")
            var sub, act = ""
            if (e.state === "run") {
                sub = win.dlProgressText(e)
                act = '<a class="dact stop" href="https://downloads.local/cancel?id=' + e.did + '">' + win.t("Annulla", "Cancel") + '</a>'
            } else if (e.state === "done") {
                sub = win.fmtBytes(e.received) + " · " + when
                act = '<a class="dact" href="https://downloads.local/open?id=' + e.did + '">' + win.t("Apri", "Open") + '</a>'
                    + '<a class="dact" href="https://downloads.local/openwith?id=' + e.did + '">' + win.t("Apri con…", "Open with…") + '</a>'
            } else {
                sub = (e.state === "fail" ? win.t("Non riuscito", "Failed") : win.t("Annullato", "Cancelled")) + " · " + when
                if (e.state === "fail")
                    act = '<a class="dact" href="https://downloads.local/retry?id=' + e.did + '">' + win.t("Riprova", "Retry") + '</a>'
            }
            var bar = (e.state === "run" && e.total > 0)
                ? '<span class="bar"><span class="fill" id="b' + e.did + '" style="width:' + Math.round(e.received * 100 / Math.max(e.total, 1)) + '%"></span></span>' : ''
            return '<div class="drow"><span class="hfav" style="background:' + ico[0] + '">' + ico[1] + '</span>'
                 + '<span class="hbody"><span class="ht">' + win.htmlEsc(e.name) + '</span>'
                 + '<span class="hu" id="t' + e.did + '">' + win.htmlEsc(sub) + '</span>' + bar + '</span>' + act + '</div>'
        }).join("") : '<div class="empty">' + win.t("Nessun download. I file scaricati finiscono in ", "No downloads. Downloaded files go to ") + win.dlDirs[win.cfgDlDir].n + '.</div>'
        var clear = rows.some(function(e) { return e.state !== "run" })
            ? '<a class="clear" href="https://downloads.local/clear">' + win.t("Svuota elenco", "Clear list") + '</a>' : ''
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Download", "Downloads")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
.empty{color:var(--faint);font-size:14px;padding:14px 2px}
.clear{display:inline-block;color:var(--danger);font-size:14px;text-decoration:none;margin:6px 0 10px}
.drow{display:flex;align-items:center;gap:14px;padding:10px 2px;border-bottom:1px solid var(--line)}
.dact{flex:none;color:var(--link);font-size:14px;text-decoration:none;padding:10px 4px 10px 12px}
.dact.stop{color:var(--danger)}
.bar{display:block;height:4px;background:var(--pill);border-radius:2px;margin-top:6px;overflow:hidden}
.fill{display:block;height:100%;background:var(--accent);border-radius:2px}
${histCss}
</style></head><body>
<h1>${win.t("Download", "Downloads")}</h1>${clear}
${body}
</body></html>`
    }

    // ===================== IMPOSTAZIONI (pagina interna) =====================
    // pagina modellata sul Browser SFOS (scelte utente 12 lug: Password e
    // Permessi placeholder, niente "Barra strumenti fissa"). Tutto HTML puro
    // (link sentinella https://settings.local/... + form GET per la homepage):
    // deve funzionare anche col toggle JavaScript spento
    property bool settingsClearArm: false   // "Pulisci dati" chiede conferma inline
    // task 1.4: le Impostazioni si aprono in una scheda dedicata (non più sopra
    // la pagina corrente). L'argomento view resta per compatibilità coi chiamanti.
    function openSettings(view) {
        openInternalInNewTab("settings", win.t("Impostazioni", "Settings"))
    }
    function sToggle(k, on, title, desc) {
        // id="r_K" stabile per riga: consente l'aggiornamento DOM mirato al
        // toggle (task 1.4) senza ricaricare tutta la pagina → niente scroll-to-top
        return '<a class="srow" id="r_' + k + '" href="https://settings.local/set?k=' + k + '&v=' + (on ? 0 : 1) + '">'
             + '<span class="sbody"><span class="st">' + title + '</span>'
             + (desc ? '<span class="sd">' + desc + '</span>' : '') + '</span>'
             + '<span class="sw' + (on ? ' on' : '') + '"></span></a>'
    }
    // JS mirato per riflettere un cambio impostazione nel DOM SENZA reload
    // (task 1.4). Ritorna "" per le chiavi che devono comunque ricaricare
    // (uitheme ricolora tutta la pagina; cleardata/sethome cambiano struttura).
    function settingsLiveJs(k, v) {
        // DNS sicuro: se la scelta è stata rifiutata la pagina si ricarica e mostra quella in uso
        if ((k === "dns" && cfgDnsMode !== v) || (k === "dnssrv" && cfgDnsSrv !== v)) return ""
        if (k === "search" || k === "dldir" || k === "trlang" || k === "ua" || k === "dns" || k === "dnssrv") {   // radio: sposta il pallino nel gruppo
            return "(function(){var g=document.querySelectorAll('.rg_" + k + "');"
                 + "for(var i=0;i<g.length;i++)g[i].classList.remove('on');"
                 + "var a=document.getElementById('rad_" + k + "_" + v + "');"
                 + "if(a){var d=a.querySelector('.rad');if(d)d.classList.add('on');}})();"
        }
        var bools = ["js","cookies","popups","dnt","cookies3p","noreferrer",
                     "storage3p","dark","startprivate","closetabs","farble","nocookie","barautohide","homenewtab","anim","swipenav","barbottom","pushsites","antihijack","gpuraster",
                     "loupe","tabstrip","tabgroups","urlswipe","restoretabs"]
        if (bools.indexOf(k) >= 0) {           // toggle: commuta .on e inverte l'href
            var on = v === "1"
            return "(function(){var a=document.getElementById('r_" + k + "');if(!a)return;"
                 + "var sw=a.querySelector('.sw');if(sw)sw.classList." + (on ? "add" : "remove") + "('on');"
                 + "a.setAttribute('href','https://settings.local/set?k=" + k + "&v=" + (on ? 0 : 1) + "');"
                 // «Nascondi scorrendo» esiste solo con la barra in basso: la riga
                 // c'e' sempre, qui si mostra o si nasconde (prima si ricaricava
                 // la pagina, che tornava in cima)
                 + (k === "barbottom" ? "var h=document.getElementById('r_barautohide');if(h)h.style.display='" + (on ? "" : "none") + "';" : "")
                 + (k === "tabstrip" ? "var g=document.getElementById('r_tabgroups');if(g)g.style.display='" + (on ? "" : "none") + "';" : "")
                 + "})();"
        }
        return ""
    }
    function settingsHtml() {
        var engines = builtinEngineOrder.map(function(k) {
            var on = cfgSearch === k
            return '<a class="srow" id="rad_search_' + k + '" href="https://settings.local/set?k=search&v=' + k + '">'
                 + '<span class="rad rg_search' + (on ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + builtinEngines[k].n + '</span></span></a>'
        }).join("")
        // personalizzati: radio + ✕ per toglierlo (un <div> che contiene due link,
        // perché un <a> dentro un <a> non è HTML valido)
        engines += customEngines.map(function(e) {
            var on = cfgSearch === e.id
            return '<div class="srow" style="padding:0">'
                 + '<a class="srow" style="flex:1;border:0;min-width:0" id="rad_search_' + e.id + '" href="https://settings.local/set?k=search&v=' + e.id + '">'
                 + '<span class="rad rg_search' + (on ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + htmlEsc(e.n) + '</span>'
                 + '<span class="sd" style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">' + htmlEsc(e.q) + '</span></span></a>'
                 + '<a class="act red" href="https://settings.local/delsearch?id=' + e.id + '">✕</a></div>'
        }).join("")
        var dldirs = ["downloads", "documents", "pictures", "videos", "music"].map(function(k) {
            var on = cfgDlDir === k
            return '<a class="srow" id="rad_dldir_' + k + '" href="https://settings.local/set?k=dldir&v=' + k + '">'
                 + '<span class="rad rg_dldir' + (on ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + dlDirs[k].n + '</span>'
                 + '<span class="sd">' + dlDirs[k].p.replace("/home/defaultuser", "~") + '</span></span></a>'
        }).join("")
        // «Traduci pagina»: lingua di arrivo (sistema + elenco)
        var sysName = trLangName((function() { var c = ("" + Qt.locale().name).split("_")[0].toLowerCase();
            for (var i = 0; i < trLangs.length; i++) if (trLangs[i][0] === c) return c; return "en" })())
        var trRows = [["sys", win.t("Lingua di sistema", "System language") + " (" + sysName + ")"]].concat(trLangs).map(function(l) {
            var on = (l[0] === "sys") ? !cfgTrLang : cfgTrLang === l[0]
            return '<a class="srow" id="rad_trlang_' + l[0] + '" href="https://settings.local/set?k=trlang&v=' + l[0] + '">'
                 + '<span class="rad rg_trlang' + (on ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + l[1] + '</span></span></a>'
        }).join("")
        // User agent: tre scelte + stringa libera
        var uaRow = function(v, title, desc) {
            return '<a class="srow" id="rad_ua_' + v + '" href="https://settings.local/set?k=ua&v=' + v + '">'
                 + '<span class="rad rg_ua' + (cfgUaMode === v ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + title + '</span>'
                 + '<span class="sd" style="word-break:break-all">' + htmlEsc(desc) + '</span></span></a>'
        }
        var uaRows = uaRow("android", win.t("Predefinito (Android)", "Default (Android)"), uaMobile)
                   + uaRow("sailfish", "Sailfish OS", uaSailfish)
                   + (cfgUaCustom.length ? uaRow("custom", win.t("Personalizzato", "Custom"), cfgUaCustom) : "")
        // DNS sicuro: tre modi spiegati a parole + il servizio
        var dnsRow = function(v, title, desc) {
            return '<a class="srow" id="rad_dns_' + v + '" href="https://settings.local/set?k=dns&v=' + v + '">'
                 + '<span class="rad rg_dns' + (cfgDnsMode === v ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + title + '</span>'
                 + '<span class="sd">' + desc + '</span></span></a>'
        }
        var dnsRows = dnsRow("off", win.t("Spento", "Off"),
                             win.t("Si usa il DNS del telefono, come le altre app.",
                                   "The phone's DNS is used, like other apps."))
                    + dnsRow("auto", win.t("Acceso (consigliato)", "On (recommended)"),
                             win.t("Le richieste viaggiano cifrate verso il servizio scelto qui sotto. Se il servizio non risponde, per quella volta si usa il DNS del telefono: i siti si aprono sempre.",
                                   "Requests travel encrypted to the service chosen below. If the service doesn't answer, the phone's DNS is used that time: sites always open."))
                    + dnsRow("strict", win.t("Acceso, senza eccezioni", "On, no exceptions"),
                             win.t("Solo richieste cifrate, mai il DNS del telefono. Più privato, ma se il servizio non risponde i siti non si aprono: in quel caso torna su «Acceso».",
                                   "Encrypted requests only, never the phone's DNS. More private, but if the service doesn't answer, sites won't open: if that happens, switch back to “On”."))
        var dnsSrvRow = function(k, name, desc) {
            return '<a class="srow" id="rad_dnssrv_' + k + '" href="https://settings.local/set?k=dnssrv&v=' + k + '">'
                 + '<span class="rad rg_dnssrv' + (cfgDnsSrv === k ? ' on' : '') + '"></span>'
                 + '<span class="sbody"><span class="st">' + name + '</span>'
                 + '<span class="sd"' + (k === "custom" ? ' style="word-break:break-all"' : '') + '>' + desc + '</span></span></a>'
        }
        var dnsSrvRows = dnsServerOrder.map(function(k) {
            return dnsSrvRow(k, dnsServers[k].n, win.t(dnsServers[k].it, dnsServers[k].en))
        }).join("") + (cfgDnsCustom.length ? dnsSrvRow("custom", win.t("Personalizzato", "Custom"), htmlEsc(cfgDnsCustom)) : "")
        // Widevine: stato in QUESTO processo + percorso salvato per il prossimo avvio
        var wvNow = (typeof rtNative !== "undefined") ? "" + rtNative.widevineStatus() : ""
        var wvSaved = (typeof rtNative !== "undefined") ? "" + rtNative.startupWidevinePath() : ""
        var wvText = wvNow.indexOf("on:") === 0 ? win.t("Passato al motore (se il sito non riproduce, la libreria potrebbe non essere compatibile): ", "Passed to the engine (if a site won't play, the library may not be compatible): ") + wvNow.substring(3)
                   : wvNow.indexOf("missing:") === 0 ? win.t("File non trovato: ", "File not found: ") + wvNow.substring(8)
                   : wvNow.indexOf("space:") === 0 ? win.t("Il percorso non può contenere spazi: ", "The path cannot contain spaces: ") + wvNow.substring(6)
                   : win.t("Non impostato", "Not set")
        var clearRow = settingsClearArm
            ? '<div class="srow"><span class="sbody"><span class="st" style="color:var(--danger)">' + win.t("Pulire i dati di navigazione?", "Clear browsing data?") + '</span>'
              + '<span class="sd">' + win.t("Cronologia, elenco download, cache e sessione", "History, download list, cache and session") + '</span></span>'
              + '<a class="act red" href="https://settings.local/cleardata2">' + win.t("Pulisci", "Clear") + '</a>'
              + '<a class="act" href="https://settings.local/cancelclear">' + win.t("Annulla", "Cancel") + '</a></div>'
            : '<a class="srow" href="https://settings.local/cleardata"><span class="sbody">'
              + '<span class="st">' + win.t("Pulisci dati navigazione", "Clear browsing data") + '</span>'
              + '<span class="sd">' + win.t("Cronologia, elenco download e cache", "History, download list and cache") + '</span></span></a>'
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Impostazioni", "Settings")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px 22px 60vh}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
h2{font-size:13px;color:var(--muted);font-weight:600;margin:26px 0 4px;text-transform:uppercase;letter-spacing:.6px}
.srow{display:flex;align-items:center;gap:14px;padding:13px 2px;border-bottom:1px solid var(--line);text-decoration:none;color:var(--fg)}
.sbody{flex:1;min-width:0;display:flex;flex-direction:column}
.st{font-size:15px}
.sd{font-size:12px;color:var(--muted2);margin-top:2px}
.sw{flex:none;width:46px;height:26px;border-radius:13px;background:var(--swoff);position:relative;transition:background .15s}
.sw.on{background:var(--accent)}
.sw::after{content:"";position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%;background:var(--knob);transition:left .15s}
.sw.on::after{left:23px}
.rad{flex:none;width:20px;height:20px;border-radius:50%;border:2px solid var(--faint)}
.rad.on{border-color:var(--accent);background:radial-gradient(circle,var(--link) 0 5px,transparent 6px)}
.dis .st{color:var(--faint)}
.badge{flex:none;font-size:11px;color:var(--muted);border:1px solid var(--swoff);border-radius:9px;padding:3px 9px}
.chev{flex:none;color:var(--faint);font-size:22px;line-height:1}
.act{flex:none;color:var(--link);font-size:14px;text-decoration:none;padding:10px 4px 10px 12px}
.act.red{color:var(--danger)}
form{display:flex;gap:10px;padding:13px 2px;border-bottom:1px solid var(--line)}
input{flex:1;min-width:0;background:var(--input);border:1px solid var(--swoff);border-radius:8px;color:var(--fg);font-size:15px;padding:10px 12px;outline:none}
input:focus{border-color:var(--accent)}
button{flex:none;background:var(--accent);border:0;border-radius:8px;color:#fff;font-size:14px;padding:10px 16px}
</style></head><body>
<h1>${win.t("Impostazioni", "Settings")}</h1>
<h2>${win.t("Pagina iniziale", "Home page")}</h2>
<form action="https://settings.local/sethome" method="get">
<input name="u" value="${htmlEsc(cfgHome)}" placeholder="${win.t("HOME di RooTitanium", "RooTitanium HOME")}" inputmode="url" autocapitalize="off" autocorrect="off">
<button>${win.t("Salva", "Save")}</button>
</form>
${sToggle("homenewtab", cfgHomeNewTab, win.t("⌂ apre una nuova scheda", "⌂ opens a new tab"), win.t("Il pulsante HOME apre la pagina iniziale in una scheda nuova invece di sostituire quella attuale", "The HOME button opens the home page in a new tab instead of replacing the current one"))}
<h2>${win.t("Motore di ricerca", "Search engine")}</h2>
${engines}
<form action="https://settings.local/addsearch" method="get" style="flex-wrap:wrap">
<input name="n" placeholder="${win.t("Nome (es. Wikipedia)", "Name (e.g. Wikipedia)")}" autocapitalize="off" autocorrect="off" style="flex:1 1 100%">
<input name="u" placeholder="${win.t("Indirizzo con %s al posto della ricerca", "Address with %s in place of the query")}" inputmode="url" autocapitalize="off" autocorrect="off">
<button>${win.t("Aggiungi", "Add")}</button>
</form>
<div class="sd" style="padding:8px 2px 0">${win.t("Esempio: https://it.wikipedia.org/w/index.php?search=%s", "Example: https://en.wikipedia.org/w/index.php?search=%s")}</div>
<h2>Privacy</h2>
${sToggle("startprivate", cfgStartPrivate, win.t("Avvia in navigazione privata", "Start in private browsing"), "")}
${sToggle("dnt", cfgDnt, win.t("Non tenere traccia", "Do Not Track"), win.t("Chiede ai siti di non tracciarti (DNT)", "Asks sites not to track you (DNT)"))}
${sToggle("js", cfgJs, win.t("Attiva JavaScript", "Enable JavaScript"), win.t("Consentito, raccomandato", "Allowed, recommended"))}
${sToggle("cookies", cfgCookies, win.t("Conserva i cookies alla chiusura", "Keep cookies on exit"), win.t("Spento: i login non sopravvivono al riavvio", "Off: logins don't survive a restart"))}
${sToggle("popups", cfgPopups, win.t("Popup e nuove schede dai siti", "Popups and new tabs from sites"), win.t("Spento: i link si aprono nella scheda corrente", "Off: links open in the current tab"))}
${sToggle("farble", cfgFarble, win.t("Disattiva fingerprint", "Disable fingerprinting"), win.t("Anti-tracciamento stile Brave/Cromite: nasconde l'impronta del browser", "Brave/Cromite-style anti-tracking: hides the browser fingerprint"))}
${sToggle("nocookie", cfgNoCookieBanner, win.t("Rifiuta i banner cookie", "Reject cookie banners"), win.t("Rifiuta o nasconde automaticamente gli avvisi sui cookie", "Automatically rejects or hides cookie notices"))}
${sToggle("cookies3p", cfg3pCookies, win.t("Blocca i cookie di terze parti", "Block third-party cookies"), win.t("Più privacy, ma può rompere i login federati («accedi con Google»)", "More privacy, but can break federated logins (“sign in with Google”)"))}
${sToggle("noreferrer", cfgNoReferrer, win.t("Non inviare il referrer ai siti esterni", "Don't send the referrer to external sites"), win.t("Le terze parti incorporate non sapranno da quale sito arrivi", "Embedded third parties won't learn which site you're on"))}
${sToggle("storage3p", cfg3pStorage, win.t("Isola lo storage di terze parti", "Isolate third-party storage"), win.t("Attivo al prossimo avvio dell'app", "Takes effect next time the app starts"))}
<div class="srow dis"><span class="sbody"><span class="st">Password</span><span class="sd">${win.t("Per sicurezza usa un gestore dedicato (Proton Pass, Bitwarden, KeePassXC)", "For security use a dedicated manager (Proton Pass, Bitwarden, KeePassXC)")}</span></span></div>
<a class="srow" href="https://permsapp.local/"><span class="sbody"><span class="st">${win.t("Permessi App", "App Permissions")}</span><span class="sd">${win.t("Cosa RooTitanium può usare: fotocamera, microfono, posizione, notifiche, download", "What RooTitanium can use: camera, microphone, location, notifications, downloads")}</span></span><span class="chev">›</span></a>
<a class="srow" href="https://permissions.local/"><span class="sbody"><span class="st">${win.t("Permessi siti", "Site Permissions")}</span><span class="sd">${win.t("Decisioni per singolo sito su fotocamera, microfono, posizione, notifiche", "Per-site choices for camera, microphone, location, notifications")}</span></span><span class="chev">›</span></a>
${(typeof rtNative !== "undefined" && rtNative.sfbAvailable()) ? '<a class="srow" href="https://import.local/"><span class="sbody"><span class="st">' + win.t("Importa da Sailfish Browser", "Import from Sailfish Browser") + '</span><span class="sd">' + win.t("Scegli cosa portare qui: segnalibri, cronologia, cookie, permessi dei siti", "Choose what to bring over: bookmarks, history, cookies, site permissions") + '</span></span><span class="chev">›</span></a>' : ''}
${clearRow}
<h2>${win.t("DNS sicuro", "Secure DNS")}</h2>
<div class="sd" style="padding:4px 2px 6px">${win.t("Per aprire un sito, il telefono chiede prima il suo indirizzo a un servizio chiamato DNS. Di solito la domanda viaggia in chiaro e chi gestisce la rete (il wifi, l'operatore) può vedere quali siti visiti. Con il DNS sicuro (DNS over HTTPS) la domanda è cifrata. Vale da subito.", "To open a site, the phone first asks a service called DNS for its address. Usually the question travels unencrypted, so whoever runs the network (the Wi-Fi, your carrier) can see which sites you visit. With Secure DNS (DNS over HTTPS) the question is encrypted. Takes effect immediately.")}</div>
${dnsRows}
<div class="sd" style="padding:14px 2px 2px;font-weight:600">${win.t("Servizio", "Service")}</div>
${dnsSrvRows}
<form action="https://settings.local/setdns" method="get">
<input name="u" value="${htmlEsc(cfgDnsCustom)}" placeholder="${win.t("Altro servizio: https://…/dns-query", "Other service: https://…/dns-query")}" inputmode="url" autocapitalize="off" autocorrect="off">
<button>${win.t("Usa", "Use")}</button>
</form>
<div class="sd" style="padding:8px 2px 0">${win.t("Per esempio l'indirizzo personale di NextDNS. Vuoto + Usa = toglie il servizio personalizzato.", "For example your personal NextDNS address. Empty + Use = removes the custom service.")}</div>
<h2>${win.t("Notifiche push dei siti", "Site push notifications")}</h2>
${sToggle("pushsites", cfgPushSites, win.t("Notifiche push dei siti (BETA)", "Site push notifications (BETA)"), pushStatusText())}
<a class="srow" href="https://pushhelp.local/"><span class="sbody"><span class="st">${win.t("Istruzioni", "Instructions")}</span><span class="sd">${win.t("Cosa serve (Foghorn), come attivarle e come provarle", "What you need (Foghorn), how to turn them on and test them")}</span></span><span class="chev">›</span></a>
<h2>${win.t("Lingua di traduzione", "Translation language")}</h2>
<div class="sd" style="padding:4px 2px 6px">${win.t("«Traduci pagina» nel menù ⋮ traduce in questa lingua, sul telefono: il testo non esce dal dispositivo. Il traduttore per ogni lingua si scarica la prima volta (~26 MB per direzione).", "“Translate page” in the ⋮ menu translates into this language on the phone: the text never leaves the device. Each language's translator is downloaded the first time (~26 MB per direction).")}</div>
${trRows}
<h2>${win.t("Download — Destinazione", "Downloads — Location")}</h2>
${dldirs}
<h2>${win.t("Tema dell'app", "App theme")}</h2>
<a class="srow" href="https://settings.local/set?k=uitheme&v=dark"><span class="rad${win.uiDark ? ' on' : ''}"></span><span class="sbody"><span class="st">${win.t("Scuro", "Dark")}</span></span></a>
<a class="srow" href="https://settings.local/set?k=uitheme&v=light"><span class="rad${!win.uiDark ? ' on' : ''}"></span><span class="sbody"><span class="st">${win.t("Chiaro", "Light")}</span></span></a>
${sToggle("anim", cfgAnim, win.t("Animazioni fluide", "Smooth animations"), win.t("Menù, dialoghi e pagine compaiono e spariscono con una breve transizione", "Menus, dialogs and pages fade and slide in and out"))}
<h2>${win.t("Barra degli indirizzi e schede", "Address bar and tabs")}</h2>
${sToggle("barbottom", cfgBarBottom, win.t("Barra degli indirizzi in basso", "Address bar at the bottom"), win.t("Più comoda da raggiungere col pollice", "Easier to reach with your thumb"))}
${sToggle("barautohide", cfgBarAutoHide, win.t("Nascondi scorrendo", "Hide while scrolling"), win.t("Scorrendo in giù la barra si nasconde, scorrendo in su ricompare", "Scrolling down hides the bar, scrolling up brings it back")).replace('<a class="srow"', cfgBarBottom ? '<a class="srow"' : '<a style="display:none" class="srow"')}
${sToggle("urlswipe", cfgUrlSwipe, win.t("Scorri la barra per cambiare scheda", "Swipe the bar to switch tabs"), win.t("Trascina la barra degli indirizzi verso sinistra o destra per passare alla scheda accanto", "Drag the address bar left or right to go to the next or previous tab"))}
${sToggle("tabstrip", cfgTabStrip, win.t("Barra delle schede", "Tab bar"), win.t("Le schede aperte in una fila sotto la barra degli indirizzi: tocca per passare, ✕ per chiudere, + per aprirne una nuova", "Open tabs in a row under the address bar: tap to switch, ✕ to close, + to open a new one"))}
${sToggle("tabgroups", cfgTabGroups, win.t("Gruppi di schede", "Tab groups"), win.t("Una seconda fila con i gruppi: ognuno ha le sue schede e un nome. Tieni premuto un gruppo per rinominarlo o chiuderlo, una scheda per spostarla in un altro gruppo", "A second row with groups: each one has its own tabs and a name. Long-press a group to rename or close it, a tab to move it to another group")).replace('<a class="srow"', cfgTabStrip ? '<a class="srow"' : '<a style="display:none" class="srow"')}
${sToggle("restoretabs", !cfgCloseTabs, win.t("Riapri le schede all'avvio", "Reopen tabs on startup"), win.t("Alla riapertura di RooTitanium ritrovi le schede aperte alla chiusura, ognuna nel suo gruppo. Le schede anonime non si riaprono mai", "When RooTitanium starts again you get back the tabs that were open when you closed it, each in its group. Private tabs are never reopened"))}
<h2>${win.t("Pagine web", "Web pages")}</h2>
${sToggle("dark", cfgDark, win.t("Forza pagine scure", "Force dark web pages"), win.t("Scurisce anche i siti dal tema chiaro (indipendente dal tema dell'app)", "Also darkens light-themed sites (independent of the app theme)"))}
${sToggle("loupe", cfgLoupe, win.t("Lente sulla selezione", "Magnifier on selection"), win.t("Mentre trascini un pallino della selezione, il testo sotto il dito compare ingrandito sopra", "While you drag a selection handle, the text under your finger is shown enlarged above it"))}
${sToggle("swipenav", cfgSwipeNav, win.t("Swipe per Indietro e Avanti", "Swipe for Back and Forward"), win.t("Trascina dal centro della pagina: verso destra torni indietro, verso sinistra vai avanti", "Drag from the middle of the page: right goes back, left goes forward"))}
${sToggle("forcezoom", cfgForceZoom, win.t("Zoom su tutti i siti", "Zoom on all websites"), win.t("Allarga e rimpicciolisci con due dita anche le pagine che lo vietano", "Pinch to zoom in and out even on pages that block it"))}
${sToggle("gpuraster", cfgGpuRaster, win.t("Disegna le pagine con la GPU", "Draw pages with the GPU"), (typeof rtNative !== "undefined" && rtNative.gpuRasterAutoOff() ? win.t("Spento in automatico su questa GPU, che disegna strisce sulle pagine. ", "Turned off automatically on this GPU, which draws stripes on pages. ") : "") + win.t("Spegnilo se le pagine mostrano strisce o riquadri sbagliati. Attivo al prossimo avvio dell'app", "Turn it off if pages show stripes or wrong blocks. Takes effect next time the app starts"))}
${sToggle("antihijack", cfgAntiHijack, win.t("Blocca link nascosti e pubblicità a sorpresa", "Block hidden links and surprise ads"), win.t("Un tocco apre un altro sito solo se hai toccato un link visibile verso quel sito: niente popup o pagine pubblicitarie quando premi play su un video", "A tap opens another site only if you tapped a visible link to it: no popups or ad pages when you press play on a video"))}
<h2>User agent</h2>
<div class="sd" style="padding:4px 2px 6px">${win.t("Come RooTitanium si presenta ai siti. Alcuni siti, vedendo «Android», rimandano alla loro app nel Play Store. Vale dalle pagine caricate dopo il cambio; «Versione desktop» nel menù ⋮ ha la precedenza.", "How RooTitanium introduces itself to websites. Some sites see “Android” and send you to their Play Store app. Applies to pages loaded after the change; “Desktop site” in the ⋮ menu takes precedence.")}</div>
${uaRows}
<form action="https://settings.local/setua" method="get">
<input name="u" value="${htmlEsc(cfgUaCustom)}" placeholder="${win.t("User agent personalizzato", "Custom user agent")}" autocapitalize="off" autocorrect="off">
<button>${win.t("Usa", "Use")}</button>
</form>
<div class="sd" style="padding:8px 2px 0">${win.t("Vuoto + Usa = torna al predefinito. Per Netflix e simili serve un Chrome desktop, es.:", "Empty + Use = back to the default. Netflix and similar sites need a desktop Chrome, e.g.:")} <span style="word-break:break-all">${htmlEsc(uaDesktop.replace("x86_64", "aarch64"))}</span></div>
<h2>Widevine (DRM)</h2>
<div class="sd" style="padding:4px 2px 6px">${win.t("RooTitanium non contiene Widevine, che serve ai siti di streaming a pagamento. Se lo hai installato tu, scrivi qui il percorso completo del file libwidevinecdm.so (della stessa architettura dell'app). Vale dal prossimo avvio.", "RooTitanium does not include Widevine, which paid streaming sites need. If you installed it yourself, enter the full path of the libwidevinecdm.so file here (same architecture as the app). Takes effect next time the app starts.")}</div>
<div class="srow dis"><span class="sbody"><span class="st">${win.t("Stato", "Status")}</span><span class="sd" style="word-break:break-all">${htmlEsc(wvText)}</span></span></div>
<form action="https://settings.local/setwv" method="get">
<input name="p" value="${htmlEsc(wvSaved)}" placeholder="/…/libwidevinecdm.so" inputmode="url" autocapitalize="off" autocorrect="off">
<button>${win.t("Salva", "Save")}</button>
</form>
<a class="srow" href="https://settings.local/pickwv"><span class="sbody"><span class="st">${win.t("Sfoglia…", "Browse…")}</span><span class="sd">${win.t("Scegli il file libwidevinecdm.so dalla memoria del telefono", "Pick the libwidevinecdm.so file from the phone storage")}</span></span><span class="chev">›</span></a>
<h2>${win.t("Informazioni", "About")}</h2>
<a class="srow" href="https://about.local/"><span class="sbody"><span class="st">${win.t("Informazioni su RooTitanium", "About RooTitanium")}</span><span class="sd">${win.t("Versione, crediti e licenza", "Version, credits and license")}</span></span><span class="chev">›</span></a>
<script>
// La tastiera copre la parte bassa dello schermo e la vista non si accorcia:
// la casella che prende il fuoco va portata a metà schermo (il padding-bottom
// di 60vh del body dà lo spazio per scorrere anche le ultime caselle).
// Due tentativi: la tastiera impiega un attimo ad aprirsi.
document.addEventListener("focusin", function(e) {
  if (!/^(INPUT|TEXTAREA)$/.test(e.target.tagName)) return;
  [350, 900].forEach(function(t) { setTimeout(function() { e.target.scrollIntoView({ block: "center" }) }, t) });
});
</script>
</body></html>`
    }

    // ===================== NOTIFICHE PUSH: stato e istruzioni (task 2.8 #0) =====================
    function pushStatusText() {
        var st = (typeof rtPush !== "undefined") ? "" + rtPush.status() : "noengine"
        if (st === "noengine") return win.t("Non disponibili con questa versione del motore", "Not available with this engine version")
        if (st === "noname") return win.t("Il connettore D-Bus non è partito: riavvia RooTitanium", "The D-Bus connector did not start: restart RooTitanium")
        if (st === "nodistributor") return win.t("Serve Foghorn, che non è installato: vedi Istruzioni", "Foghorn is needed and is not installed: see Instructions")
        var d = st.replace(/^ready:/, "")
        return cfgPushSites ? win.t("Attive: le consegna " + d + ", anche ad app chiusa", "On: delivered by " + d + ", even with the app closed")
                            : win.t(d + " è installato: accendi per ricevere le notifiche dei siti anche ad app chiusa. Da spento le push non compaiono, ma le iscrizioni già fatte restano e ogni push avvia brevemente l'app; i siti aperti possono comunque inviare notifiche. Per fermare un sito: Revoca in Permessi siti. Per zittirli tutti: Notifiche in Permessi App",
                                    d + " is installed: turn on to get site notifications even with the app closed. While off, pushes don't show, but existing subscriptions stay and each push briefly starts the app; open sites can still send notifications. To stop a site: Revoke in Site Permissions. To silence them all: Notifications in App Permissions")
    }
    // ===================== IMPORTAZIONE DA SAILFISH BROWSER (task 3.5 #5) =====================
    // Il C++ (rtNative.sfb*) legge una COPIA del profilo di Sailfish Browser; qui si
    // sceglie cosa importare e si scrive nelle tabelle dell'app. Niente password:
    // RooTitanium non ha un gestore (vedi Documentation/TASK-3.5.md §5).
    property var sfbSel: ({ h: true, b: true, c: true, p: true })
    property var sfbCounts: null
    property string sfbMsg: ""
    function sfbRun() {
        if (typeof rtNative === "undefined") return
        var done = []
        if (sfbSel.h) {
            var hl = rtNative.sfbHistory(), nNew = 0
            try { histDb().transaction(function(tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS history(url TEXT PRIMARY KEY, title TEXT, ts INTEGER, visits INTEGER DEFAULT 1)")
                for (var i = 0; i < hl.length; i++) {
                    var e = hl[i]
                    // già presente: si sommano le visite e resta la data più recente
                    var r = tx.executeSql("UPDATE history SET visits=visits+?, ts=MAX(ts,?) WHERE url=?", [e.visits, e.ts, e.url])
                    if (r.rowsAffected === 0) {
                        tx.executeSql("INSERT INTO history(url,title,ts,visits) VALUES(?,?,?,?)", [e.url, e.title || e.url, e.ts, e.visits]); nNew++
                    }
                }
            }) } catch(err) { console.warn("import cronologia: " + err) }
            done.push(win.t("cronologia: ", "history: ") + hl.length + (nNew < hl.length ? win.t(" (" + nNew + " nuove)", " (" + nNew + " new)") : ""))
        }
        if (sfbSel.b) {
            var bl = rtNative.sfbBookmarks(), nB = 0
            try { histDb().transaction(function(tx) {
                bmEnsure(tx)
                for (var i = 0; i < bl.length; i++) {
                    var host = histHost(bl[i].url)
                    var r = tx.executeSql("INSERT OR IGNORE INTO bookmarks(url,title,color,letter,ts,home) VALUES(?,?,?,?,?,0)",
                                          [bl[i].url, bl[i].title || host, bmColor(host), host.charAt(0).toUpperCase(), Date.now() + i])
                    nB += r.rowsAffected
                }
            }) } catch(err) { console.warn("import segnalibri: " + err) }
            done.push(win.t("segnalibri: ", "bookmarks: ") + nB)
        }
        if (sfbSel.c) {
            var nC = rtNative.sfbImportCookies(normalProfile)
            done.push(win.t("cookie: ", "cookies: ") + Math.max(0, nC))
        }
        if (sfbSel.p) {
            var pl = rtNative.sfbPermissions(), nP = 0
            for (var i = 0; i < pl.length; i++) {
                try {
                    var t = pl[i].type === "geo" ? WebEnginePermission.PermissionType.Geolocation : WebEnginePermission.PermissionType.Notifications
                    var perm = normalProfile.queryPermission(pl[i].origin, t)
                    if (!perm.isValid) continue
                    if (pl[i].allow) perm.grant(); else perm.deny()
                    nP++
                } catch(err) { console.warn("import permesso: " + err) }
            }
            done.push(win.t("permessi: ", "permissions: ") + nP)
        }
        sfbMsg = done.length ? win.t("Importati — ", "Imported — ") + done.join(", ") : win.t("Niente da importare: nessuna voce scelta", "Nothing imported: no item selected")
        toast.show(sfbMsg)
    }
    function importHtml() {
        var T = function(it, en) { return win.t(it, en) }
        if (!sfbCounts && typeof rtNative !== "undefined") sfbCounts = rtNative.sfbScan()
        var c = sfbCounts || { found: false }
        function row(k, n, title, desc) {
            var on = sfbSel[k] && n > 0
            return '<a class="srow' + (n > 0 ? '' : ' dis') + '" href="' + (n > 0 ? 'https://import.local/set?k=' + k : '#') + '">'
                 + '<span class="sbody"><span class="st">' + title + ' <span class="n">' + n + '</span></span><span class="sd">' + desc + '</span></span>'
                 + '<span class="sw ' + (on ? 'on' : '') + '"></span></a>'
        }
        var body
        if (!c.found) {
            body = '<div class="hint">' + T("Sailfish Browser non ha un profilo su questo telefono: non c'è niente da importare.", "Sailfish Browser has no profile on this phone: there is nothing to import.") + '</div>'
        } else {
            var any = (sfbSel.h && c.history > 0) || (sfbSel.b && c.bookmarks > 0) || (sfbSel.c && c.cookies > 0) || (sfbSel.p && c.perms > 0)
            body = row("b", c.bookmarks, T("Segnalibri", "Bookmarks"), T("Aggiunti ai tuoi segnalibri, senza doppioni", "Added to your bookmarks, without duplicates"))
                 + row("h", c.history, T("Cronologia", "History"), T("Le pagine già presenti tengono la data più recente", "Pages already here keep the most recent date"))
                 + row("c", c.cookies, T("Cookie", "Cookies"), T("Restano attivi gli accessi ai siti; solo i cookie non scaduti", "Keeps you signed in to sites; only cookies that haven't expired"))
                 + row("p", c.perms, T("Permessi dei siti", "Site permissions"), T("Posizione e notifiche concesse o negate ai siti", "Location and notifications allowed or blocked for sites"))
                 + '<a class="btn' + (any ? '' : ' off') + '" href="' + (any ? 'https://import.local/run' : '#') + '">' + T("Importa", "Import") + '</a>'
                 + (sfbMsg ? '<div class="msg">' + win.htmlEsc(sfbMsg) + '</div>' : '')
                 + '<div class="hint">' + T("Sailfish Browser non viene modificato: RooTitanium legge una copia dei suoi dati. Le password non si importano: per quelle usa un gestore come Proton Pass o Bitwarden.", "Sailfish Browser is not changed: RooTitanium reads a copy of its data. Passwords are not imported: use a manager such as Proton Pass or Bitwarden for those.") + '</div>'
        }
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${T("Importa da Sailfish Browser", "Import from Sailfish Browser")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
.hint{color:var(--muted2);font-size:12px;margin:14px 0;line-height:1.5}
.srow{display:flex;align-items:center;gap:14px;padding:13px 2px;border-bottom:1px solid var(--line);text-decoration:none;color:var(--fg)}
.srow.dis{opacity:.45}
.sbody{flex:1;min-width:0;display:flex;flex-direction:column}
.st{font-size:15px} .n{color:var(--muted2);font-size:13px}
.sd{font-size:12px;color:var(--muted2);margin-top:2px}
.sw{flex:none;width:46px;height:26px;border-radius:13px;background:var(--swoff);position:relative}
.sw.on{background:var(--accent)}
.sw::after{content:"";position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%;background:var(--knob)}
.sw.on::after{left:23px}
.btn{display:block;text-align:center;margin:20px 0 0;padding:12px;border-radius:10px;background:var(--accent);color:var(--knob);text-decoration:none;font-size:15px;font-weight:600}
.btn.off{opacity:.4}
.msg{margin:14px 0 0;padding:10px 12px;border-radius:10px;background:var(--card);color:var(--fg2);font-size:14px}
</style></head><body>
<h1>${T("Importa da Sailfish Browser", "Import from Sailfish Browser")}</h1>
<div class="hint" style="margin-top:2px">${T("Scegli cosa portare in RooTitanium, poi tocca Importa.", "Choose what to bring into RooTitanium, then tap Import.")}</div>
${body}
</body></html>`
    }
    function pushHelpHtml() {
        var T = function(it, en) { return win.t(it, en) }
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${T("Notifiche push dei siti", "Site push notifications")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px 20px 40px;line-height:1.5;font-size:15px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px} h2{color:var(--accent);font-size:15px;font-weight:600;margin:24px 0 8px}
.beta{color:var(--muted);font-size:13px;margin:0 0 14px} p,li{color:var(--fg2)} ol,ul{padding-left:22px;margin:6px 0} li{margin:5px 0}
a{color:var(--link);text-decoration:none} code{background:var(--card);border-radius:4px;padding:1px 4px;font-size:.88em;word-break:break-all}
.st{background:var(--card);border-radius:10px;padding:10px 12px;margin:4px 0 0;color:var(--fg2)}
table{border-collapse:collapse;width:100%;font-size:14px} td{border-top:1px solid var(--line);padding:8px 6px;vertical-align:top;color:var(--fg2)} td:first-child{color:var(--fg);width:38%}
</style></head><body>
<h1>${T("Notifiche push dei siti", "Site push notifications")}</h1>
<div class="beta">BETA · ${T("spente di default", "off by default")}</div>
<div class="st">${T("Stato adesso", "Status now")}: ${win.htmlEsc(win.pushStatusText())}</div>

<h2>${T("Cosa sono", "What they are")}</h2>
<p>${T("Alcuni siti (chat, posta, social, notizie) possono mandarti una notifica anche quando non li hai aperti. Sui telefoni Android passano dai server di Google; RooTitanium usa invece <b>UnifiedPush</b>: una piccola app, <b>Foghorn</b>, tiene un'unica connessione al servizio push di Mozilla per tutte le app del telefono e sveglia RooTitanium quando un sito ha qualcosa per te.",
 "Some sites (chats, mail, social networks, news) can send you a notification even when you don't have them open. On Android phones these go through Google's servers; RooTitanium uses <b>UnifiedPush</b> instead: a small app, <b>Foghorn</b>, keeps one single connection to Mozilla's push service for all the apps on the phone and wakes RooTitanium up when a site has something for you.")}</p>
<p>${T("Il contenuto è cifrato dal sito fino al telefono: né Mozilla né Foghorn possono leggerlo.", "The content is encrypted from the site to the phone: neither Mozilla nor Foghorn can read it.")}</p>

<h2>${T("Cosa serve", "What you need")}</h2>
<ul>
<li>${T("Sailfish OS 5.1 (provato su 5.1).", "Sailfish OS 5.1 (tested on 5.1).")}</li>
<li>${T("L'app <b>Foghorn</b> 0.7.0 o successiva, da OpenRepos (si installa con Storeman):", "The <b>Foghorn</b> app, 0.7.0 or newer, from OpenRepos (install it with Storeman):")} <a href="https://openrepos.net/content/projectmoon/foghorn">openrepos.net/content/projectmoon/foghorn</a></li>
<li>${T("Una connessione a Internet.", "An Internet connection.")}</li>
</ul>

<h2>${T("Passo per passo", "Step by step")}</h2>
<ol>
<li>${T("Installa Foghorn e aprilo una volta dalla sua icona: controlla che il suo servizio sia attivo.", "Install Foghorn and open it once from its icon: check that its service is running.")}</li>
<li>${T("Lascia Foghorn sul servizio predefinito, <b>Mozilla</b>. Non scegliere ntfy: nelle prove di RooTelegram il server pubblico ntfy.sh non consegnava quasi nulla.", "Leave Foghorn on its default service, <b>Mozilla</b>. Don't pick ntfy: in RooTelegram's tests the public ntfy.sh server delivered almost nothing.")}</li>
<li>${T("In RooTitanium, Impostazioni → <b>Notifiche push dei siti</b>: accendi l'interruttore. Controlla anche che «Notifiche» sia acceso in Impostazioni → Permessi App.", "In RooTitanium, Settings → <b>Site push notifications</b>: turn the switch on. Also check that “Notifications” is on in Settings → App Permissions.")}</li>
<li>${T("Apri il sito e accetta quando ti chiede di inviarti notifiche (spesso c'è un pulsante apposta nelle sue impostazioni).", "Open the site and accept when it asks to send you notifications (often there is a button for it in its settings).")}</li>
<li>${T("Prova: chiudi RooTitanium del tutto (✕ sulla sua cover) e fatti mandare qualcosa dal sito. La notifica arriva lo stesso.", "Try it: close RooTitanium completely (✕ on its cover) and have the site send you something. The notification still arrives.")}</li>
</ol>

<h2>${T("Come si comporta", "How it behaves")}</h2>
<table>
<tr><td>${T("App aperta o in cover", "App open or minimized")}</td><td>${T("La notifica compare come sempre.", "The notification shows up as usual.")}</td></tr>
<tr><td>${T("App chiusa", "App closed")}</td><td>${T("Foghorn avvia RooTitanium senza finestra e senza schede, il sito mostra la sua notifica e l'app si richiude da sola pochi secondi dopo. Toccando la notifica RooTitanium si apre normalmente e resta aperto.", "Foghorn starts RooTitanium without a window and without tabs, the site shows its notification and the app closes again by itself a few seconds later. Tapping the notification opens RooTitanium normally, and it stays open.")}</td></tr>
<tr><td>${T("Tocchi la notifica", "You tap the notification")}</td><td>${T("Si apre la pagina scelta dal sito. Se l'app era chiusa parte da zero, quindi ci mette qualche secondo in più.", "The page chosen by the site opens. If the app was closed it starts from scratch, so it takes a few seconds longer.")}</td></tr>
<tr><td>${T("Interruttore spento", "Switch off")}</td><td>${T("I siti non possono iscriversi e le push non compaiono. Le iscrizioni già fatte restano: Foghorn continua a riceverle e a contarle, ogni push avvia brevemente l'app e riaccendendo tornano a funzionare. Un sito aperto in una scheda può comunque inviare notifiche: per zittirli tutti spegni Notifiche in Permessi App.", "Sites can't subscribe and pushes don't show. Existing subscriptions stay: Foghorn keeps receiving and counting them, each push briefly starts the app, and turning it back on makes them work again. A site open in a tab can still send notifications: to silence them all, turn off Notifications in App Permissions.")}</td></tr>
<tr><td>${T("Non vuoi più un sito", "You no longer want a site")}</td><td>${T("Impostazioni → Permessi siti → Revoca: l'iscrizione sparisce subito da Foghorn. Se il sito richiede il permesso alla visita successiva, rifiuta. Togliere solo la voce da Foghorn non basta: il permesso resta e il sito può iscriversi di nuovo.", "Settings → Site Permissions → Revoke: the subscription disappears from Foghorn right away. If the site asks again on your next visit, refuse. Removing only the entry in Foghorn is not enough: the permission stays and the site can subscribe again.")}</td></tr>
<tr><td>${T("Navigazione anonima", "Private browsing")}</td><td>${T("Niente notifiche, come in Chrome.", "No notifications, as in Chrome.")}</td></tr>
</table>

<h2>${T("Se non funziona", "Troubleshooting")}</h2>
<ul>
<li>${T("«Serve Foghorn»: installalo e aprilo (passo 1).", "“Foghorn is needed”: install and open it (step 1).")}</li>
<li>${T("Le notifiche non arrivano: controlla che Foghorn usi Mozilla e che tra le sue app registrate ci sia RooTitanium; controlla «Notifiche» in Permessi App e il permesso del sito in Permessi siti.", "Notifications don't arrive: check that Foghorn uses Mozilla and that RooTitanium is among its registered apps; check “Notifications” in App Permissions and the site's permission in Site Permissions.")}</li>
<li>${T("Qualche sito vecchio cifra le push nel formato «aesgcm», che tiene le chiavi nelle intestazioni HTTP: UnifiedPush consegna solo il contenuto, quindi quelle push non si possono leggere e vanno perse. I siti attuali usano «aes128gcm» e funzionano.", "A few old sites encrypt pushes in the “aesgcm” format, which keeps the keys in the HTTP headers: UnifiedPush only delivers the content, so those pushes can't be read and are lost. Current sites use “aes128gcm” and work.")}</li>
</ul>

<h2>${T("Per utenti esperti", "For advanced users")}</h2>
<ul>
<li>${T("Log dell'app: righe <code>[rtpush]</code>. Log di Foghorn:", "App log: lines tagged <code>[rtpush]</code>. Foghorn's log:")} <code>devel-su journalctl -f | grep foghornd</code> ${T("(una sveglia appare come", "(a wake-up shows up as")} <code>push for org.unifiedpush.Connector.rootitanium</code>).</li>
<li>${T("D-Bus: RooTitanium possiede", "D-Bus: RooTitanium owns")} <code>org.unifiedpush.Connector.rootitanium</code> (<code>/org/unifiedpush/Connector</code>, <code>org.unifiedpush.Connector2</code>). ${T("Ad app chiusa la avvia il file", "When it is closed, it is started by")} <code>/usr/share/dbus-1/services/org.unifiedpush.Connector.rootitanium.service</code>.</li>
<li>${T("Interruttore:", "Switch:")} <code>~/.local/share/harbour-rootitanium/push-on</code> ${T("(presente = acceso). Iscrizioni e indirizzi dei siti:", "(present = on). Site subscriptions and addresses:")} <code>rtpush.json</code> ${T("nella cartella «GCM Store» del profilo: tienilo privato.", "in the profile's “GCM Store” folder: keep it private.")}</li>
</ul>
</body></html>`
    }

    // ===================== INFORMAZIONI (About) =====================
    // Pagina interna in stile RooTelegram: avatar RootGPT, nome+versione, crediti
    // e licenze. L'avatar è incorporato come data URI (WebP ~5KB) così renderizza
    // dentro la pagina https://about.local/ senza dipendere da uno schema/file
    // esterno (le pagine interne bloccano i fetch a schema custom). I link esterni
    // (github, chromium…) NON sono *.local, quindi navigano normalmente al sito.
    readonly property string aboutAvatar: "data:image/webp;base64,UklGRnw8AABXRUJQVlA4WAoAAAAQAAAA7wAA7wAAQUxQSKEOAAANCQdtJDmS9qo+8mc8aYdBRP8n4JQAioDdwgCOC7r+fgPmPW52uLtF4S0SFrdQ3WFVXWHrLLm0rVu6AStPeBaDXCPxFoV3aHiDljMH2qNufGk4Oubfh/Q/OQFRQ60NxW3bONL+a6dcv29ETABDbXfOar/myIpjM0dHbuIKzvwUJrACw1iDQRSHUB7AnS16km1bliRJkqya/4gLLxCFC2IkEfDexgFsuP0DewA4ALd+xARMgJxIkgRJ4o/71LdKNRZAWOtjAeBhRMQE/Ete8b/6X5D+TSaGQKb/jR2WZ5BnyY3TDJDEbCHJ32EhASrvru7uv9x1/+nd+//37sgwmf+O//Dx8z9z+2zTaUpAQtcRYmCooSCewGmIAGkCZFgDWgRJEQaH0F2EGGAKYIIVQgZxQIvwBEQwIdTw5LEMeAidRGKAHp/A08CDrAhCknguaQiiJiyBFvhmBTykawgpYDjeAzyoIjhITrLkr1OkkTAQRaXBfbgwoIQOIaGhCDXCgzyPsxIugQBCQv4yB6mNNRiGnEIUFtIZcol4SyAqI+gsgGtGGGGlIYLYOQBtooiKQL4vIl+eQMQTBMPIyqICWod4iQQgIKdBErmIeQIqmpoYBkGL6LsTkLWAdkDHLk5PjtAAgUxSCPQwTCDAQkar4Y4J7AQ8j/jmRRMwSQ/irCBOjxnkk0QACYGQJPJJgh2rIagNYSUZkEHflKCYSMJBHBAEFiuWCCWCyA8KkEQKkYceGggCQxgkkUHYdyQiKgEhxxnlsRBMElCU+Pl4TCkSSDIIj6XYGCEgRez4fhXUEUheJxEZEvS5pWL8/niaSXl7CxImIs0lgeQl9K3IyRAFKqMzMoTUUOOLB2GGlRAmNjEVOGhxo2/DUMUtPIwzSp5rsPhTg3Zg8TzFhrHcEclp3wVgWhgeUUKQiKnxZ0cQcKQgKbIwtDwpvwN9TzCBiCIPoSEor9LAKkGWKCKQQaxentwYN54XRBiMTF5sGAWGCMpfWtyHXprB5/2JEVHQLXYmDXnBUZbt8CYoYiVe2gtjwSCB4AAyGI2XLQUHJsBAyBWtw1clyTLt7QORKTBeeAgHlIk89KHEg9VrMmHQunVEmITIiy9YhGSIjPcMAvIl7RiYFu95QCDG91hgBAKrj0FiSS/HQ080ap2EPOo3AVg8hjRPsWjFejHITSiw8CQQ5BsNg0BaaKDQjXi9OxAoCBBAvtkggQBBgWDH6zUkMgMjwfiOPUgMzETCXomnYQhEHsijfM/xGCwRCMNaryENgSAyhPbwTefDCWEiCITlS9hbAiGELBb6bT2WHpoQQiB97hUkAoRUiNTiW098KxEqIUDkCzCAkEBKNDmgRUogIYC9AB6UMwBLTphBGoCNeuAlCmXYg+EJAMMeDFOIPz+BQAwCjDMGBghGIJB/mAQYJ2imdwBrWdAwQPqTkhAPJIMwTpklmASLkPwzEg8jl7cIjXtaiLe8xFjkH2CxQA8skfh7KpEGK/DQ/oBYgad5g+S7iWfCLWuBHn652KUA2YjDJo9yJkC5wy9mWOB9wpMLt/C9QMO+VgCSHmbaeSwzVhKAX6hRPMYnk+O+MTLfyKNyfhnf6gEaT6XrpPHUAlZ9+ioJh7aTAPkbbECAtLMY5BeBkGjAiPs79NiQA04k5GtmCSAJIHQkIYAkgDS/ABiliRDJnRMhshTjSybJjacSl5Z4eiPJL2AljEYY9zbk5CA1f5NIUItBhpcyTDg8BYnfbUAKJsH3OHWfA8mgBMzfsndg5iDljbfy+FDCZQau32GjEEs5La4tNUojlPK3fBJAA3nKvWoEFkC2/GVLeapfJY+D34fUewZovww+ASKPcnOBeIyARftFay1EEnt5MogZSYTB536N8WECIqSPq6+ECIgF/hL48KhIcngTkihAMH+BDIYgQOTZIBEgaIfYrxCEhD3j8vZwkMeQ/KlCDLWQ8nKeElphhD9nUUv8qM84veuUizxF+5lbtFBIenH8Y5JQeOLtJwgPrU+QuL5I0GmxkJ9L4mN9jxV32hvJnwkSGn0GNIAJ2MkJCf4A2DUUIHMAzAQozhk/3A1aiMZjwoZFeMLNHwg5jClPcoOdNOowRvgDCQhoESMmWkBA/oAUp0p8vhlkHVI1lJ4V6SI+VDJDqbwRr0SfAHHMceLbAVs0rmPI8zDuEzDIWNKEA3wPQ4Dq032aYY8lvRl2vudb5Xm3NAXbAoOyvMlzBW0Sx5oxpJOgHgQNUfSNISuKtCDQpEHIsWeMEE6yAMU+AlhriAGkUYCghAuIORLwQgpCFiRaOAeGFhM8EmDHyfLaA5ZHsgOKYTFKYk+BFNG49kb0RGJViVbEJy9QNGsRMYsCV2KKQWwaglFGI7yJWJOIRnQLCe5DGn2bgCeWvAciCXw83GTHOCAJSmGAP0btE3BQGsDI2NXA5AAWAgg0C0AAoR3ino9dY+0i5o1YmM6iZXjIwQCR92YhRwQcnj4kwwr5UIPT9GnL1MoaaYy+H8vG5+Sw9p418C3DgtPuE6GR3zDy/oiFNB7Hr2FAOB7PlEWOk3iUFJ66jVQttJFyMa6OkjOE9TWNeR6EYETsK2JEuqxxNK9EjBCbxggxTkAIlzGEgFbjMaZNHk9PS5NtJUvLkDPbhocRHuBiYS9AIP4pCwSY/4gy/l94D+ZAGaBAkPuAAAfIynm8gElQn4fbZCP0ZpnGsj6ktb1xB5jDJI+nn7NzsbDXTOSNffOc8SEqbbGvZymjysRhIlPlPISGsaxxQiwI46HDFMMQMI72xbbeyTAT8C1OE30CsoBTeDpLDWqAWdj5GbvaNUMb2WnIsmHNJEtOSGcpoZEGHATaMBYIA4GzvqfsWjttPCYHfC8dpdwBIzkJKv8Tq8o7FST/p0P8ng9HibWLmJ8ZAgjQJAIEEH4SYGTgKIHJAQxL4QP8OUmfgIPSjyAJfDy+N8iOcUASn4T7kEZfLOqJJe/BBuFNxBYRjegWsk5MMQj3IASjjD7NCxTN2FPMosDlfCN6IoFzABKtiI+BQRsl/0xT7gRDKcOdLO/bY3m0C1NIuoFogWMUWgQ3eXoswwX/PBDwwjwmlEZ9BLA9AuitWDx6wQdCTp0iGCG8wfG0hBDFYkuLIoT0IQywSSAOEQ3pDJAf7JamaCxpUJY3+evq032aYThEGHa+51t9FsZ9AkZ+v2+G+1xwgO8hPxzHHAf6HKEVjesY8oNFuogPvU9W7CZvxKsfQopTRT+aQS6pGrofiQQEtMh/BIkWEJD8mBzGlJN2A+ykUYcx+iHoBi1E4xygYRGecPMnsGsoQKbnMxOgOCc/ESQ0mgHdLwE7OSH5+UjiY+0Ajxew095I8ms8tCbI+ZWg02L9ilu0UEjC73TXJKHwxH4Oi1riqM/X4VynXOQpyi8sxFALqa+zeUpohRG/RuJYwoCMu5vAQR5Dfq0RO0EeyLMlDwTtUH9NBgGKJGQnMyGJAgT7NQQeAiKkj5uvhAiIxa/fGwyRxB6eLGYkEQafX3fiASJ/5eIC8RgBi34dFs91lby/c92H1CueK78xz3wWyGnHskbgs2z81pRCLOWUc1GjNEKp34MXmDlI+fF1KI8PJVxm4PjNGZCCSfD9PFSfA8mgBOQLSlCLQYadyTDh8BQkfn9WwmiEcW1DTg5SvwCQJDeeSoeSeHojSb6oUZoIkX+bEiGyFONrZgkgCSD0t0gIIAkg/SKPIdGAEeffooYccCIhXzfh0HYSIGCnMSBA2lkM+jr4Vg/QeGp5mjSeWsCq8YUbxWN8MjnktjEy38ij0leCACQ9zLTjWGasJAD54oYF3ic8uW8L3ws0jK8euxQgGz3Jg+QTOROgXPyJsQJP8wbZOohnwi1rgR7+ERYL9MASiXMGEmmwAg/lj0w8jFzeIrRjhIV4y0uMxZ+bhHggGaR5iJMEk2AREn+2BBgnaD7tDMFlQcMAiT89gUAMAgw8QcEBghEI5B/3KJRhgIZdIKALMEwhXmSAcsZDCeY3l0H6gI0CfA0+EBJIicb3b5ESSMjrSAQIqRCpT+S3lfhWIlRCgOg1sLcEQghZrJTvu/TQhBACaa8iDIEgMoQGkN9QApwQJoJAWLxK0zAEIg/kUb7jHgiWCIRhjNdqSGQGRsL6hjxIDMxEwnjFOxAoCBBI8BsJEggQFAh2vGK5CQUWngSC4TcRBoG00EChG70eDz3RqHUS8qh9ExaPIc1TLFrxkiWNBHvrAYEY6MsrMAKB1ccgseRVJyDYfTgiTEJMfWHVIiRDZLxnEBAvWw8WKW8JiEzBlb6owoAyEZA+lHggLzzmiV7ycAAZDEbiy4mwOjAB9kCuyOKlWy5SIwq6xU6EMfClBFFRO7wJiliJxcuX99D4y4IIwAGI+CIij6wiRFD+0uLkWwwIE4go8hAakpD4h0VCEifEEkUcsiDGN5nU0sLwiBKCREwJ/6CQMiJBSJHFYJIn8X3GSGSXh3FGyXMNdoJ/QNAOLJ6n2DDWlgUd32s3PGFAZXRGhpAaZgh+mSDMsBLCxCam8miD5LsVckkgeZ1EZEjQ55aS+cxf1rNMyttbkDARaS4JBIrveocoASHHGeWxEEwSSJTyiX/Rk5QigSSD8FiKjRECUoR814ZgIgkHcUAQWKxYIpRI8qMCSaQQeeihgSAwhEES+fCdCyZgkh7EWUGcHjNIQBJBQiAkiCQgwY7VENSGsJIMiL+HshbQDujYxelJxsgHSFIIEEoyvUwOG62GOybwPQGfj24g4gmCYWRlURFwAl4igIAEBBCkQeNRRVMTwyDIuGMuEW8JRGUEFsCRBoellZYGiJ0DUEFMRSDfF5HFISU0FKFGeJDHWYlckiEhEhIC5CC1tYSFnEIUVnJLIQUMx3uAB0VwUEIAIc9DQBoJA1FYwH24MKA4qcQAPT6Bp3GQVQYZEn8tYQiiJoC1wDcr4CVXFWKAKYBphSCQZUALT8BEMCFUMoAy4JLbCjEw1BDxBELSBA+NBWlYA1pUWGFwyb8XAFZQOCC0LQAAUKMAnQEq8ADwAD49GIpDIiGhFkmO2CADxLGEOADISf9rL4nId+Se7T6d+D3u8yVrP/e/tH74P1B7DP7Cepj1Ff270jft36rnm6+o/+uXXW+j1+uXW6/ur+3Ps9YKxyg/e+Dfj396fvX7rf47lTdX+Zn8y/D/8b/C+kX/h8V/kp/rf3L2C/yb+jf6j7jOQBtd6CPuL9z/8H+J8k7W58cebbyMFA3yXf9P/7eiv67/+X+u+Bb+Z/3n0reo4/ahTcni1NfLbtzpqfCRt8d9gIhUCvY0UjvinR9vcaJf00+6eXVe/6/zbcKojvdO/WTc4dEBbzuX9z1mbFRKj/qYZ5CAhHNcZ6/AWwu6Xo0CaZOoBTSyZq9l0cjQGXYBoDxts3MoeQF6UACYN+3bhl9l5AR6J9oZXbEiN2Zm5iOpvenbBY4BwGVnRjLc+rAkpt5e3RxzuUKEmK7lLwmmvhz6cKzGwZ9nDQOLSOdEoT4gXIPOrxEwMCJEcKOUnxL7Kb9by2gcjTJbZrXKNqBh2dDC1SgSKB/hx99mQe0MTP14CFL7xPYym4ny0x9+raXEsFiYJ76zSVmCPJmVVNHiT4L842Rf2XzJL+rXx2W4J7OvVYULrmCQdk284/Ch8UTc4MGprZhGgLKBo/t6aRKixxmZIFvk0OSIat5/J3HppG2L2eyBqCwrBQ8Bn8xK5TgFLqxTy85Fw070ZHv3eMqwOWR8kqtXaurBt826xmpgOW1G6C8J6KwwAJrAQYT/qmIQekST1HR+A3cefjVD+Nr4q4FD1WYZZ5jRwcrXPtINl29dmvxyL6WYVitJl2av54gogpn/34Xw4ypxQPUhXcarlF97/kaA76+RE1KX+2ePR0zubbZZXnSXtplCpKHc4scGv1ZU+qYmReVlE1tcrTrpQgkElaXmIk1TgWwHWL4hXBTLuL9ZsaWiOeA//JOg72l+ZLM+eVk6zNWQxCZiuL7tNvjTC9sBquMY2OVavEzaE+zf9LtBPu+BzquAJUbn6/r9/erygx8D9ZSt5hnVY6sTn8G0aMbmccLlfJgdvqIafISkG3kvresNO+tEEp/KJT/fCAi83eUNHi3EubvxcBcR4rurnX1W5d+ugUGTK/ZaBlJl7RnGyxtff2XR4CySPxMk/nq9sBUB1lp6+3F/Z2VZewAflY650tv8ldfEjk2jahpvJ/zUMafZhlhcFYkENHCg7mzArFyD98JblnD0w9gvnJpDHe3c/A/jELvQI+//vx+Tc7c1p316T55iLWlIDT+L8YjK3vcwK+Zl2EsmZFB2H3oswqutsrNjdNwNiQj1vSzuoGAYvnAAmTIQj+LruACfE/IU1mybnw3+TZvZA6medcL81iDNhrDQbvHlL4pi6mdmjx9S+Kyxgw8ylELDlbTJVEFcGaeV0Tb0g6k+mHorcwgPns+v2LdRQCb7Np7n5phF1RJ2iyVeQq2+a+dxNwRzfbOSXo7GMf/S9fNvqGN96tv37jcE73IAsT0VBezlaQajWOX4mYefQZrD4nbcng5qnVWropXn2Fcj2SXGVJBRdt9QTLfEfgLqxrQ2ZZnFFN9fUtGvDihHzED6l4NpBKa13pEaQbk4eO0AhiV2Szb+Qwv4Pd7VaVrSe0/45PRTADeSipbPAT5qIPMSeNzdYA7j4GoC36ZLkTsY9/FNILAD9r8ToBj+j1D2wAN4lCktjPEbtMBiYAGjDsiE/Wvk2HQ0zDAEeKTSrfEtuTI2BRVoa2B9lsyf1XEx4AD+7npAtIajrf0GqW68NlXCn47y8cgmq6gBCHIPwjydEnSDMgUSc7gXaIUdJlwtBuiDKKFejHCRzAJuR3ASDdkqeSo5bruE6dvtNbCvHl53Ooi9bImcDyRwJzXWydsg5cG8JI6BiUshP45VvhIvw5q+S6gxjt41msubqv//emomd9LuIc7TdMmiC8gRZo4GPRNOdSv6YE/yZl2cZWPKKW5k076Nzywv8jCErVMixXTJJ3XKFRUXJjYUr0kDezwX2np5kBqhjWmalV01M9eR6e6fflMfBUgCbGyWnLxehWvIqjVy6R44ErIS2PF3l41ayw/gnNZ7rEAdUx1NbDHHO3PXU4XIDTfdIeJRg8sd4GLRzVs02BwsuZVvIcNAMZLtE1/5G1BWsQ4qzUlRu5/Z7TMY9JhOpqZjw2e4EiP5WykCS49dw+S3c9nqmqTZu+RP8kFmux3k94xImvHNtDg8cEnYKYi6RDGBcNpTt8p6OLbazkFcJ8Fs31e/n0UT1rXIX1Juxov+ZeRfTCBvcU+Nf+tdrHYroADo2/FJsw2zwMxnCXa3XmU0PeGYEmMtotH13T7epyDsBUpQdsZnC2iToyuBYi4lP5AAx6CveOsxKxO/nAtllkYMKBGQvwOzrBKUzg4IrX87Es9uSPbj99Mo8LBu3Bfz0QyuyZGjNcq6rlf7LuGJl9qHU92PRZO8QgJBafgTY2gbfMW/TmtvpmlfQboqR7OBe8RmvrOh7YfZCF9nzXAsbCZJyCTMhfdBQX1lPz0fYU0NfkTY0vMFhFTHyss7HZOU0B44spczY2NwFba+wrNISjl9KTEfv4PZuH464ivaRAkeMuL+lCjPaQ02qRSukb2qQ5hxTjkJPCQRe++0gS+KUJZ6AoELChMrALU8lczsMdcms0LHaAzSpagSFePh/lxRgn4esUwkDEDGxZ9O0BHO/2EQXsmA02btcWot3+8eEZGAEB5GGyHl+aK2hoi5W8/KMUOahlcK1mLz6biLhkaqNCUvdaRM/X3c3Zf3a76Fd7RgiO+s1lo8xqFhDqxjvXzjxYFugTW8cVgD1jqfeJziLsrfbZjL3PCo0ig8gPkV7/8+LM1o9fokWBiZ6x/ko2bQePM7J02cYaCOHguu/vb6PXYIYw+viLV+9vn06N/Ia1VIcrE+ck2NFaPsh9Fa3tS9f6kMFrYvAIKLQA2L7hGH3JGrXvYAzpqclY0Lvlv6nkrZtF+KchQKd0GX71AArktsDik77mhspyK7IEyxp5aDEMKEZffmADyv8rATxARpkOIMaBvO95BeiTgVK3kokMkujs0rJAoNjyXtTAoChQXZTEoG1kGR01KUE/kYO+ANZSNbMDbacb2nL2Wm56O/Md84CEVvAkDk/SI3C/b6seosfy6ag0NrvEEWHoD2/8YBvnMCE/YqBEuVUZY0V1HN7hqAd/5PUmqlGkJlGQeqkUnQYKrq7tgAbosyA/p0NEhvDih9JwaSDB9pI3ABWOmdaUJx3KYUlCwwi5REkBqKI5A8yeEEkfE3VhcVLRgEjubZ9j62J75sh5ACObWeeRSF5AaweA7XbUrjaOyKdZRZb0VV8QT4nO61G+7utPeRZ2TEQQeax2OqAjhvjkNPHY8rHMeLD3vz/RKHvFlxbAovwFNG6M5hynKXvAsmexFAhOTwlshu4etRkuOjl0L49goOfIE89RSZr0j9A5c7CFV9LGmx2C1ap4NP2olvDX8ZTWYm5vV2g9VRid31Fsqr/uOg18Z9Os6fud4zW8JNO2ZY7ffNejCGkyIj9gdoBaX0LGfAvI/RdXPJOS+Dt77C4YwTYwCQ27k9m4g3zZfAiIA2Rilom+/9xnV/CMWB+UnVBhW6OaWJDQrf3VXH0+nwUn6QVp7govo2HZ1iKxXTmaY9sfq0Wc3eO507wvCSEHiAqm/wfxM1Jj6MUX2GCkTCNkL62z2Y4c9pY7nmEFa7KGKp9amJ8U5LyAl6RJpwNzGFJJgvTiAySPT00h3BxzYDc2CJn87ATxUSDxsmYZKOPDvi/4xikSO9QEIB8/ZoiL0Sor5XSXEE8G5s0BReYowZFBlaRijCO0cdH2JePL1u54BUaxWYI2RwxbWGcND6GE9Ahu3kH5C7OPY+vbvtqyOEyWb/0JcjHGP3SACYF6xm2vldfTQey3AKlvfQmhu+YsBmyN9T+THBcwr+BICt/wREeODmVhrjBWIViNIF3C/HecBNTfzk9X/irhFyOpJZuckWAOYEJCszRyp3EPTIQAcO81fkEqTm9TMtYXY51/r8kHdWQrsHZTNd8iUJTKp9M5XnR820DfqmNnWFWz0Uh2lnXh6sYsLdV2JE6gDHePpUkUdooOOWpZ5yzGVUXtkjTA1IgAjCwqej9LXMzYAH2vvM0CvywKZIFmc0rm2cVJdqlDfS95mvmqNqYlBFAM7W0mT6P/t8Q6Jxc/yM+dTE4WK2cX92cnES0gZbxuYrbVJzaNtl43Q8p4g/h62DAaAugOYjRX6C466gKfMpwX6uh6Zk1rrOWAuA3xO9/tUDwyed8vAB91c3H/JfKQ8tGMc6Uz/mZTgheLQaOxBiHD6cnX2ONG1E3/WExxhwx0x3PEAy5nNHBFYgftHLUmxkROpiBSdsGNU3rNqRAhYi4a3whweId3UtnQ5PXkk43yXfEw/LNlP7hijLm5vZtPHpoyVGyuR5/ssQBd6K9+w/XY5ckA4zjiAM8JLweeUX7+pgzG8UEcdq7RYiYt7hmoTn5ELG6BJNvToVObx2o7MO3PQaTZ9JJHqE6GRMdadmP92B7un39fYBQwlG3UoHL9SwwqgMHazvNsHP+UBE7AKKp0XXSNFBOZZpTAvSonjcqO3CqfU45K7/FZhfLFTkhbdQ+YnYAoz2zHoBejJod8YhhoTL3Gn8L/zTnuzX+uglc1GcurGMkoeJ4gNNaWjzLFfgdGbZYizx+FikZ268aCuQUoZuRpdEzjw0x2wvoWr57/shutyjPGjHeJU73iegV1A6mCbQAcdaHw+Mdia8DWdKSefnZdfV9JkBm5j6QvIQ5zjH89N8SHn/Ev7EPUaFhCAUVHmn3ogSVYh86FXslf0igVP/kEN8aO6HIZ2OblLeI8I+uVPHDEj32wTTCKMbuSBuu3dlXVyYmRjFDYGfzUi7sMeItlZd6RF3V+ZiLCy/E3YV243sg+UYy9VPJeQHuURUa5sEtCsg8Nq+C1C+ZxBgJQPLiK4oz5S63e73gkMUMp1C/uHWBFP0isIzmFMjsCkZo52Gz3rvsCP5j3IENdsIVKj7lVIqOY9ohWU536aPLf8cBhrVr1btemJANnHdg6Rz/IX2KF7jGPEi3WdoLgSu65x5kPS7IIH14rKW9ojjt6h7pEZWzKseXcL/HkzzWrNUjlIVl5vTI6NIHwuLWhYpMAmvN098RUZZdbn+YbuJ4Lm1KMEINvYgF9HhWsSNi+b9v0YcLNnSD7irZUtfxh4EwtQ7+w9MlyXM//HkNOLeqFRFHZw9L5ckmUmPjP4KHIk/iwVsNQhevfQE6rIVcw7AnOYnm1tC3l7rXY4X50tsr1J9PP7NXf69352Qeg5y/25w7kkiu0IbQQtew3XeeatwmeRx8kqsNk5XI2lW7Za62wRrOT7HGCsF++o+D8CkZjCGEpxULrvidi1NXx6wLFpp7ynoHka2/Lx2dmSunLChC6WmWlXz8AzWSlqTgrSB0T3tydd9gjnOyPF60ij172gK3yO7o965jrHjFpnJH8msecGvxSs2dz+9WPfKUGWd4rfzLelaZJh6tTRQ0C266NYS4m+KHRUm9wHGf2Da3B8B8vDaidcziz5hoeXLgOB1gIsZClHZNWL7GNza7AHZRH1h3p2DakkK65Pt7m0UJ92t0HE97dHPGrXYhAsmTy2achvp/5Zj3tbu+hLh0iiYV2ef79yRUf1iDkDyQ1fEU236owiS5uBD19/4Ih1zp4f1ilSE7Wp+w4oW5LL7gx8v41sVq+j6tQ5IB6+/0tBynzqCheJUFXeGAhPj4w/WOg/t4/7hxRRln+qN7DYB6fGRHX6m+U7MiECntJMg/T58G7yBTpFMCm6wi+acgH8B2IA21YpiBBy+snW9mzSmSsqichVAtdQmb7LGXcJuwBU9HV0tMVO7Mz1BJpSMztJR06lnYF7+uKbp5Ryk/l67B3oC4navWoLxUvWcXmjipckY6HcV2EagR1bLwoQ4FvBG5lVKo/yTNZUizfD3krTBjJOr3P85od6C37mKudi3g2ICOLzEeJVBcN/XVYMn+t418S9XT6zWqrqfdQX6w6ObrGu1sYkbWIvbdV0eyVIUmUSpOCGEdc6t1SSgC+DWG2PyEdTB+3Ph0g548Vs5CuBejHw2wDMEdW7z1DfVX7J1idVkbXKZyzN75GSnZFvX63SSBLqmXi+IdjlhqP0LeEJiz3M+8CGnYunk3sTIF/3e1h87lU1v2fYJRIekrIU7bo2Scg+x11Vbxu/0xAZRhcRsctSPf9q3kQOrMMixaOi+Wwe35rZ1z4mhhn5OWn1tYTCYLhBOvxcDsTZDl3Nfi/vyg+TSd56l1vj7mdUkw6dRgoca2ozwUj2ZTGoANwfRKE+40fDnW+mzCm+BhvySMyjC6r/af0bKn8PA7TdcLYXmu5F8GYCPa9IMSTiKE9necrgnzde1GYwl+01jyDufLk08kdOBwcZHQ7Xf7v6OV0V+j3P438MSV8P6io73jwajP24N9PdAAk3MEMVAHyNQIwLQzPHKXAjXFTBDu/uPCAvNf7NDFnlCOO/iF2jsDy0kM+QMx8ntBIHdj9onOFv+kumfwE1o4C7iXxV/uNuHVoD0S1Q4vNo9ctGlfNdV11FIoiOjgdJdDAz3n90c8ME9OCdtSPSaZxk9TeDFvhBFXgXunxjEuY87Qq6kRK6TlIp+vY6k71fvFkKEgSh3RRPmIJgbMr2ALVMzObwf9rOqcCir8GUN1MnqtkdNQE1BoNJaXodAjfwKomcgr2mDRMJabNthNgs/o5j/bvnebcPdSQfTWud4qL2JEc1unpglSyCFEzq/khO9fcBPLVZ0bDawXLK24X5mo+S66GrJOiFW9PUK+/bTsW3ZnIC/9xe53eUr/eouQ0U1AyG0Ijja6JR5t0n5ZJd6i2Ze8JQyEEngVkiW1ymXDdlHdMnvsoFm/hWVLfKdyh/Okheh/D8iIQjpdSuca3vptdbnUUhqLZt5/qMIGI2NjCY8Dn+KO5+V0xSAhmTXqEWttinZ2TYZ1yi4vEeXUDB+ZFpIut9Lx/m8B6Rg8QsKmTBL+y5viLo+kQiBc45x0Qs9FyYmMUXdF7KYzhphTUWBMSWucs4rFpHillGy6dXsrNCLBdncTaO6xtSperreHoMc+sDEz2QapHo6dsCc41CN3Cq1nCq14/0cPIKTQ/hCpwHgvV6SwWePoDmLK3Ma92tPrWRZItD15WTVToFhFcdAHElL9tOW/ZEsnxhG8XcPRcQiGVyS+mknoajGYffTxs4tw2hLCyZqz+Ipag+WxFTjnE7NKuzMER9S9agnjVPQCyj8nHRTQuhhfpvRM5YypFukL9kQzF+tFifcz2UVsFHcP4dwXeMXStpwmmecrkjGnj19Eoabve8UK8+23+qF16mG79Hjs/W4jivMLEwg437BCTOFI7m4oiH1u0BEAkqWFpE9HabuJhgy6tnkEGLDTYdlwJjc0mBBczhf1l3KWbyyHym2TkXWOtK5/TL086AC1mR54e9f1ur2K+kOWRs6VvRLL7IP+rH2gpDItSgsod9brtjyzZMHxxyeGt5LkTdBzgGWlmafuPh65Xkz4+/PvGLeAPesu+ZoVrRr4LlhP4vDqywVZNXfhb8zwdjSzEe6GW/ByMkhE33PbmoVbkJi9AQzw+oBtHDWuzxoQJ8YXc9z7G+j6AgRfkAm45bNwGVy2PUoYdYXOclilbNvp+h8DCZIsM3vm7tO/Us0CIoSSp9u9+/8zwPa18w2kMobkDlVEothKCpj9gd6IjcAUm6/EuUvYjXtmRUSbixOPUXzvWcakJTD1C/l4dad0SXhlzs+Mxtb/lqPs97mLYw0Q2/EoTRypI/jV8xUlrSkdlHSWJ322NBbH/KsByV0AtrlBKZtvTzBYhXrRe7J0jgumUlEtSwR8OoRoBdKC5l5Rvbw1K6GPIK/9mzIVcJobvjCX9sgK5o3qBybU3O5RO2Wl77WfXFUc/liKHH00M1E2NG3/Th+5K0d52oAfyjYbHk7gSVH5NYKKDyIEKWwPNS2n5zIMryrfyLc4IxxW6q6Xy7EylhSamtI1YU+X6d3nKuiZzmPKZt39vuylFP8H+CPitbkPC8b8CeYhIQdR7xJxGvWP8HOMsL1LtZEwW4CnNPwUd+PoEyKiw3h90TWktNNK+IrMIW15Vge+GIrlUgnO4DEg0i2TbqceqwkxrOMkkoAeGrHnFt79B35ZMNHV8mX9hi9XVkieFWTOEMLO8CPHgJ3aJcTVULXdZPMZAaPDYM84LDxW3rYveHWqun8Qc7fC5kgv3ZgYasyoId9xlQAfaXtNPPKk2655PuwNRcKLyLUXtxufi2t0nfU6TO/ZYEFN34F5X+uf10yogN/lClztTYw6u4OYOP2x7J0dpqlmu+pH1mE/RU+0hF265Z/Nyuqs0D8hUSgV7gxRc8daEgeijROLkF2ceNXevwY5CKoFt+Tj63Iau+4BadM/Ol6C9zuN+K/OriOq0mYNGZZ3nNei9J5ublV/2vj+fIuxt9gY0WgaYIw3DmtmpIHtipQmdkUJfiwn1TQeMu5oghcgUlgEljrL4XlNF1Lp5MPkgmsgyxe36eqDSCDMax3ZMyWi3NEdhUdobBb9vI9XK9EsFX5vzdVDrrv33gM19ccu0yxj1lcskNM4Wk19INomIz4W8Y4acyK4Dkko5CKxLTACO+EP9z2Dq455DMoNod0vazqpbsEvBZUfrmXT2fhX0yYIl7PsU8crrAy7teC+/li+DPGtdj22w+kflYTlfKEihRz5ESl9f6FtqnQ1lwvKMo9Uv5dMJtfFwbElXPUy6FyRDjRAVUm3zwK4bN1DY0G63lTjXeppT3pnGxFkLkZRMCR+ZINOs0zpMpZMRVpDPbpihNP9F54MlCxBP9vXOzCAdZnanxBJTtzG7bfsT58nNfSlp2Kv1TGgP2HVGTt+SIClnqHr8vI4yoXC8Pvi2ahqLMnM9YmCNrY91x52AyFuny5z8WhlRWIFE+4RF7HLUggCDbTdXeJ75zTGE4ZjR7IX+0zCVDLdP39MrRjyjNcsYz/gXjlkQ7skrs9rKG/0nIQJsjVp0KltsYXC2tmE3WQ3/zjMF/PvMGi2ZpU0WkfcsanSbOh8Mp9/xtMaJ2qDbYxBdBQR1H9fIZbetS+yqECV+RYiPX/WcngerUXAt75qlhPNtCCNc8WPOsQQOWqfD7mVA7JvV9Ne+J0hb6rIxR/F6fidOHaPSf431ZysWPKFslRRWuDeKRb2X2jIhZzMBxOQ84fJiSo75jHsWKzqwvvNfnBgxHbXn6W891nNb/mnmHdFMTTzc68H0NB8CxESNYgrI8XTZ4GhKIp6C3UUQ0r6xKgeUFF/m02l82k9ULZhw+9ejgjdyNiW8VJZ/q90pg5Ar0pRlSNNoClgTLuYdvmncRgl3jl9Vnz8LwXKJUtrA0WHXV2SD8jy7xn/yaHJrmb3iIXj2uumpgOwrhUu5KjKAN0tJdF6J5ycQGQxNf/jsJbCxU3CR/fntzSvWCB/J5aCGmOnGGphyoZ6DO3I4aLGzBxeR47vK8NJtksXTM6u3MZlEEBPvgRJShgqJS1Zk06rmTPmL/Smv6ZmoUrlqJLJPqFp3pPYm2E9hfBI0/gWeOB3uU0vnbxvm+ceSaHh0RqE99lspQIfe7fsqQVkbOusB0lfzDXDtkwd/RRf8s+6inyVM2ViQFnrHF+WK7whKA+IyfFLfa8pU4iV+6+eCAUMigrDGqHu73uyGBbR3UnNitwsM4NbOLNQsNZulgTwLCathHkoAqAONOhiS0p1UP2r+QZ4biGeicqse7pGQYccQDRMf+n+5XHscEDLr6JPkNG3C4CQX2LEmIWIfZHQfS7pZ8jkS6WDQ8tE/gr1ekjEKPYa/xc/iodlJbnWswBuYwopw+23SwmyGaNZss+Z1hFDGgAqtmbLqSgnCBRl0lgqjU2DBYD+xvvSg0DPNI5oRrDW0i5j214NI7m6Y3clXDEyALT9mGX8B+uJjnP4CZW/tgkYaqwmBBZ0/klGc+H8oQvzAgHp5NZsOJJAnzWU399q8Uo40ONSusTmRd5t73RF26wcWjuul85qImBc/rktxweg1LRpQ11iXY4XlTZ3ITQZd0fZlnqsNaAL0VNtULDYXaj5oMvikG1jKyu5lv6uXZN3RV+R3715I/zBBcyZXv7KEGJ96mFQtx5X+vqxqoV0lKQBLulmrNOgBTsdvU1Z2QbXMN/fWMtRi4CAlQL0SVUT8sDZZCSotR9gRitE2kw5XGIzJFN8XheXwasHiNGMvywB5OPIzc8aD2L3LLtJEfY/pTV/LEVY8IOvO0cJ4Kv0+YoNhLPKWTCU31ydb6Wm1VQcVotg+vet0hBs0tLIjIPu5rtZjqqyTvVolzmkDhiT58HzjzId69sgHrOQzHukGWhbJr5tm3ecnXf33x/CC796bTgvRrlRFHrKiqkoDAC0R+wgHcdtoX6ZIcUV6U6x43kdz2G8bHh+FJE5YZaK/ux1JPM70HI5W/2M3yQH8n269mvRuK0HN2qTsQxwz6UuiEff3Cb0wDjJwSAm3LEPb7hWHYzob8pKS9ArOZaasmjUF3E1gcJI1rPRlq3sw8XFF9li/GsTojTlZKLbjmo75Kw0zBWuuL5GBLlRXjJYwb4zA60BbFzHj8eg8IiQI/kw0X5sqaLX2bnHFkCdi7+g/5uzk+duHUUj8U4t/0BQ8xumsH1FChpISx6jzMJ2GjS2rnEiJe3qU0nFQQuYzvF/rnP54RGIP/RdfyEYN4WWxBbVSO2exF91YgWrqtDrjtVze+WiZ12DJH1Sa/IPpEdZD8slhL6+N3eiHZoQWRRahs6tBjL/ra5G1QxpHuJOmjOqHTkCjF+64SreAM5kZbM7fqN2loqjD8c1uLOnjsSFyXkX+cOWlcs/dfic27+5nlgxTcOFphe4KmoCcseGbi80fUCnZ4shp/N8PDPC1C3MDSefTsthIkBbMr7Nu4gdxgsQ8kmLAMB63xiCf5ULuN4JWeGap1Eh6sHVVcg9rGp26atoU1lC7osCqNkmUv4PcSvlyXVH8F7opa1quGxwQnh83NyHlqDtKvSoRTf00j5M1q5EEt+WF0RJy0XTbescvxy5vR9u9+1sy5UAFGTmXeXhUGbXc82ibQszZYNrlAxH60P9/n0XWc9ljLMtWJUCHvXKjx2nH7W42IAtDGPWWMJv/npV/RwFOepFh/YFPU42Z44R8RvdDrGt6MuqA5Bkdh6f+htFWZBcsBcKR3HHMAp0Owki2hNymYFRlWTWdUj9cfq3L/QfVq243HKgX91iyp0Ap9WXyxe4YS2aWYF5EoF2Twlpj0f/qKtJ/620BsH26XYIQpENLhNA+kDyUD+rwlZmP093k2ROeE6UWwbNUizhD53IM5gri/0i7LNHJ+MoiCCI5+FN9+U2pXxC1/z2v3LQ7OxODTMhM4C6jweEjcbgEL9OKzztMDOse1qgrSgHWa9O+mdJJMyPvNCjQJjPsIWTsydtIV9Or+bibUcwiFxwftwTg7Ot3RvJ6GnEYL0kyjlL1fiLratZCEa3jcLA7+ObJj90l9/vaMsa4hVCdL10zSjvxHSdJ9J0kEWKWu/7PoAjqYversOYqO0nobp4EkZl8jjTU5MUeXiaTM9q9R/qN4+TthCL/rKNcJgQunrLCxZMxEqDtSvWxidzxXQa9S7b84Hq7/1PYU9+xuDnfgMyjU4z1PmYzgS+GuEsF/nOaBQ8yR4j/Qx8YPSR7KxYbGiPGiXztk2ta+ZnzOna4KD1Ygbd+SNF5shNASidtZKorEFnzn7mgGVEeq597NMAbOiB3Ko7gUyH1n2ON5TE0nGlcy+3mqc1MsHorf7h1PPmE0gFpOlhGTGOAW2c2DpX78xDAUJLQmJsN7jsMU8wrIY/6Qj7WEtpdFwGpyO2EWEjgMpN0jb3UwIdzO9ehE++NjtlbR27kC/I9xatFVW+wZ3JzQkoKBeD+qpkrX4cNWdKSSBG19BEnEEYNoLp0ZmHFv+M9cJz8DuBWrFl7eCUyfUboBwRlUyphLYUDf1khny/Mq2QYI2pwB45D7ljyZL0lh0xaJwQNL9LOH+igF19HCxQGdpwF2csiivwAP4AE5/DP9t1qXUUen20Ac0q78n81Vb9iAf8ljtTiunNk+rf0dowmwbT7PYim/OeAFrvFv1L20Q9wLxq+ZCYsCpko4VS/wwsCXGBBKeG84YFDadGAh+YA49mkJKHZKfcUBgY467bEblaUjj9ISAQetwMVjD230tDN5f0X5F75e6y8LmM5Z/juWN3166JWpCFmcmVJ9jpciDHAMjUdYK368m+p5r8JyxGOwdVQisW/vlBiydgxFYjUrHYDHCB0MtVNITAMhVd3wcttFaOlCBvT9p15ToXgv+vVonC7gW4vdE5ZDxpimhg0j40LVUD1sgFOnKo+EL/qbjGEO1cIaUB9EeVU0cKB/9f9cd9Lh8490SCOOP2e8RywDehf5zLLCTDMiK5sRdfV69erxbZrpuZ4aBkh7j3tjKtlf5eoa7/amBCrnFR3v9wGKSaeXX1yGbQDp5UkrjuYVQ6nuPFzUt2IorVHruBGbbxBrsw72FbaxkpbZIt6qZE1VYvPkMyWiQ5PVm+mxC2pNRxC1BuzaTA7rRkiU13DUMHqBj7sveFx2hfNc3DecsYz2I/4rkV7j6B1N5AlKYL2dmej3r1VXoH6f2QyFLXEjbTF5ixVRKn7kspeGatHLZTX44Jog5FIIjrmFxGXLuljlxoeYQcQlDP7bbFNoe3vGZdh0SAEOtmAJ/yXHmkte40mRerGNVvtn3a/Nk+3Ci16XYmMtFopT6VStUnx15cRy6mx6UNXGFl11NSKyTCJ0cVMa+CsxjrF5OeevHrjH+8mR9y+WCrTnOO0Udgvl+htufGZ6YG8nBvENpY3jUbIUa/VQQVXzmRpT7r2ZayKz2MVykEJnz2eORXfBavhJpNCRh0lXh+IX44yUY4sHqincFBB9psVjJGHvdcMCsAQcQjxvi9pSN7uPXnqUJ/nsG2oBGxs9Ag3a2CVNPy9YDrKM/NruHsvCTypg+YNv+14fgIMuBht6yMUbW+Jk5m62aA0d49csRojG6KptdIR6gShUD+c0naMI5gQgWld/RVu9Uu/1TGUvzxrvl3kF27M5+s29BtvHeyKV9gEMK4gErlFaxXZByQcGgMWyCIzuyGXJFt9tys+Mrli+iFncnAHfyr28cYhOH3xWkJVMBDPP07VopZNZ25OxAqcs4QS/V72AuYAmRbTh585MtT+2vpC1R+/Q1qPFL9XH1eg8oEbjP5S3oes2HeF90zwO1VfP6yvstyIAIzMnAwwNOGdyCsNIYdxf2bdRqhM30AKto7bx/FRLLa4T/Hx7SeNMZk7dbJAKb9HyflrrWzA+xbtao3Xj3KZUlDPH0Ybkk/k5kA8/WIDYtwI6kteBHgsSNKyDfb/8acD7VEc5k+khr5bQutapReQ6nDH4iU2muD9JSJKFeeKHQt6/97Kcp5hFIq/0ptVbOLCik5LWO+BW8v4h1tm3zMEkFAQjFsLRbHAHMG3mpKW3cLsJ3b73jQpQWMP8MQmaJyGK3zFVVjX8tVsue5DHruz/fWLGi84hATQuuZB8XxO3elBPDBS6B7JpWFRkAOQh6KB8vX2XMuhQGf0XVSbac6qfebwTo6kKDtWrSgSg+yHTtn4DPDyxt9UMxJ7o1g97HSIs5aTAKLqVFnu33XKsJsTRiiC6WJvHG8om9H58Uv+hHQidi/QPBcmf21PWseWr+qV8QI+7iMzhvwhVQQuUvv7U3LrsF6+xa1Gzg69ozyJPLwr6xfYSCJW336pM0PtnNG6e+UuWc7kUd7N2cxzysCVHT/VaCmqgctv7/fPjhuJD1WtnS7x6MdLor73uWxjg4HDcbpLrvrNYguVUcJDOFg6uwU14LFW8PaGdFAh3mdxMBluuIgzgomdllxbvdVMrabsAKztq9wViLL3RIoYEq/bmJips6S9f9mXH81vNRp4QCkHD2NSeivNq7syNyws/o1oJMjp2d8Q9IrdwaGxFao6aW3XsaeNkUXbkirDV1RqrnP8i2aUpScO83/Sfz8nC2kqR37Lio1Kt1DufUrygAkVTGJyfAf5wNrILaDv2H/5hpRTAAP0RQS3zWAU/kwenKoinHyE/8P8tyaPaJc5+tX5E6CQkDt+RMzYFkY+HOTi6U+NHEcnwhIroUWPA5l2AHHcDVhOPSk/ZLLkE0mFlt3/bfhpsbTM90vpjPa35qfYHyEfnHIb96M85kjeZuZ4ouIozZ8cul0GLrK8j+X6o3vr+k4krn8gfYTVEAwVIA3cokAOZvgUM/AAt1Dw/tbd8UyWyqiX6NHFWY/xukLGpitb0iMmzPNvhol1XrUDgAk1HjZzNO+a/FvqOmRuXAzdXjIAEG6SLz5ZTFhf5vNifsICsJAmTAPowlDH2yTZggZksqq0wWEZi4d1y34thHt8ylSCq2wKy7ZdXcWsphjxQGgg/ohvLbUPwweUQu+Y47hkuMkZyHJC07t2SWBIaBrFq0tgMnC8FJDQz4KigepEnm6ZHaTqN+ZRPUpha2A1sSQQAHbq3R1s2wVtr16iJ3MsxuRDs4IgwPHRNPiQlVYqa4sr5Gn17vXNAxfJfv44Ienqf4cenvIOG0cxmeyPqqZsCsau2bGnDeQLT1wCEB/lJ4r1OY7j6k9v9HvZ6e7ML0jzu2fvhf4a84UfJuw/rDSMHxeFf/c6MztHWp6cOtjX2r8QTXjRM1nwota9Jn2mkE/aiVoJMH9LmHF3Quz/UWkk9tkqpn/uOeSZIay9jRMWvEdHYTmg9CF73j9+c16/CnWuTAawKHC+J0sgIKimjVVO0SyDOlWi89UmFvQSUa2xQZWNijyRW4Y+HD/rd3RVSMWVlOXJamq64rczrZn5ZoL/HfVijm5cnOQfwS17jBf3rgJzk9kYhSC+c4/tQ8wH75hf8IOD9WTg34b74Bzw/u4wAAEDZmus3KyDhMYH1BUdKxD5h2BIMameUK7WP1rOoWCGv6D7v2p3PItg66LbNuRqSvomUzXYE5iRoJir19XYuaowKt8KDUCTyBz1xlIDHMMqIcwnBdftE6gyQ6Cq4FkikOL+9nNbjiNPf94+XcSA+5t4iMMzKZWI2TALh5iRcMok+LeA0PwB/O7rbG33t3H+FDKt74DquIHAtQattGfYfy4QJcj5IfhHsg1RnBsuqd/P/Ty6GwZvnfSApQzaX8g6dlJTqcRoRrAMN9CXGrxl+N3RM0AnBN2MQxB8X4voHJKm0NacwIbiN1O5m4MOXdI549CWPyFwlUtP9RymLVZyQHexNrRF4sM1zWD+Fbnc8l7xCzMJUpg6XIUGCCQ5SEoEZRldmdU4al7d92lF3FzC2VM6AOzapNUMaMXwsqPdifxehHEIZ2Yi7puzpVHZTSy26FKeR+8IL7vdc8w+8DIvi2XZ1zkfRA3a3E6JubrUWpEWknRSbHz30nH3euvb4YH2q+2UYoOG2JnATMbAxKAzywydfjl2NcGbvtjyPf74Re3dx4r7b4ea6HJ6qDmPtf1+AHSZ+L024DDyVfHObE3lGiD3FAYkvrneGNM3FD38Bhvlz/0Aq8oAAAAAAA"
    function aboutHtml() {
        var repo = "https://github.com/RootGPT-YouTube/RooTitanium-SailfishOS"
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Informazioni su RooTitanium", "About RooTitanium")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:26px 22px 40px;text-align:center;line-height:1.5}
.htitle{color:var(--accent);font-size:19px;font-weight:600;margin:0 0 22px}
.avatar{width:180px;height:180px;border-radius:50%;object-fit:cover;display:block;margin:0 auto 18px}
.name{font-size:26px;font-weight:400;margin:0 0 10px}
.sub{font-size:14px;margin:0 0 6px}
.by{color:var(--muted);font-size:13px;margin:0 auto 16px;max-width:26em}
a{color:var(--link);text-decoration:none}
.lnk{display:block;font-size:14px;margin:9px 0}
hr{border:0;border-top:1px solid var(--line);margin:24px 0}
.lic{font-size:14px;margin:0 0 4px}
h2{color:var(--accent);font-size:14px;font-weight:600;margin:28px 0 12px}
.cr{font-size:13px;margin:0 auto 4px;max-width:30em}
.crlnk{display:block;font-size:13px;margin:2px 0 16px}
.foot{color:var(--muted);font-size:12px;margin-top:24px}
</style></head><body>
<div class="htitle">${win.t("Informazioni su RooTitanium", "About RooTitanium")}</div>
<img class="avatar" src="${win.aboutAvatar}" alt="RootGPT">
<div class="name">RooTitanium ${win.appVersion}</div>
<div class="sub">${win.t("Un browser Qt6 WebEngine per Sailfish OS", "A Qt6 WebEngine browser for Sailfish OS")}</div>
<div class="by">${win.t("di RootGPT, con Claude (Anthropic)", "by RootGPT, with Claude (Anthropic)")}</div>
<a class="lnk" href="${repo}">${win.t("Codice sorgente su GitHub", "Source code on GitHub")}</a>
<hr>
<div class="lic">${win.t("Rilasciato sotto licenza GNU GPLv3", "Released under the GNU GPLv3")}</div>
<div class="by">${win.t("Qt e Chromium inclusi sono sotto LGPLv3 e BSD (vedi NOTICE.md nel repository).", "Bundled Qt and Chromium are under LGPLv3 and BSD (see NOTICE.md in the repository).")}</div>
<h2>${win.t("Crediti", "Credits")}</h2>
<div class="cr">${win.t("RooTitanium è costruito su Qt 6.12 e Qt WebEngine 6.140. Lo stack Qt lo compiliamo noi e viaggia dentro l'app, partendo dal packaging Qt 6 per Sailfish OS di Adam Pigg (piggz) e dalle sue patch. Grazie per averlo reso disponibile sotto LGPLv3!", "RooTitanium is built on Qt 6.12 and Qt WebEngine 6.140. We build the Qt stack ourselves and ship it inside the app, starting from the Qt 6 packaging for Sailfish OS by Adam Pigg (piggz) and his patches. Thanks for making it available under the LGPLv3!")}</div>
<a class="crlnk" href="https://doc.qt.io/qt-6/qtwebengine-index.html">${win.t("Apri Qt WebEngine", "Open Qt WebEngine")}</a>
<div class="cr">${win.t("Il motore che disegna le pagine è Chromium. Copyright The Chromium Authors, disponibile secondo la licenza BSD.", "The engine that draws the pages is Chromium. Copyright The Chromium Authors, available under the BSD license.")}</div>
<a class="crlnk" href="https://www.chromium.org/">${win.t("Apri il sito di Chromium", "Open the Chromium website")}</a>
<div class="cr">${win.t("Questa versione monta Qt WebEngine 6.140: il motore è Chromium 140, con le correzioni di sicurezza retroportate fino alla 158.0.8127.89. Quel lavoro di backport è del progetto Chromium e di The Qt Company. Grazie a chi tiene al sicuro un motore che nessuno di noi potrebbe presidiare da solo.", "This release ships Qt WebEngine 6.140: the engine is Chromium 140, carrying the security fixes backported up to 158.0.8127.89. That backporting work is done by the Chromium project and by The Qt Company. Thanks to those who keep an engine secure that none of us could watch over alone.")}</div>
<a class="crlnk" href="https://chromereleases.googleblog.com/">${win.t("Apri gli annunci di sicurezza di Chrome", "Open the Chrome security releases")}</a>
<div class="cr">${win.t("Le correzioni che fanno funzionare il motore su Sailfish OS — EGL, compositor a texture condivise, aarch64 — sono di Rinigus, che cura il packaging del motore per la community, con i contributi di Adam Pigg (piggz) e Peter G. (nephros). Senza il loro lavoro questo browser non esisterebbe. Con Chromium 140 il motore ha smesso di condividere da solo la GPU con Qt e le pagine restavano nere: la patch che rimette insieme i due (la 0308) è di RooTitanium.", "The fixes that make the engine work on Sailfish OS — EGL, shared GL texture compositor, aarch64 — are by Rinigus, who maintains the engine packaging for the community, with contributions from Adam Pigg (piggz) and Peter G. (nephros). Without their work this browser would not exist. With Chromium 140 the engine stopped sharing the GPU with Qt on its own and pages stayed black: the patch that brings the two back together (0308) is by RooTitanium.")}</div>
<a class="crlnk" href="https://github.com/sailfishos-chum/qt6-qtwebengine">${win.t("Apri il packaging del motore", "Open the engine packaging")}</a>
<div class="cr">${win.t("I video vengono decodificati dal chip del telefono grazie a droidmedia di Jolla, che porta il decoder video di Android su Sailfish OS attraverso libhybris. droidmedia è disponibile secondo la licenza Apache 2.0.", "Videos are decoded by the phone's own chip thanks to droidmedia by Jolla, which brings Android's video decoder to Sailfish OS through libhybris. droidmedia is available under the Apache 2.0 license.")}</div>
<a class="crlnk" href="https://github.com/sailfishos/droidmedia">${win.t("Apri droidmedia su GitHub", "Open droidmedia on GitHub")}</a>
<div class="cr">${win.t("Le protezioni anti-fingerprint e il blocco dei banner cookie sono ispirati a Brave e Cromite. Grazie per il lavoro pionieristico sulla privacy nel browser!", "The anti-fingerprint protections and cookie-banner blocking are inspired by Brave and Cromite. Thanks for the pioneering work on browser privacy!")}</div>
<a class="crlnk" href="https://github.com/brave/brave-browser" style="margin-bottom:2px">${win.t("Apri Brave su GitHub", "Open Brave on GitHub")}</a>
<a class="crlnk" href="https://github.com/uazo/cromite">${win.t("Apri Cromite su GitHub", "Open Cromite on GitHub")}</a>
<div class="cr">${win.t("La tastiera di sistema arriva dal plugin input-context di Maliit per Qt6, mantenuto dal progetto sailfishos-open sotto LGPLv2. La segnalazione che si potesse usare, e le prove sul campo per farla funzionare, sono di Cristoffer (Imperador). Grazie!", "The system keyboard comes from the Maliit input-context plugin for Qt6, maintained by the sailfishos-open project under the LGPLv2. The report that it could be used, and the field testing to make it work, are by Cristoffer (Imperador). Thanks!")}</div>
<a class="crlnk" href="https://github.com/sailfishos-open/maliit-framework">${win.t("Apri Maliit su GitHub", "Open Maliit on GitHub")}</a>
<div class="cr">${win.t("Gira su Sailfish OS di Jolla. Grazie alla community per averlo mantenuto vivo!", "Runs on Sailfish OS by Jolla. Thanks to the community for keeping it alive!")}</div>
<a class="crlnk" href="https://sailfishos.org/">${win.t("Apri Sailfish OS", "Open Sailfish OS")}</a>
<div class="foot">© 2026 RootGPT · GPLv3</div>
</body></html>`
    }

    // ===================== PERMESSI (#4) =====================
    // API WebEngine 6.8: la view emette permissionRequested(QWebEnginePermission);
    // il permesso ha origin/permissionType/state e i metodi grant()/deny()/reset().
    // Le decisioni sono persistite dal profilo (persistentPermissionsPolicy) e
    // rilette con listAllPermissions() per la pagina di gestione permissions.local.
    property var permPending: null          // permesso in attesa di decisione (tenuto vivo)
    function permLabel(t) {
        var T = WebEnginePermission.PermissionType
        if (t === T.Geolocation)             return win.t("Conoscere la tua posizione", "Know your location")
        if (t === T.Notifications)           return win.t("Inviarti notifiche", "Send you notifications")
        if (t === T.MediaAudioCapture)       return win.t("Usare il microfono", "Use the microphone")
        if (t === T.MediaVideoCapture)       return win.t("Usare la fotocamera", "Use the camera")
        if (t === T.MediaAudioVideoCapture)  return win.t("Usare fotocamera e microfono", "Use camera and microphone")
        if (t === T.DesktopVideoCapture)     return win.t("Registrare lo schermo", "Record the screen")
        if (t === T.DesktopAudioVideoCapture) return win.t("Registrare schermo e audio", "Record screen and audio")
        if (t === T.ClipboardReadWrite)      return win.t("Leggere gli appunti", "Read the clipboard")
        if (t === T.LocalFontsAccess)        return win.t("Elencare i caratteri installati", "List installed fonts")
        if (t === T.MouseLock)               return win.t("Bloccare il puntatore del mouse", "Lock the mouse pointer")
        return win.t("Un permesso", "A permission")
    }
    function permHost(p) { return ("" + p.origin).replace(/^[a-z]+:\/\//i, "").replace(/\/.*$/, "") }
    // gate master "Permessi App": true = la capacità è concessa a livello app e si
    // può chiedere al sito; false = revocata, si nega senza interpellare l'utente.
    function permMasterAllows(t) {
        var T = WebEnginePermission.PermissionType
        if (t === T.MediaVideoCapture)      return cfgPermCam
        if (t === T.MediaAudioCapture)      return cfgPermMic
        if (t === T.MediaAudioVideoCapture) return cfgPermCam && cfgPermMic
        if (t === T.Geolocation)            return cfgPermLoc
        if (t === T.Notifications)          return cfgPermNotif
        return true   // altri tipi non coperti dai master → flusso normale
    }
    property var permBlockedToastAt: ({})   // ultimo avviso "bloccato" per tipo di permesso
    function showPermission(p, priv) {
        // incognito: niente notifiche, come Chrome (resterebbero sulla schermata
        // di blocco e negli Eventi anche dopo aver chiuso la scheda)
        if (priv && p.permissionType === WebEnginePermission.PermissionType.Notifications) {
            try { p.deny() } catch(e) {}
            toast.show(win.t("Notifiche non disponibili in incognito", "Notifications are not available in incognito"))
            return
        }
        // Interruttore generale spento: si nega SENZA salvare la decisione per il
        // sito (reset subito dopo il deny). Prima il rifiuto restava nei «Permessi
        // siti» come se l'avesse scelto l'utente, e riaccendendo l'interruttore il
        // sito restava bloccato finché non si faceva «Revoca» a mano.
        if (!permMasterAllows(p.permissionType)) {
            try { p.deny(); p.reset() } catch(e) {}
            // Il rifiuto era muto: il sito (es. ChatGPT voce) richiedeva di nuovo e
            // all'utente sembrava un loop della richiesta. Ora si dice cosa e' spento
            // e dove riattivarlo (al massimo una volta ogni 10 s per tipo).
            var now = Date.now(), k = "" + p.permissionType
            if (!(permBlockedToastAt[k] > now - 10000)) {
                permBlockedToastAt[k] = now
                toast.show(win.t("Bloccato da RooTitanium: ", "Blocked by RooTitanium: ")
                           + permLabel(p.permissionType).toLowerCase()
                           + win.t(". Attivalo in Impostazioni › Permessi App",
                                   ". Enable it in Settings › App Permissions"))
            }
            return
        }
        permPending = p
        permDlg.host = permHost(p)
        permDlg.msg = permLabel(p.permissionType)
        permDlg.open = true
    }
    function permDecide(grant) {
        permDlg.open = false
        if (permPending) {
            if (grant) permPending.grant(); else permPending.deny()
            permPending = null
        }
        permRefreshPage()
    }
    // elenco permessi decisi (solo profilo normale: l'incognito è in memoria e
    // non ha una pagina di gestione persistente). Ordinati per origine.
    function permList() {
        var out = []
        try {
            var all = normalProfile.listAllPermissions()
            for (var i = 0; i < all.length; i++) {
                var p = all[i]
                var S = WebEnginePermission.State
                if (p.state !== S.Granted && p.state !== S.Denied) continue
                out.push({ origin: "" + p.origin, host: permHost(p), type: p.permissionType,
                           label: permLabel(p.permissionType), granted: p.state === S.Granted })
            }
        } catch(e) { console.warn("listAllPermissions non disponibile: " + e) }
        out.sort(function(a, b) { return a.host < b.host ? -1 : a.host > b.host ? 1 : a.type - b.type })
        return out
    }
    // revoca: reset() riporta il permesso a "chiedi" (il sito richiederà di nuovo)
    function permReset(origin, type) {
        try {
            var p = normalProfile.queryPermission(origin, type)
            if (p.isValid) p.reset()
            // notifiche: anche l'iscrizione push va tolta subito da Foghorn
            if (type === WebEnginePermission.PermissionType.Notifications && typeof rtPush !== "undefined")
                rtPush.revokeOrigin("" + origin)
        } catch(e) { console.warn("queryPermission/reset: " + e) }
    }
    // true = l'origine di u ha il permesso Notifiche concesso (e l'interruttore
    // generale e' acceso): la sua scheda non va congelata in background
    function notifKeepAlive(u) {
        if (!cfgPermNotif) return false
        var m = /^(https?:\/\/[^\/]+)/i.exec("" + u)
        if (!m) return false
        try {
            var p = normalProfile.queryPermission(m[1], WebEnginePermission.PermissionType.Notifications)
            return p.isValid && p.state === WebEnginePermission.State.Granted
        } catch(e) { return false }
    }
    function permRefreshPage() {
        if (currentView && currentView.localPage === "permissions")
            loadInternal(currentView, "permissions", permissionsHtml(), "https://permissions.local/")
    }
    function permissionsHtml() {
        var rows = permList()
        var body = rows.length ? rows.map(function(p) {
            var st = p.granted ? [win.t("Consentito", "Allowed"), "#4ea866"] : [win.t("Bloccato", "Blocked"), "#f28b82"]
            var enc = encodeURIComponent(p.origin) + "&t=" + p.type
            return '<div class="prow"><span class="pbody"><span class="pt">' + win.htmlEsc(p.host) + '</span>'
                 + '<span class="pu">' + win.htmlEsc(p.label) + '</span></span>'
                 + '<span class="pst" style="color:' + st[1] + '">' + st[0] + '</span>'
                 + '<a class="pact" href="https://permissions.local/reset?o=' + enc + '">' + win.t("Revoca", "Revoke") + '</a></div>'
        }).join("") : '<div class="empty">' + win.t("Nessun permesso concesso o bloccato. Quando un sito chiede fotocamera, microfono, posizione o notifiche, la tua scelta comparirà qui.", "No permissions granted or blocked. When a site asks for camera, microphone, location or notifications, your choice will appear here.") + '</div>'
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Permessi siti", "Site Permissions")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
.hint{color:var(--faint);font-size:12px;margin:2px 0 10px}
.empty{color:var(--faint);font-size:14px;padding:14px 2px;line-height:1.5}
.prow{display:flex;align-items:center;gap:12px;padding:12px 2px;border-bottom:1px solid var(--line)}
.pbody{flex:1;min-width:0;display:flex;flex-direction:column}
.pt{font-size:15px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pu{font-size:12px;color:var(--muted2);margin-top:2px}
.pst{flex:none;font-size:12px}
.pact{flex:none;color:var(--link);font-size:14px;text-decoration:none;padding:10px 2px 10px 10px}
</style></head><body>
<h1>${win.t("Permessi siti", "Site Permissions")}</h1>
<div class="hint">${win.t("Consenti o blocca l'accesso dei siti a fotocamera, microfono, posizione e notifiche. Revoca = il sito tornerà a chiedere.", "Allow or block sites from using camera, microphone, location and notifications. Revoke = the site will ask again.")}</div>
${body}
</body></html>`
    }

    // "Permessi App": interruttori master di capacità (sopra i permessi per-sito).
    // I toggle puntano a permsapp.local/set?k=…&v=… (router: applySetting + reload).
    function permsAppHtml() {
        function aRow(k, on, title, desc) {
            return '<a class="srow" href="https://permsapp.local/set?k=' + k + '&v=' + (on ? 0 : 1) + '">'
                 + '<span class="sbody"><span class="st">' + title + '</span><span class="sd">' + desc + '</span></span>'
                 + '<span class="sw ' + (on ? 'on' : '') + '"></span></a>'
        }
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Permessi App", "App Permissions")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
.hint{color:var(--muted2);font-size:12px;margin:2px 0 14px;line-height:1.5}
.srow{display:flex;align-items:center;gap:14px;padding:13px 2px;border-bottom:1px solid var(--line);text-decoration:none;color:var(--fg)}
.sbody{flex:1;min-width:0;display:flex;flex-direction:column}
.st{font-size:15px}
.sd{font-size:12px;color:var(--muted2);margin-top:2px}
.sw{flex:none;width:46px;height:26px;border-radius:13px;background:var(--swoff);position:relative}
.sw.on{background:var(--accent)}
.sw::after{content:"";position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%;background:var(--knob)}
.sw.on::after{left:23px}
</style></head><body>
<h1>${win.t("Permessi App", "App Permissions")}</h1>
<div class="hint">${win.t("Cosa RooTitanium può usare, per TUTTI i siti. Se spegni una voce, l'app la nega automaticamente a ogni sito, sopra i permessi decisi in «Permessi siti».", "What RooTitanium can use, for ALL sites. If you turn an item off, the app automatically denies it to every site, on top of the choices made in «Site Permissions».")}</div>
${aRow("permcam", cfgPermCam, win.t("Fotocamera", "Camera"), win.t("I siti possono chiedere di usare la fotocamera", "Sites can ask to use the camera"))}
${aRow("permmic", cfgPermMic, win.t("Microfono", "Microphone"), win.t("I siti possono chiedere di usare il microfono", "Sites can ask to use the microphone"))}
${aRow("permloc", cfgPermLoc, win.t("Posizione", "Location"), win.t("I siti possono chiedere la tua posizione", "Sites can ask for your location"))}
${aRow("permnotif", cfgPermNotif, win.t("Notifiche", "Notifications"), win.t("I siti possono chiedere di inviarti notifiche", "Sites can ask to send you notifications"))}
${aRow("permdl", cfgPermDownload, win.t("Download / File", "Downloads / Files"), win.t("Consenti il salvataggio di file sul dispositivo", "Allow saving files to the device"))}
</body></html>`
    }

    // landing incognito (stile Chrome/Cromite)
    function incognitoHtml() {
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<title>${win.t("Nuova scheda in incognito", "New incognito tab")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--incbg);color:var(--fg);font-family:sans-serif;margin:0;padding:28px}
.wrap{max-width:640px;margin:32px auto} .ico{width:76px;height:76px;border-radius:50%;background:var(--pill);
display:flex;align-items:center;justify-content:center;margin-bottom:22px}
h1{font-size:23px;font-weight:500;margin:0 0 14px} p{color:var(--muted);line-height:1.55;font-size:15px}
.box{background:var(--inccard);border-radius:10px;padding:16px 20px;margin-top:18px}
.box b{color:var(--fg);display:block;margin-bottom:6px} ul{margin:0;padding-left:20px;color:var(--muted);line-height:1.7;font-size:15px}
</style></head><body><div class="wrap">
<div class="ico"><svg width="42" height="42" viewBox="0 0 24 24" fill="none" stroke="#e8eaed" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="7" cy="15" r="3.1"/><circle cx="17" cy="15" r="3.1"/><path d="M10.1 14.6h3.8"/><path d="M3.8 12.2 5.3 7.6A2 2 0 0 1 7.2 6.2h9.6a2 2 0 0 1 1.9 1.4l1.5 4.6"/></svg></div>
<h1>${win.t("Stai navigando in incognito", "You've gone incognito")}</h1>
<p>${win.t("Le altre persone che usano questo dispositivo non vedranno la tua attività, quindi puoi navigare in modo più privato.", "Other people using this device won't see your activity, so you can browse more privately.")}</p>
<div class="box"><b>${win.t("RooTitanium non salverà:", "RooTitanium won't save:")}</b><ul><li>${win.t("la cronologia di navigazione", "your browsing history")}</li><li>${win.t("i cookie e i dati dei siti", "cookies and site data")}</li><li>${win.t("le informazioni inserite nei moduli", "information entered in forms")}</li></ul></div>
<div class="box"><b>${win.t("La tua attività potrebbe comunque essere visibile a:", "Your activity might still be visible to:")}</b><ul><li>${win.t("i siti web che visiti", "the websites you visit")}</li><li>${win.t("il tuo provider Internet", "your internet provider")}</li></ul></div>
</div></body></html>`
    }

    // pagina DIAGNOSTICA (si apre digitando "probe" nella barra): mostra le media
    // query pointer/hover viste dalla pagina, logga gli eventi input per ogni tap
    // e ha un <video> H.264 con bottone fullscreen per isolare il nero da YouTube
    function probeHtml() {
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><style>${win.themeVars()}
body{background:#111;color:#eee;font-family:monospace;margin:0;padding:12px;font-size:14px}
#big{background:#274;padding:30px 0;text-align:center;font-size:20px;border-radius:10px;margin:10px 0;-webkit-user-select:none;user-select:none}
pre{white-space:pre-wrap;font-size:13px;color:#8f8;min-height:180px}
video{width:100%;background:#000}
button{font-size:18px;padding:12px 18px;margin:8px 0}
#mq{color:#ff8}
</style></head><body>
<div id="mq"></div>
<div id="cp"></div>
<div id="big">TAP QUI (test eventi)</div>
<pre id="log"></pre>
<p>H.264 (mp4):</p>
<video id="v1" controls preload="metadata" src="https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_1MB.mp4"></video>
<button onclick="fs('v1')">FULLSCREEN H.264</button>
<p>VP9 (webm):</p>
<video id="v2" controls preload="metadata" src="https://test-videos.co.uk/vids/bigbuckbunny/webm/vp9/720/Big_Buck_Bunny_720_10s_1MB.webm"></video>
<button onclick="fs('v2')">FULLSCREEN VP9</button>
<script>
var t0=0;
function addl(s){var l=document.getElementById('log');l.textContent=(s+"\\n"+l.textContent).split("\\n").slice(0,22).join("\\n")}
function fs(id){document.getElementById(id).requestFullscreen().catch(function(e){addl('FS ERR: '+e)})}
function ev(e){var dt=(t0?Math.round(performance.now()-t0):0);if(e.type==='pointerdown'&&dt>500){t0=performance.now();dt=0;addl('---')}if(!t0){t0=performance.now()}addl('+'+dt+'ms '+e.type+(e.pointerType?' ('+e.pointerType+')':''))}
['pointerdown','pointerup','touchstart','touchend','mousedown','mouseup','click','contextmenu'].forEach(function(t){document.getElementById('big').addEventListener(t,ev)});
document.getElementById('mq').textContent='hover:none='+matchMedia('(hover: none)').matches+' pointer:coarse='+matchMedia('(pointer: coarse)').matches+' | ontouchstart='+('ontouchstart' in window)+' maxTouch='+navigator.maxTouchPoints;
var vt=document.createElement('video');
document.getElementById('cp').textContent='canPlay avc1='+vt.canPlayType('video/mp4; codecs="avc1.42E01E"')+' aac='+vt.canPlayType('audio/mp4; codecs="mp4a.40.2"')+' vp9='+vt.canPlayType('video/webm; codecs="vp9"')+' opus='+vt.canPlayType('audio/webm; codecs="opus"')+' av1='+vt.canPlayType('video/mp4; codecs="av01.0.05M.08"')+' | MSE='+(!!window.MediaSource);
document.addEventListener('fullscreenchange',function(){addl('fullscreenchange: '+(document.fullscreenElement?'ON':'OFF'))});
['v1','v2'].forEach(function(id){var v=document.getElementById(id);v.addEventListener('error',function(){addl(id+' ERR code='+(v.error&&v.error.code)+' msg='+(v.error&&v.error.message))});v.addEventListener('playing',function(){addl(id+' PLAYING '+v.videoWidth+'x'+v.videoHeight)})});
</script></body></html>`
    }

    // ===================== CRONOLOGIA (LocalStorage/SQLite, persistente) =====================
    // registra le visite delle schede NORMALI (mai incognito) su LoadSucceeded;
    // pagine interne (host *.local, about:blank) escluse. DB in OfflineStorage.
    // la cronologia non deve MAI impedire il load di HOME/pagine: ogni errore
    // SQL/LocalStorage viene ingoiato e riportato in _histErr (diagnosi)
    property string _histErr: ""
    function histDb() { return LocalStorage.openDatabaseSync("RooTitanium", "1.0", "Dati RooTitanium", 1000000) }
    function histAdd(url, title) {
        url = "" + url
        if (!/^https?:\/\//i.test(url) || /^https?:\/\/[^\/]*\.local(\/|$)/i.test(url)) return
        try {
            histDb().transaction(function(tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS history(url TEXT PRIMARY KEY, title TEXT, ts INTEGER, visits INTEGER DEFAULT 1)")
                var t = ("" + title) || url
                var r = tx.executeSql("UPDATE history SET title=?, ts=?, visits=visits+1 WHERE url=?", [t, Date.now(), url])
                if (r.rowsAffected === 0) tx.executeSql("INSERT INTO history(url,title,ts) VALUES(?,?,?)", [url, t, Date.now()])
            })
        } catch(e) { _histErr = "" + e; console.warn("cronologia add: " + e) }
    }
    // il titolo spesso arriva DOPO LoadSucceeded: aggiorna la riga esistente
    function histTitle(url, title) {
        url = "" + url; title = "" + title
        if (title.length === 0 || !/^https?:\/\//i.test(url)) return
        try {
            histDb().transaction(function(tx) {
                tx.executeSql("UPDATE history SET title=? WHERE url=?", [title, url])
            })
        } catch(e) {}
    }
    function histRecent(n) {
        var out = []
        try {
            histDb().transaction(function(tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS history(url TEXT PRIMARY KEY, title TEXT, ts INTEGER, visits INTEGER DEFAULT 1)")
                var rs = tx.executeSql("SELECT url,title,ts FROM history ORDER BY ts DESC LIMIT ?", [n])
                for (var i = 0; i < rs.rows.length; i++) out.push(rs.rows.item(i))
            })
        } catch(e) { _histErr = "" + e; console.warn("cronologia read: " + e) }
        return out
    }
    // lista vuota = TUTTI i link visitati: «Svuota cronologia» e «Pulisci dati
    // di navigazione» passano di qui, e ora lasciano davvero tutto pulito
    function histClear() { try { histDb().transaction(function(tx) { tx.executeSql("DELETE FROM history") }) } catch(e) {} histForgetVisited([]) }

    // Cancellazione SELETTIVA (richiesta utenti, 12 ott): una voce, un sito o un
    // periodo. Insieme alla nostra tabella si toglie anche la traccia dei «link
    // visitati» di Chromium (il colore dei link), che il profilo QML non espone:
    // la tocca rtNative.clearVisitedLinks in main.cpp. Su un binario vecchio la
    // funzione manca e si cancella solo la cronologia, come prima.
    function histForgetVisited(urls) {
        try {
            if (typeof rtNative !== "undefined" && rtNative.clearVisitedLinks)
                rtNative.clearVisitedLinks(normalProfile, urls)
        } catch(e) { console.warn("link visitati: " + e) }
    }
    function histRemove(url) {
        try { histDb().transaction(function(tx) { tx.executeSql("DELETE FROM history WHERE url=?", ["" + url]) }) } catch(e) {}
        histForgetVisited(["" + url])
    }
    // URL del sito `host` (stesso confronto di histHost: www. tolto), in JS e
    // non con un LIKE, cosi' «tube.com» non si porta via «youtube.com»
    function histHostUrls(host) {
        var out = []
        try {
            histDb().transaction(function(tx) {
                var rs = tx.executeSql("SELECT url FROM history")
                for (var i = 0; i < rs.rows.length; i++) {
                    var u = rs.rows.item(i).url
                    if (win.histHost(u) === host) out.push(u)
                }
            })
        } catch(e) {}
        return out
    }
    function histRemoveHost(host) {
        var urls = histHostUrls(host)
        try { histDb().transaction(function(tx) { for (var i = 0; i < urls.length; i++) tx.executeSql("DELETE FROM history WHERE url=?", [urls[i]]) }) } catch(e) {}
        if (urls.length) histForgetVisited(urls)
    }
    // periodi: 1h = ultima ora, today = da mezzanotte, 7d = ultimi 7 giorni, all = tutto
    function histSince(r) {
        if (r === "1h") return Date.now() - 3600 * 1000
        if (r === "today") { var d = new Date(); d.setHours(0, 0, 0, 0); return d.getTime() }
        if (r === "7d") return Date.now() - 7 * 24 * 3600 * 1000
        return 0
    }
    function histRangeCount(r) {
        var n = 0
        try { histDb().transaction(function(tx) { n = tx.executeSql("SELECT COUNT(*) AS n FROM history WHERE ts>=?", [histSince(r)]).rows.item(0).n }) } catch(e) {}
        return n
    }
    function histRemoveRange(r) {
        if (r === "all") { histClear(); return }
        var urls = []
        try {
            histDb().transaction(function(tx) {
                var rs = tx.executeSql("SELECT url FROM history WHERE ts>=?", [histSince(r)])
                for (var i = 0; i < rs.rows.length; i++) urls.push(rs.rows.item(i).url)
                tx.executeSql("DELETE FROM history WHERE ts>=?", [histSince(r)])
            })
        } catch(e) {}
        if (urls.length) histForgetVisited(urls)
    }
    function histRangeLabel(r) {
        if (r === "1h") return win.t("dell'ultima ora", "from the last hour")
        if (r === "today") return win.t("di oggi", "from today")
        if (r === "7d") return win.t("degli ultimi 7 giorni", "from the last 7 days")
        return win.t("di tutta la cronologia", "of the whole history")
    }

    // ===================== SEGNALIBRI (stessa SQLite della cronologia) =====================
    // DUE concetti separati (scelta utente 12 lug): la tabella bookmarks è la
    // RACCOLTA (si cancella solo dalla pagina Segnalibri, ✕); la colonna home=1
    // marca il sottoinsieme mostrato come Preferiti in HOME (toggle ⌂ nella
    // pagina Segnalibri; il ✕ della HOME fa solo home=0, il segnalibro resta).
    // I 6 preferiti storici sono il SEED, inserito una volta sola (flag kv
    // bmSeeded): se l'utente li rimuove non devono risorgere al riavvio.
    function bmEnsure(tx) {
        tx.executeSql("CREATE TABLE IF NOT EXISTS bookmarks(url TEXT PRIMARY KEY, title TEXT, color TEXT, letter TEXT, ts INTEGER, home INTEGER DEFAULT 0)")
        // migrazione DB pre-esistenti (senza colonna home): il DEFAULT 1 mette
        // in HOME le righe già presenti (erano i tile correnti), i nuovi
        // inserimenti passano home esplicito
        try { tx.executeSql("ALTER TABLE bookmarks ADD COLUMN home INTEGER DEFAULT 1") } catch(e) {}
        tx.executeSql("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT)")
        if (tx.executeSql("SELECT v FROM kv WHERE k='bmSeeded'").rows.length === 0) {
            var seed = [
                ["DuckDuckGo","https://lite.duckduckgo.com/lite/","#de5833","D"],
                ["Wikipedia","https://it.m.wikipedia.org","#636466","W"],
                ["YouTube","https://m.youtube.com","#ff0000","Y"],
                ["GitHub","https://github.com","#6e5494","G"],
                ["Reddit","https://www.reddit.com","#ff4500","R"],
                ["OpenStreetMap","https://www.openstreetmap.org","#7ebc6f","M"]
            ]
            for (var i = 0; i < seed.length; i++)
                tx.executeSql("INSERT OR IGNORE INTO bookmarks(url,title,color,letter,ts,home) VALUES(?,?,?,?,?,1)",
                              [seed[i][1], seed[i][0], seed[i][2], seed[i][3], i])
            tx.executeSql("INSERT INTO kv(k,v) VALUES('bmSeeded','1')")
        }
    }
    function bmAll(homeOnly) {
        var out = []
        try {
            histDb().transaction(function(tx) {
                bmEnsure(tx)
                var rs = tx.executeSql("SELECT url,title,color,letter,home FROM bookmarks" + (homeOnly ? " WHERE home=1" : "") + " ORDER BY ts ASC")
                for (var i = 0; i < rs.rows.length; i++) out.push(rs.rows.item(i))
            })
        } catch(e) { _histErr = "" + e; console.warn("segnalibri read: " + e) }
        return out
    }
    function bmSetHome(url, v) {
        try { histDb().transaction(function(tx) { bmEnsure(tx); tx.executeSql("UPDATE bookmarks SET home=? WHERE url=?", [v ? 1 : 0, "" + url]) }) } catch(e) {}
    }
    // sposta su/giù nella lista: scambia i ts col vicino (l'ordine è ts ASC,
    // quindi si riordina di conseguenza anche la griglia della HOME)
    function bmMove(url, up) {
        try { histDb().transaction(function(tx) {
            bmEnsure(tx)
            var rs = tx.executeSql("SELECT url,ts FROM bookmarks ORDER BY ts ASC")
            var idx = -1
            for (var i = 0; i < rs.rows.length; i++) if (rs.rows.item(i).url === "" + url) { idx = i; break }
            var j = up ? idx - 1 : idx + 1
            if (idx < 0 || j < 0 || j >= rs.rows.length) return
            var a = rs.rows.item(idx), b = rs.rows.item(j)
            tx.executeSql("UPDATE bookmarks SET ts=? WHERE url=?", [b.ts, a.url])
            tx.executeSql("UPDATE bookmarks SET ts=? WHERE url=?", [a.ts, b.url])
        }) } catch(e) {}
    }
    function bmAdd(url, title) {
        url = "" + url
        if (!/^https?:\/\//i.test(url) || /^https?:\/\/[^\/]*\.local(\/|$)/i.test(url)) {
            toast.show(win.t("Questa pagina non si può aggiungere", "This page can't be added")); return
        }
        var host = histHost(url)
        var t = ("" + title).length ? "" + title : host
        try {
            histDb().transaction(function(tx) {
                bmEnsure(tx)
                if (tx.executeSql("SELECT url FROM bookmarks WHERE url=?", [url]).rows.length) {
                    toast.show(win.t("Già nei segnalibri", "Already bookmarked"))
                } else {
                    // home=0: in HOME ci va solo per scelta esplicita (⌂ nella pagina Segnalibri)
                    tx.executeSql("INSERT INTO bookmarks(url,title,color,letter,ts,home) VALUES(?,?,?,?,?,0)",
                                  [url, t, bmColor(host), host.charAt(0).toUpperCase(), Date.now()])
                    toast.show(win.t("Aggiunto ai segnalibri", "Bookmark added"))
                }
            })
        } catch(e) { _histErr = "" + e; console.warn("segnalibri add: " + e) }
    }
    function bmColor(host) {
        var palette = ["#de5833","#4285f4","#0f9d58","#6e5494","#ff4500","#7ebc6f","#f4b400","#ab47bc","#00acc1","#ff7043"]
        var hsum = 0; for (var i = 0; i < host.length; i++) hsum = (hsum * 31 + host.charCodeAt(i)) % 9973
        return palette[hsum % palette.length]
    }
    // modifica nome e indirizzo; false = rifiutata (la pagina riapre la riga).
    // Colore e lettera seguono l'host solo se l'host cambia.
    function bmUpdate(oldUrl, url, title) {
        url = ("" + url).trim(); title = ("" + title).trim()
        if (url.length && !/^[a-z]+:\/\//i.test(url)) url = "https://" + url
        if (!/^https?:\/\/[^\/\s]+/i.test(url) || /^https?:\/\/[^\/]*\.local(\/|$)/i.test(url)) {
            toast.show(win.t("Indirizzo non valido", "Invalid address")); return false
        }
        var ok = true
        try {
            histDb().transaction(function(tx) {
                bmEnsure(tx)
                if (url !== oldUrl && tx.executeSql("SELECT url FROM bookmarks WHERE url=?", [url]).rows.length) {
                    toast.show(win.t("Già nei segnalibri", "Already bookmarked")); ok = false; return
                }
                var host = histHost(url)
                var t = title.length ? title : host
                if (host !== histHost(oldUrl))
                    tx.executeSql("UPDATE bookmarks SET url=?, title=?, color=?, letter=? WHERE url=?",
                                  [url, t, bmColor(host), host.charAt(0).toUpperCase(), oldUrl])
                else
                    tx.executeSql("UPDATE bookmarks SET url=?, title=? WHERE url=?", [url, t, oldUrl])
            })
        } catch(e) { _histErr = "" + e; console.warn("segnalibri edit: " + e); return false }
        return ok
    }
    function bmRemove(url) {
        try { histDb().transaction(function(tx) { bmEnsure(tx); tx.executeSql("DELETE FROM bookmarks WHERE url=?", ["" + url]) }) } catch(e) {}
    }

    // vista completa segnalibri (menù ⋮ → Segnalibri). Per riga: ⌂ = toggle
    // presenza in HOME (unico posto dove si AGGIUNGE ai preferiti HOME),
    // ✕ = cancella il segnalibro (unico posto dove si cancella davvero).
    // Sentinelle https://bookmarks.local/{home,del}?... in onNavigationRequested
    function bookmarksHtml(editing) {
        var items = bmAll(false)
        var body = items.length
            ? items.map(function(b) {
                var host = win.histHost(b.url)
                var t = win.htmlEsc(b.title && ("" + b.title).length ? b.title : host)
                var inHome = b.home === 1 || b.home === "1"
                var enc = encodeURIComponent(b.url)
                if (editing && b.url === editing)
                    return '<form class="bedit" data-o="' + win.htmlEsc(enc) + '">'
                         + '<label>' + win.t("Nome", "Name") + '<input name="t" value="' + win.htmlEsc(b.title || "") + '" autocomplete="off"></label>'
                         + '<label>' + win.t("Indirizzo", "Address") + '<input name="u" type="url" value="' + win.htmlEsc(b.url) + '" autocomplete="off" autocapitalize="none" spellcheck="false"></label>'
                         + '<div class="bebtn"><a class="becancel" href="https://bookmarks.local/">' + win.t("Annulla", "Cancel") + '</a><button type="submit">' + win.t("Salva", "Save") + '</button></div></form>'
                return '<div class="brow"><a class="bmain" href="' + win.htmlEsc(b.url) + '"><span class="hfav" style="background:' + b.color + '">' + win.htmlEsc(b.letter) + '</span><span class="hbody"><span class="ht">' + t + '</span><span class="hu">' + win.htmlEsc(host) + '</span></span></a>'
                     + '<span class="bmov"><a class="bar" href="https://bookmarks.local/move?d=up&u=' + enc + '">▲</a><a class="bar" href="https://bookmarks.local/move?d=dn&u=' + enc + '">▼</a></span>'
                     + '<a class="bhome' + (inHome ? ' on' : '') + '" title="' + win.t("Mostra in HOME", "Show on HOME") + '" href="https://bookmarks.local/home?v=' + (inHome ? 0 : 1) + '&u=' + enc + '">⌂</a>'
                     + '<a class="bedt" title="' + win.t("Modifica", "Edit") + '" href="https://bookmarks.local/edit?u=' + enc + '">✎</a>'
                     + '<a class="bdel" href="https://bookmarks.local/del?u=' + enc + '">✕</a></div>'
              }).join("")
            : '<div class="empty">' + win.t("Nessun segnalibro. Aggiungi la pagina che stai guardando dal menù ⋮ → “Aggiungi ai segnalibri”.", "No bookmarks. Add the page you're viewing from the ⋮ menu → “Add bookmark”.") + '</div>'
        var hint = items.length ? '<div class="hint">' + win.t("⌂ verde = mostrato nei Preferiti della HOME · ✎ = modifica · ✕ = elimina il segnalibro", "⌂ green = shown in HOME Favorites · ✎ = edit · ✕ = delete the bookmark") + '</div>' : ''
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Segnalibri", "Bookmarks")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 10px}
.empty{color:var(--faint);font-size:14px;padding:14px 2px}
.hint{color:var(--faint);font-size:12px;margin:2px 0 8px}
.brow{display:flex;align-items:center;border-bottom:1px solid var(--line)}
.bmain{display:flex;align-items:center;gap:14px;flex:1;min-width:0;text-decoration:none;color:var(--fg2);padding:10px 2px}
.bmov{flex:none;display:flex;flex-direction:column;gap:2px;margin-left:4px}
.bar{color:#5a5a64;font-size:12px;line-height:14px;text-decoration:none;padding:2px 8px}
.bhome{flex:none;color:#4a4a54;font-size:21px;text-decoration:none;padding:10px 8px}
.bhome.on{color:var(--ok)}
.bdel{flex:none;color:var(--muted2);font-size:19px;text-decoration:none;padding:10px 4px 10px 14px}
.bedt{flex:none;color:var(--muted2);font-size:19px;text-decoration:none;padding:10px 6px}
.bedit{border-bottom:1px solid var(--line);padding:10px 2px 14px}
.bedit label{display:block;color:var(--faint);font-size:12px;margin:6px 0 0}
.bedit input{display:block;width:100%;margin-top:4px;padding:10px;font-size:16px;color:var(--fg);background:var(--input);border:1px solid var(--line);border-radius:8px}
.bebtn{display:flex;justify-content:flex-end;align-items:center;gap:18px;margin-top:12px}
.becancel{color:var(--muted2);text-decoration:none;font-size:15px}
.bebtn button{font-size:15px;padding:9px 20px;border:0;border-radius:18px;background:var(--ok);color:#fff}
${histCss}
</style></head><body>
<h1>${win.t("Segnalibri", "Bookmarks")}</h1>${hint}
${body}
<script>
// il salvataggio passa dalla sentinella save?o=&u=&t= (encodeURIComponent, non il
// GET del form che codifica gli spazi come +)
document.querySelectorAll("form.bedit").forEach(function(f) {
    var i = f.querySelector("input"); if (i) { i.focus(); i.select() }
    f.addEventListener("submit", function(e) {
        e.preventDefault()
        location.href = "https://bookmarks.local/save?o=" + f.dataset.o
            + "&u=" + encodeURIComponent(f.elements.u.value) + "&t=" + encodeURIComponent(f.elements.t.value)
    })
})
</script>
</body></html>`
    }

    function htmlEsc(s) { return ("" + s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;") }
    function histHost(u) { var m = ("" + u).match(/^[a-z]+:\/\/([^\/]+)/i); return m ? m[1].replace(/^www\./, "") : u }

    // righe cronologia condivise da HOME e vista completa
    // withDel: solo nella vista completa, la ✕ accanto alla riga (la HOME resta
    // pulita). La ✕ e' un link a parte, fuori dalla riga, per non cancellare
    // toccando la pagina.
    function histRowsHtml(items, withTime, withDel) {
        return items.map(function(h) {
            var host = win.histHost(h.url)
            var t = win.htmlEsc(h.title && ("" + h.title).length ? h.title : host)
            var when = withTime ? '<span class="hw">' + Qt.formatDateTime(new Date(h.ts), "dd/MM hh:mm") + '</span>' : ''
            var row = '<a class="hrow" href="' + win.htmlEsc(h.url) + '"><span class="hfav">' + win.htmlEsc(host.charAt(0).toUpperCase()) + '</span><span class="hbody"><span class="ht">' + t + '</span><span class="hu">' + win.htmlEsc(host) + '</span></span>' + when + '</a>'
            if (!withDel) return row
            return '<div class="hline">' + row + '<a class="hx" title="' + win.t("Elimina", "Delete") + '" href="https://history.local/del?u=' + encodeURIComponent(h.url) + '">✕</a></div>'
        }).join("")
    }
    readonly property string histCss: `
.hrow{display:flex;align-items:center;gap:14px;text-decoration:none;color:var(--fg2);padding:10px 2px;border-bottom:1px solid var(--line)}
.hfav{flex:none;width:38px;height:38px;border-radius:50%;background:var(--pill);color:var(--fg);display:flex;align-items:center;justify-content:center;font-size:18px;font-weight:700}
.hbody{display:flex;flex-direction:column;min-width:0;flex:1}
.ht{color:var(--fg);font-size:15px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.hu{color:var(--muted2);font-size:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.hw{flex:none;color:var(--faint);font-size:12px;margin-left:8px}
.hmore{display:block;text-align:right;color:var(--link);font-size:14px;text-decoration:none;padding:12px 2px}
.hline{display:flex;align-items:center;border-bottom:1px solid var(--line)}
.hline .hrow{flex:1;min-width:0;border-bottom:0}
.hx{flex:none;width:44px;height:44px;display:flex;align-items:center;justify-content:center;color:var(--muted2);font-size:18px;text-decoration:none}`

    // vista completa (menù ⋮ → Cronologia, o link dalla HOME); "svuota" =
    // link sentinella https://history.local/clear intercettato in onNavigationRequested
    // avviso: null, {kind:"host",host,n} dopo aver tolto una voce (offre il
    // resto del sito) o {kind:"range",r,n} = conferma prima di cancellare un
    // periodo. Le conferme sono link interni: niente dialoghi JS.
    function historyHtml(avviso) {
        var items = histRecent(200)
        var body = items.length
            ? histRowsHtml(items, true, true)
            : '<div class="empty">' + win.t("La cronologia è vuota.", "History is empty.") + '</div>'
        var periodi = items.length
            ? '<div class="per"><span class="pl">' + win.t("Elimina:", "Delete:") + '</span>'
              + '<a href="https://history.local/ask?r=1h">' + win.t("ultima ora", "last hour") + '</a>'
              + '<a href="https://history.local/ask?r=today">' + win.t("oggi", "today") + '</a>'
              + '<a href="https://history.local/ask?r=7d">' + win.t("ultimi 7 giorni", "last 7 days") + '</a>'
              + '<a class="all" href="https://history.local/ask?r=all">' + win.t("tutto", "everything") + '</a></div>'
            : ''
        var box = ''
        if (avviso && avviso.kind === "host") {
            var chi = '<b>' + win.htmlEsc(avviso.host) + '</b>'
            box = '<div class="ask">' + (avviso.n === 1
                    ? win.t("Voce eliminata. C'è un'altra voce di ", "Entry deleted. There is 1 more entry from ") + chi + '.'
                    : win.t("Voce eliminata. Ci sono altre ", "Entry deleted. There are ") + avviso.n + win.t(" voci di ", " more entries from ") + chi + '.')
                + '<div class="askb"><a class="bdanger" href="https://history.local/delhost?h=' + encodeURIComponent(avviso.host) + '">' + win.t("Elimina tutto il sito", "Delete the whole site") + '</a>'
                + '<a class="bplain" href="https://history.local/">' + win.t("Lascia", "Keep") + '</a></div></div>'
        } else if (avviso && avviso.kind === "range") {
            box = '<div class="ask">' + (avviso.n > 0
                    ? (avviso.n === 1 ? win.t("Eliminare 1 voce ", "Delete 1 entry ") : win.t("Eliminare ", "Delete ") + avviso.n + win.t(" voci ", " entries ")) + win.histRangeLabel(avviso.r) + '?'
                      + '<div class="askb"><a class="bdanger" href="https://history.local/delrange?r=' + avviso.r + '">' + win.t("Elimina", "Delete") + '</a>'
                      + '<a class="bplain" href="https://history.local/">' + win.t("Annulla", "Cancel") + '</a></div>'
                    : win.t("Nessuna voce ", "No entries ") + win.histRangeLabel(avviso.r) + '.')
                + '</div>'
        }
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>${win.t("Cronologia", "History")}</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:22px}
h1{font-size:20px;font-weight:600;margin:6px 0 4px}
.empty{color:var(--faint);font-size:14px;padding:14px 2px}
.per{display:flex;flex-wrap:wrap;align-items:center;gap:6px 14px;font-size:14px;margin:8px 0 10px}
.per .pl{color:var(--muted)}
.per a{color:var(--link);text-decoration:none}
.per a.all{color:var(--danger)}
.ask{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px;margin:6px 0 12px;font-size:14px;line-height:1.45}
.askb{display:flex;gap:10px;margin-top:12px}
.askb a{flex:1;text-align:center;text-decoration:none;border-radius:20px;padding:9px 6px;font-size:14px}
.bdanger{background:var(--danger);color:#fff}
.bplain{background:var(--pill);color:var(--fg)}
${histCss}
</style></head><body>
<h1>${win.t("Cronologia", "History")}</h1>${periodi}${box}
${body}
</body></html>`
    }

    // pagina HOME / nuova scheda (Preferiti = segnalibri con home=1 + Cronologia).
    // Long-press su un tile = modalità modifica (badge ✕ = togli dalla HOME, il
    // segnalibro RESTA nella raccolta): il contextmenu viene preventDefault-ato
    // in pagina, così il nostro menù QML non si apre sopra
    // quante voci di cronologia entrano nella HOME SENZA scrollbar verticale:
    // altezza viewport CSS (fisica/zoom, meno toolbar) meno le parti fisse
    // (logo, titoli, link, margini) e le righe della griglia preferiti;
    // stime in px CSS: riga cronologia ~60, riga griglia 82 + gap 18
    function homeHistCount(gridRows) {
        // stesso criterio dello zoomFactor: lato corto dello SCHERMO
        var zoom = wantZoom()
        var viewH = height - toolbar.height
        var vh = viewH / zoom
        var fixed = 26 + 60 + 58 + 58 + 40 + 50   // padding, logo, 2×h2, hmore, fondo+margine
        var grid = gridRows > 0 ? gridRows * 82 + (gridRows - 1) * 18 : 20
        // minimo 6 (scelta utente): con molti preferiti (3-4 righe di griglia)
        // può tornare la scrollbar, accettato — meglio della cronologia monca
        return Math.max(6, Math.min(8, Math.floor((vh - fixed - grid) / 60)))
    }

    function homeHtml() {
        var favs = bmAll(true)
        var tiles = favs.slice(0, 12).map(function(f) {
            var t = htmlEsc(f.title && ("" + f.title).length ? f.title : histHost(f.url))
            return '<a class="tile" href="' + htmlEsc(f.url) + '"><span class="bx" data-del="https://bookmarks.local/delhome?u=' + encodeURIComponent(f.url) + '">✕</span><span class="fav" style="background:' + f.color + '">' + htmlEsc(f.letter) + '</span><span class="tl">' + t + '</span></a>'
        }).join("")
        if (!favs.length) tiles = '<div class="empty" style="grid-column:1/-1">' + win.t("Nessun preferito. Scegli cosa mostrare qui col ⌂ nella pagina Segnalibri (menù ⋮).", "No favorites yet. Pick what to show here with ⌂ on the Bookmarks page (⋮ menu).") + '</div>'
        var favsMore = favs.length > 12 ? '<a class="hmore" href="https://bookmarks.local/">' + win.t("Tutti i segnalibri →", "All bookmarks →") + '</a>' : ''
        var gridRows = Math.ceil(Math.min(favs.length, 12) / 3)
        var hist = histRecent(homeHistCount(gridRows))
        var histSection = hist.length
            ? histRowsHtml(hist, false) + '<a class="hmore" href="https://history.local/">' + win.t("Tutta la cronologia →", "All history →") + '</a>'
            : '<div class="empty">' + win.t("La cronologia apparirà qui.", "Your history will appear here.") + '</div>'
        if (_histErr.length) histSection += '<!-- histErr: ' + htmlEsc(_histErr) + ' -->'
        return `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>Home</title><style>${win.themeVars()}
*{box-sizing:border-box} body{background:var(--bg);color:var(--fg);font-family:sans-serif;margin:0;padding:26px}
h2{font-size:14px;color:var(--muted);font-weight:600;margin:28px 0 14px;text-transform:uppercase;letter-spacing:.6px}
.logo{text-align:center;font-size:30px;font-weight:700;margin:18px 0 6px;color:var(--fg)}
.logo .inf{display:inline-block;width:1.16em;height:.52em;margin:0 .03em 0 .02em;vertical-align:.02em;overflow:visible}
.logo span{background:linear-gradient(180deg,#d3dbe3 0%,#9aa8b6 45%,#71808f 100%);-webkit-background-clip:text;-webkit-text-fill-color:transparent}
.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:18px}
.tile{display:flex;flex-direction:column;align-items:center;text-decoration:none;color:var(--fg2);gap:9px;position:relative;min-width:0;max-width:100%}
.fav{width:58px;height:58px;border-radius:16px;display:flex;align-items:center;justify-content:center;color:#fff;font-size:25px;font-weight:700;box-shadow:0 4px 12px rgba(0,0,0,.28),inset 0 1px 0 rgba(255,255,255,.18);transition:transform .18s cubic-bezier(.34,1.56,.64,1)}
.tile:active .fav{transform:scale(.88)}
.tl{font-size:13px;max-width:100%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.empty{color:var(--faint);font-size:14px;padding:6px 2px}
.bx{display:none;position:absolute;top:-8px;left:calc(50% + 16px);width:26px;height:26px;border-radius:50%;background:#e35b5b;color:#fff;font-size:15px;line-height:26px;text-align:center;font-weight:700;z-index:2}
body.edit .bx{display:block}
body.edit .fav{opacity:.7}
${histCss}
</style></head><body>
<div class="logo" aria-label="RooTitanium">R<svg class="inf" viewBox="0 0 100 44" aria-hidden="true"><path d="M50 22C42 12 35 6 25 6 15 6 7 13 7 22s8 16 18 16c10 0 17-6 25-16s15-16 25-16c10 0 18 7 18 16s-8 16-18 16c-10 0-17-6-25-16z" fill="none" stroke="currentColor" stroke-width="11.5"/></svg><span>Titanium</span></div>
<h2>${win.t("Preferiti", "Favorites")}</h2><div class="grid">${tiles}</div>${favsMore}
<h2>${win.t("Cronologia", "History")}</h2>${histSection}
<script>
(function(){
  var eb = document.body, armTs = 0;
  document.addEventListener('contextmenu', function(e){
    var t = e.target.closest ? e.target.closest('.tile') : null;
    if (t) { e.preventDefault(); eb.classList.add('edit'); armTs = Date.now(); }
    else if (eb.classList.contains('edit')) { e.preventDefault(); eb.classList.remove('edit'); }
  });
  // in modalità modifica i click non navigano: ✕ rimuove, altrove si esce.
  // il click sintetico che segue il long-press di ingresso va ignorato (armTs)
  document.addEventListener('click', function(e){
    if (!eb.classList.contains('edit')) return;
    e.preventDefault(); e.stopPropagation();
    var x = e.target.closest ? e.target.closest('.bx') : null;
    if (x) location.href = x.getAttribute('data-del');
    else if (Date.now() - armTs > 700) eb.classList.remove('edit');
  }, true);
})();
</script>
</body></html>`
    }

    // --- spoof metriche schermo per la rotazione interna ---
    // la rotazione è nostra (appRoot), quindi per Chromium lo SCHERMO resta
    // portrait 1080x2520: i player (YouTube!) dimensionano il fullscreen su
    // screen.width/height e orientation → video piazzato fuori viewport
    // (rect y=(2520-608)/2=956, verificato via CDP). Qui: getter di Screen/
    // ScreenOrientation scambiati quando siamo in landscape + evento
    // orientationchange, come una rotazione fisica vera.
    readonly property string screenSpoofJs: `(function(){
        if (window.__rtSpoof) return; window.__rtSpoof = true;
        var land = false;
        // NB: screen.* deve restare in px CSS come su Android Chrome (ora ci pensa
        // --force-device-scale-factor in run.sh: Chromium riporta già DIP=px CSS).
        // Il player YouTube (base.js pK()) confronta outerW*outerH (px CSS) col
        // max storico che include screen.w*screen.h — quando screen era in px
        // FISICI il rapporto ~0.14 → "player minimizzato" a ogni resize → hTq→F3
        // = exitFullscreen+pausa dopo ~200ms (verificato via CDP).
        function swapGet(proto, wName, hName) {
            var dw = Object.getOwnPropertyDescriptor(proto, wName), dh = Object.getOwnPropertyDescriptor(proto, hName);
            if (!dw || !dh || !dw.get || !dh.get) return;
            Object.defineProperty(proto, wName, { configurable: true, get: function(){ var w = dw.get.call(this), h = dh.get.call(this); return land ? Math.max(w,h) : Math.min(w,h); } });
            Object.defineProperty(proto, hName, { configurable: true, get: function(){ var w = dw.get.call(this), h = dh.get.call(this); return land ? Math.min(w,h) : Math.max(w,h); } });
        }
        try { swapGet(Screen.prototype, 'width', 'height'); } catch(e){}
        // availWidth/availHeight: Chromium con --force-device-scale-factor corregge
        // width/height in px CSS (412x961) ma NON avail*, che restano FISICI
        // (1080x2520) → availWidth(1080) > width(412), impossibile su un device
        // vero e segnale-bot lampante (l'anti-bot di X controlla availWidth<=width,
        // sospetta concausa del blocco login #7). Li allineo ai getter width/height
        // già spoofati (avail == dimensione piena, come una PWA mobile fullscreen)
        try {
            Object.defineProperty(Screen.prototype, 'availWidth',  { configurable: true, get: function(){ return this.width;  } });
            Object.defineProperty(Screen.prototype, 'availHeight', { configurable: true, get: function(){ return this.height; } });
            Object.defineProperty(Screen.prototype, 'availLeft',   { configurable: true, get: function(){ return 0; } });
            Object.defineProperty(Screen.prototype, 'availTop',    { configurable: true, get: function(){ return 0; } });
        } catch(e){}
        try {
            var ot = Object.getOwnPropertyDescriptor(ScreenOrientation.prototype, 'type');
            var oa = Object.getOwnPropertyDescriptor(ScreenOrientation.prototype, 'angle');
            Object.defineProperty(ScreenOrientation.prototype, 'type',  { configurable: true, get: function(){ return land ? 'landscape-primary' : ot.get.call(this); } });
            Object.defineProperty(ScreenOrientation.prototype, 'angle', { configurable: true, get: function(){ return land ? 90 : oa.get.call(this); } });
        } catch(e){}
        try { Object.defineProperty(window, 'orientation', { configurable: true, get: function(){ return land ? 90 : 0; } }); } catch(e){}
        // lock() qui NON esiste (NotSupportedError) ma YouTube ci CONTA: su
        // Android è il lock a ruotare lo schermo, e se fallisce esce dal
        // fullscreen (visto via CDP: lock RIFIUTATO → exitFullscreen da base.js).
        // Spoof: il lock landscape commuta subito lo spoof e risolve la promise.
        try {
            ScreenOrientation.prototype.lock = function(o){
                var L = ('' + o).indexOf('landscape') === 0;
                window.__rtSetLandscape(L, true);
                return Promise.resolve();
            };
            ScreenOrientation.prototype.unlock = function(){};
        } catch(e){}
        // su Android Chrome outer == inner (CSS px); qui di default sono px fisici
        try {
            Object.defineProperty(window, 'outerWidth',  { configurable: true, get: function(){ return window.innerWidth; } });
            Object.defineProperty(window, 'outerHeight', { configurable: true, get: function(){ return window.innerHeight; } });
        } catch(e){}
        // valori SUBITO, eventi DOPO: se orientationchange arriva durante la
        // transizione fullscreen (prima di fullscreenchange), il watchdog di
        // YouTube (base.js hTq→F3) esce dal fullscreen e PAUSA il video — visto
        // via CDP: exit a +23ms dall'evento, con fullscreenElement ancora null.
        // Con gli eventi a transizione assestata il layout nasce già coi valori
        // nuovi e l'orientationchange tardivo è solo una conferma innocua.
        // 3.6.1: l'evento parte solo se lo stato finale è diverso dall'ultimo
        // annunciato. Shaka Player (Invidious) in modalità mobile chiede
        // lock('landscape') entrando a tutto schermo; col video verticale il QML
        // riporta poi lo spoof in verticale e prima partiva comunque un change con
        // 'portrait-primary': Shaka (enableFullscreenOnRotation) lo prende per una
        // rotazione dell'utente ed esce dal tutto schermo (misurato via CDP).
        // Il cambio chiesto da lock() aspetta di più (1200 ms): copre la misura del
        // video nel QML (fino a 6 × 150 ms), così un'andata e ritorno non si vede.
        var pend = null, sent = false;
        window.__rtSetLandscape = function(v, fromLock){
            v = !!v; if (v === land) return; land = v;
            if (pend) clearTimeout(pend);
            pend = setTimeout(function(){
                pend = null;
                if (land === sent) return;
                sent = land;
                try { screen.orientation.dispatchEvent(new Event('change')); } catch(e){}
                try { window.dispatchEvent(new Event('orientationchange')); } catch(e){}
            }, fromLock ? 1200 : 600);
        };
    })();`

    // --- fix tap YouTube mobile: il tap che RIVELA i controlli non deve mettere in pausa ---
    // Storia (serve per capire la forma attuale): a luglio 2026 QtWebEngine
    // sintetizzava dopo il touchend un mousedown/mouseup/click (~20ms) che su
    // m.youtube.com atterrava sul tap-catcher invisibile (player-controls-background,
    // opacity:0 + pointer-events:auto) → il tap che doveva solo RIVELARE i controlli
    // faceva anche play/pausa. Rimedio di allora: inghiottire i mouse-event di coda.
    // A settembre 2026 YouTube ha cambiato il player mweb: il click di coda se lo
    // assorbe lui (come su Android Chrome) e il reveal avviene PROPRIO su quel click.
    // Misurato via CDP + tap iniettati sul device: con lo script vecchio 0 tap su 4
    // facevano comparire i controlli, senza script 4 su 4 e nessuna pausa spuria.
    // Ingoiare i click, oggi, è il bug: i controlli non compaiono (e sembrava
    // intermittente perché il gesto che parte fuori dal catcher, o il click che
    // arriva oltre la finestra dei 400ms, sfuggiva alla soppressione).
    // Forma attuale: NON si tocca più nessun evento — si ripara solo l'effetto
    // collaterale, se e quando ricompare. Se il gesto inizia sul player mweb coi
    // controlli NASCOSTI (catcher trasparente) mentre il video va, allora nessun
    // tap dell'utente può essere un "pausa" voluto (il bottone è invisibile): se
    // subito dopo il video risulta in pausa, è la pausa spuria e la annulliamo.
    // Costo zero quando YouTube si comporta bene, e il fix torna da solo se YT
    // ricambia idea. Gli embed ytp e gli altri siti non sono toccati.
    readonly property string ytTapFixJs: `(function(){
        if (window.__rtYtTapFix) return; window.__rtYtTapFix = true;
        function catcher(){ return document.querySelector('.player-controls-background'); }
        function hidden(){ var b = catcher();
            return !!b && parseFloat(getComputedStyle(b).opacity || '1') < 0.5; }
        var armed = false, wasPlaying = false, t1 = 0, t2 = 0;
        window.addEventListener('touchstart', function(e){
            var t = e.target;
            armed = !!(t && t.closest && t.closest('#player-control-container')) && hidden();
            var v = document.querySelector('video');
            wasPlaying = armed && !!v && !v.paused && !v.ended;
        }, {capture:true, passive:true});
        window.addEventListener('touchcancel', function(){ armed = false; }, {capture:true, passive:true});
        window.addEventListener('touchend', function(){
            if (!armed) return; armed = false;
            if (!wasPlaying) return;
            var v = document.querySelector('video'); if (!v) return;
            // due controlli (la pausa può arrivare col click di coda, in ritardo)
            function undo(){ if (v.paused && !v.ended) { try { v.play(); } catch(err){} } }
            clearTimeout(t1); clearTimeout(t2);
            t1 = setTimeout(undo, 120); t2 = setTimeout(undo, 380);
        }, {capture:true, passive:true});

        // --- tap-to-seek sulla barra di avanzamento ---
        // Il player mweb tratta la barra come un solo scrubber a trascinamento:
        // misurato sul device, un tap fermo (e anche un micro-drag di 5px) non
        // sposta di un fotogramma, mentre un drag di 30px salta. Su un telefono
        // il gesto naturale è toccare il punto dove si vuole andare, quindi lo
        // aggiungiamo noi: se il gesto è iniziato E finito sulla barra senza
        // trascinamento, saltiamo alla frazione toccata. Col trascinamento non
        // interveniamo: quello YouTube lo gestisce già bene da solo.
        var BAR = 'yt-progress-bar, .ytPlayerProgressBarDragContainer, .ytp-progress-bar';
        var g = null;
        window.addEventListener('touchstart', function(e){
            var t = e.target, b = t && t.closest && t.closest(BAR), p = e.touches && e.touches[0];
            g = (b && p) ? {bar:b, x:p.clientX, y:p.clientY, at:Date.now(), moved:0} : null;
        }, {capture:true, passive:true});
        window.addEventListener('touchmove', function(e){
            var p = e.touches && e.touches[0]; if (!g || !p) return;
            g.moved = Math.max(g.moved, Math.abs(p.clientX - g.x), Math.abs(p.clientY - g.y));
        }, {capture:true, passive:true});
        window.addEventListener('touchcancel', function(){ g = null; }, {capture:true, passive:true});
        window.addEventListener('touchend', function(e){
            var s = g; g = null;
            if (!s || s.moved > 12 || Date.now() - s.at > 700) return;   // drag o pressione lunga: a YouTube
            var v = document.querySelector('video');
            if (!v || !isFinite(v.duration) || v.duration <= 0) return;  // niente dirette
            var host = s.bar.closest('yt-progress-bar') || s.bar;
            var r = host.getBoundingClientRect(); if (r.width < 40) return;
            var p = (e.changedTouches && e.changedTouches[0]) || null;
            var f = (((p ? p.clientX : s.x) - r.left) / r.width);
            f = f < 0 ? 0 : (f > 1 ? 1 : f);
            var to = f * v.duration;
            if (Math.abs(to - v.currentTime) < 1) return;
            var mp = document.getElementById('movie_player');
            if (mp && typeof mp.seekTo === 'function') { try { mp.seekTo(to, true); return; } catch(err){} }
            try { v.currentTime = to; } catch(err){}
        }, {capture:true, passive:true});
    })();`

    // ===================== SWIPE INDIETRO/AVANTI (toggle, acceso di default) =====================
    // Trascinando dal centro della pagina verso destra si torna indietro, verso
    // sinistra si va avanti. Come rtYtTapFix, lo script ASCOLTA soltanto (tutti
    // listener passive): il sito riceve ogni tocco come prima. Una MouseArea QML
    // sopra la pagina invece si mangerebbe i tocchi (era il difetto della
    // selezione del testo). Verso QML parla col canale di console già usato da
    // rtSelectMenu: "__rtswipe:p:<f>" durante il gesto (f = frazione della
    // soglia, >0 verso Indietro), poi "go:back" / "go:fwd" oppure "end".
    //
    // Il gesto resta al sito quando il sito lo usa: caroselli che chiamano
    // preventDefault, elementi con touch-action senza pan-x (mappe, slider fatti
    // coi pointer event), contenitori che scorrono in orizzontale, campi, video,
    // canvas, iframe, la barra di YouTube; e poi pagina ingrandita, selezione in
    // corso, due dita.
    readonly property string swipeNavJs: `(function(){
        if (window.__rtSwipeNav) return; window.__rtSwipeNav = true;
        var SKIP = 'input,textarea,select,[contenteditable=""],[contenteditable="true"],video,canvas,iframe,embed,object,'
                 + '[role=slider],[role=scrollbar],yt-progress-bar,.ytp-progress-bar,.ytPlayerProgressBarDragContainer';
        var g = null;
        function send(m){ console.log('__rtswipe:' + m); }
        function blocked(t){
            if (!t || t.nodeType !== 1) t = t && t.parentElement;
            if (!t) return true;
            if (t.closest(SKIP)) return true;
            for (var el = t; el && el.nodeType === 1; el = el.parentElement) {
                var cs = getComputedStyle(el), ta = cs.touchAction;
                // touch-action che esclude pan-x = il sito gestisce da sé il laterale
                if (ta && ta !== 'auto' && ta !== 'manipulation' && ta.indexOf('pan-x') < 0) return true;
                if (el !== document.documentElement && el !== document.body) {
                    var ox = cs.overflowX;
                    if ((ox === 'auto' || ox === 'scroll') && el.scrollWidth > el.clientWidth + 2) return true;
                }
            }
            return false;
        }
        function finish(){
            window.removeEventListener('touchmove', onMove, {passive:true});
            var s = g; g = null; return s;
        }
        function kill(){ if (g && !g.dead) { if (g.shown) send('end'); g.dead = true; g.shown = false; } }
        function onMove(e){
            if (!g || g.dead) return;
            var p = e.touches && e.touches[0];
            // il sito ha preso il gesto, o la pagina ha scorso in orizzontale: è suo
            if (!p || e.touches.length !== 1 || e.defaultPrevented || window.scrollX !== g.sx) { kill(); return; }
            var dx = p.clientX - g.x, dy = p.clientY - g.y, ax = Math.abs(dx), ay = Math.abs(dy);
            if (!g.dir) {
                if (ax < 12 && ay < 12) return;
                if (ay > ax * 0.7) { kill(); return; }       // verticale: è uno scroll
                g.dir = 1;
            } else if (ay > Math.max(48, ax * 0.8)) { kill(); return; }
            var f = dx / (g.w * 0.25);                       // soglia = un quarto della larghezza
            if (Math.abs(f - g.f) >= 0.06 || (Math.abs(f) >= 1) !== (Math.abs(g.f) >= 1)) {
                send('p:' + f.toFixed(2)); g.shown = true; g.f = f;
            }
            g.f = f;
        }
        window.addEventListener('touchstart', function(e){
            if (g) { kill(); finish(); }                     // secondo dito o gesto nuovo
            if (!e.touches || e.touches.length !== 1) return;
            var vv = window.visualViewport;
            if (vv && vv.scale > 1.05) return;               // ingrandita: il laterale serve a muoversi
            var p = e.touches[0], w = window.innerWidth;
            if (p.clientX < w * 0.2 || p.clientX > w * 0.8) return;   // solo dal centro
            var sel = window.getSelection && window.getSelection();
            if (sel && !sel.isCollapsed) return;             // selezione in corso: ci sono i pallini
            if (blocked(e.target)) return;
            g = { x: p.clientX, y: p.clientY, sx: window.scrollX, w: w, dir: 0, f: 0, shown: false, dead: false };
            // registrato ADESSO, cioè dopo gli handler della pagina: così a ogni
            // touchmove vede se uno di loro ha chiamato preventDefault
            window.addEventListener('touchmove', onMove, {passive:true});
        }, {capture:true, passive:true});
        window.addEventListener('touchend', function(){
            var s = finish(); if (!s || s.dead) return;
            if (s.dir && Math.abs(s.f) >= 1) send(s.f > 0 ? 'go:back' : 'go:fwd');
            else if (s.shown) send('end');
        }, {capture:true, passive:true});
        window.addEventListener('touchcancel', function(){ kill(); finish(); }, {capture:true, passive:true});
    })();`

    // avanzamento dello swipe nella scheda corrente: >0 verso Indietro, <0 verso
    // Avanti, |1| = soglia superata. Resta 0 se in quella direzione non c'è pagina.
    property real swipeF: 0
    // rete di sicurezza: se la pagina sparisce a metà gesto (navigazione, crash
    // del renderer) il messaggio di fine non arriva e la freccia resterebbe su.
    // Legata agli eventi e non a un timer: un timer la toglieva anche col dito
    // fermo e ancora giù.
    Connections {
        target: win.currentView
        ignoreUnknownSignals: true
        function onLoadingChanged() { win.swipeF = 0 }
        function onRenderProcessTerminated() { win.swipeF = 0 }
    }
    function onSwipeMsg(view, m) {
        if (view !== currentView) return
        if (m === "end")    { swipeF = 0; return }
        if (m === "go:back") { swipeF = 0; if (view.canGoBack) view.goBack(); return }
        if (m === "go:fwd")  { swipeF = 0; if (view.canGoForward) view.goForward(); return }
        if (m.indexOf("p:") === 0) {
            var f = parseFloat(m.substring(2)) || 0
            if ((f > 0 && !view.canGoBack) || (f < 0 && !view.canGoForward)) f = 0
            swipeF = f
        }
    }

    function pushOrientation() {
        var land = orient !== 0
        for (var i = 0; i < tabsRepeater.count; i++) {
            var v = tabsRepeater.itemAt(i)
            if (v) v.runJavaScript("window.__rtSetLandscape && window.__rtSetLandscape(" + land + ")")
        }
    }
    onOrientChanged: {
        pushOrientation()
        // La tastiera di SISTEMA vive in una superficie sua e non ruota con noi:
        // l'angolo glielo dobbiamo dire, e il canale e' il "container" D-Bus che
        // main.cpp espone al plugin maliit (vedi RtMaliitContainer in main.cpp).
        if (useMaliit && typeof rtNative !== "undefined" && rtNative.setKeyboardOrientation)
            rtNative.setKeyboardOrientation(orient)
    }

    // Alla comparsa della tastiera di sistema, riafferma l'angolo: il plugin
    // inoltra al server solo con un campo a fuoco, quindi la prima notifica
    // arriva insieme alla tastiera e lipstick puo' aver gia' riservato l'area di
    // una tastiera verticale. Il ritardo lascia al server il tempo di creare la
    // sua superficie prima che il calcolo venga rifatto.
    Connections {
        target: Qt.inputMethod
        function onVisibleChanged() {
            if (Qt.inputMethod.visible && win.useMaliit && win.orient !== 0)
                kbdReassert.restart()
        }
    }
    Timer {
        id: kbdReassert
        interval: 250
        onTriggered: if (typeof rtNative !== "undefined" && rtNative.reassertKeyboardOrientation)
                         rtNative.reassertKeyboardOrientation()
    }

    ListModel { id: tabsModel }

    // Web Push (task 2.8 #0): un sito ha chiesto le notifiche push ma sul
    // telefono non c'e' un distributore UnifiedPush
    Connections {
        target: (typeof rtPush !== "undefined") ? rtPush : null
        function onNoDistributor() {
            toast.show(win.t("Per le notifiche push dei siti installa Foghorn (OpenRepos)",
                             "For site push notifications install Foghorn (OpenRepos)"))
        }
    }

    // Link aperto da un'ALTRA app mentre RooTitanium e' gia' in esecuzione:
    // main.cpp lo riceve via DBus (org.freedesktop.Application) e lo rilancia
    // qui. Sempre in una NUOVA scheda: non si butta via la pagina aperta.
    // typeof: rtOpen manca se il binario e' piu' vecchio di questo test.qml.
    Connections {
        target: (typeof rtOpen !== "undefined") ? rtOpen : null
        function onWakeShow() { win.wakeUp() }
        function onOpenRequested(url) {
            if (!url) return
            url = win.takeAutoFs(url)
            win.wakeUp()
            // il sito apre una pagina (clients.openWindow dopo un tocco sulla
            // notifica): basta questa, niente salto alla scheda dell'origine. Di
            // qualunque sito: aprire un altro dominio e' lecito (misurato 19 ott:
            // col confronto sull'origine il salto riportava indietro la vista)
            if (notifFocus.running) notifFocus.stop()
            // Se l'unica scheda è la Home appena aperta (tipico: app avviata
            // proprio dal link, via attivazione DBus), il link la sostituisce:
            // una Home vuota accanto al link è solo una scheda in più da chiudere.
            var v = tabsRepeater.itemAt(0)
            if (tabsModel.count === 1 && tabsModel.get(0).start === "home" && !tabsModel.get(0).priv
                    && v && !v.canGoBack && (v.localPage === "home" || ("" + v.url) === cfgHome)) {
                currentTab = 0
                v.url = "" + url
                Qt.callLater(refreshCurrent)
                return
            }
            win.newTabUrl(false, "" + url)
        }
        // tocco su una notifica di un sito (task 2.7 #1): si va alla sua scheda
        // (prima la corrente, poi le altre); se non c'e' piu', una nuova
        function onNotificationClicked(origin) {
            var o = ("" + origin).replace(/\/+$/, "")
            if (!o) return
            win.wakeUp()
            // un attimo di attesa: una notifica push fa di solito aprire al
            // service worker la pagina giusta (clients.openWindow), che arriva
            // come onOpenRequested e annulla questo salto all'origine
            notifFocus.origin = o
            notifFocus.interval = 900
            notifFocus.restart()
        }
        // tocco su una notifica di un processo precedente (patch 0310): il
        // motore ha consegnato il click al sito, che deve prima ripartire;
        // l'origine si apre solo se entro 4 s non arriva la sua pagina
        function onPersistentClicked(origin) {
            var o = ("" + origin).replace(/\/+$/, "")
            if (!o) return
            win.wakeUp()
            notifFocus.origin = o
            notifFocus.interval = 4000
            notifFocus.restart()
        }
    }
    Timer {
        id: notifFocus
        property string origin: ""
        interval: 900
        onTriggered: {
            var o = origin
            function same(i) {
                var e = tabsModel.get(i)
                var u = "" + (e ? e.murl : "")
                return e && !e.priv && (u === o || u.indexOf(o + "/") === 0)
            }
            if (currentTab >= 0 && currentTab < tabsModel.count && same(currentTab)) return
            for (var i = 0; i < tabsModel.count; i++)
                if (same(i)) { win.switchTab(i); return }
            win.newTabUrl(false, o)
        }
    }
    // avvio: config dalla kv PRIMA di creare la prima view (cfgJs/cfgCookies
    // sono binding, ma la homepage/incognito di partenza si decide qui);
    // ripristino sessione solo se "chiudi schede all'uscita" è spento
    Component.onCompleted: {
        // NB: NON chiamare win.showFullScreen() qui. In 1.4 forzava un
        // set_fullscreen Wayland *reale* per rimediare alla fascia nera su X10 III
        // (compositor che degrada il FullScreen dichiarativo a Maximized), ma su
        // X10 II (Adreno 508) la riconfigurazione della surface faceva perdere il
        // buffer alla subsurface di QtWebEngine → schermo nero dopo il primo frame
        // (report teirdes, 5.1.0.11). Ripristinato il solo FullScreen dichiarativo
        // (visibility: Window.FullScreen) come in 1.3: la fascia nera cosmetica su
        // certi X10 III è preferibile al browser inutilizzabile su X10 II.
        loadCfg()
        applyClientHints()
        // da sveglia niente sessione ne' pop-up: niente pagine caricate per
        // nessuno, e il pop-up una-tantum si consumerebbe senza essere visto
        // (trappola pagata da RooTelegram). Si parte in wakeUp().
        if (!wakeHidden) startUi()
    }
    property bool uiStarted: false
    function wakeUp() {
        if (!wakeHidden) return
        console.log("[rtpush] sveglia → app vera")
        wakeHidden = false
        startUi()
    }
    function startUi() {
        if (uiStarted) return
        uiStarted = true
        // pop-up una-tantum: spiega come gestire i permessi via «Permessi App»
        // (mostrato una sola volta, differito così compare sopra la UI pronta).
        if (!cfgFirstRunSeen) Qt.callLater(function() { firstRunDlg.open = true })
        // URL passato dal chooser di sistema (main.cpp → rtOpenUrl via .desktop %u).
        // typeof: la property manca se il binario è più vecchio del test.qml (scp).
        var initUrl = (typeof rtOpenUrl !== "undefined" && rtOpenUrl) ? takeAutoFs(rtOpenUrl) : ""
        if (cfgStartPrivate && initUrl === "") { tabGroups = [{ id: 1, n: "" }]; saveGroups(); newTab(true); return }
        var urls = []
        if (!cfgCloseTabs) { try { urls = JSON.parse(kvGet("session_tabs", "[]")) } catch(e) { urls = [] } }
        if (!urls) urls = []
        // Niente schede da riaprire (opzione spenta, o sessione vuota): via anche
        // i gruppi della volta scorsa, si riparte dal solo «Generale». Altrimenti
        // la scheda nuova finiva nel primo gruppo rimasto in elenco, magari uno
        // creato dall'utente e chiuso da tempo.
        if (!urls.length) { tabGroups = [{ id: 1, n: "" }]; saveGroups() }
        // Avvio con un link (task 2.5 #3): le schede della sessione restano e il
        // link si apre in una scheda IN PIÙ, attiva. Prima il link sostituiva
        // l'intera sessione e le schede aperte sparivano.
        if (!urls.length && initUrl === "") { newTab(false, tabGroups[0].id); pruneGroups(); return }
        var gs = []
        if (urls.length) { try { gs = JSON.parse(kvGet("session_tabgrp", "[]")) || [] } catch(e) { gs = [] } }
        for (var i = 0; i < urls.length; i++)
            tabsModel.append({ priv: false, start: "" + urls[i], murl: "" + urls[i], mtitle: "…",
                               grp: groupById(gs[i]) ? gs[i] : tabGroups[0].id, seen: 0 })
        if (initUrl !== "") tabsModel.append({ priv: false, start: initUrl, murl: initUrl, mtitle: "…", grp: grpForNew(), seen: Date.now() })
        pruneGroups()
        currentTab = initUrl !== "" ? tabsModel.count - 1 : 0
        if (initUrl !== "") saveSession()
        Qt.callLater(refreshCurrent)
    }

    // Contenitore della UI: NON ruota: la finestra ce la consegna gia' orientata
    // il compositor, e ruotare anche qui vorrebbe dire girare due volte.
    Item {
        id: appRoot
        anchors.fill: parent

    // Item e non Column: la barra può stare in alto o in basso (task 2.5 #2)
    Item {
        anchors.fill: parent

        // ===================== TOOLBAR =====================
        Rectangle {
            id: toolbar
            width: parent.width
            height: 78 * win.u
            // in basso: sopra la tastiera virtuale interna, e scivola giù di
            // barHide altezze quando l'auto-hide la nasconde
            // con la barra delle schede (task 3.8) sotto c'è anche quella, e
            // l'auto-hide le porta giù insieme
            y: win.cfgBarBottom
               ? appRoot.height - (inputPanel.active ? inputPanel.height : 0) - height - tabStrip.height
                 + win.barHide * (height + tabStrip.height)
               : 0
            z: 2   // durante lo scivolamento passa SOPRA la pagina
            visible: !win.videoFS     // video a tutto schermo → via la toolbar
            color: win.currentPrivate ? win.pal.incBar : win.pal.bg

            Item {
                id: homeBtn
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 6 * win.u
                width: 48 * win.u; height: parent.height
                Text { anchors.centerIn: parent; text: "⌂"; color: win.pal.fg; font.pixelSize: 30 * win.u }
                PressHalo { pressed: hma.pressed }
                MouseArea { id: hma; anchors.fill: parent; onClicked: { urlbar.focus = false; if (win.cfgHomeNewTab) win.newTab(win.currentPrivate); else win.goHome(win.currentView) } }
            }

            // back button; durante il caricamento diventa cerchio con ✕ (stop)
            Item {
                id: backBtn
                anchors.left: homeBtn.right; anchors.verticalCenter: parent.verticalCenter
                width: 48 * win.u; height: parent.height
                readonly property bool loading: win.currentView ? win.currentView.loading === true : false
                readonly property bool canBack: win.currentView ? win.currentView.canGoBack === true : false
                opacity: (loading || canBack) ? 1.0 : 0.35
                onLoadingChanged: backIcon.requestPaint()
                Canvas {
                    id: backIcon
                    anchors.centerIn: parent
                    width: 30 * win.u; height: 30 * win.u
                    Component.onCompleted: requestPaint()
                    onPaint: {
                        var c = getContext("2d"); c.reset()
                        var s = width
                        c.strokeStyle = win.pal.fg; c.lineWidth = Math.max(1, s*0.09); c.lineCap = "round"; c.lineJoin = "round"
                        if (backBtn.loading) {
                            c.beginPath(); c.arc(s/2, s/2, s*0.44, 0, 2*Math.PI); c.stroke()
                            c.beginPath(); c.moveTo(s*0.34,s*0.34); c.lineTo(s*0.66,s*0.66)
                            c.moveTo(s*0.66,s*0.34); c.lineTo(s*0.34,s*0.66); c.stroke()
                        } else {
                            c.beginPath(); c.moveTo(s*0.80,s*0.5); c.lineTo(s*0.22,s*0.5)
                            c.moveTo(s*0.44,s*0.26); c.lineTo(s*0.20,s*0.5); c.lineTo(s*0.44,s*0.74); c.stroke()
                        }
                    }
                }
                PressHalo { pressed: bma.pressed }
                MouseArea {
                    id: bma; anchors.fill: parent
                    onClicked: {
                        if (!win.currentView) return
                        if (backBtn.loading) { win.currentView.startNav = ""; win.currentView.stop() }
                        else if (backBtn.canBack) win.currentView.goBack()
                    }
                }
            }

            // Ricarica (task 2.6 #1): fra Indietro e la barra, richiesto dagli utenti
            Item {
                id: reloadBtn
                anchors.left: backBtn.right; anchors.verticalCenter: parent.verticalCenter
                width: 44 * win.u; height: parent.height
                opacity: win.currentView ? 1.0 : 0.35
                Canvas {
                    id: reloadIco
                    anchors.centerIn: parent
                    width: 28 * win.u; height: 28 * win.u
                    property color fgc: win.pal.fg      // tema chiaro/scuro → ridisegna
                    onFgcChanged: requestPaint()
                    Component.onCompleted: requestPaint()
                    // icona 2.9.9: arco di 3/4 di giro col varco in alto a destra
                    // e punta a V tracciata (prima: triangolo pieno, sbilanciato)
                    onPaint: {
                        var c = getContext("2d"); c.reset()
                        var s = width, cx = s / 2, cy = s / 2, r = s * 0.34
                        c.strokeStyle = win.pal.fg
                        c.lineWidth = Math.max(1, s * 0.085); c.lineCap = "round"; c.lineJoin = "round"
                        var a0 = -Math.PI * 0.18, a1 = Math.PI * 1.5   // dalle 2 alle 12, in senso orario
                        c.beginPath(); c.arc(cx, cy, r, a0, a1, false); c.stroke()
                        // punta: in cima all'arco, rivolta nel verso di rotazione (destra)
                        var ex = cx, ey = cy - r, h = s * 0.15
                        c.beginPath()
                        c.moveTo(ex - h * 0.55, ey - h); c.lineTo(ex + h * 0.45, ey); c.lineTo(ex - h * 0.55, ey + h)
                        c.stroke()
                    }
                    RotationAnimation on rotation { id: reloadSpin; running: false; from: 0; to: 360; duration: 560; easing.type: Easing.OutCubic }
                }
                PressHalo { pressed: rma.pressed }
                MouseArea { id: rma; anchors.fill: parent
                    onClicked: { urlbar.focus = false
                                 if (!win.currentView) return
                                 if (win.cfgAnim) reloadSpin.restart()
                                 win.currentView.reload() } }
            }

            Item {
                id: menuBtn
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.rightMargin: 6 * win.u
                width: 44 * win.u; height: parent.height
                Column { anchors.centerIn: parent; spacing: 5 * win.u
                    Repeater { model: 3; Rectangle { width: 6*win.u; height: 6*win.u; radius: width/2; color: win.pal.fg } } }
                PressHalo { pressed: mma.pressed }
                MouseArea { id: mma; anchors.fill: parent; onClicked: menu.open = !menu.open }
            }

            // contatore schede → apre switcher
            Item {
                id: tabsBtn
                anchors.right: menuBtn.left; anchors.verticalCenter: parent.verticalCenter
                width: 48 * win.u; height: parent.height
                Rectangle {
                    anchors.centerIn: parent
                    width: 30 * win.u; height: 30 * win.u; radius: 6 * win.u
                    color: "transparent"; border.color: win.pal.fg2; border.width: 2 * win.u
                    Text { anchors.centerIn: parent; text: tabsModel.count; color: win.pal.fg; font.pixelSize: 18 * win.u; font.bold: true }
                }
                PressHalo { pressed: tma.pressed }
                MouseArea { id: tma; anchors.fill: parent; onClicked: { urlbar.focus = false; switcher.showPrivate = win.currentPrivate; switcher.open = true } }
            }

            Rectangle {
                id: pill
                anchors.left: reloadBtn.right; anchors.right: tabsBtn.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 4 * win.u; anchors.rightMargin: 4 * win.u
                height: 54 * win.u; radius: height / 2; clip: true
                color: urlbar.activeFocus ? win.pal.card : (win.currentPrivate ? win.pal.incPill : win.pal.surface)
                border.color: urlbar.activeFocus ? win.pal.focus : win.pal.border; border.width: 1
                transform: Translate { x: win.pillDx * 0.35
                    Behavior on x { enabled: win.pillDx === 0; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } }
                opacity: 1 - Math.min(Math.abs(win.pillDx) / (400 * win.u), 0.4)

                // icona: lucchetto (normale) o incognito (privata)
                Item {
                    id: infoIcon
                    anchors.left: parent.left; anchors.leftMargin: 18 * win.u; anchors.verticalCenter: parent.verticalCenter
                    width: 22 * win.u; height: 22 * win.u
                    // lucchetto
                    Item {
                        anchors.fill: parent; visible: !win.currentPrivate
                        Rectangle { anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; width: 20*win.u; height: 13*win.u; radius: 3*win.u; color: win.pal.muted }
                        Rectangle { anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter; width: 12*win.u; height: 14*win.u; radius: 6*win.u; color: "transparent"; border.color: win.pal.muted; border.width: 2.5*win.u }
                    }
                    // incognito (occhiali) disegnato a Canvas
                    Canvas {
                        anchors.fill: parent; visible: win.currentPrivate
                        onPaint: { var c=getContext("2d"); c.reset(); var s=width; c.strokeStyle=win.pal.incAccent; c.fillStyle=win.pal.incAccent; c.lineWidth=s*0.09; c.lineCap="round"
                            c.beginPath(); c.arc(s*0.30,s*0.58,s*0.16,0,2*Math.PI); c.arc(s*0.70,s*0.58,s*0.16,0,2*Math.PI); c.stroke()
                            c.beginPath(); c.moveTo(s*0.44,s*0.55); c.lineTo(s*0.56,s*0.55); c.stroke()
                            c.beginPath(); c.arc(s*0.5,s*0.30,s*0.22,Math.PI*0.15,Math.PI*0.85); c.stroke() }
                    }
                }

                Text {
                    anchors.left: infoIcon.right; anchors.right: parent.right; anchors.leftMargin: 12*win.u; anchors.rightMargin: 20*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !urlbar.activeFocus
                    text: {
                        if (!win.currentView) return ""
                        var u = "" + win.currentView.shownUrl
                        if (u === "" || u === "about:blank") return '<span style="color:' + win.pal.faint + '">' + win.t("Cerca o inserisci un indirizzo", "Search or type a URL") + '</span>'
                        return win.colorizeUrl(u)
                    }
                    textFormat: Text.RichText; font.pixelSize: 22 * win.u
                }

                TextInput {
                    id: urlbar
                    anchors.left: infoIcon.right; anchors.right: parent.right; anchors.leftMargin: 12*win.u; anchors.rightMargin: 20*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    visible: activeFocus
                    color: win.pal.fg; font.pixelSize: 22 * win.u; clip: true
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                    selectByMouse: true
                    onActiveFocusChanged: if (activeFocus && win.currentView) { var u = "" + win.currentView.url; text = (u === "about:blank" ? "" : u); selectAll() }
                    onAccepted: { win.go(text); focus = false }
                }

                // unica MouseArea sempre attiva su TUTTA la pillola: il TextInput da solo
                // è una striscia alta quanto il testo e il longpress mancava il bersaglio
                // Swipe orizzontale (opzione, stile Vivaldi, task 3.8): passa alla
                // scheda accanto nell'ordine della barra delle schede. Il clic che
                // chiude uno swipe non deve aprire la tastiera.
                MouseArea {
                    anchors.fill: parent
                    property real sx: 0
                    property bool swiping: false
                    onPressed: function(mouse) { sx = mouse.x; swiping = false }
                    onPositionChanged: function(mouse) {
                        if (!win.cfgUrlSwipe || urlbar.activeFocus) return
                        var dx = mouse.x - sx
                        if (!swiping && Math.abs(dx) > 16 * win.u) swiping = true
                        if (swiping) win.pillDx = dx
                    }
                    onReleased: function(mouse) {
                        if (!swiping) return
                        var dx = mouse.x - sx
                        win.pillDx = 0
                        if (Math.abs(dx) > 70 * win.u) win.swipeTab(dx < 0 ? 1 : -1)
                    }
                    onCanceled: { swiping = false; win.pillDx = 0 }
                    onClicked: function(mouse) {
                        if (swiping) { swiping = false; return }
                        if (urlbar.activeFocus) {
                            var p = mapToItem(urlbar, mouse.x, mouse.y)
                            urlbar.cursorPosition = urlbar.positionAt(p.x, p.y)
                        } else urlbar.forceActiveFocus()
                    }
                    onPressAndHold: { if (swiping) return; urlbar.forceActiveFocus(); win.showUrlbarMenu() }
                }
            }
        }

        // ===================== BARRA DELLE SCHEDE (task 3.8) =====================
        // Sempre subito SOTTO la barra degli indirizzi, che stia in alto o in
        // basso (come nella foto di Vivaldi mandata dall'utente): prima fila le
        // schede del gruppo, seconda fila i gruppi. Si scorrono in orizzontale;
        // tocco = passa, ✕ = chiude (solo sulla scheda attiva, come Vivaldi),
        // long press = menù (chiudi, sposta nel gruppo / rinomina, chiudi gruppo).
        // Con la tastiera aperta sparisce, per lasciare spazio alla pagina.
        Rectangle {
            id: tabStrip
            readonly property real rowH: 50 * win.u
            // (inputPanel.active è il Loader della tastiera interna, non dice se è aperta)
            readonly property bool shown: win.cfgTabStrip && toolbar.visible && !Qt.inputMethod.visible
            width: parent.width
            height: shown ? (win.cfgTabGroups ? 2 : 1) * rowH + 6 * win.u : 0
            y: toolbar.y + toolbar.height
            z: 2
            visible: shown
            clip: true
            color: win.currentPrivate ? win.pal.incBar : win.pal.bg
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: win.pal.border }

            Column {
                anchors.fill: parent; anchors.topMargin: 3 * win.u; anchors.bottomMargin: 3 * win.u
                // --- schede ---
                Item {
                    width: parent.width; height: tabStrip.rowH
                    ListView {
                        id: stripTabs
                        anchors.left: parent.left; anchors.leftMargin: 4 * win.u
                        anchors.right: stripNewTab.left
                        height: parent.height
                        orientation: ListView.Horizontal
                        clip: true; boundsBehavior: Flickable.StopAtBounds
                        model: tabsModel
                        function follow() { if (win.currentTab >= 0 && win.currentTab < count) positionViewAtIndex(win.currentTab, ListView.Contain) }
                        Connections { target: win; function onCurrentTabChanged() { Qt.callLater(stripTabs.follow) }
                                                   function onCurGrpChanged() { Qt.callLater(stripTabs.follow) } }
                        onCountChanged: Qt.callLater(follow)
                        delegate: Item {
                            id: stripTab
                            readonly property bool shown: win.stripShows(model.priv, model.grp)
                            readonly property bool cur: index === win.currentTab
                            readonly property var view: (tabsRepeater.count, tabsRepeater.itemAt(index))
                            width: shown ? 176 * win.u : 0
                            height: ListView.view ? ListView.view.height : 0
                            visible: shown
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 3 * win.u
                                radius: 10 * win.u
                                color: stma.pressed ? win.pal.line : (stripTab.cur ? win.pal.card : win.pal.surface)
                                border.color: stripTab.cur ? win.pal.focus : win.pal.border
                                border.width: stripTab.cur ? 2 * win.u : 1
                                MouseArea { id: stma; anchors.fill: parent
                                    onClicked: win.switchTab(index)
                                    onPressAndHold: win.tabMenu(index, stripTab.mapToItem(appRoot, 0, 0).x) }
                                Image {
                                    id: stripFav
                                    anchors.left: parent.left; anchors.leftMargin: 10 * win.u; anchors.verticalCenter: parent.verticalCenter
                                    width: 22 * win.u; height: 22 * win.u; sourceSize: Qt.size(width, height)
                                    source: stripTab.view && stripTab.view.icon ? stripTab.view.icon : ""
                                    visible: status === Image.Ready
                                }
                                // senza favicon: l'iniziale del titolo in un cerchio
                                Rectangle {
                                    visible: !stripFav.visible
                                    anchors.centerIn: stripFav; width: stripFav.width; height: width; radius: width / 2
                                    color: model.priv ? win.pal.incAccent : win.pal.accent
                                    Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 13 * win.u; font.bold: true
                                        text: ("" + (model.mtitle || "?")).replace(/^[^A-Za-z0-9À-ÿ]+/, "").charAt(0).toUpperCase() }
                                }
                                Text {
                                    anchors.left: stripFav.right; anchors.leftMargin: 8 * win.u
                                    anchors.right: stripClose.visible ? stripClose.left : parent.right; anchors.rightMargin: 8 * win.u
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: model.mtitle; color: win.pal.fg; font.pixelSize: 17 * win.u; elide: Text.ElideRight
                                }
                                Text {
                                    id: stripClose
                                    visible: stripTab.cur
                                    anchors.right: parent.right; anchors.rightMargin: 10 * win.u; anchors.verticalCenter: parent.verticalCenter
                                    text: "✕"; color: win.pal.fg2; font.pixelSize: 18 * win.u
                                    MouseArea { anchors.fill: parent; anchors.margins: -12 * win.u; onClicked: win.closeTab(index) }
                                }
                            }
                        }
                    }
                    Item {
                        id: stripNewTab
                        anchors.right: parent.right; width: 52 * win.u; height: parent.height
                        Text { anchors.centerIn: parent; text: "+"; color: win.pal.fg; font.pixelSize: 32 * win.u }
                        PressHalo { pressed: sntma.pressed }
                        MouseArea { id: sntma; anchors.fill: parent; onClicked: { urlbar.focus = false; win.newTab(win.currentPrivate) } }
                    }
                }
                // --- gruppi ---
                Item {
                    width: parent.width; height: tabStrip.rowH
                    visible: win.cfgTabGroups
                    ListView {
                        id: stripGroupsView
                        anchors.left: parent.left; anchors.leftMargin: 4 * win.u
                        anchors.right: stripNewGrp.left
                        height: parent.height
                        orientation: ListView.Horizontal
                        clip: true; boundsBehavior: Flickable.StopAtBounds
                        model: win.stripGroups
                        delegate: Item {
                            id: grpChip
                            readonly property bool cur: modelData.id === win.curGrp
                            width: Math.min(220 * win.u, Math.max(120 * win.u, grpTxt.implicitWidth + grpCnt.implicitWidth + 44 * win.u))
                            height: ListView.view ? ListView.view.height : 0
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 3 * win.u
                                radius: 10 * win.u
                                color: sgma.pressed ? win.pal.line : (grpChip.cur ? win.pal.card : win.pal.surface)
                                border.color: grpChip.cur ? win.pal.focus : win.pal.border
                                border.width: grpChip.cur ? 2 * win.u : 1
                                MouseArea { id: sgma; anchors.fill: parent
                                    onClicked: win.switchGroup(modelData.id)
                                    onPressAndHold: win.groupMenu(modelData.id, grpChip.mapToItem(appRoot, 0, 0).x) }
                                Text {
                                    id: grpTxt
                                    anchors.left: parent.left; anchors.leftMargin: 12 * win.u
                                    anchors.right: grpCnt.left; anchors.rightMargin: 8 * win.u
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.name; color: win.pal.fg; font.pixelSize: 17 * win.u
                                    font.bold: grpChip.cur; elide: Text.ElideRight
                                }
                                Text {
                                    id: grpCnt
                                    anchors.right: parent.right; anchors.rightMargin: 12 * win.u
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.count; color: win.pal.muted; font.pixelSize: 15 * win.u
                                }
                            }
                        }
                    }
                    Item {
                        id: stripNewGrp
                        anchors.right: parent.right; width: 52 * win.u; height: parent.height
                        Text { anchors.centerIn: parent; text: "+"; color: win.pal.fg; font.pixelSize: 32 * win.u }
                        PressHalo { pressed: sngma.pressed }
                        MouseArea { id: sngma; anchors.fill: parent; onClicked: { urlbar.focus = false; win.newGroup() } }
                    }
                }
            }
        }

        // ===================== AREA PAGINA (una WebEngineView per scheda) =====================
        Item {
            id: pageArea
            width: parent.width
            onYChanged: win.queueHandleRects()
            onHeightChanged: win.queueHandleRects()
            // Con l'auto-hide la pagina si allunga SUBITO quando la barra parte
            // verso il basso, e si accorcia solo quando la barra è tornata del
            // tutto: un solo resize atomico per verso (la barra scorre sopra la
            // pagina nel frattempo), niente reflow a ogni fotogramma.
            readonly property real barSpace: !toolbar.visible ? 0
                : (win.cfgBarBottom && (win.barAutoHideOn && win.barAutoHidden && !win.barPinned || win.barHide > 0.001)) ? 0
                : toolbar.height + tabStrip.height
            y: win.cfgBarBottom ? 0 : barSpace
            height: appRoot.height - barSpace - (inputPanel.active ? inputPanel.height : 0)
            // animazione SOLO per la tastiera: durante fullscreen/rotazione il
            // resize deve essere atomico — il viewport intermedio (larghezza già
            // ruotata, altezza ancora in animazione) faceva credere al watchdog
            // di YouTube di essere minimizzato → exitFullscreen + pausa (via CDP)
            Behavior on height { enabled: inputPanel.active; NumberAnimation { duration: 150 } }

            // freccia dello swipe Indietro/Avanti: entra dal bordo mentre trascini
            // e si accende oltre la soglia. Nessuna MouseArea: non tocca i tocchi.
            Rectangle {
                id: swipeArrow
                readonly property real f: win.swipeF
                readonly property real a: Math.min(Math.abs(f), 1)
                readonly property bool armed: Math.abs(f) >= 1
                readonly property bool back: f > 0
                visible: f !== 0 && !win.videoFS
                z: 30
                width: 56 * win.u; height: width; radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                x: back ? (-width + a * (width + 16 * win.u)) : (parent.width - a * (width + 16 * win.u))
                color: armed ? win.pal.accent : win.pal.surface
                border.color: win.pal.border; border.width: armed ? 0 : 1
                opacity: 0.35 + 0.65 * a
                onBackChanged: arrowIco.requestPaint()
                onArmedChanged: arrowIco.requestPaint()
                Canvas {
                    id: arrowIco
                    anchors.centerIn: parent
                    width: 28 * win.u; height: width
                    Component.onCompleted: requestPaint()
                    onPaint: {
                        var c = getContext("2d"); c.reset()
                        var s = width
                        c.strokeStyle = swipeArrow.armed ? "#ffffff" : win.pal.fg
                        c.lineWidth = Math.max(1, s * 0.1); c.lineCap = "round"; c.lineJoin = "round"
                        c.beginPath()
                        if (swipeArrow.back) {
                            c.moveTo(s*0.80, s*0.5); c.lineTo(s*0.22, s*0.5)
                            c.moveTo(s*0.44, s*0.26); c.lineTo(s*0.20, s*0.5); c.lineTo(s*0.44, s*0.74)
                        } else {
                            c.moveTo(s*0.20, s*0.5); c.lineTo(s*0.78, s*0.5)
                            c.moveTo(s*0.56, s*0.26); c.lineTo(s*0.80, s*0.5); c.lineTo(s*0.56, s*0.74)
                        }
                        c.stroke()
                    }
                }
            }

            Repeater {
                id: tabsRepeater
                model: tabsModel
                WebEngineView {
                    id: webView
                    anchors.fill: parent
                    visible: index === win.currentTab
                    property bool priv: model.priv
                    // pagina interna correntemente mostrata via loadHtml ("home",
                    // "downloads", "history", ...): loadHtml NON aggiorna la
                    // proprietà url (niente urlChanged, verificato su 6.8.3),
                    // quindi lo stato va tracciato a parte. "" = pagina web vera.
                    property string localPage: ""
                    // «Traduci pagina»: la pagina mostrata è tradotta (pallino nel menù)
                    property bool rtTranslated: false
                    // renderer ucciso (vedi win.renderRecover)
                    property bool renderDead: false
                    property real renderRecoverAt: 0
                    // true = il renderer è andato in crash (SIGSEGV…), non ucciso per memoria
                    property bool renderCrashed: false
                    property bool renderOther: false
                    onRenderProcessTerminated: function(status, code) {
                        // anche lo stato «normale»: a zygote morto Chromium non sa
                        // leggere l'uscita e la dichiara normale (misurato 7/11)
                        // scheda scartata dal lifecycle: Qt la ricarica da sé al ritorno
                        if (lifecycleState === WebEngineView.LifecycleState.Discarded) return
                        win.onRenderDead(this, status, code)
                    }
                    onScrollPositionChanged: if (index === win.currentTab) win.barOnScroll(scrollPosition.y)
                    profile: priv ? incognitoProfile : normalProfile
                    // Zoom sul lato corto dello SCHERMO, non della finestra: la
                    // finestra si rimpicciolisce quando il compositor le sottrae
                    // l'area della tastiera di sistema, e con il lato corto della
                    // finestra il fattore crollava da 2.6 a 1.2 — pagina di colpo
                    // minuscola appena si apriva la tastiera in orizzontale.
                    // Viewport CSS ~412px in portrait, ~960px in landscape.
                    // NB: --force-device-scale-factor NON cambia il DSF della view
                    // (QtWebEngine usa il dpr della QQuickWindow = 1) ma corregge
                    // screen.* (in DIP) e le soglie gesture del display
                    zoomFactor: win.wantZoom()
                    // Lo zoom vive nel frame del renderer, non nella view: se il
                    // processo renderer muore (scheda scartata in background,
                    // OOM killer, crash) la ricarica riparte a 1.0 — Qt lo
                    // riapplica solo se il processo nuovo è GIÀ avviato
                    // (RenderFrameHostChanged + process.IsValid()), e sul
                    // telefono di solito non lo è. Risultato: viewport di 1080px,
                    // il sito sceglie il layout desktop con «Versione desktop»
                    // spenta (segnalazione utente, riprodotta 12/12 uccidendo il
                    // renderer e ricaricando). Il binding non se ne accorge: il
                    // valore voluto non è cambiato. Qui si confronta lo zoom
                    // EFFETTIVO (il getter legge quello del motore) e lo si
                    // riscrive; il binding va rimesso, l'assegnazione lo rompe.
                    function fixZoom() {
                        var z = win.wantZoom()
                        if (Math.abs(zoomFactor - z) < 0.01) return
                        zoomFactor = z
                        zoomFactor = Qt.binding(function() { return win.wantZoom() })
                    }
                    onRenderProcessPidChanged: fixZoom()
                    onLoadProgressChanged: fixZoom()
                    // Pallini di selezione nostri. Serve per sapere DOVE sono:
                    // Chromium passa al delegate x/y/width/height esatti del
                    // rettangolo con cui fa il test di aggancio, e senza quelli
                    // un tocco sul testo selezionato è indistinguibile dalla
                    // presa di un pallino. Effetto collaterale gradito: al posto
                    // dell'asset grigio di Chromium desktop disegniamo un pallino
                    // a tema, e il bordo chiaro lo rende visibile su qualunque
                    // pagina. Il disegno riempie ESATTAMENTE il rettangolo: quello
                    // che si vede è quello che si può afferrare.
                    touchHandleDelegate: Component {
                        Item {
                            id: touchHandleItem
                            Component.onCompleted: { win.regTouchHandle(touchHandleItem); win.queueHandleRects() }
                            Component.onDestruction: { win.unregTouchHandle(touchHandleItem); win.queueHandleRects() }
                            onXChanged: win.queueHandleRects()
                            onYChanged: win.queueHandleRects()
                            onWidthChanged: win.queueHandleRects()
                            onVisibleChanged: win.queueHandleRects()
                            onOpacityChanged: win.queueHandleRects()
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: win.pal.accent
                                border.color: "#ffffff"
                                border.width: Math.max(1, Math.round(width / 12))
                            }
                        }
                    }
                    settings.fullScreenSupportEnabled: true
                    settings.javascriptEnabled: win.cfgJs
                    // task 2.6 #4: col default (solo da tocco) gli intent:// arrivati
                    // per redirect morivano dentro Chromium senza passare da
                    // onNavigationRequested. Ora passano tutti e il filtro è là.
                    settings.unknownUrlSchemePolicy: WebEngineSettings.AllowAllUnknownUrlSchemes
                    Component.onCompleted: {
                        userScripts.collection = win.buildScripts()
                        // REVISION(6,7): guardia come in applyViewPrefs
                        try { settings.forceDarkMode = win.cfgDark } catch(e) {}
                        if (model.start === "adopt:") { /* la pagina arriva da request.openIn */ }
                        else if (model.start === "incognito") win.loadInternal(this, "incognito", win.incognitoHtml(), "about:blank")
                        else if (model.start === "home") win.goHome(this)
                        else if (("" + model.start).indexOf("internal:") === 0) win.loadInternalStart(this, ("" + model.start).substring(9))
                        else url = model.start
                        win.refreshCurrent()
                    }
                    // --- lifecycle: sospendi le schede in background per non
                    //     saturare la RAM (con swap zram → thrashing → freeze
                    //     globale del device, come i canali pesanti di RooTelegram).
                    //     Frozen sospende JS/timer/polling; dopo un po' Discarded
                    //     libera del tutto il renderer (ricarica da url al ritorno).
                    //     Le pagine interne (loadHtml) NON si scartano: Discard
                    //     ricarica da url e loadHtml non aggiorna url → perderemmo
                    //     l'HTML. Restano al più Frozen (statiche, costo ~nullo).
                    //     Transizioni ammesse: Active→Frozen e Frozen→Discarded
                    //     solo con view !visible; →Active sempre.
                    onVisibleChanged: {
                        if (visible) {
                            discardTimer.stop()
                            lifecycleState = WebEngineView.LifecycleState.Active
                        } else if (!priv && localPage === "" && win.notifKeepAlive(url)) {
                            // sito autorizzato alle notifiche (task 2.7 #1): congelato
                            // non potrebbe piu' mandarne → resta attivo in background
                        } else if (win.adoptPopup && win.adoptOpener === webView) {
                            // aspetta la risposta del popup di login
                        } else {
                            lifecycleState = WebEngineView.LifecycleState.Frozen
                            if (localPage === "") discardTimer.restart()
                        }
                    }
                    Timer {
                        id: discardTimer
                        interval: 60000   // 60s in background → scarta il renderer
                        onTriggered: if (!webView.visible && webView.localPage === "" && !win.notifKeepAlive(webView.url))
                                         webView.lifecycleState = WebEngineView.LifecycleState.Discarded
                    }
                    // popup/nuove schede dai siti (#6): window.open, target=_blank…
                    // niente request.openIn (le nostre view nascono dal Repeater):
                    // si apre l'URL richiesto in una scheda nuova, senza legame
                    // con l'opener — per un mini-browser basta. Toggle OFF: i
                    // gesti dell'utente restano nella scheda corrente, i popup
                    // spontanei (non user-initiated) muoiono con un toast
                    onNewWindowRequested: function(request) {
                        var u = "" + request.requestedUrl
                        if (u === "" || u === "about:blank") return
                        if (win.cfgPopups && win.isLoginHost(win.histHost(u)) && win.adoptLoginPopup(webView, request, u)) return
                        if (win.cfgPopups) { win.popupOpener = index; win.newTabUrl(priv, u) }
                        else if (request.userInitiated) url = u
                        else toast.show(win.t("Popup bloccato: ", "Popup blocked: ") + win.histHost(u))
                    }
                    // il motore manda windowCloseRequested solo quando la chiusura e' permessa:
                    // chrome.tabs.remove di un'estensione (patch 0321) o finestra aperta da script
                    onWindowCloseRequested: {
                        var cv = webView
                        if (win.adoptPopup === webView) Qt.callLater(function() { win.closeAdopted(cv) })
                        else Qt.callLater(function() {
                            for (var i = 0; i < tabsModel.count; i++)
                                if (tabsRepeater.itemAt(i) === cv) { win.closeTab(i); break }
                        })
                    }
                    // pagine caricate mentre siamo già in landscape: sincronizza lo spoof
                    // prima pagina web della scheda, finche' non e' arrivata (vedi extRelaunch)
                    property string startNav: ""
                    property int startTries: 0
                    property bool relaunching: false
                    onLoadingChanged: function(li) {
                        if (win.extStarting && !relaunching) {
                            if (li.status === WebEngineView.LoadStartedStatus) {
                                if (/^https?:/.test("" + li.url)) startNav = "" + li.url
                            } else if (li.status === WebEngineView.LoadStoppedStatus && startNav !== "") {
                                extAbort.view = webView
                                extAbort.restart()
                            } else startNav = ""
                        }
                        if (li.status === WebEngineView.LoadStartedStatus) {
                            if (rtTranslated && win.trBusy && win.trBusyView === webView) { win.trGen++; win.trBusy = false }
                            rtTranslated = false
                        }
                        shownUrl = "" + url
                        fixZoom()
                        // ogni pagina nuova parte con la barra visibile (task 2.6 #5):
                        // su una pagina che non scorre non tornerebbe più
                        if (li.status !== WebEngineView.LoadStartedStatus && index === win.currentTab) win.barShow()
                        if (li.status === WebEngineView.LoadSucceededStatus) {
                            renderDead = false
                            if (win.orient !== 0)
                                runJavaScript("window.__rtSetLandscape && window.__rtSetLandscape(true)")
                            if (!priv) win.histAdd(url, title)   // cronologia: solo schede normali
                        }
                    }
                    // link interni cronologia (la HOME/vista sono loadHtml: host fittizio .local)
                    onNavigationRequested: function(request) {
                        // Chromium 140 (QtWebEngine 6.140): agire sulla vista DENTRO il
                        // gestore fa fallire un controllo interno (SIGTRAP, crash degli
                        // interruttori in Impostazioni). Qui solo reject(); il lavoro
                        // si fa dopo, a richiesta chiusa (Qt.callLater).
                        var u = "" + request.url
                        if (/^https:\/\/(history|bookmarks|downloads|settings|permissions|reader|permsapp|about|pushhelp|import)\.local\//.test(u)) {
                            request.reject(); startNav = ""   // rifiuto voluto: niente rilancio
                            var view = this
                            Qt.callLater(function() { win.internalNav(view, u) })
                        } else if (win.antiHijackStop(this, request, u)) {
                            request.reject(); startNav = ""   // rifiuto voluto: niente rilancio
                            var hv = this
                            Qt.callLater(function() { win.antiHijackAsk(hv, u) })
                        } else if (/^https:\/\/play\.google\.com\/store\/apps\/details/i.test(u)
                                   && (request.navigationType === WebEngineNavigationRequest.RedirectNavigation
                                       || (request.navigationType !== WebEngineNavigationRequest.TypedNavigation && request.userInitiated !== true))) {
                            // un sito che ci SPINGE sul Play Store (non un link toccato
                            // dall'utente): app Android che qui non si installano.
                            // Caso tipico: «Avvia» di Google Maps (task 2.6 #4)
                            request.reject(); startNav = ""   // rifiuto voluto: niente rilancio
                            var pv = this
                            Qt.callLater(function() { win.androidAppOnly(u, pv) })
                        } else if (!/^(https?|about|data|blob|file|qrc|chrome|view-source|javascript):/i.test(u)
                                   && !/^intent:/i.test(u) && request.userInitiated !== true) {
                            // schema esterno (tel:, mailto:, …) senza tocco dell'utente:
                            // bloccato come faceva la policy di default
                            request.reject(); startNav = ""   // rifiuto voluto: niente rilancio
                        } else if (/^intent:/i.test(u)) {
                            // link per un'app Android (task 2.6 #4: Indicazioni di
                            // Google Maps reindirizza a intent://): Chromium non lo
                            // apre → si fa come Chrome senza l'app, URL di riserva
                            request.reject(); startNav = ""   // rifiuto voluto: niente rilancio
                            // Yandex Maps tenta un intent:// da solo al caricamento del
                            // percorso (né pacchetto né URL di riserva): senza tocco si
                            // scarta muto. NB: un intent arrivato per redirect qui NON
                            // risulta RedirectNavigation, non si può filtrare su quello
                            if (request.userInitiated !== true && !/;(package|S\.browser_fallback_url)=/.test(u)) return
                            var iv = this
                            Qt.callLater(function() { win.openIntent(iv, u) })
                        }
                    }
                    // richiesta permesso di un sito (geoloc/notifiche/camera/mic/…):
                    // mostriamo il dialogo QML; grant()/deny() sul permesso, che il
                    // profilo persiste. Senza handler le richieste morivano in silenzio.
                    onPermissionRequested: function(permission) { win.showPermission(permission, priv) }
                    // Testo della barra. Con Chromium 140 una pagina interna (loadHtml)
                    // CAMBIA url ma Qt NON emette urlChanged (misurato il 12/10): la
                    // barra, legata a url, restava sul sito precedente. Lo rileggiamo
                    // anche a ogni caricamento, quando il valore e' gia' quello giusto.
                    property string shownUrl: ""
                    property var ahTap: null        // #5: ultimo tocco riferito dallo script ({t, site})
                    property string ahAllow: ""     // #5: salto concesso dall'utente, una volta
                    property bool ahVeilSaid: false // #5: avviso «strato invisibile» gia' dato su questa pagina
                    onUrlChanged: { shownUrl = "" + url; localPage = ""; ahVeilSaid = false; try { settings.forceDarkMode = win.cfgDark } catch(e) {} tabsModel.setProperty(index, "murl", "" + url); win.saveSession(); if (index === win.currentTab) win.barShow() }
                    onTitleChanged: {
                        tabsModel.setProperty(index, "mtitle", title && title.length ? "" + title : win.t("Nuova scheda", "New tab"))
                        if (!priv) win.histTitle(url, title)   // il titolo spesso arriva dopo il load
                    }
                    onContextMenuRequested: function(request) {
                        request.accepted = true          // sopprime il menù nativo (minuscolo, non scalato)
                        win.showContext(this, request)
                    }
                    // quick-menu di selezione touch di Chromium ("Copy | …"): canale
                    // separato da contextMenuRequested, va soppresso a parte
                    onTouchSelectionMenuRequested: function(request) {
                        request.accepted = true
                        win.showTouchSelection(this, request)
                    }
                    // alert/confirm/prompt nativi: minuscoli e non scalati → UI nostra
                    onJavaScriptDialogRequested: function(request) {
                        request.accepted = true
                        win.showJsDialog(request)
                    }
                    // <input type=file>: soppresso il FileDialog desktop, picker QML nostro
                    onFileDialogRequested: function(request) {
                        request.accepted = true
                        win.openFilePicker(request)
                    }
                    onTooltipRequested: function(request) { request.accepted = true }  // niente tooltip nativi minuscoli
                    // canale dello user script rtSelectMenu (niente WebChannel: una
                    // riga di console basta e non richiede rebuild del C++).
                    // ⚠️ connettendo questo segnale il logging JS di serie si spegne
                    // (QQuickWebEngineViewPrivate ritorna subito): warning ed errori
                    // li ristampiamo noi, com'era prima.
                    onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                        if (message === "__rtsel:open") { win.openSelectMenu(this); return }
                        if (message.indexOf("__rtswipe:") === 0) { win.onSwipeMsg(this, message.substring(10)); return }
                        if (message.indexOf("__rtah:") === 0) { win.onAntiHijackMsg(this, message.substring(7)); return }
                        if (message.indexOf("__rtfsdim:") === 0) {
                            if (win.videoFS && this === win.currentView) win.fsSetDims(message.substring(10))
                            return }
                        if (message.indexOf("__rtext:") === 0
                            && /^https:\/\/chromewebstore\.google\.com\//.test("" + this.url)) {
                            win.extFromStore(message.substring(8)); return }
                        // con la diagnostica attiva anche i console.log: spesso e' li'
                        // che i siti scrivono il motivo di un errore
                        if (rtDiag || level >= WebEngineView.WarningMessageLevel)
                            console.warn("[js] " + sourceID + ":" + lineNumber + " " + message)
                    }
                    onFindTextFinished: function(result) {
                        win.findCur = result.activeMatch
                        win.findTot = result.numberOfMatches
                    }
                    // esito di printToPdf (Salva pagina come PDF)
                    onPdfPrintingFinished: function(filePath, success) {
                        var name = ("" + filePath).replace(/^.*\//, "")
                        toast.show(success ? win.t("PDF salvato in Documenti: ", "PDF saved to Documents: ") + name
                                           : win.t("Salvataggio PDF fallito", "PDF save failed"))
                    }
                    // video a tutto schermo: senza accept() la richiesta JS viene
                    // rifiutata e il player resta inline. Accettata → landscape auto
                    onFullScreenRequested: function(request) {
                        request.accept()
                        win.videoFS = request.toggleOn
                    }
                }
            }
        }
    }

    // ===================== CERCA NELLA PAGINA (UI) =====================
    // barra sotto la toolbar (overlay, non sposta la pagina); find-as-you-type
    // con findText(), contatore n/m da onFindTextFinished, ▲▼ prev/next.
    // findText("") a chiusura pulisce le evidenziazioni. NB: qui siamo dentro
    // appRoot (Item ruotabile): proprietà e funzioni stanno su win.
    Rectangle {
        id: findBar
        property bool open: false
        // stile Chrome mobile: la barra di ricerca SOSTITUISCE la toolbar
        // (overlay a tutta altezza sopra di essa, z sopra pagina e toolbar)
        y: win.cfgBarBottom ? toolbar.y : 0
        width: parent.width; height: toolbar.height
        visible: (open || opacity > 0) && !win.videoFS; z: 40
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        transform: Translate { y: findBar.open || !win.cfgAnim ? 0 : (win.cfgBarBottom ? 1 : -1) * findBar.height * 0.6
            InOut on y { rest: 0 } }
        color: win.pal.surface
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.pal.border }

        MenuIcon { id: findIco; kind: "search"; anchors.left: parent.left; anchors.leftMargin: 18*win.u; anchors.verticalCenter: parent.verticalCenter; width: 26*win.u; height: 26*win.u }

        TextInput {
            id: findInput
            anchors.left: findIco.right; anchors.leftMargin: 14 * win.u
            anchors.right: findCount.left; anchors.rightMargin: 8 * win.u
            anchors.verticalCenter: parent.verticalCenter
            color: "white"; font.pixelSize: 22 * win.u; clip: true
            inputMethodHints: Qt.ImhNoAutoUppercase
            selectByMouse: true
            onTextChanged: {
                win.findCur = 0; win.findTot = 0
                if (win.currentView && findBar.open) win.currentView.findText(text)
            }
            onAccepted: win.findNextMatch(false)
            Text { anchors.verticalCenter: parent.verticalCenter; visible: findInput.text.length === 0
                   text: win.t("Cerca nella pagina", "Find in page"); color: win.pal.faint; font.pixelSize: 22 * win.u }
        }
        Text {
            id: findCount
            anchors.right: findPrev.left; anchors.rightMargin: 6 * win.u
            anchors.verticalCenter: parent.verticalCenter
            text: win.findTot ? (win.findCur + "/" + win.findTot) : (findInput.text.length ? "0/0" : "")
            color: win.pal.muted; font.pixelSize: 18 * win.u
        }
        Item { id: findPrev; anchors.right: findNextB.left; width: 46*win.u; height: parent.height
            Text { anchors.centerIn: parent; text: "▲"; color: win.pal.fg; font.pixelSize: 20*win.u }
            PressHalo { pressed: fpma.pressed }
            MouseArea { id: fpma; anchors.fill: parent; onClicked: win.findNextMatch(true) } }
        Item { id: findNextB; anchors.right: findClose.left; width: 46*win.u; height: parent.height
            Text { anchors.centerIn: parent; text: "▼"; color: win.pal.fg; font.pixelSize: 20*win.u }
            PressHalo { pressed: fnma.pressed }
            MouseArea { id: fnma; anchors.fill: parent; onClicked: win.findNextMatch(false) } }
        Item { id: findClose; anchors.right: parent.right; anchors.rightMargin: 4*win.u; width: 46*win.u; height: parent.height
            Text { anchors.centerIn: parent; text: "✕"; color: win.pal.fg; font.pixelSize: 22*win.u }
            PressHalo { pressed: fcma.pressed }
            MouseArea { id: fcma; anchors.fill: parent; onClicked: win.closeFind() } }
    }

    // ===================== MENU (⋮) =====================
    // onPressAndHold: dopo un longpress il click NON viene emesso → senza questo
    // un longpress fuori dal menù lo lasciava aperto (e "mangiava" il gesto)
    MouseArea { anchors.fill: parent; z: 49; enabled: menu.open; onClicked: menu.open = false; onPressAndHold: menu.open = false }

    Rectangle {
        id: menu
        property bool open: false
        // y esplicito: un anchors.top verso toolbar non valeva (toolbar non è
        // sorella: «Cannot anchor to an item that isn't a parent or sibling»)
        anchors.right: parent.right
        y: win.cfgBarBottom ? toolbar.y - height : toolbar.y + toolbar.height
        // In orizzontale la lista intera (~950 px) non ci sta: l'altezza si ferma
        // allo spazio tra la barra e il bordo dello schermo e le voci scorrono
        // dentro menuFlick (prima «Ruota in orizzontale», Impostazioni ed Esci
        // restavano fuori schermo, irraggiungibili). Idea dalla prova di DeepSeek.
        readonly property real fullH: menuCol.height + 16 * win.u
        readonly property real roomH: Math.max(120 * win.u, win.cfgBarBottom
            ? toolbar.y - 8 * win.u
            : parent.height - (toolbar.y + toolbar.height) - 8 * win.u)
        width: 340 * win.u; height: Math.min(fullH, roomH)
        color: win.pal.card; border.color: win.pal.border; border.width: 1; radius: 16 * win.u
        SoftShadow { r: menu.radius }
        visible: open || opacity > 0; z: 50
        opacity: open ? 1 : 0; enabled: open
        onOpenChanged: if (open) menuFlick.contentY = 0
        InOut on opacity {}
        scale: open || !win.cfgAnim ? 1 : 0.55
        transformOrigin: win.cfgBarBottom ? Item.BottomRight : Item.TopRight
        InOut on scale { inEasing: Easing.OutBack }
        Flickable {
            id: menuFlick
            anchors.fill: parent; anchors.margins: 1   // il bordo resta visibile
            clip: true
            contentWidth: width; contentHeight: menu.fullH
            interactive: menu.fullH > menu.height
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
        Column {
            id: menuCol; width: menuFlick.width; y: 8 * win.u
            Repeater {
                model: win.menuModel
                delegate: Loader {
                    width: menuCol.width
                    sourceComponent: modelData.t === "sep" ? sepComp : rowComp
                    onLoaded: if (modelData.t !== "sep") { item.entry = modelData; item.idx = index }
                }
            }
        }
        }
        // barretta che dice «c'è altro sotto/sopra»
        Rectangle {
            visible: menuFlick.interactive; z: 2
            anchors.right: parent.right; anchors.rightMargin: 3 * win.u
            width: 4 * win.u; radius: width / 2; color: win.pal.muted; opacity: 0.6
            height: Math.max(24 * win.u, menu.height * menu.height / menu.fullH)
            y: (menu.height - height) * (menuFlick.contentY / Math.max(1, menu.fullH - menu.height))
        }
    }

    // ===================== «Traduci pagina»: motore nascosto =====================
    // Nasce alla prima traduzione e poi resta (modelli già in memoria per le
    // pagine successive). Non è una scheda: niente lifecycle, niente barra.
    // Il WASM di Bergamot non restituisce mai la memoria che prende (sul POCO ~630 MB di
    // processo con due coppie caricate, misurato 29 nov): finito di tradurre, dopo 90 s
    // di quiete si distrugge la vista e il suo renderer termina. La traduzione dopo
    // riparte in qualche secondo (modelli già su disco).
    Timer {
        id: trSpegni
        interval: 90000
        onTriggered: {
            if (win.trBusy || Object.keys(win.trPend).length || win.trCoda.length) { restart(); return }
            win.trEngineReady = false
            trEngineLoader.active = false
        }
    }
    Loader {
        id: trEngineLoader
        active: false
        sourceComponent: WebEngineView {
            width: 1; height: 1; visible: false
            profile: normalProfile
            url: "rtres://translator/engine.html"
            onLoadingChanged: function(li) {
                if (li.status === WebEngineView.LoadFailedStatus) {
                    win.trBusy = false
                    toast.show(win.t("Motore di traduzione non trovato nel bundle", "Translation engine missing from the bundle"))
                }
            }
            onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                if (message.indexOf("RTTR ") === 0) { win.trEngineMsg(message.substring(5)); return }
                if (level >= WebEngineView.WarningMessageLevel) console.warn("[tr] " + sourceID + ":" + lineNumber + " " + message)
            }
        }
    }
    Connections {
        target: typeof rtNative !== "undefined" ? rtNative : null
        ignoreUnknownSignals: true
        function onTranslationFileFetched(pair, name, ok, err) {
            var k = pair + "/" + name, cb = win.trDl[k]
            if (!cb) return
            var d = win.trDl; delete d[k]; win.trDl = d
            cb(ok, err)
        }
    }

    Component {
        id: sepComp
        Item { height: 13 * win.u
            Rectangle { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 18*win.u; anchors.rightMargin: 18*win.u; height: 1; color: win.pal.border } }
    }

    Component {
        id: rowComp
        Rectangle {
            id: menuRow
            property var entry
            property int idx: 0
            height: 62 * win.u; color: rma.pressed ? win.pal.line : "transparent"
            // voci in cascata a ogni apertura del menù
            transform: Translate { id: menuRowTr }
            Connections { target: menu; function onOpenChanged() { if (menu.open && win.cfgAnim) menuRowIn.restart() } }
            SequentialAnimation {
                id: menuRowIn
                PropertyAction { target: menuRow; property: "opacity"; value: 0 }
                PropertyAction { target: menuRowTr; property: "x"; value: 36 * win.u }
                PauseAnimation { duration: 40 + Math.min(menuRow.idx, 14) * 24 }
                ParallelAnimation {
                    NumberAnimation { target: menuRow; property: "opacity"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                    NumberAnimation { target: menuRowTr; property: "x"; to: 0; duration: 380; easing.type: Easing.OutQuint }
                }
            }
            MenuIcon { id: ic; anchors.left: parent.left; anchors.leftMargin: 22*win.u; anchors.verticalCenter: parent.verticalCenter
                width: 32*win.u; height: 32*win.u; kind: entry ? entry.ic : "" }
            Text { anchors.left: parent.left; anchors.leftMargin: 74*win.u; anchors.right: toggleDot.left; anchors.rightMargin: 8*win.u
                anchors.verticalCenter: parent.verticalCenter; text: entry ? entry.l : ""; color: win.pal.fg; font.pixelSize: 21*win.u; elide: Text.ElideRight }
            Rectangle { id: toggleDot; anchors.right: parent.right; anchors.rightMargin: 22*win.u; anchors.verticalCenter: parent.verticalCenter
                width: 16*win.u; height: 16*win.u; radius: width/2; visible: entry && entry.toggle === true
                color: (entry && entry.a === "rotate" ? win.manualLandscape
                        : entry && entry.a === "translate" ? (win.currentView !== null && win.currentView.rtTranslated === true)
                        : win.desktopMode) ? "#4ea866" : "transparent"
                border.color: win.pal.muted; border.width: 2*win.u }
            MouseArea { id: rma; anchors.fill: parent; onClicked: win.doAction(entry.a) }
        }
    }

    // ===================== CONTEXT MENU (visuale) =====================
    // Strato che chiude il menù contestuale toccando fuori. Copre tutto lo
    // schermo, sta sopra la pagina e finché è attivo la pagina non riceve nulla.
    //
    // ⚠️ Col menù della SELEZIONE TOUCH quel comportamento è sbagliato due volte:
    // il tocco sul pallino moriva qui (il menù si chiudeva e Chromium non vedeva
    // mai il press → il pallino non si agganciava al dito), e il tocco fuori
    // scioglieva solo il menù, lasciando in piedi la selezione: servivano tre
    // tocchi per tornare puliti. Quando il menù è quello della selezione il
    // tocco quindi NON è nostro: lo rifiutiamo sempre e ci limitiamo a chiudere
    // il menù. Sul pallino Chromium lo usa per trascinare e poi richiede lui il
    // menù (updateMenu() → showMenu() su SELECTION_HANDLE_DRAG_STOPPED,
    // touch_selection_controller_client_qt.cpp), con limiti nuovi. Altrove il
    // tocco è un congedo, e la richiesta che segue la butta showTouchSelection.
    //
    // Per il menù di longpress (link, immagini, barra indirizzi) resta invece
    // com'era: il tocco viene consumato, così chiudere il menù non fa partire
    // per sbaglio il link che c'è sotto.
    // ===================== LENTE DELLA SELEZIONE (task 3.8) =====================
    // Mentre un dito trascina un pallino (segnale handleDrag di main.cpp) la riga
    // di testo sopra il pallino compare ingrandita, più in alto del dito che la
    // coprirebbe: come in SailfishOS e RooTelegram. ShaderEffectSource vivo solo
    // finché la lente è visibile; fuori dal trascinamento non costa nulla.
    Rectangle {
        id: loupe
        readonly property real zoom: 1.8
        readonly property bool shown: win.cfgLoupe && win.handleDragging && win.currentView !== null && !win.videoFS
        readonly property var view: shown ? win.currentView : null
        // centro della sorgente: la riga sopra il pallino, alla x del dito
        readonly property point src: view ? view.mapFromItem(null, win.dragX, win.dragLineY - 10 * win.u) : Qt.point(0, 0)
        width: Math.min(parent.width - 16 * win.u, 200 * win.u); height: 70 * win.u
        radius: 14 * win.u
        x: Math.max(8 * win.u, Math.min(win.dragX - width / 2, parent.width - width - 8 * win.u))
        // sopra la riga; se in cima non c'è posto, sotto il dito
        y: (win.dragLineY - 40 * win.u - height >= 8 * win.u)
           ? win.dragLineY - 40 * win.u - height
           : Math.min(parent.height - height - 8 * win.u, win.dragY + 60 * win.u)
        z: 58
        visible: shown
        color: win.pal.card; border.color: win.pal.border; border.width: 2 * win.u
        SoftShadow { r: loupe.radius }
        ShaderEffectSource {
            anchors.fill: parent; anchors.margins: 4 * win.u
            sourceItem: loupe.view
            live: loupe.shown
            hideSource: false
            smooth: true
            sourceRect: Qt.rect(loupe.src.x - width / loupe.zoom / 2, loupe.src.y - height / loupe.zoom / 2,
                                width / loupe.zoom, height / loupe.zoom)
        }
    }
    Connections {
        target: (typeof rtNative !== "undefined") ? rtNative : null
        ignoreUnknownSignals: true
        function onHandleDrag(active, x, y) { win.onHandleDrag(active, x, y) }
    }

    MouseArea {
        anchors.fill: parent; z: 59; enabled: ctxMenu.open
        onPressed: function(mouse) {
            if (ctxMenu.touchSel) {
                // Sul pallino il tocco serve a Chromium per trascinare, e il menù
                // deve tornare a fine trascinamento. Ovunque altrove — testo
                // selezionato compreso — è l'utente che congeda il menù, quindi
                // la richiesta che segue va buttata.
                var p = mapToItem(appRoot, mouse.x, mouse.y)
                if (!win.onTouchHandle(p.x, p.y)) win.touchSelKillAt = Date.now()
                // callLater: chiudere qui e ora spegnerebbe questa MouseArea
                // (enabled: ctxMenu.open) nel mezzo della consegna dell'evento.
                mouse.accepted = false
                Qt.callLater(function() { ctxMenu.open = false })
                return
            }
            ctxMenu.open = false
        }
        onClicked: ctxMenu.open = false
        onPressAndHold: ctxMenu.open = false
    }

    Rectangle {
        id: ctxMenu
        property bool open: false
        property real px: 0
        property real py: 0
        // true = è il menù della selezione touch (non quello di longpress):
        // lo strato di chiusura si comporta in modo diverso, vedi sotto
        property bool touchSel: false
        // menù della selezione al primo livello = barra orizzontale compatta
        // (task 3.8), centrata su cx; i sottomenù («Altro») tornano a elenco
        property real cx: 0
        readonly property real barH: 60 * win.u
        readonly property bool horiz: touchSel && win.ctxPrev.length === 0
        // più largo quando ci sono voci delle estensioni: i loro titoli sono lunghi
        readonly property bool wide: win.ctxModel.some(function(e) { return e.ext === true || e.back === true })
        width: horiz ? Math.min(appRoot.width - 16 * win.u, ctxRow.width + 12 * win.u)
                     : Math.min(appRoot.width - 16 * win.u, (wide ? 430 : 320) * win.u)
        height: horiz ? barH : Math.min(ctxCol.height + 16 * win.u, appRoot.height - 16 * win.u)
        onOpenChanged: { if (open) win.ctxPrev = []; win.queueHandleRects() }
        onXChanged: if (open) win.queueHandleRects()
        onYChanged: if (open) win.queueHandleRects()
        onHeightChanged: if (open) win.queueHandleRects()
        x: Math.max(8*win.u, Math.min(horiz ? cx - width / 2 : px, appRoot.width  - width  - 8*win.u))
        y: Math.max(8*win.u, Math.min(py, appRoot.height - height - 8*win.u))
        color: win.pal.card; border.color: win.pal.border; border.width: 1; radius: 14 * win.u
        SoftShadow { r: ctxMenu.radius }
        visible: open || opacity > 0; z: 60
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        scale: open || !win.cfgAnim ? 1 : 0.6
        InOut on scale { inEasing: Easing.OutBack }
        // più alto dello schermo = si scorre (prima le ultime voci finivano fuori)
        Flickable {
            id: ctxHFlick
            visible: ctxMenu.horiz
            anchors.fill: parent; anchors.leftMargin: 6 * win.u; anchors.rightMargin: 6 * win.u
            contentWidth: ctxRow.width; clip: true
            flickableDirection: Flickable.HorizontalFlick
            interactive: contentWidth > width; boundsBehavior: Flickable.StopAtBounds
            Row {
                id: ctxRow; height: ctxHFlick.height
                Repeater {
                    model: ctxMenu.horiz ? win.ctxModel : []
                    delegate: Loader {
                        height: ctxRow.height
                        sourceComponent: modelData.sep === true ? null : ctxChipComp
                        onLoaded: { item.first = index === 0; item.entry = modelData }
                    }
                }
            }
        }
        Flickable {
            id: ctxFlick
            visible: !ctxMenu.horiz
            anchors.fill: parent; anchors.topMargin: 8 * win.u; anchors.bottomMargin: 8 * win.u
            contentHeight: ctxCol.height; clip: true
            interactive: contentHeight > height; boundsBehavior: Flickable.StopAtBounds
            Connections { target: win; function onCtxModelChanged() { ctxFlick.contentY = 0 } }
            Column {
                id: ctxCol; width: ctxFlick.width
                Repeater {
                    model: ctxMenu.horiz ? [] : win.ctxModel
                    delegate: Loader {
                        width: ctxCol.width
                        sourceComponent: modelData.sep === true ? sepComp : ctxRowComp
                        onLoaded: if (modelData.sep !== true) item.entry = modelData
                    }
                }
            }
        }
    }

    // voce della barra orizzontale della selezione
    Component {
        id: ctxChipComp
        Item {
            property var entry
            property bool first: false
            readonly property bool hasSub: entry && entry.sub ? entry.sub.length > 0 : false
            width: chipTxt.implicitWidth + 34 * win.u
            height: parent ? parent.height : 60 * win.u
            Rectangle { anchors.fill: parent; anchors.margins: 6 * win.u; radius: 10 * win.u
                color: chma.pressed ? win.pal.line : "transparent" }
            Rectangle { visible: !first; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: 1; height: parent.height * 0.45; color: win.pal.border }
            Text { id: chipTxt; anchors.centerIn: parent
                text: entry ? entry.l + (hasSub ? " ›" : "") : ""
                color: win.pal.fg; font.pixelSize: 20 * win.u }
            MouseArea { id: chma; anchors.fill: parent
                onClicked: {
                    var e = entry
                    if (hasSub) Qt.callLater(win.ctxOpenSub, e)
                    else win.ctxAction(e.a)
                } }
        }
    }

    Component {
        id: ctxRowComp
        Rectangle {
            property var entry
            readonly property bool off: entry ? entry.dis === true : false
            readonly property bool isBack: entry ? entry.back === true : false
            readonly property bool hasSub: entry && entry.sub ? entry.sub.length > 0 : false
            height: Math.max(58 * win.u, ctxTxt.implicitHeight + 24 * win.u)
            color: !off && crma.pressed ? win.pal.line : "transparent"
            Text {
                id: ctxBackTxt
                visible: isBack
                anchors.left: parent.left; anchors.leftMargin: 24*win.u
                anchors.verticalCenter: parent.verticalCenter
                text: "‹"; color: win.pal.muted; font.pixelSize: 30*win.u
            }
            Text {
                id: ctxTxt
                anchors.left: parent.left; anchors.leftMargin: (isBack ? 48 : 24)*win.u
                anchors.right: parent.right; anchors.rightMargin: (hasSub ? 48 : 20)*win.u
                anchors.verticalCenter: parent.verticalCenter
                text: entry ? entry.l : ""
                // titolo del sottomenù: attenuato e in grassetto
                color: isBack ? win.pal.muted : off ? win.pal.faint : win.pal.fg
                font.bold: isBack
                font.pixelSize: 21*win.u
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            }
            Text {
                visible: hasSub
                anchors.right: parent.right; anchors.rightMargin: 20*win.u
                anchors.verticalCenter: parent.verticalCenter
                text: "›"; color: win.pal.muted; font.pixelSize: 30*win.u
            }
            MouseArea { id: crma; anchors.fill: parent
                enabled: !off
                // callLater: cambiare il modello distrugge questa riga nel mezzo del suo clic
                onClicked: {
                    var e = entry
                    if (isBack) Qt.callLater(win.ctxBack)
                    else if (hasSub) Qt.callLater(win.ctxOpenSub, e)
                    else win.ctxAction(e.a)
                } }
        }
    }

    // ===================== SWITCHER SCHEDE =====================
    Rectangle {
        id: switcher
        property bool open: false
        property bool showPrivate: false
        anchors.fill: parent
        color: showPrivate ? win.pal.incBg : win.pal.bg
        visible: open || opacity > 0; z: 80
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        scale: open || !win.cfgAnim ? 1 : 1.14
        InOut on scale { inEasing: Easing.OutQuint }

        // barra superiore
        Rectangle {
            id: swBar
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 84 * win.u; color: "transparent"

            // chiudi switcher
            Text { anchors.left: parent.left; anchors.leftMargin: 20*win.u; anchors.verticalCenter: parent.verticalCenter
                text: "✕"; color: win.pal.fg; font.pixelSize: 28*win.u
                MouseArea { anchors.fill: parent; anchors.margins: -14*win.u; onClicked: switcher.open = false } }

            // segmenti Normali / Incognito
            Row {
                anchors.centerIn: parent; spacing: 8 * win.u
                Rectangle {
                    width: 130*win.u; height: 50*win.u; radius: 25*win.u
                    color: !switcher.showPrivate ? win.pal.card : "transparent"
                    Text { anchors.centerIn: parent; text: win.t("Schede ", "Tabs ") + win.tabCount(false); color: win.pal.fg; font.pixelSize: 18*win.u }
                    MouseArea { anchors.fill: parent; onClicked: switcher.showPrivate = false }
                }
                Rectangle {
                    width: 150*win.u; height: 50*win.u; radius: 25*win.u
                    color: switcher.showPrivate ? win.pal.incTab : "transparent"
                    Text { anchors.centerIn: parent; text: "Incognito " + win.tabCount(true); color: win.pal.incAccent; font.pixelSize: 18*win.u }
                    MouseArea { anchors.fill: parent; onClicked: switcher.showPrivate = true }
                }
            }

            // nuova scheda (nel filtro corrente)
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: 18*win.u; anchors.verticalCenter: parent.verticalCenter
                width: 50*win.u; height: 50*win.u; radius: 12*win.u; color: pma.pressed ? win.pal.accentPress : win.pal.accent
                Text { anchors.centerIn: parent; text: "+"; color: "white"; font.pixelSize: 32*win.u }
                MouseArea { id: pma; anchors.fill: parent; onClicked: win.newTab(switcher.showPrivate) }
            }
        }

        // griglia card
        Flickable {
            anchors.top: swBar.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: 16 * win.u
            contentHeight: cardsFlow.height; clip: true
            Flow {
                id: cardsFlow
                width: parent.width; spacing: 16 * win.u
                Repeater {
                    model: tabsModel
                    delegate: Rectangle {
                        id: tabCard
                        visible: model.priv === switcher.showPrivate
                        // le card arrivano dal basso una dopo l'altra
                        transform: Translate { id: tabCardTr }
                        Connections { target: switcher; function onOpenChanged() { if (switcher.open && win.cfgAnim) tabCardIn.restart() } }
                        SequentialAnimation {
                            id: tabCardIn
                            PropertyAction { target: tabCard; property: "opacity"; value: 0 }
                            PropertyAction { target: tabCardTr; property: "y"; value: 70 * win.u }
                            PauseAnimation { duration: 60 + Math.min(index, 8) * 45 }
                            ParallelAnimation {
                                NumberAnimation { target: tabCard; property: "opacity"; to: 1; duration: 280; easing.type: Easing.OutCubic }
                                NumberAnimation { target: tabCardTr; property: "y"; to: 0; duration: 460; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                            }
                        }
                        // chiusura: la card si rimpicciolisce e svanisce, poi la scheda se ne va
                        SequentialAnimation {
                            id: tabCardOut
                            ParallelAnimation {
                                NumberAnimation { target: tabCard; property: "opacity"; to: 0; duration: 200; easing.type: Easing.InCubic }
                                NumberAnimation { target: tabCard; property: "scale"; to: 0.7; duration: 220; easing.type: Easing.InCubic }
                            }
                            ScriptAction { script: { var i = index; tabCard.scale = 1; tabCard.opacity = 1; win.closeTab(i) } }
                        }
                        width: (cardsFlow.width - 16*win.u) / 2
                        height: width * 1.35
                        radius: 12 * win.u
                        color: win.pal.surface
                        SoftShadow { r: tabCard.radius }
                        // bordo in un livello SOPRA l'intestazione: sul Rectangle
                        // stesso il bordo blu della scheda attiva restava coperto in alto
                        Rectangle { anchors.fill: parent; z: 5; radius: parent.radius; color: "transparent"
                            border.color: index === win.currentTab ? win.pal.focus : win.pal.line; border.width: index === win.currentTab ? 3*win.u : 1 }

                        // header: titolo + chiudi
                        Rectangle {
                            id: cardHead
                            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                            height: 46 * win.u; radius: 12 * win.u
                            color: model.priv ? win.pal.incCard : win.pal.surface
                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 12*win.u; color: parent.color }  // squadra il basso
                            Text { anchors.left: parent.left; anchors.leftMargin: 12*win.u; anchors.right: closeX.left; anchors.rightMargin: 6*win.u
                                anchors.verticalCenter: parent.verticalCenter; text: model.mtitle; color: win.pal.fg; font.pixelSize: 16*win.u; elide: Text.ElideRight }
                            Text { id: closeX; anchors.right: parent.right; anchors.rightMargin: 12*win.u; anchors.verticalCenter: parent.verticalCenter
                                text: "✕"; color: win.pal.fg2; font.pixelSize: 20*win.u
                                MouseArea { anchors.fill: parent; anchors.margins: -10*win.u
                                    onClicked: { if (win.cfgAnim) { if (!tabCardOut.running) tabCardOut.start() } else win.closeTab(index) } } }
                        }
                        // corpo: url (placeholder anteprima)
                        Text {
                            anchors.top: cardHead.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 12*win.u
                            text: ("" + model.murl).replace(/^https?:\/\//, ""); color: win.pal.muted; font.pixelSize: 14*win.u
                            wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight
                        }
                        MouseArea { anchors.fill: parent; anchors.topMargin: 46*win.u; onClicked: win.switchTab(index) }
                    }
                }
            }
        }
    }

    // ===================== ANIMAZIONI (2.9.9) =====================
    // Behavior con entrata e uscita diverse: entrata lunga e decelerata (o con
    // un piccolo rimbalzo per ciò che "salta fuori": menù, dialoghi), uscita
    // corta e accelerata. `rest` è il valore della proprietà ad elemento aperto:
    // si va verso di lui = entrata. targetValue lo fissa il Behavior PRIMA di
    // far partire l'animazione, quindi durata e curva sono già quelle giuste.
    component InOut: Behavior {
        id: io
        property real rest: 1
        property int inEasing: Easing.OutQuint
        readonly property bool entering: Math.abs(Number(io.targetValue) - io.rest) < 0.0001
        enabled: win.cfgAnim
        NumberAnimation {
            duration: io.entering ? win.animIn : win.animOut
            easing.type: io.entering ? io.inEasing : Easing.InCubic
            easing.overshoot: 1.3
        }
    }
    // ombra morbida senza effetti GPU: anelli semitrasparenti sempre più larghi,
    // spostati un po' in basso. z negativo = disegnata SOTTO il genitore
    component SoftShadow: Item {
        property real r: 0
        anchors.fill: parent; z: -1
        Repeater {
            model: 6
            Rectangle {
                readonly property real g: (index + 1) * 2.5 * win.u
                x: -g; y: -g + (index + 1) * 1.5 * win.u
                width: parent.width + 2 * g; height: parent.height + 2 * g
                radius: parent.r + g; color: "#000000"; opacity: 0.05
            }
        }
    }
    // alone circolare sotto il dito per i pulsanti tondi: cresce dal centro
    component PressHalo: Rectangle {
        property bool pressed: false
        anchors.fill: parent; radius: width / 2
        color: win.pal.fg
        opacity: pressed ? 0.14 : 0
        scale: pressed || !win.cfgAnim ? 1 : 0.5
        Behavior on opacity { enabled: win.cfgAnim; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on scale { enabled: win.cfgAnim; NumberAnimation { duration: 300; easing.type: Easing.OutQuint } }
    }

    // ===================== ICONE MENU (Canvas) =====================
    component MenuIcon: Canvas {
        property string kind: ""
        onKindChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: {
            var ctx = getContext("2d"); ctx.reset()
            var s = width, m = s * 0.14, cx = s/2, cy = s/2
            ctx.strokeStyle = win.pal.fg2; ctx.fillStyle = win.pal.fg2
            ctx.lineWidth = Math.max(1, s * 0.07); ctx.lineCap = "round"; ctx.lineJoin = "round"
            function rrect(x,y,w,h,r){ ctx.beginPath(); ctx.moveTo(x+r,y); ctx.arcTo(x+w,y,x+w,y+h,r); ctx.arcTo(x+w,y+h,x,y+h,r); ctx.arcTo(x,y+h,x,y,r); ctx.arcTo(x,y,x+w,y,r); ctx.closePath() }
            var k = kind
            if (k === "newtab" || k === "private") {
                rrect(m,m,s-2*m,s-2*m,s*0.14); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(cx,cy-s*0.16); ctx.lineTo(cx,cy+s*0.16); ctx.moveTo(cx-s*0.16,cy); ctx.lineTo(cx+s*0.16,cy); ctx.stroke()
                if (k === "private") { ctx.beginPath(); rrect(m,m,s-2*m,s*0.20,s*0.08); ctx.fill() }
            } else if (k === "search") {
                ctx.beginPath(); ctx.arc(s*0.42,s*0.42,s*0.24,0,2*Math.PI); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.60,s*0.60); ctx.lineTo(s*0.84,s*0.84); ctx.stroke()
            } else if (k === "grid") {
                var d = s*0.13, g = s*0.11, x0 = s*0.22, y0 = s*0.22
                for (var i=0;i<3;i++) for (var j=0;j<3;j++){ ctx.beginPath(); ctx.rect(x0+i*(d+g), y0+j*(d+g), d, d); ctx.fill() }
            } else if (k === "share") {
                var r = s*0.09
                var p1x=s*0.72,p1y=s*0.22, p2x=s*0.28,p2y=s*0.5, p3x=s*0.72,p3y=s*0.78
                ctx.beginPath(); ctx.moveTo(p2x,p2y); ctx.lineTo(p1x,p1y); ctx.moveTo(p2x,p2y); ctx.lineTo(p3x,p3y); ctx.stroke()
                ctx.beginPath(); ctx.arc(p1x,p1y,r,0,2*Math.PI); ctx.arc(p2x,p2y,r,0,2*Math.PI); ctx.arc(p3x,p3y,r,0,2*Math.PI); ctx.fill()
            } else if (k === "pdf") {
                rrect(s*0.24,m,s*0.5,s-2*m,s*0.05); ctx.stroke()
                for (var li=0; li<3; li++){ ctx.beginPath(); ctx.moveTo(s*0.33, s*0.36+li*s*0.14); ctx.lineTo(s*0.65, s*0.36+li*s*0.14); ctx.stroke() }
            } else if (k === "desktop") {
                rrect(s*0.16,s*0.22,s*0.68,s*0.42,s*0.05); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.08,s*0.76); ctx.lineTo(s*0.92,s*0.76); ctx.stroke()
            } else if (k === "rotate") {
                rrect(s*0.32,s*0.14,s*0.36,s*0.62,s*0.07); ctx.stroke()
                ctx.beginPath(); ctx.arc(cx,cy+s*0.06,s*0.42,Math.PI*0.25,Math.PI*0.75); ctx.stroke()
                var axr=cx+Math.cos(Math.PI*0.25)*s*0.42, ayr=cy+s*0.06+Math.sin(Math.PI*0.25)*s*0.42
                ctx.beginPath(); ctx.moveTo(axr,ayr); ctx.lineTo(axr-s*0.11,ayr+s*0.01); ctx.moveTo(axr,ayr); ctx.lineTo(axr-s*0.01,ayr-s*0.11); ctx.stroke()
            } else if (k === "star") {
                ctx.beginPath()
                for (var t=0;t<10;t++){ var rad = (t%2===0)? s*0.34 : s*0.15; var an = -Math.PI/2 + t*Math.PI/5; var px=cx+rad*Math.cos(an), py=cy+rad*Math.sin(an); if(t===0) ctx.moveTo(px,py); else ctx.lineTo(px,py) }
                ctx.closePath(); ctx.fill()
            } else if (k === "staradd") {
                ctx.beginPath()
                for (var t2=0;t2<10;t2++){ var rad2=(t2%2===0)?s*0.30:s*0.13; var an2=-Math.PI/2+t2*Math.PI/5; var px2=cx-s*0.06+rad2*Math.cos(an2), py2=cy+s*0.04+rad2*Math.sin(an2); if(t2===0) ctx.moveTo(px2,py2); else ctx.lineTo(px2,py2) }
                ctx.closePath(); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.78,s*0.14); ctx.lineTo(s*0.78,s*0.38); ctx.moveTo(s*0.66,s*0.26); ctx.lineTo(s*0.90,s*0.26); ctx.stroke()
            } else if (k === "history") {
                ctx.beginPath(); ctx.arc(cx,cy,s*0.30,0,2*Math.PI); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(cx,cy); ctx.lineTo(cx,cy-s*0.18); ctx.moveTo(cx,cy); ctx.lineTo(cx+s*0.15,cy+s*0.05); ctx.stroke()
            } else if (k === "download") {
                ctx.beginPath(); ctx.moveTo(cx,s*0.18); ctx.lineTo(cx,s*0.60); ctx.moveTo(cx-s*0.15,s*0.44); ctx.lineTo(cx,s*0.62); ctx.lineTo(cx+s*0.15,s*0.44); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.22,s*0.80); ctx.lineTo(s*0.78,s*0.80); ctx.stroke()
            } else if (k === "settings") {
                ctx.beginPath(); ctx.arc(cx,cy,s*0.16,0,2*Math.PI); ctx.stroke()
                for (var g2=0; g2<8; g2++){ var a2 = g2*Math.PI/4; ctx.beginPath(); ctx.moveTo(cx+Math.cos(a2)*s*0.22, cy+Math.sin(a2)*s*0.22); ctx.lineTo(cx+Math.cos(a2)*s*0.32, cy+Math.sin(a2)*s*0.32); ctx.stroke() }
            } else if (k === "reader") {
                // articolo: riga titolo spessa + righe di testo
                ctx.lineWidth = Math.max(1, s * 0.11)
                ctx.beginPath(); ctx.moveTo(s*0.18,s*0.24); ctx.lineTo(s*0.60,s*0.24); ctx.stroke()
                ctx.lineWidth = Math.max(1, s * 0.07)
                ctx.beginPath(); ctx.moveTo(s*0.18,s*0.46); ctx.lineTo(s*0.82,s*0.46); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.18,s*0.62); ctx.lineTo(s*0.82,s*0.62); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.18,s*0.78); ctx.lineTo(s*0.58,s*0.78); ctx.stroke()
            } else if (k === "translate") {
                // due fumetti: «A» e un ideogramma stilizzato
                rrect(s*0.10,s*0.14,s*0.48,s*0.40,s*0.07); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.22,s*0.46); ctx.lineTo(s*0.34,s*0.22); ctx.lineTo(s*0.46,s*0.46)
                ctx.moveTo(s*0.27,s*0.38); ctx.lineTo(s*0.41,s*0.38); ctx.stroke()
                rrect(s*0.44,s*0.46,s*0.46,s*0.40,s*0.07); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.54,s*0.58); ctx.lineTo(s*0.80,s*0.58)
                ctx.moveTo(s*0.67,s*0.54); ctx.lineTo(s*0.67,s*0.78)
                ctx.moveTo(s*0.56,s*0.76); ctx.lineTo(s*0.78,s*0.66); ctx.stroke()
            } else if (k === "puzzle") {
                // tessera di puzzle: quadrato con un dente sopra e uno a destra
                ctx.beginPath()
                ctx.moveTo(s*0.18,s*0.34); ctx.lineTo(s*0.40,s*0.34)
                ctx.arc(s*0.48,s*0.28,s*0.09,Math.PI*0.75,Math.PI*0.25,false)
                ctx.lineTo(s*0.70,s*0.34); ctx.lineTo(s*0.70,s*0.48)
                ctx.arc(s*0.76,s*0.56,s*0.09,Math.PI*1.25,Math.PI*0.75,false)
                ctx.lineTo(s*0.70,s*0.82); ctx.lineTo(s*0.18,s*0.82); ctx.closePath(); ctx.stroke()
            } else if (k === "folder") {
                ctx.beginPath(); ctx.moveTo(s*0.16,s*0.30); ctx.lineTo(s*0.42,s*0.30); ctx.lineTo(s*0.50,s*0.40); ctx.lineTo(s*0.84,s*0.40)
                ctx.arcTo(s*0.86,s*0.40,s*0.86,s*0.46,s*0.04); ctx.lineTo(s*0.86,s*0.72); ctx.arcTo(s*0.86,s*0.76,s*0.82,s*0.76,s*0.04)
                ctx.lineTo(s*0.18,s*0.76); ctx.arcTo(s*0.14,s*0.76,s*0.14,s*0.72,s*0.04); ctx.lineTo(s*0.14,s*0.34); ctx.arcTo(s*0.14,s*0.30,s*0.18,s*0.30,s*0.04); ctx.stroke()
            } else if (k === "file") {
                ctx.beginPath(); ctx.moveTo(s*0.28,s*0.16); ctx.lineTo(s*0.58,s*0.16); ctx.lineTo(s*0.74,s*0.32); ctx.lineTo(s*0.74,s*0.84); ctx.lineTo(s*0.28,s*0.84); ctx.closePath(); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(s*0.58,s*0.16); ctx.lineTo(s*0.58,s*0.32); ctx.lineTo(s*0.74,s*0.32); ctx.stroke()
            } else if (k === "exit") {
                // simbolo di spegnimento: arco aperto in alto + barretta
                ctx.beginPath(); ctx.arc(cx,cy+s*0.04,s*0.30,-Math.PI*0.32,Math.PI*1.32,false); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(cx,s*0.12); ctx.lineTo(cx,s*0.48); ctx.stroke()
            } else if (k === "up") {
                ctx.beginPath(); ctx.moveTo(cx,s*0.78); ctx.lineTo(cx,s*0.24); ctx.moveTo(cx-s*0.20,s*0.44); ctx.lineTo(cx,s*0.22); ctx.lineTo(cx+s*0.20,s*0.44); ctx.stroke()
            }
        }
    }

    // ===================== FILE PICKER (overlay) =====================
    // foglio opaco a tutto schermo sopra la pagina: header + scorciatoie + lista.
    // FolderListModel dà la navigazione quasi gratis (folder/parentFolder + ruoli).
    FolderListModel {
        id: fileModel
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: false
        sortField: FolderListModel.Name
        folder: "file:///home/defaultuser/Downloads"
    }
    // Schede SD e memorie esterne: ognuna è una sottocartella di /run/media/<utente>,
    // col nome dell'UUID o dell'etichetta, quindi non si possono scrivere fisse.
    FolderListModel {
        id: sdModel
        readonly property string base: "file:///run/media/defaultuser"
        showFiles: false
        showDotAndDotDot: false
        sortField: FolderListModel.Name
        folder: base
    }
    // ===================== FOGLIO MENÙ A TENDINA =====================
    // Sostituisce il popup nativo dei <select>. Foglio dal basso: va bene per tre
    // voci come per le centinaia di una tendina di marche auto (lista scrollabile,
    // si apre già posizionata sulla voce corrente).
    Item {
        id: selMenu
        property bool open: false
        anchors.fill: parent
        visible: open || opacity > 0; z: 93
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        Rectangle {
            anchors.fill: parent; color: "black"; opacity: 0.45
            MouseArea { anchors.fill: parent; onClicked: win.selectMenuDone(-1) }   // tap fuori = annulla
        }
        Rectangle {
            id: selSheet
            transform: Translate { y: selMenu.open || !win.cfgAnim ? 0 : selSheet.height
                InOut on y { rest: 0 } }
            anchors.bottom: parent.bottom; width: parent.width
            height: Math.min(parent.height * 0.7, selHeader.height + selList.contentHeight + 16*win.u)
            color: win.pal.card; radius: 12*win.u
            MouseArea { anchors.fill: parent }   // il foglio assorbe i tap, non chiude
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 14*win.u; color: parent.color }  // squadra il basso

            Rectangle {
                id: selHeader
                anchors.top: parent.top; width: parent.width; height: 60*win.u
                color: "transparent"
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 24*win.u
                    anchors.right: selCancel.left; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.selTitle.length ? win.selTitle : win.t("Scegli", "Choose")
                    color: win.pal.fg2; font.pixelSize: 19*win.u; elide: Text.ElideRight
                }
                Rectangle {
                    id: selCancel
                    anchors.right: parent.right; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    width: selCancelTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                    color: selCancelMa.pressed ? win.pal.neutralPress : "transparent"
                    Text { id: selCancelTxt; anchors.centerIn: parent; text: win.t("Annulla", "Cancel")
                        color: win.pal.link; font.pixelSize: 19*win.u }
                    MouseArea { id: selCancelMa; anchors.fill: parent; onClicked: win.selectMenuDone(-1) }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.pal.border }
            }

            ListView {
                id: selList
                anchors.top: selHeader.bottom; anchors.bottom: parent.bottom
                anchors.bottomMargin: 8*win.u
                width: parent.width; clip: true
                model: win.selModel
                delegate: Rectangle {
                    width: ListView.view.width; height: 60*win.u
                    color: (modelData.d === true) ? "transparent" : (selRowMa.pressed ? win.pal.neutralPress : "transparent")
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1
                        color: win.pal.line; opacity: 0.5 }
                    Text {
                        id: selRowTxt
                        anchors.left: parent.left; anchors.leftMargin: 24*win.u
                        anchors.right: selRowTick.left; anchors.rightMargin: 12*win.u
                        anchors.verticalCenter: parent.verticalCenter
                        // l'optgroup finisce come prefisso: una riga sola, niente intestazioni
                        text: (modelData.g && modelData.g.length ? modelData.g + " · " : "") + modelData.l
                        color: (modelData.d === true) ? win.pal.faint
                             : (index === win.selCur ? win.pal.link : win.pal.fg)
                        font.pixelSize: 21*win.u; elide: Text.ElideRight
                    }
                    Text {
                        id: selRowTick
                        anchors.right: parent.right; anchors.rightMargin: 20*win.u
                        anchors.verticalCenter: parent.verticalCenter
                        visible: index === win.selCur
                        text: "✓"; color: win.pal.link; font.pixelSize: 24*win.u; font.bold: true
                    }
                    MouseArea {
                        id: selRowMa; anchors.fill: parent
                        enabled: modelData.d !== true
                        onClicked: win.selectMenuDone(modelData.i)
                    }
                }
            }
        }
    }

    // ===================== ESTENSIONI: modello, foglio, popup =====================
    Timer { id: extPathTimer; property int tries: 0; interval: 250; repeat: true
        triggeredOnStart: true; onTriggered: win.extTryScan() }
    FolderListModel {
        id: extDirModel
        showFiles: false; showDirs: true; showDotAndDotDot: false; showHidden: false
        folder: ""
        // ⚠️ con folder vuoto FolderListModel parte dalla cartella di lavoro dell'app
        // (/home/rootitanium): si scansiona solo la cartella delle estensioni
        onStatusChanged: if (status === FolderListModel.Ready && win.extScanDir !== ""
                             && ("" + folder) === "file://" + win.extScanDir) win.extLoadInstalled()
    }

    Item {
        id: extSheetBox
        property bool open: false
        anchors.fill: parent
        visible: open || opacity > 0; z: 93
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        Rectangle {
            anchors.fill: parent; color: "black"; opacity: 0.45
            MouseArea { anchors.fill: parent; onClicked: extSheetBox.open = false }
        }
        Rectangle {
            id: extSheet
            transform: Translate { y: extSheetBox.open || !win.cfgAnim ? 0 : extSheet.height
                InOut on y { rest: 0 } }
            anchors.bottom: parent.bottom; width: parent.width
            height: Math.min(parent.height * 0.75,
                             extHeader.height + extFooter.height + 24*win.u
                             + (win.extList.length ? extListView.contentHeight : extEmpty.implicitHeight + 36*win.u))
            color: win.pal.card; radius: 12*win.u
            MouseArea { anchors.fill: parent }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 14*win.u; color: parent.color }

            Rectangle {
                id: extHeader
                anchors.top: parent.top; width: parent.width; height: 60*win.u
                color: "transparent"
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 24*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.t("Estensioni", "Extensions")
                    color: win.pal.fg2; font.pixelSize: 19*win.u
                }
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    width: extCloseTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                    color: extCloseMa.pressed ? win.pal.neutralPress : "transparent"
                    Text { id: extCloseTxt; anchors.centerIn: parent; text: win.t("Chiudi", "Close")
                        color: win.pal.link; font.pixelSize: 19*win.u }
                    MouseArea { id: extCloseMa; anchors.fill: parent; onClicked: extSheetBox.open = false }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.pal.border }
            }

            Text {
                id: extEmpty
                visible: win.extList.length === 0
                anchors.top: extHeader.bottom; anchors.topMargin: 18*win.u
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 24*win.u; anchors.rightMargin: 24*win.u
                wrapMode: Text.WordWrap; color: win.pal.muted; font.pixelSize: 17*win.u
                text: win.extMgr ? win.t("Nessuna estensione. Apri il Chrome Web Store, scegli un'estensione (Manifest V3, per esempio uBlock Origin Lite) e tocca «Aggiungi a RooTitanium». Va anche un file .zip o .crx.",
                                         "No extensions. Open the Chrome Web Store, pick an extension (Manifest V3, for example uBlock Origin Lite) and tap “Add to RooTitanium”. A .zip or .crx file works too.")
                                 : win.t("Questa versione del motore non supporta le estensioni.",
                                         "This engine version does not support extensions.")
            }

            ListView {
                id: extListView
                anchors.top: extHeader.bottom; anchors.bottom: extFooter.top
                width: parent.width; clip: true
                model: win.extList
                delegate: Rectangle {
                    // terza riga con la parola chiave nella barra (chrome.omnibox, patch 0323)
                    readonly property bool kwShown: !!modelData.kw && modelData.on && !modelData.err
                    readonly property real rowBase: kwShown ? 94 : 76
                    width: ListView.view.width; height: (rowBase + (modelData.us >= 0 ? 52 : 0))*win.u
                    color: extRowMa.pressed ? win.pal.neutralPress : "transparent"
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1
                        color: win.pal.line; opacity: 0.5 }
                    Column {
                        id: extInfoCol
                        anchors.left: parent.left; anchors.leftMargin: 24*win.u
                        anchors.right: extSwitch.left; anchors.rightMargin: 12*win.u
                        anchors.verticalCenter: extSwitch.verticalCenter
                        spacing: 2*win.u
                        Text { width: parent.width; text: modelData.name; elide: Text.ElideRight
                            color: modelData.on ? win.pal.fg : win.pal.faint; font.pixelSize: 20*win.u }
                        Text { width: parent.width; elide: Text.ElideRight; font.pixelSize: 15*win.u
                            color: modelData.err ? win.extDanger : win.pal.muted
                            text: modelData.err ? modelData.err
                                : (modelData.on ? (modelData.popup ? win.t("Tocca per il pannello · tieni premuto per rimuovere",
                                                                           "Tap for its panel · hold to remove")
                                                                   : win.t("Accesa · tieni premuto per rimuovere",
                                                                           "On · hold to remove"))
                                                : win.t("Spenta", "Off")) }
                        Text { width: parent.width; elide: Text.ElideRight; font.pixelSize: 15*win.u
                            visible: kwShown; color: win.pal.muted
                            text: win.t("Barra degli indirizzi: scrivi «" + modelData.kw + "» e il testo",
                                        "Address bar: type \u201c" + modelData.kw + "\u201d and your text") }
                    }
                    MouseArea {
                        id: extRowMa; anchors.fill: parent
                        onClicked: win.extOpenPopup(modelData)
                        onPressAndHold: { extRemoveBox.target = modelData; extRemoveBox.open = true }
                    }
                    // interruttore (sopra la MouseArea della riga)
                    Rectangle {
                        id: extSwitch
                        anchors.right: parent.right; anchors.rightMargin: 20*win.u
                        y: (rowBase*win.u - height)/2   // 23 con la riga normale da 76
                        width: 52*win.u; height: 30*win.u; radius: height/2
                        color: modelData.on ? win.pal.ok : (win.uiDark ? "#3a3a44" : "#cdced4")
                        Rectangle {
                            width: 24*win.u; height: width; radius: width/2; color: win.uiDark ? "#e8eaed" : "#ffffff"
                            anchors.verticalCenter: parent.verticalCenter
                            x: modelData.on ? parent.width - width - 3*win.u : 3*win.u
                        }
                        MouseArea { anchors.fill: parent; anchors.margins: -10*win.u
                            onClicked: win.extToggle(modelData) }
                    }
                    // freccia dal nome dell'estensione (sotto la prima lettera) che scende e gira a destra
                    // verso «Consenti script utente», così si vede che l'opzione è di quell'estensione
                    Canvas {
                        id: extUsArrow
                        visible: modelData.us >= 0
                        readonly property color tint: win.pal.muted
                        readonly property real tipY: rowBase*win.u + 22*win.u   // centro della riga opzione
                        x: 24*win.u
                        y: extInfoCol.y + extInfoCol.height + 4*win.u
                        width: 34*win.u
                        height: Math.max(tipY - y + 6*win.u, 12*win.u)
                        onTintChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var c = getContext("2d"), u = win.u
                            c.reset()
                            var lx = 7*u                 // sotto il centro della prima lettera
                            var ty = height - 6*u        // altezza della punta
                            var r = 6*u                  // raggio della curva a 90°
                            c.strokeStyle = tint; c.fillStyle = tint
                            c.lineWidth = Math.max(1.5, 2*u); c.lineCap = "round"
                            c.beginPath()
                            c.moveTo(lx, 0)
                            c.lineTo(lx, ty - r)
                            c.arcTo(lx, ty, lx + r, ty, r)
                            c.lineTo(width - 7*u, ty)
                            c.stroke()
                            c.beginPath()                // punta
                            c.moveTo(width, ty)
                            c.lineTo(width - 9*u, ty - 5*u)
                            c.lineTo(width - 9*u, ty + 5*u)
                            c.closePath(); c.fill()
                        }
                    }
                    // «Consenti script utente» (patch 0322): solo per chi usa chrome.userScripts
                    Item {
                        visible: modelData.us >= 0
                        anchors.left: parent.left; anchors.leftMargin: 64*win.u
                        anchors.right: parent.right; anchors.rightMargin: 20*win.u
                        y: rowBase*win.u; height: 44*win.u
                        Text { anchors.left: parent.left; anchors.right: extUsSwitch.left; anchors.rightMargin: 12*win.u
                            anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.WordWrap
                            font.pixelSize: 15*win.u; color: win.pal.muted
                            text: win.t("Consenti script utente (eseguono codice nelle pagine)",
                                        "Allow user scripts (they run code in pages)") }
                        Rectangle {
                            id: extUsSwitch
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 44*win.u; height: 26*win.u; radius: height/2
                            color: modelData.us === 1 ? win.pal.ok : (win.uiDark ? "#3a3a44" : "#cdced4")
                            Rectangle {
                                width: 20*win.u; height: width; radius: width/2; color: win.uiDark ? "#e8eaed" : "#ffffff"
                                anchors.verticalCenter: parent.verticalCenter
                                x: modelData.us === 1 ? parent.width - width - 3*win.u : 3*win.u
                            }
                            MouseArea { anchors.fill: parent; anchors.margins: -10*win.u
                                onClicked: win.extToggleUserScripts(modelData) }
                        }
                    }
                }
            }

            Column {
                id: extFooter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8*win.u
                width: parent.width; visible: win.extMgr !== null
                Rectangle { width: parent.width; height: 1; color: win.pal.border }
                Repeater {
                    model: win.extMgr ? [
                        { k: "store", l: win.t("Apri il Chrome Web Store in modalità Versione desktop",
                                               "Open the Chrome Web Store in Desktop site mode"),
                          s: win.t("Scegli un'estensione e tocca il pulsante blu «Aggiungi a RooTitanium»",
                                   "Pick an extension and tap the blue “Add to RooTitanium” button") },
                        { k: "link", l: win.t("Installa da un link del Web Store…", "Install from a Web Store link…"),
                          s: win.t("Incolla l'indirizzo della pagina dell'estensione o il suo ID",
                                   "Paste the extension page address or its ID") },
                        { k: "file", l: win.t("＋ Aggiungi da un file (.zip o .crx)…", "＋ Add from a file (.zip or .crx)…"),
                          s: win.t("Un pacchetto già scaricato nel telefono", "A package already on the phone") }
                    ] : []
                    delegate: Rectangle {
                        width: extFooter.width; height: Math.max(64*win.u, extFootCol.height + 18*win.u)
                        color: extFootMa.pressed ? win.pal.neutralPress : "transparent"
                        Column {
                            id: extFootCol
                            anchors.left: parent.left; anchors.leftMargin: 24*win.u
                            anchors.right: parent.right; anchors.rightMargin: 24*win.u
                            anchors.verticalCenter: parent.verticalCenter; spacing: 2*win.u
                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.l
                                color: win.pal.link; font.pixelSize: 19*win.u }
                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.s
                                color: win.pal.muted; font.pixelSize: 14*win.u }
                        }
                        MouseArea { id: extFootMa; anchors.fill: parent
                            onClicked: modelData.k === "store" ? win.extOpenStore()
                                     : modelData.k === "link" ? extLinkBox.show()
                                     : win.extAdd() }
                    }
                }
            }
        }
    }

    // «Installa da un link del Web Store»: se la scheda aperta è già la pagina di
    // un'estensione, il campo parte col suo indirizzo
    Item {
        id: extLinkBox
        property bool open: false
        function show() {
            var cur = win.currentView ? "" + win.currentView.url : ""
            extLinkInput.text = win.extStoreId(cur) ? cur : ""
            open = true
            extLinkInput.forceActiveFocus()
        }
        function go() {
            var s = extLinkInput.text.trim()
            if (!win.extStoreId(s)) {
                toast.show(win.t("Non trovo l'ID dell'estensione in questo link", "No extension ID found in this link"))
                return
            }
            open = false; extSheetBox.open = false
            Qt.inputMethod.hide()
            win.extFromStore(s)
        }
        onOpenChanged: if (!open) Qt.inputMethod.hide()
        anchors.fill: parent
        visible: open || opacity > 0; z: 95
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.45
            MouseArea { anchors.fill: parent; onClicked: extLinkBox.open = false } }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.18
            width: parent.width * 0.9
            height: extLinkCol.height + 32*win.u
            color: win.pal.card; radius: 12*win.u
            MouseArea { anchors.fill: parent }
            Column {
                id: extLinkCol
                anchors.top: parent.top; anchors.topMargin: 16*win.u
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 22*win.u; anchors.rightMargin: 22*win.u
                spacing: 14*win.u
                Text { width: parent.width; wrapMode: Text.WordWrap; color: win.pal.fg; font.pixelSize: 19*win.u
                    text: win.t("Link della pagina dell'estensione nel Chrome Web Store, oppure il suo ID (32 lettere)",
                                "Link to the extension page on the Chrome Web Store, or its ID (32 letters)") }
                Rectangle {
                    width: parent.width; height: 52*win.u; radius: 8*win.u
                    color: "transparent"; border.width: 1; border.color: win.pal.border
                    TextInput {
                        id: extLinkInput
                        anchors.fill: parent; anchors.leftMargin: 12*win.u; anchors.rightMargin: 12*win.u
                        verticalAlignment: TextInput.AlignVCenter
                        color: win.pal.fg; font.pixelSize: 18*win.u; clip: true
                        inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhUrlCharactersOnly
                        selectByMouse: true
                        onAccepted: extLinkBox.go()
                        Text { anchors.verticalCenter: parent.verticalCenter; visible: extLinkInput.text.length === 0
                            text: "https://chromewebstore.google.com/detail/…"; color: win.pal.faint
                            font.pixelSize: 18*win.u; elide: Text.ElideRight; width: parent.width }
                    }
                }
                Row {
                    anchors.right: parent.right; spacing: 12*win.u
                    Rectangle { width: extLinkPasteTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                        color: extLinkPasteMa.pressed ? win.pal.neutralPress : "transparent"
                        Text { id: extLinkPasteTxt; anchors.centerIn: parent; text: win.t("Incolla", "Paste")
                            color: win.pal.link; font.pixelSize: 19*win.u }
                        MouseArea { id: extLinkPasteMa; anchors.fill: parent
                            onClicked: { extLinkInput.selectAll(); extLinkInput.paste() } } }
                    Rectangle { width: extLinkNoTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                        color: extLinkNoMa.pressed ? win.pal.neutralPress : "transparent"
                        Text { id: extLinkNoTxt; anchors.centerIn: parent; text: win.t("Annulla", "Cancel")
                            color: win.pal.link; font.pixelSize: 19*win.u }
                        MouseArea { id: extLinkNoMa; anchors.fill: parent; onClicked: extLinkBox.open = false } }
                    Rectangle { width: extLinkGoTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                        color: extLinkGoMa.pressed ? win.pal.neutralPress : "transparent"
                        Text { id: extLinkGoTxt; anchors.centerIn: parent; text: win.t("Installa", "Install")
                            color: win.pal.link; font.pixelSize: 19*win.u; font.bold: true }
                        MouseArea { id: extLinkGoMa; anchors.fill: parent; onClicked: extLinkBox.go() } }
                }
            }
        }
    }

    // conferma di rimozione (tieni premuto su una riga)
    Item {
        id: extRemoveBox
        property bool open: false
        property var target: null
        anchors.fill: parent
        visible: open || opacity > 0; z: 95
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.45
            MouseArea { anchors.fill: parent; onClicked: extRemoveBox.open = false } }
        Rectangle {
            anchors.centerIn: parent; width: parent.width * 0.86
            height: extRemoveCol.height + 32*win.u
            color: win.pal.card; radius: 12*win.u
            MouseArea { anchors.fill: parent }
            Column {
                id: extRemoveCol
                anchors.top: parent.top; anchors.topMargin: 16*win.u
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 22*win.u; anchors.rightMargin: 22*win.u
                spacing: 16*win.u
                Text { width: parent.width; wrapMode: Text.WordWrap; color: win.pal.fg; font.pixelSize: 19*win.u
                    text: win.t("Rimuovere «", "Remove “") + (extRemoveBox.target ? extRemoveBox.target.name : "")
                          + win.t("»? Le sue impostazioni andranno perse.", "”? Its settings will be lost.") }
                Row {
                    anchors.right: parent.right; spacing: 12*win.u
                    Rectangle { width: extNoTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                        color: extNoMa.pressed ? win.pal.neutralPress : "transparent"
                        Text { id: extNoTxt; anchors.centerIn: parent; text: win.t("Annulla", "Cancel")
                            color: win.pal.link; font.pixelSize: 19*win.u }
                        MouseArea { id: extNoMa; anchors.fill: parent; onClicked: extRemoveBox.open = false } }
                    Rectangle { width: extYesTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                        color: extYesMa.pressed ? win.pal.neutralPress : "transparent"
                        Text { id: extYesTxt; anchors.centerIn: parent; text: win.t("Rimuovi", "Remove")
                            color: win.extDanger; font.pixelSize: 19*win.u }
                        MouseArea { id: extYesMa; anchors.fill: parent
                            onClicked: { extRemoveBox.open = false; if (extRemoveBox.target) win.extRemove(extRemoveBox.target) } } }
                }
            }
        }
    }

    // pannello (popup) dell'estensione: vista a parte, non una scheda (il motore la
    // riconosce dall'URL del popup e la esclude da tabs.query)
    Item {
        id: extPopupBox
        property bool open: false
        property string title: ""
        anchors.fill: parent
        visible: open || opacity > 0; z: 94
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        property string url: ""
        // la vista esiste solo a pannello aperto: chiusa, sarebbe una «scheda» in più per
        // le estensioni (tabs.query) e un processo che occupa memoria
        onOpenChanged: if (!open) url = ""
        // come in Chrome: il pannello si chiude quando si passa a un'altra scheda
        // (es. «Apri il cruscotto» ne apre una nuova)
        Connections { target: win; function onCurrentTabChanged() { if (extPopupBox.open) extPopupBox.open = false } }
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.45
            MouseArea { anchors.fill: parent; onClicked: extPopupBox.open = false } }
        Rectangle {
            id: extPopupSheet
            transform: Translate { y: extPopupBox.open || !win.cfgAnim ? 0 : extPopupSheet.height
                InOut on y { rest: 0 } }
            anchors.bottom: parent.bottom; width: parent.width; height: parent.height * 0.75
            color: win.pal.card; radius: 12*win.u
            MouseArea { anchors.fill: parent }
            Rectangle {
                id: extPopupHeader
                anchors.top: parent.top; width: parent.width; height: 56*win.u; color: "transparent"
                Text { anchors.left: parent.left; anchors.leftMargin: 24*win.u
                    anchors.right: extPopupClose.left; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                    text: extPopupBox.title; color: win.pal.fg2; font.pixelSize: 19*win.u }
                Rectangle {
                    id: extPopupClose
                    anchors.right: parent.right; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    width: extPopupCloseTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                    color: extPopupCloseMa.pressed ? win.pal.neutralPress : "transparent"
                    Text { id: extPopupCloseTxt; anchors.centerIn: parent; text: win.t("Chiudi", "Close")
                        color: win.pal.link; font.pixelSize: 19*win.u }
                    MouseArea { id: extPopupCloseMa; anchors.fill: parent; onClicked: extPopupBox.open = false }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.pal.border }
            }
            Loader {
                anchors.top: extPopupHeader.bottom; anchors.bottom: parent.bottom
                anchors.left: parent.left; anchors.right: parent.right
                active: extPopupBox.url !== ""
                sourceComponent: WebEngineView {
                    id: extPopupView
                    profile: normalProfile
                    // «Copia» delle estensioni (navigator.clipboard.writeText) passa da
                    // permissionRequested, che qui nessuno gestisce: restava appesa senza errori.
                    // Solo nel pannello: nelle schede i siti continuano a chiedere il permesso
                    settings.javascriptCanAccessClipboard: true
                    url: extPopupBox.url
                    backgroundColor: win.pal.card
                    // stesso zoom delle schede (senza, testo minuscolo: le pagine delle
                    // estensioni sono pensate per il desktop); Chromium lo azzera a ogni caricamento
                    function fixZoom() { var z = win.wantZoom(); if (Math.abs(zoomFactor - z) > 0.01) zoomFactor = z }
                    onLoadProgressChanged: fixZoom()
                    onRenderProcessPidChanged: fixZoom()
                    // i pannelli sono pensati per la finestrella desktop: Proton Pass si dà
                    // 600×430 px fissi (html/body !important), qui ridotti a una striscia in
                    // cima al foglio, con la ricerca schiacciata fra quattro pulsanti. Altezza
                    // = quella del foglio per tutti; per Proton la ricerca su una riga sua
                    onLoadingChanged: function(li) {
                        if (li.status !== WebEngineView.LoadSucceededStatus) return
                        runJavaScript("(function(){if(window.__rtPopupFit)return;window.__rtPopupFit=1;"
                            + "var s=document.createElement('style');s.textContent="
                            + "'html,body{height:100vh!important;max-height:none!important}"
                            + "header:has(> div > .pass-searchbar) > div{flex-wrap:wrap!important;row-gap:8px}"
                            + ".pass-searchbar{order:10;flex:1 0 100%!important;min-height:44px}';"
                            + "(document.head||document.documentElement).appendChild(s)})()")
                        // 3.6.1: come il popup di Chrome, il pannello può chiudersi da sé. Qui
                        // Chromium rifiuta window.close() («Scripts may close only the windows
                        // that were opened by them»: la vista non l'ha aperta uno script), e
                        // Bitwarden dopo «Esci» restava su una pagina morta. Il canale è la console.
                        runJavaScript("window.close=function(){console.log('__rtpanelclose')}")
                    }
                    onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                        if (message === "__rtpanelclose") { extPopupBox.open = false; return }
                        // connettendo il segnale il logging JS di serie si spegne: warning ed
                        // errori li ristampiamo noi, come per le schede
                        if (rtDiag || level >= WebEngineView.WarningMessageLevel)
                            console.warn("[js] " + sourceID + ":" + lineNumber + " " + message)
                    }
                    // window.close() del pannello (es. dopo una scelta) lo chiude
                    onWindowCloseRequested: extPopupBox.open = false
                    // link «apri in nuova scheda» del pannello (es. la dashboard) → scheda vera
                    onNewWindowRequested: function(request) {
                        extPopupBox.open = false
                        win.newTabUrl(false, "" + request.requestedUrl)
                    }
                }
            }
        }
    }

    Rectangle {
        id: filePicker
        property bool open: false
        property bool multi: false
        property var chosen: []
        readonly property string curPath: ("" + fileModel.folder).replace(/^file:\/\//, "")
        anchors.fill: parent
        color: win.pal.bg
        visible: open || opacity > 0; z: 92
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        transform: Translate { y: filePicker.open || !win.cfgAnim ? 0 : filePicker.height * 0.3
            InOut on y { rest: 0 } }
        onOpenChanged: if (!open) fileList.positionViewAtBeginning()
        MouseArea { anchors.fill: parent }   // foglio modale: assorbe i tap che sfuggono

        // scorciatoie: token del path + etichetta bilingue
        readonly property var shortcuts: [
            { l: win.t("Home", "Home"),        p: "/home/defaultuser" },
            { l: win.t("Download", "Downloads"), p: "/home/defaultuser/Downloads" },
            { l: win.t("Immagini", "Pictures"),  p: "/home/defaultuser/Pictures" },
            { l: win.t("Documenti", "Documents"), p: "/home/defaultuser/Documents" },
            { l: win.t("Video", "Videos"),      p: "/home/defaultuser/Videos" }
        ]

        // --- header ---
        Rectangle {
            id: fpHeader
            anchors.top: parent.top; width: parent.width; height: 64*win.u
            color: win.pal.surface
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.pal.border }
            MenuIcon { id: fpUp; kind: "up"; width: 30*win.u; height: 30*win.u
                anchors.left: parent.left; anchors.leftMargin: 18*win.u; anchors.verticalCenter: parent.verticalCenter }
            MouseArea { anchors.fill: fpUp; anchors.margins: -12*win.u
                onClicked: { if (("" + fileModel.parentFolder).length > 0) fileModel.folder = fileModel.parentFolder } }
            Text {
                anchors.left: fpUp.right; anchors.leftMargin: 16*win.u
                anchors.right: fpCancel.left; anchors.rightMargin: 12*win.u
                anchors.verticalCenter: parent.verticalCenter
                text: filePicker.curPath.replace("/home/defaultuser", "~")
                color: win.pal.fg; font.pixelSize: 20*win.u; elide: Text.ElideLeft
            }
            Rectangle {
                id: fpCancel
                anchors.right: parent.right; anchors.rightMargin: 12*win.u
                anchors.verticalCenter: parent.verticalCenter
                width: fpCancelTxt.paintedWidth + 28*win.u; height: 46*win.u; radius: 23*win.u
                color: fpCancelMa.pressed ? win.pal.neutralPress : "transparent"
                Text { id: fpCancelTxt; anchors.centerIn: parent; text: win.t("Annulla", "Cancel"); color: win.pal.link; font.pixelSize: 19*win.u }
                MouseArea { id: fpCancelMa; anchors.fill: parent; onClicked: win.filePickerCancel() }
            }
        }

        // --- scorciatoie ---
        component FpChip: Rectangle {
            required property string label
            required property string path
            anchors.verticalCenter: parent.verticalCenter
            width: scTxt.paintedWidth + 32*win.u; height: 40*win.u; radius: 20*win.u
            property bool sel: filePicker.curPath === path
            color: scMa.pressed ? win.pal.accentPress : (sel ? win.pal.accent : win.pal.card)
            border.color: win.pal.border; border.width: sel ? 0 : 1
            Text { id: scTxt; anchors.centerIn: parent; text: parent.label
                color: parent.sel ? "white" : win.pal.fg2; font.pixelSize: 17*win.u }
            MouseArea { id: scMa; anchors.fill: parent; onClicked: fileModel.folder = "file://" + parent.path }
        }
        Flickable {
            id: fpShortRow
            anchors.top: fpHeader.bottom; width: parent.width; height: 58*win.u
            contentWidth: fpShortInner.width; clip: true; flickableDirection: Flickable.HorizontalFlick
            Row {
                id: fpShortInner
                height: parent.height; spacing: 8*win.u
                leftPadding: 16*win.u; rightPadding: 16*win.u
                // davanti alle cartelle fisse: in fondo finirebbero fuori schermo
                Repeater {
                    model: sdModel
                    FpChip {
                        required property string fileName
                        required property string filePath
                        label: sdModel.count === 1 ? win.t("Scheda SD", "SD card") : fileName
                        path: filePath
                    }
                }
                Repeater {
                    model: filePicker.shortcuts
                    FpChip {
                        required property var modelData
                        label: modelData.l
                        path: modelData.p
                    }
                }
            }
        }
        Rectangle { anchors.top: fpShortRow.bottom; width: parent.width; height: 1; color: win.pal.border }

        // --- lista file/cartelle ---
        ListView {
            id: fileList
            anchors.top: fpShortRow.bottom; anchors.bottom: fpConfirm.visible ? fpConfirm.top : parent.bottom
            width: parent.width; clip: true
            model: fileModel
            delegate: Rectangle {
                width: ListView.view.width; height: 66*win.u
                color: rowMa.pressed ? win.pal.neutralPress : "transparent"
                property bool picked: filePicker.multi && !fileIsDir && filePicker.chosen.indexOf("" + fileUrl) >= 0
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1
                    anchors.leftMargin: 66*win.u; color: win.pal.line; opacity: 0.5 }
                MenuIcon { id: rowIco; kind: fileIsDir ? "folder" : "file"
                    width: 30*win.u; height: 30*win.u
                    anchors.left: parent.left; anchors.leftMargin: 20*win.u; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.left: rowIco.right; anchors.leftMargin: 16*win.u
                    anchors.right: rowEnd.left; anchors.rightMargin: 12*win.u
                    anchors.verticalCenter: parent.verticalCenter
                    text: fileName; color: win.pal.fg; font.pixelSize: 20*win.u; elide: Text.ElideRight
                }
                // a destra: chevron per le cartelle, dimensione per i file, spunta se scelto
                Item {
                    id: rowEnd; width: 40*win.u; height: parent.height
                    anchors.right: parent.right; anchors.rightMargin: 16*win.u
                    Text { visible: fileIsDir; anchors.centerIn: parent; text: "›"; color: win.pal.muted; font.pixelSize: 26*win.u }
                    Text { visible: !fileIsDir && !parent.parent.picked; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right
                        text: win.fmtFileSize(fileSize); color: win.pal.muted; font.pixelSize: 15*win.u }
                    Text { visible: parent.parent.picked; anchors.centerIn: parent; text: "✓"; color: win.pal.ok; font.pixelSize: 24*win.u; font.bold: true }
                }
                // fileUrl, non fileURL: Qt 6.12 ha tolto il ruolo vecchio (dà undefined,
                // e nessuna cartella si apriva; misurato sul POCO 18 ott)
                MouseArea { id: rowMa; anchors.fill: parent
                    onClicked: fileIsDir ? (fileModel.folder = fileUrl) : win.filePickerPick(fileUrl) }
            }
            // cartella vuota
            Text {
                anchors.centerIn: parent; visible: fileModel.count === 0 && fileModel.status === FolderListModel.Ready
                text: win.t("Cartella vuota", "Empty folder"); color: win.pal.muted; font.pixelSize: 19*win.u
            }
        }

        // --- barra conferma (solo selezione multipla) ---
        Rectangle {
            id: fpConfirm
            visible: filePicker.multi
            anchors.bottom: parent.bottom; width: parent.width; height: 72*win.u
            color: win.pal.surface
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: win.pal.border }
            Text { anchors.left: parent.left; anchors.leftMargin: 20*win.u; anchors.verticalCenter: parent.verticalCenter
                text: win.t("Selezionati: ", "Selected: ") + filePicker.chosen.length; color: win.pal.fg2; font.pixelSize: 18*win.u }
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: 16*win.u; anchors.verticalCenter: parent.verticalCenter
                width: fpOkTxt.paintedWidth + 44*win.u; height: 52*win.u; radius: 26*win.u
                opacity: filePicker.chosen.length > 0 ? 1 : 0.4
                color: fpOkMa.pressed ? win.pal.accentPress : win.pal.accent
                Text { id: fpOkTxt; anchors.centerIn: parent; text: win.t("Carica", "Upload"); color: "white"; font.pixelSize: 19*win.u }
                MouseArea { id: fpOkMa; anchors.fill: parent; enabled: filePicker.chosen.length > 0; onClicked: win.filePickerConfirm() }
            }
        }
    }

    // ===================== DIALOGO JS (alert/confirm/prompt) =====================
    Rectangle {
        id: jsDlg
        property bool open: false
        property int dtype: 0
        property string host: ""
        property string msg: ""
        property alias input: jsInput.text
        readonly property bool isPrompt: dtype === JavaScriptDialogRequest.DialogTypePrompt
        anchors.fill: parent
        color: "#99000000"
        visible: open || opacity > 0; z: 90
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        onOpenChanged: if (open && isPrompt) { jsInput.forceActiveFocus(); if (win.jsCb) jsInput.selectAll() }
        MouseArea { anchors.fill: parent; onPressAndHold: {} }   // modale: blocca i gesti sotto

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(jsDlg.width - 48*win.u, 460*win.u)
            scale: jsDlg.open || !win.cfgAnim ? 1 : 0.7
            InOut on scale { inEasing: Easing.OutBack }
            height: dlgCol.height + 36*win.u
            radius: 14*win.u; color: win.pal.card; border.color: win.pal.border; border.width: 1
            SoftShadow { r: 14 * win.u }
            Column {
                id: dlgCol
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top; anchors.topMargin: 18*win.u
                width: parent.width - 44*win.u
                spacing: 14*win.u
                Text { width: parent.width; text: jsDlg.host; visible: jsDlg.host.length > 0
                    color: win.pal.muted; font.pixelSize: 17*win.u; elide: Text.ElideRight }
                Text { width: parent.width; text: jsDlg.msg; color: win.pal.fg; font.pixelSize: 21*win.u; wrapMode: Text.Wrap }
                Rectangle {
                    width: parent.width; height: 54*win.u; radius: 8*win.u
                    visible: jsDlg.isPrompt
                    color: win.pal.surface; border.color: jsInput.activeFocus ? win.pal.focus : win.pal.border; border.width: 1
                    TextInput { id: jsInput; anchors.fill: parent; anchors.leftMargin: 14*win.u; anchors.rightMargin: 14*win.u
                        verticalAlignment: TextInput.AlignVCenter; color: "white"; font.pixelSize: 20*win.u; clip: true
                        onAccepted: win.jsDialogDone(true) }
                }
                Row {
                    anchors.right: parent.right; spacing: 10*win.u
                    Rectangle {
                        width: annullaTxt.paintedWidth + 40*win.u; height: 56*win.u; radius: 28*win.u
                        visible: jsDlg.dtype !== JavaScriptDialogRequest.DialogTypeAlert
                        color: jcma.pressed ? win.pal.line : "transparent"
                        Text { id: annullaTxt; anchors.centerIn: parent; text: win.t("Annulla", "Cancel"); color: win.pal.link; font.pixelSize: 20*win.u }
                        MouseArea { id: jcma; anchors.fill: parent; onClicked: win.jsDialogDone(false) }
                    }
                    Rectangle {
                        width: okTxt.paintedWidth + 40*win.u; height: 56*win.u; radius: 28*win.u
                        color: joma.pressed ? win.pal.accentPress : win.pal.accent
                        Text { id: okTxt; anchors.centerIn: parent; text: "OK"; color: "white"; font.pixelSize: 20*win.u }
                        MouseArea { id: joma; anchors.fill: parent; onClicked: win.jsDialogDone(true) }
                    }
                }
            }
        }
    }

    // ===================== DIALOGO PERMESSI (#4) =====================
    // "<host> vuole: <azione>" con Blocca/Consenti. Stessa UI del dialogo JS.
    Rectangle {
        id: permDlg
        property bool open: false
        property string host: ""
        property string msg: ""
        anchors.fill: parent
        color: "#99000000"
        visible: open || opacity > 0; z: 90
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        MouseArea { anchors.fill: parent; onPressAndHold: {} }   // modale

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(permDlg.width - 48*win.u, 460*win.u)
            scale: permDlg.open || !win.cfgAnim ? 1 : 0.7
            InOut on scale { inEasing: Easing.OutBack }
            height: permCol.height + 36*win.u
            radius: 14*win.u; color: win.pal.card; border.color: win.pal.border; border.width: 1
            SoftShadow { r: 14 * win.u }
            Column {
                id: permCol
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top; anchors.topMargin: 18*win.u
                width: parent.width - 44*win.u
                spacing: 14*win.u
                Text { width: parent.width; text: permDlg.host; visible: permDlg.host.length > 0
                    color: win.pal.muted; font.pixelSize: 17*win.u; elide: Text.ElideRight }
                Text { width: parent.width; text: win.t("Vuole: ", "Wants to: ") + permDlg.msg; color: win.pal.fg; font.pixelSize: 21*win.u; wrapMode: Text.Wrap }
                Row {
                    anchors.right: parent.right; spacing: 10*win.u
                    Rectangle {
                        width: permNoTxt.paintedWidth + 40*win.u; height: 56*win.u; radius: 28*win.u
                        color: pnma.pressed ? win.pal.line : "transparent"
                        Text { id: permNoTxt; anchors.centerIn: parent; text: win.t("Blocca", "Block"); color: win.pal.link; font.pixelSize: 20*win.u }
                        MouseArea { id: pnma; anchors.fill: parent; onClicked: win.permDecide(false) }
                    }
                    Rectangle {
                        width: permYesTxt.paintedWidth + 40*win.u; height: 56*win.u; radius: 28*win.u
                        color: pyma.pressed ? win.pal.accentPress : win.pal.accent
                        Text { id: permYesTxt; anchors.centerIn: parent; text: win.t("Consenti", "Allow"); color: "white"; font.pixelSize: 20*win.u }
                        MouseArea { id: pyma; anchors.fill: parent; onClicked: win.permDecide(true) }
                    }
                }
            }
        }
    }

    // pop-up una-tantum al primo avvio: spiega dove gestire i permessi.
    Rectangle {
        id: firstRunDlg
        property bool open: false
        anchors.fill: parent
        color: "#99000000"
        visible: open || opacity > 0; z: 95
        opacity: open ? 1 : 0; enabled: open
        InOut on opacity {}
        MouseArea { anchors.fill: parent; onPressAndHold: {} }   // modale
        function dismiss() {
            win.cfgFirstRunSeen = true
            win.kvSet("first_run_seen", "1")
            open = false
        }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(firstRunDlg.width - 48*win.u, 470*win.u)
            scale: firstRunDlg.open || !win.cfgAnim ? 1 : 0.7
            InOut on scale { inEasing: Easing.OutBack }
            height: frCol.height + 36*win.u
            radius: 14*win.u; color: win.pal.card; border.color: win.pal.border; border.width: 1
            SoftShadow { r: 14 * win.u }
            Column {
                id: frCol
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top; anchors.topMargin: 18*win.u
                width: parent.width - 44*win.u
                spacing: 14*win.u
                Text { width: parent.width; text: win.t("Permessi in RooTitanium", "Permissions in RooTitanium"); color: win.pal.fg
                    font.pixelSize: 22*win.u; font.bold: true; wrapMode: Text.Wrap }
                Text { width: parent.width; color: win.pal.fg2; font.pixelSize: 17*win.u; wrapMode: Text.Wrap
                    lineHeight: 1.25
                    text: win.t("Puoi decidere tu cosa l'app può usare. In <b>Impostazioni › Permessi App</b> attivi o revochi in blocco fotocamera, microfono, posizione, notifiche e download. In <b>Permessi siti</b> gestisci le scelte per ogni singolo sito.\n\nSe revochi una voce in «Permessi App», nessun sito potrà più chiederla.", "You decide what the app can use. In <b>Settings › App Permissions</b> you enable or revoke camera, microphone, location, notifications and downloads all at once. In <b>Site Permissions</b> you manage the choices for each individual site.\n\nIf you revoke an item in «App Permissions», no site can ask for it anymore.") ; textFormat: Text.RichText }
                Row {
                    anchors.right: parent.right; spacing: 10*win.u
                    Rectangle {
                        width: frOkTxt.paintedWidth + 40*win.u; height: 56*win.u; radius: 28*win.u
                        color: frma.pressed ? win.pal.accentPress : win.pal.accent
                        Text { id: frOkTxt; anchors.centerIn: parent; text: win.t("Ho capito", "Got it"); color: "white"; font.pixelSize: 20*win.u }
                        MouseArea { id: frma; anchors.fill: parent; onClicked: firstRunDlg.dismiss() }
                    }
                }
            }
        }
    }

    // toast (conferme brevi)
    Rectangle {
        id: toast
        property string msg: ""
        // messaggi lunghi: si va a capo (prima il testo usciva dai bordi) e
        // restano a schermo in proporzione alla lunghezza
        function show(m) { msg = m; opacity = 1; toastTimer.interval = Math.max(1900, m.length * 55); toastTimer.restart() }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 44 * win.u
        width: Math.min(tt.implicitWidth, parent.width - 76 * win.u) + 44 * win.u
        height: Math.max(60 * win.u, tt.paintedHeight + 28 * win.u)
        radius: Math.min(30 * win.u, height / 2)
        color: "#e6000000"; opacity: 0; visible: opacity > 0; z: 200
        Behavior on opacity { NumberAnimation { duration: win.cfgAnim ? 320 : 250; easing.type: win.cfgAnim ? Easing.OutCubic : Easing.Linear } }
        transform: Translate { y: win.cfgAnim ? (1 - toast.opacity) * 36 * win.u : 0 }
        scale: win.cfgAnim ? 0.85 + 0.15 * opacity : 1
        Text { id: tt; anchors.centerIn: parent; width: toast.width - 44 * win.u
               text: toast.msg; color: "white"; font.pixelSize: 18 * win.u
               wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
        Timer { id: toastTimer; interval: 1900; onTriggered: toast.opacity = 0 }
    }

    // Tastiera QtVirtualKeyboard in-app: RIPIEGO, si istanzia solo dove la
    // tastiera di sistema non e' disponibile (niente plugin maliit nel bundle o
    // niente maliit-server sul device). Con Maliit attivo va lasciata proprio
    // non creata: l'InputPanel si mostra sul focus per conto suo e affiancava
    // una seconda tastiera a quella di sistema.
    // In landscape resta larga come il lato corto (a tutta larghezza scalerebbe
    // fino a coprire l'intero schermo).
    Loader {
        id: inputPanel
        active: !win.useMaliit
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: Math.min(parent.width, win.width)
        z: 99
        sourceComponent: InputPanel {
            width: inputPanel.width
            visible: active
        }
    }

    }   // fine appRoot
}
