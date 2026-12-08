#!/usr/bin/env python3
# Analizzatore di compatibilità delle estensioni di Chrome con RooTitanium.
#
# Perché un'estensione non funziona? Quasi sempre per uno di questi motivi, che
# qui si cercano senza farla girare:
#   1. Manifest V2: il motore accetta solo MV3 (extension_loader.cpp).
#   2. Un namespace chrome.X che il motore non espone: nel service worker
#      chrome.X è undefined e la prima riga che lo tocca (spesso
#      chrome.X.onY.addListener, eseguita all'avvio) lancia TypeError e il
#      worker muore: l'estensione resta «accesa» ma non fa niente.
#   3. Un membro mancante in un namespace esposto (chrome.tabs.captureVisibleTab).
#   4. Una funzione esposta ma senza implementazione nel browser (fallisce alla
#      chiamata, di solito senza far morire il worker).
#   5. Chiavi del manifest che RooTitanium non sa mostrare (side_panel,
#      options_ui, chrome_url_overrides...).
#
# La mappa del motore (api-motore.json) si rigenera con sonda_dump.py +
# mappa_api.py quando cambia il motore (nuove patch di API).
#
# Uso: analizza.py <ID del Web Store | file.crx | file.zip | cartella> [...]
# Copyright 2026 RooTitanium, GPL-3.0-or-later.
import io, json, os, re, struct, sys, urllib.request, zipfile
from collections import defaultdict

QUI = os.path.dirname(os.path.abspath(__file__))
MAPPA = json.load(open(os.path.join(QUI, "api-motore.json")))["api"]
# namespace che esistono in Chrome (dagli schemi dei sorgenti): filtra il rumore
# di stringhe e variabili che si chiamano «chrome» o «browser»
NAMESPACE_CHROME = set(json.load(open(os.path.join(QUI, "namespace-chrome.json"))))
RADICI_CHROME = {n.split(".")[0] for n in NAMESPACE_CHROME}
# esistono solo in certi momenti (la sonda non li vede) ma sono sempre validi
SEMPRE_OK = {"runtime.lastError", "runtime.lastError.message", "runtime.id"}
# API di Manifest V2: in un'estensione MV3 sono quasi sempre un ripiego
# («chrome.action || chrome.browserAction»), non un guasto
RIPIEGO_MV2 = {"browserAction", "pageAction", "extension"}
# membri di ogni namespace (dagli schemi): servono a riconoscere gli accessi
# INDIRETTI del codice impacchettato (webpack: «h.hB.privacy.network…», dove
# h.hB è chrome). Si cercano solo per le API che nel motore mancano o sono a metà.
MEMBRI_CHROME = json.load(open(os.path.join(QUI, "membri-chrome.json")))
# nomi troppo comuni per fidarsi di un accesso indiretto
NS_AMBIGUI = {"storage", "runtime", "tabs", "windows", "i18n", "types", "events", "test", "app",
              "dom", "system", "power", "idle", "search", "history", "action", "audio", "commands",
              "permissions", "management", "extension", "scripting", "alarms", "clipboard", "printing"}
CHROME_VER = "140.0.0.0"

# Permessi che non corrispondono a un namespace o che il motore gestisce senza API
PERMESSI_SENZA_API = {"activeTab", "background", "unlimitedStorage", "declarativeNetRequestFeedback",
                      "declarativeNetRequestWithHostAccess", "webRequestBlocking", "webRequestAuthProvider",
                      "clipboardRead", "clipboardWrite", "geolocation", "identity.email", "downloads.open",
                      "downloads.ui", "favicon", "system.cpu", "system.memory", "system.storage", "system.display"}
# Chiavi del manifest che RooTitanium non sa usare (l'estensione si carica, ma quella parte non c'è)
CHIAVI_NON_SUPPORTATE = {
    "side_panel": "pannello laterale (sidePanel) non disponibile",
    "chrome_url_overrides": "sostituzione di nuova scheda/cronologia/segnalibri non supportata",
    "devtools_page": "pagine DevTools non disponibili",
    # "omnibox": supportata dalla patch 0323 (parola chiave nella barra, senza suggerimenti)
    "options_ui": "pagina opzioni: RooTitanium non ha un punto da cui aprirla (solo il pannello dell'icona)",
    "options_page": "pagina opzioni: RooTitanium non ha un punto da cui aprirla (solo il pannello dell'icona)",
    "chrome_settings_overrides": "sostituzione motore di ricerca/home non supportata",
    "tts_engine": "motore di sintesi vocale non supportato",
    "input_components": "metodi di input non supportati",
    "file_browser_handlers": "solo ChromeOS",
}

def scarica_crx(ext_id):
    url = ("https://clients2.google.com/service/update2/crx?response=redirect"
           f"&prodversion={CHROME_VER}&acceptformat=crx2,crx3&x=id%3D{ext_id}%26uc")
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    return urllib.request.urlopen(req, timeout=60).read()

def crx_a_zip(dati):
    """toglie l'intestazione CRX2/CRX3 (come main.cpp di RooTitanium)"""
    if dati[:4] != b"Cr24":
        return dati
    ver = struct.unpack("<I", dati[4:8])[0]
    if ver == 3:
        hl = struct.unpack("<I", dati[8:12])[0]
        return dati[12 + hl:]
    pk, sl = struct.unpack("<II", dati[8:16])
    return dati[16 + pk + sl:]

def apri(sorgente):
    """dict nome_file -> bytes"""
    if os.path.isdir(sorgente):
        out = {}
        for root, _, files in os.walk(sorgente):
            for f in files:
                p = os.path.join(root, f)
                out[os.path.relpath(p, sorgente)] = open(p, "rb").read()
        return out
    if os.path.isfile(sorgente):
        dati = open(sorgente, "rb").read()
    elif re.fullmatch(r"[a-p]{32}", sorgente):
        dati = scarica_crx(sorgente)
    else:
        sys.exit(f"non riconosciuto: {sorgente}")
    z = zipfile.ZipFile(io.BytesIO(crx_a_zip(dati)))
    return {n: z.read(n) for n in z.namelist() if not n.endswith("/")}

def stato(percorso):
    """stato di chrome.<percorso> nel motore: ok | manca-namespace | manca-membro | senza-implementazione"""
    if percorso in SEMPRE_OK:
        return "ok", None
    v = MAPPA.get(percorso)
    if v:
        return v["stato"], v
    parti = percorso.split(".")
    # risale al primo antenato noto
    for i in range(len(parti) - 1, 0, -1):
        antenato = ".".join(parti[:i])
        a = MAPPA.get(antenato)
        if a:
            if a["tipo"] in ("function", "event", "property"):
                return "ok", a   # es. tabs.onUpdated.addListener, runtime.lastError.message
            return "manca-membro", None
    return "manca-namespace", None

# «chrome.» / «browser.» non preceduti da un punto o da un identificatore
# (esclude google.chrome.com, this.browser.version…)
# un membro «onQualcosa» è un evento: registrarlo su un namespace assente
# lancia TypeError e, se succede all'avvio, il service worker non si riprende
EVENTO = re.compile(r"(^|\.)on[A-Z]\w*$")
USO = re.compile(r"(?<![\w$.])(?:chrome|browser)\s*\.\s*([a-zA-Z_]\w*(?:\s*\.\s*[a-zA-Z_]\w*){0,3})")

def solo_codice(testo):
    """toglie commenti, stringhe, template ed espressioni regolari (lessico JS
    approssimato: basta a non contare i tipi JSDoc e gli URL come chiamate).
    Due trappole del codice minificato, tutto su una riga: un apice dentro
    /["']/ preso per una stringa, e i template annidati `…${ `…` }…`; sbagliarli
    fa sparire il resto del file. Il codice dentro ${ } resta (può chiamare API)."""
    out, i, n = [], 0, len(testo)
    prima = ""            # ultimo carattere significativo emesso
    pila = []             # per ogni ${ aperto: profondità delle graffe
    while i < n:
        c = testo[i]
        if c == "/" and i + 1 < n and testo[i + 1] == "/":
            j = testo.find("\n", i)
            i = n if j < 0 else j
        elif c == "/" and i + 1 < n and testo[i + 1] == "*":
            j = testo.find("*/", i + 2)
            i = n if j < 0 else j + 2
            out.append(" ")
        elif c == "/" and (prima == "" or prima in "(,=:[!&|?{};+-*%<>~^"):
            j, classe = i + 1, False
            while j < n and testo[j] != "\n":
                if testo[j] == "\\": j += 2; continue
                if testo[j] == "[": classe = True
                elif testo[j] == "]": classe = False
                elif testo[j] == "/" and not classe: break
                j += 1
            while j + 1 < n and testo[j + 1].isalpha(): j += 1   # flag g, i, m…
            out.append('""'); prima = '"'
            i = j + 1
        elif c in "'\"":
            j = i + 1
            while j < n and testo[j] != c and testo[j] != "\n":
                if testo[j] == "\\": j += 1
                j += 1
            out.append('""'); prima = '"'
            i = j + 1
        elif c == "`" or (c == "}" and pila and pila[-1] == 0):
            # parte (o riprende dopo ${…}) un template: testo fino a ` o ${
            if c == "}": pila.pop()
            j = i + 1
            while j < n:
                if testo[j] == "\\": j += 2; continue
                if testo[j] == "`": break
                if testo[j] == "$" and j + 1 < n and testo[j + 1] == "{":
                    pila.append(0); j += 1; break
                j += 1
            out.append('""' if (j >= n or testo[j] == "`") else '"" + ('); prima = "("
            i = j + 1
        else:
            if pila:
                if c == "{": pila[-1] += 1
                elif c == "}": pila[-1] -= 1
            out.append(c)
            if not c.isspace(): prima = c
            i += 1
    return "".join(out)

def usi_api(file_js):
    """percorso API -> {file: conteggio}"""
    usi = defaultdict(lambda: defaultdict(int))
    for nome, dati in file_js.items():
        testo = solo_codice(dati.decode("utf-8", "replace"))
        for m in USO.finditer(testo):
            p = re.sub(r"\s+", "", m.group(1))
            if p.split(".")[0] not in RADICI_CHROME:
                continue
            # taglia i metodi degli eventi e le proprietà generiche
            p = re.sub(r"\.(addListener|removeListener|hasListener|hasListeners|call|apply|bind|then|catch)$", "", p)
            usi[p][nome] += 1
        # accessi indiretti: «<qualcosa>.<namespace>.<membro>» con namespace
        # mancante nel motore e membro vero di quell'API
        for ns, membri in INDIRETTI.items():
            for m in re.finditer(r"(?<!chrome)(?<!browser)\.\s*" + re.escape(ns) + r"\s*\.\s*(" + membri + r")\b", testo):
                usi[f"{ns}.{m.group(1)}"][nome + " (indiretto)"] += 1
    return usi

def _indiretti():
    out = {}
    for ns, membri in MEMBRI_CHROME.items():
        if "." in ns or ns in NS_AMBIGUI or not membri:
            continue
        if MAPPA.get(ns):            # namespace presente nel motore: niente rumore
            continue
        out[ns] = "|".join(re.escape(m) for m in membri)
    return out
INDIRETTI = _indiretti()

def file_di_avvio(manifest, files):
    bg = manifest.get("background", {})
    avvio = set()
    if "service_worker" in bg:
        avvio.add(bg["service_worker"].lstrip("/"))
    for s in bg.get("scripts", []):
        avvio.add(s.lstrip("/"))
    # importScripts / import statici del worker, un livello
    for f in list(avvio):
        testo = files.get(f, b"").decode("utf-8", "replace")
        for m in re.finditer(r"""(?:importScripts\(|import\s[^'"]*?from\s*|import\s*)['"]([^'"]+\.m?js)['"]""", testo):
            dip = os.path.normpath(os.path.join(os.path.dirname(f), m.group(1))).lstrip("./")
            avvio.add(dip)
    return avvio

def messaggio_locale(manifest, files, chiave):
    """risolve __MSG_x__ con la lingua predefinita"""
    m = re.fullmatch(r"__MSG_(\w+)__", chiave or "")
    if not m:
        return chiave
    loc = manifest.get("default_locale", "en")
    try:
        msgs = json.loads(files[f"_locales/{loc}/messages.json"].decode("utf-8-sig"))
        for k, v in msgs.items():
            if k.lower() == m.group(1).lower():
                return v["message"]
    except Exception:
        pass
    return chiave

def analizza(sorgente):
    files = apri(sorgente)
    if "manifest.json" not in files:
        print(f"== {sorgente}: manifest.json assente"); return
    man = json.loads(files["manifest.json"].decode("utf-8-sig"))
    nome = messaggio_locale(man, files, man.get("name"))
    print(f"\n== {nome} {man.get('version', '')} ({sorgente})")
    problemi = []

    mv = man.get("manifest_version")
    if mv != 3:
        problemi.append(("BLOCCANTE", f"Manifest V{mv}: il motore carica solo MV3, l'estensione non parte affatto"))

    perm = list(man.get("permissions", [])) + list(man.get("optional_permissions", []))
    for p in perm:
        if not isinstance(p, str) or p in PERMESSI_SENZA_API or "://" in p or p == "<all_urls>":
            continue
        ns = p.split(".")[0]
        if stato(p)[0] == "manca-namespace" and stato(ns)[0] == "manca-namespace":
            problemi.append(("permesso", f"«{p}» dichiarato ma l'API chrome.{p} non esiste nel motore"))

    for k, spiega in CHIAVI_NON_SUPPORTATE.items():
        if k in man:
            problemi.append(("manifest", f"{k}: {spiega}"))

    js = {n: d for n, d in files.items() if n.endswith((".js", ".mjs"))}
    avvio = file_di_avvio(man, files)
    usi = usi_api(js)
    per_stato = defaultdict(list)
    for percorso, dove in sorted(usi.items()):
        st, _ = stato(percorso)
        if st != "ok":
            per_stato[st].append((percorso, dove))

    # un namespace mancante usato nei file di avvio = worker morto all'avvio (quasi sempre)
    ns_mancanti = defaultdict(lambda: defaultdict(int))
    for percorso, dove in per_stato["manca-namespace"]:
        ns = percorso.split(".")[0]
        for f, n in dove.items():
            ns_mancanti[ns][f] += n
    for ns, dove in sorted(ns_mancanti.items(), key=lambda x: -sum(x[1].values())):
        all_avvio = sorted(f for f in dove if f.replace(" (indiretto)", "") in avvio)
        # al caricamento del worker si rompe la REGISTRAZIONE di un evento
        # (chrome.X.onY.addListener in cima al file); una funzione mancante
        # fallisce solo quando viene chiamata, e spesso il codice controlla prima
        eventi_avvio = any(EVENTO.search(p) and any(f.replace(" (indiretto)", "") in avvio for f in d)
                           for p, d in per_stato["manca-namespace"] if p.split(".")[0] == ns)
        grav = "GRAVE" if eventi_avvio else ("worker" if all_avvio else "manca")
        if ns in RIPIEGO_MV2:
            grav = "minore"
        usi_ns = sorted({p for p, _ in per_stato["manca-namespace"] if p.split(".")[0] == ns})
        dettaglio = ", ".join(usi_ns[:6]) + (" …" if len(usi_ns) > 6 else "")
        dove_txt = ("nel service worker (" + ", ".join(all_avvio[:2]) + ")") if all_avvio else \
                   ("in " + ", ".join(sorted(dove)[:2]))
        problemi.append((grav, f"chrome.{ns} non esiste — {sum(dove.values())} usi {dove_txt}: {dettaglio}"))
    for st, etichetta in (("manca-membro", "membro mancante"), ("senza-implementazione", "esposta ma non implementata")):
        for percorso, dove in per_stato[st]:
            in_avvio = any(f.replace(" (indiretto)", "") in avvio for f in dove)
            problemi.append(("GRAVE" if (in_avvio and st == "manca-membro" and EVENTO.search(percorso)) else "minore",
                             f"chrome.{percorso}: {etichetta} ({sum(dove.values())} usi"
                             f"{', nel service worker' if in_avvio else ''})"))

    ordine = {"BLOCCANTE": 0, "GRAVE": 1, "worker": 2, "manca": 3, "permesso": 4, "manifest": 5, "minore": 6}
    problemi.sort(key=lambda x: ordine.get(x[0], 9))
    if not problemi:
        print("   nessun problema trovato: dovrebbe funzionare")
    for g, t in problemi:
        print(f"   [{g}] {t}")
    n_grav = sum(1 for g, _ in problemi if g in ("BLOCCANTE", "GRAVE"))
    print(f"   → verdetto: " + ("NON parte" if any(g == "BLOCCANTE" for g, _ in problemi)
                               else "probabilmente rotta all'avvio" if n_grav
                               else "parte, con funzioni mancanti" if problemi else "compatibile"))
    return problemi

if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__ if __doc__ else "uso: analizza.py <ID|crx|zip|cartella> ...")
    for s in sys.argv[1:]:
        try:
            analizza(s)
        except Exception as e:
            print(f"== {s}: errore {e}")
