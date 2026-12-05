#!/usr/bin/env python3
# Misura il video in riproduzione nella scheda visibile (risoluzione inviata dal
# sito, fotogrammi decodificati/persi, sistema DRM), via DevTools.
# Uso: misura_video.py [secondi]   Copyright 2026 RooTitanium, GPL-3.0-or-later.
import json, sys, time, urllib.request
from websockets.sync.client import connect
SEC = float(sys.argv[1]) if len(sys.argv) > 1 else 10
pages = [t for t in json.load(urllib.request.urlopen("http://localhost:9222/json")) if t["type"] == "page"]
JS = """(()=>{const vs=[...document.querySelectorAll('video')].filter(v=>v.videoWidth>0);
if(!vs.length) return null; const v=vs.sort((a,b)=>b.videoWidth-a.videoWidth)[0]; const q=v.getVideoPlaybackQuality();
return {w:v.videoWidth,h:v.videoHeight,schermo:[v.clientWidth,v.clientHeight],t:v.currentTime,pausa:v.paused,
dec:q.totalVideoFrames,persi:q.droppedVideoFrames,drm:!!v.mediaKeys,dpr:devicePixelRatio,scr:[screen.width,screen.height]}})()"""
for p in pages:
    w = connect(p["webSocketDebuggerUrl"], max_size=None)
    def ev():
        w.send(json.dumps({"id": 1, "method": "Runtime.evaluate", "params": {"expression": JS, "returnByValue": True}}))
        while True:
            m = json.loads(w.recv(timeout=20))
            if m.get("id") == 1: return m["result"]["result"].get("value")
    a = ev()
    if not a: continue
    time.sleep(SEC); b = ev()
    print(p["url"][:70])
    print(f"  risoluzione inviata dal sito: {b['w']}x{b['h']}  (riquadro sullo schermo {b['schermo'][0]}x{b['schermo'][1]} px CSS)")
    print(f"  DRM attivo: {'sì' if b['drm'] else 'no'}  devicePixelRatio visto dal sito: {b['dpr']}  schermo: {b['scr']}")
    d, p_ = b['dec'] - a['dec'], b['persi'] - a['persi']
    print(f"  in {SEC:.0f} s: {d} fotogrammi decodificati ({d/SEC:.1f}/s), {p_} persi; in pausa: {b['pausa']}")
