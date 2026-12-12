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
# Funzioni che funzionano ma che il registro generato non mostra: registrate a mano, nel
# renderer o con una risposta voluta. Prima stavano a mano in api-motore.json e si perdevano a
# ogni rigenerazione (la mappa viene riscritta da zero).
NOTE = {
    "commands.getAll": "registrata a mano in extensions_browser_client_qt.cpp (0321)",
    "extension.getViews": "nel renderer, ExtensionHooksDelegate (0318)",
    "notifications.create": "implementata dalla 0318 (verificata dal vivo)",
    "runtime.connectNative": "risponde «host not found» come Chrome senza l'app (0321)",
    "runtime.sendNativeMessage": "risponde «host not found» come Chrome senza l'app (0321)",
    "dom.openOrClosedShadowRoot": "nel renderer, DOMHooksDelegate (0325)",
    "identity.getRedirectURL": "nel renderer, identity_custom_bindings.js di Chrome (0326)",
    "i18n.detectLanguage": "nel renderer, I18nHooksDelegate con CLD3 (riacceso dalla 0327)",
    # declarativeContent (0324): le regole passano da events.addRules/getRules/removeRules,
    # registrate da extensions/browser e non dal registro generato di QtWebEngine
    "declarativeContent.onPageChanged.addRules": "events.addRules del registro di base (0324)",
    "declarativeContent.onPageChanged.getRules": "events.getRules del registro di base (0324)",
    "declarativeContent.onPageChanged.removeRules": "events.removeRules del registro di base (0324)",
}
# costruttori delle regole declarative, creati nel renderer (binding nativi)
COSTRUTTORI = re.compile(r"^declarativeContent\.(PageStateMatcher|RequestContentScript|SetIcon|ShowAction|ShowPageAction)$")
# chrome.privacy: ogni impostazione è un types.ChromeSetting le cui get/set/clear passano dal
# browser come types.ChromeSetting.<metodo>, registrate a mano (0325)
CHROME_SETTING = re.compile(r"^privacy\.\w+\.\w+\.(get|set|clear)$")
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
    """nome dell'API → classe, per le classi registrate. Per ogni DECLARE_EXTENSION_FUNCTION
    vale la classe dichiarata più vicina prima della macro (la vecchia regex prendeva la prima
    classe del file, e un header con una classe interna, es. cookies_api.h, la confondeva)."""
    nomi = {}
    cls = re.compile(r"^\s*class\s+(?:\w+_EXPORT\s+)?(\w+)\s*(?:final\s*)?:", re.M)
    dec = re.compile(r"DECLARE_EXTENSION_FUNCTION\(\s*\"([\w.]+)\"")
    macro = re.compile(r"\(\s*(\w+Function)\s*,\s*\"([\w.]+)\"")
    for h in headers:
        p = os.path.join(src, h)
        if not os.path.exists(p): continue
        testo = open(p, encoding="utf-8", errors="replace").read()
        inizi = [(m.start(), m.group(1)) for m in cls.finditer(testo)]
        for d in dec.finditer(testo):
            prima = [c for pos, c in inizi if pos < d.start()]
            if prima and prima[-1] in classi:
                nomi[d.group(1)] = prima[-1]
        # classi dichiarate con una macro nostra: MACRO(Classe, "nome.api", ISTOGRAMMA) (0326)
        for m in macro.finditer(testo):
            if m.group(1) in classi:
                nomi[m.group(2)] = m.group(1)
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
            elif nome in NOTE:
                voce["stato"], voce["nota"] = "ok", NOTE[nome]
            elif COSTRUTTORI.match(nome):
                voce["stato"], voce["nota"] = "ok", "costruttore nel renderer (0324)"
            elif CHROME_SETTING.match(nome):
                voce["stato"], voce["nota"] = "ok", "types.ChromeSetting, registrata a mano (0325)"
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
