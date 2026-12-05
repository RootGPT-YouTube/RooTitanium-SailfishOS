#!/usr/bin/env python3
# Costruisce la mappa delle API di estensione del motore RooTitanium:
#  - ESPOSTE: cosa vede il JavaScript di un'estensione (dump della sonda,
#    api-esposte.json, vedi sonda_dump.py);
#  - IMPLEMENTATE: quali funzioni hanno una classe registrata nel browser
#    (file generated_api_registration.cc del build + DECLARE_EXTENSION_FUNCTION
#    negli header inclusi).
# Una funzione esposta ma non implementata compare in JS e alla chiamata fallisce
# («Access to extension API denied» / nessuna risposta): è il caso più subdolo.
# Uso: mappa_api.py <build-gen-dir> <sorgente-chromium> api-esposte.json > api-motore.json
# Copyright 2026 RooTitanium, GPL-3.0-or-later.
import json, os, re, sys

# Funzioni che vivono nel RENDERER (binding JS di Chromium o nostri hook) e
# quindi non passano dal registro del browser pur funzionando.
RENDERER = {
    "runtime.connect", "runtime.sendMessage", "runtime.getURL", "runtime.getManifest",
    "runtime.getBackgroundPage", "runtime.getPackageDirectoryEntry", "runtime.getContexts",
    "i18n.getMessage", "i18n.getUILanguage", "tabs.connect", "tabs.sendMessage",
    "storage.local.get", "storage.local.set", "storage.local.remove", "storage.local.clear",
    "storage.local.getBytesInUse", "storage.local.getKeys", "storage.local.setAccessLevel",
    "storage.sync.get", "storage.sync.set", "storage.sync.remove", "storage.sync.clear",
    "storage.sync.getBytesInUse", "storage.sync.getKeys", "storage.sync.setAccessLevel",
    "storage.session.get", "storage.session.set", "storage.session.remove", "storage.session.clear",
    "storage.session.getBytesInUse", "storage.session.getKeys", "storage.session.setAccessLevel",
    "storage.managed.get", "storage.managed.getBytesInUse", "storage.managed.getKeys",
    "csi", "loadTimes",  # chrome.csi()/loadTimes(): non sono API di estensione
}
# i metodi delle aree di storage passano dal browser come storage.<metodo>
STORAGE_AREA = re.compile(r"^storage\.(local|sync|session|managed)\.(\w+)$")

PIATTAFORME_NO = ("IS_CHROMEOS", "IS_WIN", "IS_MAC", "IS_ANDROID", "IS_FUCHSIA", "IS_IOS")

def registrate(gen):
    """classi registrate + header inclusi, saltando i blocchi #if di altre piattaforme"""
    classi, headers = set(), []
    for root, _, files in os.walk(gen):
        for f in files:
            if f != "generated_api_registration.cc": continue
            salta = []
            for riga in open(os.path.join(root, f), encoding="utf-8"):
                r = riga.strip()
                if r.startswith("#if"):
                    salta.append(any(p in r for p in PIATTAFORME_NO) and "!" not in r)
                elif r.startswith("#endif"):
                    if salta: salta.pop()
                elif r.startswith("#include"):
                    if not any(salta): headers.append(r.split('"')[1])
                else:
                    m = re.search(r"NewExtensionFunction<(\w+)>", r)
                    if m and not any(salta): classi.add(m.group(1))
    return classi, headers

def nomi_api(classi, headers, src):
    nomi = {}
    pat = re.compile(r"class\s+(\w+)\s*(?:final\s*)?:[^{]*\{(.*?)DECLARE_EXTENSION_FUNCTION\(\s*\"([\w.]+)\"", re.S)
    for h in headers:
        p = os.path.join(src, h)
        if not os.path.exists(p): continue
        testo = open(p, encoding="utf-8", errors="replace").read()
        for m in pat.finditer(testo):
            # il blocco non deve contenere un'altra dichiarazione di classe
            if m.group(1) in classi and "\nclass " not in m.group(2):
                nomi[m.group(3)] = m.group(1)
    return nomi

def main():
    gen, src, esposte_json = sys.argv[1:4]
    classi, headers = registrate(gen)
    impl = nomi_api(classi, headers, src)
    esp = json.load(open(esposte_json))
    tutte = dict(esp.get("page", {}))
    tutte.update(esp.get("worker", {}))
    mappa = {}
    for nome, tipo in sorted(tutte.items()):
        voce = {"tipo": tipo, "worker": nome in esp.get("worker", {})}
        if tipo == "function":
            m = STORAGE_AREA.match(nome)
            if nome in impl or nome in RENDERER or (m and f"storage.{m.group(2)}" in impl):
                voce["stato"] = "ok"
            else:
                voce["stato"] = "senza-implementazione"
        else:
            voce["stato"] = "ok"
        mappa[nome] = voce
    # funzioni implementate ma non esposte (permesso o feature mancante)
    nascoste = sorted(n for n in impl if n not in tutte and not n.split(".")[0].endswith("Private")
                      and not n.split(".")[0].endswith("Internal"))
    json.dump({"api": mappa, "implementate_non_esposte": nascoste,
               "n_implementate": len(impl)}, sys.stdout, indent=1, sort_keys=True)

if __name__ == "__main__":
    main()
