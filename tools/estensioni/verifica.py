#!/usr/bin/env python3
# Verifica DAL VIVO di estensioni di Chrome in RooTitanium, sul telefono.
#
# Complemento di analizza.py (statico): qui si guarda cosa succede davvero
# all'avvio del service worker. Per ogni estensione:
#   - la si spegne e riaccende con chrome.management.setEnabled (dalla sonda),
#     con DevTools già agganciato in auto-attach: il nuovo worker parte fermo,
#     si accendono Runtime/Log e solo allora lo si lascia correre, così nessuna
#     eccezione dell'avvio va persa;
#   - si raccolgono eccezioni non gestite, console.error e la sorte del worker
#     (vivo o morto dopo qualche secondo).
#
# Requisiti: sonda installata e accesa (tools/estensioni/sonda, vedi README),
# app NON in esecuzione (lo script la lancia), ssh senza password al telefono.
#
# Uso:
#   verifica.py --telefono utente@indirizzo-del-telefono <ID Web Store|crx|zip|cartella> ...
#   verifica.py --telefono ... --pulisci     (toglie le estensioni di prova)
# Copyright 2026 RooTitanium, GPL-3.0-or-later.
import argparse, base64, hashlib, io, json, os, shutil, sqlite3, subprocess, sys, tempfile, time, urllib.request, zipfile

QUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, QUI)
import analizza  # noqa: E402  (apri(), messaggio_locale())

SONDA = "pkcloohhfpnnnhkaibijpkbbhhmmdila"
PREFISSO = "rt-prova-"                      # cartelle delle estensioni di prova sul telefono
DB = ".local/share/harbour-rootitanium/QML/OfflineStorage/Databases"
CDP = "http://localhost:9222"

def sh(tel, cmd, check=True):
    r = subprocess.run(["ssh", "-o", "BatchMode=yes", tel, cmd], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"ssh: {cmd[:80]}… → {r.stderr.strip()}")
    return r.stdout

def ferma_app(tel):
    # per identità del binario: il nome del processo è forgiato (vedi memorie)
    sh(tel, 'for p in /proc/[0-9]*; do e=$(readlink $p/exe 2>/dev/null); case "$e" in '
            '*webengine-smoke*|*QtWebEngineProcess*) kill ${p#/proc/};; esac; done; sleep 3', check=False)

def chiave_e_id():
    """chiave pubblica nuova (base64 DER) e ID di Chrome che ne deriva"""
    priv = subprocess.run(["openssl", "genrsa", "2048"], capture_output=True, check=True).stdout
    der = subprocess.run(["openssl", "rsa", "-pubout", "-outform", "DER"], input=priv,
                         capture_output=True, check=True).stdout
    ext_id = hashlib.sha256(der).hexdigest()[:32].translate(str.maketrans("0123456789abcdef", "abcdefghijklmnop"))
    return base64.b64encode(der).decode(), ext_id

def prepara(sorgente, dest_root):
    files = analizza.apri(sorgente)
    man = json.loads(files["manifest.json"].decode("utf-8-sig"))
    nome = analizza.messaggio_locale(man, files, man.get("name"))
    if "key" in man:   # la chiave del Web Store c'è di rado; se c'è, l'ID è quello
        der = base64.b64decode(man["key"])
        ext_id = hashlib.sha256(der).hexdigest()[:32].translate(str.maketrans("0123456789abcdef", "abcdefghijklmnop"))
    else:
        man["key"], ext_id = chiave_e_id()
        files["manifest.json"] = json.dumps(man, indent=1).encode()
    d = os.path.join(dest_root, PREFISSO + ext_id)
    for n, b in files.items():
        if n.startswith("_metadata/"):   # firma del Web Store: con la chiave cambiata non vale più
            continue
        p = os.path.join(d, n)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "wb").write(b)
    return ext_id, nome, d

def ext_on(tel, aggiungi=(), togli=()):
    """modifica la kv «ext_on» del QML ad app ferma (sqlite3 non c'è sul telefono)"""
    nomi = sh(tel, f"ls {DB}/*.sqlite").split()
    tmp = tempfile.mkdtemp()
    for remoto in nomi:
        loc = os.path.join(tmp, "kv.sqlite")
        subprocess.run(["scp", "-q", f"{tel}:{remoto}", loc], check=True)
        c = sqlite3.connect(loc)
        riga = c.execute("select v from kv where k='ext_on'").fetchone()
        if riga is None:
            continue
        v = [x for x in json.loads(riga[0]) if x not in togli]
        v = sorted(set(v) | set(aggiungi))
        c.execute("update kv set v=? where k='ext_on'", (json.dumps(v),))
        c.commit(); c.close()
        subprocess.run(["scp", "-q", loc, f"{tel}:{remoto}"], check=True)
    shutil.rmtree(tmp)

def lancia_app(tel):
    cmd = ('set -a; eval "$(systemctl --user show-environment)"; set +a; '
           'export QTWEBENGINE_REMOTE_DEBUGGING=9222; cd /home/rootitanium; exec /usr/bin/harbour-rootitanium')
    app = subprocess.Popen(["ssh", "-o", "ServerAliveInterval=30", tel, cmd],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    tunnel = subprocess.Popen(["ssh", "-N", "-L", "9222:localhost:9222", tel],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(60):
        try:
            urllib.request.urlopen(CDP + "/json/version", timeout=2); break
        except Exception:
            time.sleep(1)
    time.sleep(8)          # estensioni caricate e accese dal QML
    return app, tunnel

class Cdp:
    def __init__(self, url):
        from websockets.sync.client import connect
        self.w = connect(url, max_size=None, open_timeout=30)
        self.n = 0
        self.eventi = []
    def send(self, method, session=None, **params):
        self.n += 1
        m = {"id": self.n, "method": method, "params": params}
        if session: m["sessionId"] = session
        self.w.send(json.dumps(m))
        return self.n
    def attendi(self, mid, timeout=20):
        end = time.time() + timeout
        while time.time() < end:
            try: m = json.loads(self.w.recv(timeout=0.5))
            except TimeoutError: continue
            if m.get("id") == mid:
                return m
            self.eventi.append(m)
        raise TimeoutError(mid)
    def call(self, method, session=None, **params):
        r = self.attendi(self.send(method, session, **params))
        if "error" in r: raise RuntimeError(r["error"])
        return r["result"]
    def pompa(self, secondi):
        end = time.time() + secondi
        while time.time() < end:
            try: self.eventi.append(json.loads(self.w.recv(timeout=0.5)))
            except TimeoutError: pass

def sonda_session(b):
    """sessione sul service worker della sonda (da cui si chiama chrome.management).
    Se il worker dorme lo sveglia aprendo la pagina della sonda nella prima scheda
    e poi RIPORTA la scheda alla pagina di prima: senza, la scheda dell'utente
    restava sulla sonda (successo il 5 dic durante una prova a mano)."""
    ripristina = None
    try:
        for _ in range(15):
            ts = b.call("Target.getTargets")["targetInfos"]
            t = next((t for t in ts if t["type"] == "service_worker" and SONDA in t["url"]), None)
            if t:
                return b.call("Target.attachToTarget", targetId=t["targetId"], flatten=True)["sessionId"]
            pagine = [t for t in ts if t["type"] == "page"]
            if pagine and ripristina is None:
                s = b.call("Target.attachToTarget", targetId=pagine[0]["targetId"], flatten=True)["sessionId"]
                h = b.call("Page.getNavigationHistory", s)
                ripristina = (s, h["entries"][h["currentIndex"]]["id"])
                b.call("Page.navigate", s, url=f"chrome-extension://{SONDA}/sonda.html")
            time.sleep(2)
        raise RuntimeError("sonda non trovata: è installata e accesa?")
    finally:
        if ripristina:
            try:
                b.call("Page.navigateToHistoryEntry", ripristina[0], entryId=ripristina[1])
            except Exception:
                pass

def js(b, session, espr):
    r = b.call("Runtime.evaluate", session, expression=espr, returnByValue=True, awaitPromise=True)
    if "exceptionDetails" in r:
        return "ECCEZIONE " + json.dumps(r["exceptionDetails"])[:300]
    return r["result"].get("value")

def verifica_una(b, sonda, ext_id, secondi=10):
    b.eventi = []
    # auto-attach: ogni nuovo target parte FERMO finché non diciamo noi
    b.call("Target.setAutoAttach", autoAttach=True, waitForDebuggerOnStart=True, flatten=True)
    stato = js(b, sonda, f"chrome.management.get('{ext_id}').then(e=>JSON.stringify({{n:e.name,on:e.enabled}})).catch(e=>'ERR '+e.message)")
    if not stato or stato.startswith("ERR"):
        b.call("Target.setAutoAttach", autoAttach=False, waitForDebuggerOnStart=False, flatten=True)
        return {"caricata": False, "dettaglio": stato}
    js(b, sonda, f"chrome.management.setEnabled('{ext_id}', false)")
    time.sleep(1)
    js(b, sonda, f"chrome.management.setEnabled('{ext_id}', true)")
    # sblocca i target nuovi dell'estensione dopo aver acceso Runtime e Log
    fine = time.time() + secondi
    sessioni, viste = {}, set()
    while time.time() < fine:
        b.pompa(0.5)
        for m in list(b.eventi):
            if m.get("method") == "Target.attachedToTarget" and id(m) not in viste:
                viste.add(id(m))
                info, s = m["params"]["targetInfo"], m["params"]["sessionId"]
                if ext_id in info.get("url", ""):
                    sessioni[s] = info
                    for metodo in ("Runtime.enable", "Log.enable"):
                        b.send(metodo, s)
                b.send("Runtime.runIfWaitingForDebugger", s)
    b.call("Target.setAutoAttach", autoAttach=False, waitForDebuggerOnStart=False, flatten=True)
    errori = []
    for m in b.eventi:
        s, meth, p = m.get("sessionId"), m.get("method", ""), m.get("params", {})
        if s not in sessioni:
            continue
        if meth == "Runtime.exceptionThrown":
            d = p["exceptionDetails"]
            testo = d.get("exception", {}).get("description") or d.get("text", "")
            errori.append(("eccezione", testo.split("\n")[0][:300],
                           f"{d.get('url', '').split('/')[-1]}:{d.get('lineNumber', '?')}"))
        elif meth == "Runtime.consoleAPICalled" and p.get("type") in ("error", "assert"):
            a = " ".join(str(x.get("value", x.get("description", "")))[:200] for x in p.get("args", []))
            errori.append(("console.error", a[:300], ""))
        elif meth == "Log.entryAdded" and p["entry"]["level"] == "error":
            errori.append(("log", p["entry"]["text"][:300], p["entry"].get("url", "").split("/")[-1]))
    vivi = [t for t in b.call("Target.getTargets")["targetInfos"]
            if t["type"] == "service_worker" and ext_id in t["url"]]
    return {"caricata": True, "nome": json.loads(stato)["n"], "worker_vivo": bool(vivi),
            "target_visti": [i["type"] for i in sessioni.values()], "errori": errori}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--telefono", required=True)
    ap.add_argument("--pulisci", action="store_true")
    ap.add_argument("--secondi", type=int, default=10)
    ap.add_argument("sorgenti", nargs="*")
    a = ap.parse_args()
    tel = a.telefono

    if a.pulisci:
        ferma_app(tel)
        dirs = sh(tel, f"ls -d ~/.rootitanium/Extensions/{PREFISSO}* 2>/dev/null", check=False).split()
        ids = [os.path.basename(d)[len(PREFISSO):] for d in dirs]
        ext_on(tel, togli=ids)
        if dirs:
            sh(tel, "rm -r " + " ".join(dirs))
        print(f"tolte {len(dirs)} estensioni di prova")
        return

    tmp = tempfile.mkdtemp()
    prove = [prepara(s, tmp) for s in a.sorgenti]
    ferma_app(tel)
    for ext_id, nome, d in prove:
        subprocess.run(["scp", "-qr", d, f"{tel}:.rootitanium/Extensions/"], check=True)
        print(f"copiata {nome} → {ext_id}")
    shutil.rmtree(tmp)
    # la sonda (chrome.management per riavviare le estensioni) va con le prove:
    # stessa cartella con prefisso, così --pulisci toglie anche lei
    subprocess.run(["ssh", tel, f"mkdir -p .rootitanium/Extensions/{PREFISSO}{SONDA}"], check=True)
    subprocess.run(["scp", "-q"] + [os.path.join(QUI, "sonda", f) for f in os.listdir(os.path.join(QUI, "sonda"))]
                   + [f"{tel}:.rootitanium/Extensions/{PREFISSO}{SONDA}/"], check=True)
    ext_on(tel, aggiungi=[p[0] for p in prove] + [SONDA])
    app, tunnel = lancia_app(tel)
    try:
        ver = json.load(urllib.request.urlopen(CDP + "/json/version"))
        b = Cdp(ver["webSocketDebuggerUrl"])
        sonda = sonda_session(b)
        for ext_id, nome, _ in prove:
            r = verifica_una(b, sonda, ext_id, a.secondi)
            print(f"\n== {nome} ({ext_id})")
            if not r["caricata"]:
                print(f"   NON caricata dal motore: {r['dettaglio']}"); continue
            print(f"   service worker: {'vivo' if r['worker_vivo'] else 'MORTO o mai partito'}"
                  f"; target visti all'avvio: {', '.join(r['target_visti']) or 'nessuno'}")
            if not r["errori"]:
                print("   nessun errore all'avvio")
            for tipo, testo, dove in r["errori"][:25]:
                print(f"   [{tipo}] {testo}" + (f"  ({dove})" if dove else ""))
    finally:
        ferma_app(tel)
        app.terminate(); tunnel.terminate()

if __name__ == "__main__":
    main()
