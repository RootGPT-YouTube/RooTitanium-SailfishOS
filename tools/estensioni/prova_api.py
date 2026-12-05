#!/usr/bin/env python3
# Prova funzionale di webNavigation e contextMenus dalla sonda (app già lanciata
# con DevTools e tunnel attivo). Copyright 2026 RooTitanium, GPL-3.0-or-later.
import json, sys, time, urllib.request
sys.path.insert(0, __import__("os").path.dirname(__file__))
from verifica import Cdp, sonda_session, js, CDP

ver = json.load(urllib.request.urlopen(CDP + "/json/version"))
b = Cdp(ver["webSocketDebuggerUrl"])
s = sonda_session(b)
# webNavigation: ascolta, naviga una scheda, raccoglie
print(js(b, s, """self.rtEv=[]; for (const n of ['onBeforeNavigate','onCommitted','onDOMContentLoaded','onCompleted'])
  chrome.webNavigation[n].addListener(d=>rtEv.push(n+' '+d.url.slice(0,40)+' tab='+d.tabId+' frame='+d.frameId)); 'in ascolto'"""))
pag = [t for t in b.call("Target.getTargets")["targetInfos"] if t["type"] == "page" and "chrome-extension" not in t["url"]]
ps = b.call("Target.attachToTarget", targetId=pag[0]["targetId"], flatten=True)["sessionId"]
b.call("Page.navigate", ps, url="https://example.com/")
time.sleep(6)
print("\n".join(js(b, s, "rtEv") or ["NESSUN EVENTO"]))
print(js(b, s, "chrome.tabs.query({}).then(t=>Promise.all(t.map(x=>chrome.webNavigation.getAllFrames({tabId:x.id})))).then(r=>JSON.stringify(r).slice(0,300))"))
# contextMenus
print(js(b, s, "chrome.contextMenus.removeAll().then(()=>{chrome.contextMenus.create({id:'rt-prova',title:'Cerca «%s» con RooTitanium',contexts:['selection']}); chrome.contextMenus.create({id:'rt-link',title:'Apri link (prova)',contexts:['link']}); return 'create ok'})"))
print(js(b, s, "new Promise(r=>chrome.contextMenus.create({id:'rt-prova',title:'doppia'},()=>r(chrome.runtime.lastError?chrome.runtime.lastError.message:'nessun errore')))"))
print(js(b, s, "new Promise(r=>chrome.contextMenus.create({title:'senza id'},()=>r(chrome.runtime.lastError?chrome.runtime.lastError.message:'nessun errore')))"))
time.sleep(2)
