// Elenca ricorsivamente chrome.* : per ogni membro "function", "event"
// (oggetto con addListener) oppure "property". Usato dalla sonda (pagina e
// service worker) e dall'analizzatore via CDP. Copyright 2026 RooTitanium, GPL-3.0-or-later.
self.rtDumpApi = function () {
  const out = {};
  const seen = new Set();
  function walk(obj, path, depth) {
    if (!obj || depth > 4 || seen.has(obj)) return;
    seen.add(obj);
    let keys = [];
    try { keys = Object.getOwnPropertyNames(obj); } catch (e) { return; }
    for (const k of keys) {
      let v;
      try { v = obj[k]; } catch (e) { out[path + k] = "errore"; continue; }
      const p = path + k;
      if (typeof v === "function") { out[p] = "function"; continue; }
      if (v && typeof v === "object") {
        if (typeof v.addListener === "function") { out[p] = "event"; continue; }
        if (Array.isArray(v)) { out[p] = "property"; continue; }
        out[p] = "namespace";
        walk(v, p + ".", depth + 1);
        continue;
      }
      out[p] = "property";
    }
  }
  walk(self.chrome, "", 0);
  return out;
};
