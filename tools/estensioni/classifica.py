#!/usr/bin/env python3
# Classifica delle API mancanti: analizza molte estensioni (analizza.py) e conta
# quante ne blocca ciascuna API assente. Serve a scegliere cosa portare nel
# motore per primo. Uso: classifica.py <ID|crx|zip|cartella> ...
# Copyright 2026 RooTitanium, GPL-3.0-or-later.
import contextlib, io, re, sys
from collections import defaultdict
sys.path.insert(0, __import__("os").path.dirname(__file__))
import analizza

blocca, verdetti = defaultdict(set), {}
for s in sys.argv[1:]:
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            prob = analizza.analizza(s) or []
    except Exception as e:
        verdetti[s] = f"errore: {e}"; continue
    nome = re.search(r"== (.*?) \(", buf.getvalue())
    nome = nome.group(1) if nome else s
    verdetti[nome] = buf.getvalue().strip().splitlines()[-1].split("verdetto: ")[-1]
    for grav, testo in prob:
        if grav in ("GRAVE", "BLOCCANTE"):
            m = re.match(r"chrome\.([\w]+)", testo)
            blocca["Manifest V2" if grav == "BLOCCANTE" else (m.group(1) if m else testo[:40])].add(nome)
print("Verdetti:")
for n, v in sorted(verdetti.items()):
    print(f"  {n}: {v}")
print("\nAPI mancanti, per numero di estensioni che rompono all'avvio:")
for api, est in sorted(blocca.items(), key=lambda x: -len(x[1])):
    print(f"  {len(est):2d}  {api:22s} {', '.join(sorted(est))[:150]}")
