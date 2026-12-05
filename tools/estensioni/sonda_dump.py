#!/usr/bin/env python3
# Legge dalla sonda (tools/estensioni/sonda, accesa nell'app) l'elenco delle
# API chrome.* esposte dal motore, nella pagina dell'estensione e nel suo
# service worker, via DevTools (tunnel: ssh -N -L 9222:localhost:9222 telefono).
# Uso: sonda_dump.py [uscita.json]   Copyright 2026 RooTitanium, GPL-3.0-or-later.
import json, sys, time, urllib.request
from websockets.sync.client import connect

ID = "pkcloohhfpnnnhkaibijpkbbhhmmdila"
BASE = "http://localhost:9222"

class Cdp:
    def __init__(self, url):
        self.w = connect(url, max_size=None, open_timeout=30)
        self.n = 0
    def call(self, method, session=None, timeout=30, **params):
        self.n += 1
        msg = {"id": self.n, "method": method, "params": params}
        if session: msg["sessionId"] = session
        self.w.send(json.dumps(msg))
        end = time.time() + timeout
        while time.time() < end:
            m = json.loads(self.w.recv(timeout=timeout))
            if m.get("id") == self.n:
                if "error" in m: raise RuntimeError(m["error"])
                return m["result"]
        raise TimeoutError(method)
    def eval(self, expr, session=None):
        r = self.call("Runtime.evaluate", session=session, expression=expr,
                      returnByValue=True, awaitPromise=True)
        if "exceptionDetails" in r: raise RuntimeError(r["exceptionDetails"])
        return r["result"].get("value")

def main():
    ver = json.load(urllib.request.urlopen(BASE + "/json/version"))
    b = Cdp(ver["webSocketDebuggerUrl"])
    # pagina della sonda in una scheda esistente (la prima)
    page = [t for t in json.load(urllib.request.urlopen(BASE + "/json")) if t["type"] == "page"][0]
    p = Cdp(page["webSocketDebuggerUrl"])
    p.call("Page.navigate", url=f"chrome-extension://{ID}/sonda.html")
    time.sleep(4)
    out = {"page": p.eval("rtDumpApi()")}
    # service worker: va cercato a livello browser (/json non lo elenca)
    sw = None
    for _ in range(10):
        ts = b.call("Target.getTargets")["targetInfos"]
        sw = next((t for t in ts if t["type"] == "service_worker" and ID in t["url"]), None)
        if sw: break
        time.sleep(1)
    if sw:
        s = b.call("Target.attachToTarget", targetId=sw["targetId"], flatten=True)["sessionId"]
        out["worker"] = b.eval("rtDumpApi()", session=s)
    else:
        print("ATTENZIONE: service worker della sonda non trovato", file=sys.stderr)
    dest = sys.argv[1] if len(sys.argv) > 1 else "api-esposte.json"
    json.dump(out, open(dest, "w"), indent=1, sort_keys=True)
    print(f"{dest}: pagina {len(out['page'])} voci, worker {len(out.get('worker', {}))} voci")

if __name__ == "__main__":
    main()
