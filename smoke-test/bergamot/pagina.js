// RooTitanium — «Traduci pagina», parte che gira DENTRO la pagina (iniettata da test.qml
// con runJavaScript, insieme a lingua.js). Definisce window.__rtTrLib.
//
// Si traduce un BLOCCO alla volta (paragrafo, voce di elenco, titolo…) col motore in
// modalità HTML: tradurre i nodi di testo uno per uno spezzava le frasi ai link e ai
// grassetti («Sailfish OS» in grassetto da solo → «Os di pesce vela»).
// Al motore va un HTML ridotto all'osso: solo il nome del tag e un numero
// (<a data-rt="7">…</a>), niente attributi. Al ritorno gli elementi ORIGINALI vengono
// rimessi al loro posto (stessi nodi: link, ascoltatori, stato dei framework restano),
// cambiano solo i nodi di testo. Ripristino = ridare a ogni elemento toccato i figli
// che aveva prima.
(function () {
'use strict';
var SKIP = {SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, CODE:1, PRE:1, KBD:1, SAMP:1, SVG:1,
            MATH:1, SELECT:1, OPTION:1, TEMPLATE:1, IFRAME:1, CANVAS:1, INPUT:1, BUTTON:0,
            VIDEO:1, AUDIO:1, OBJECT:1, EMBED:1};
// tag inline che il motore conosce: il nome aiuta a tenere il tag sulla parola giusta
var NOTI = {A:1, B:1, I:1, U:1, S:1, EM:1, STRONG:1, SMALL:1, SUB:1, SUP:1, MARK:1, ABBR:1,
            CITE:1, DFN:1, Q:1, TIME:1, SPAN:1, LABEL:1, BDI:1, BDO:1, INS:1, DEL:1, FONT:1,
            BUTTON:1};
var LETTERA = /\p{L}/u;
// Nomi propri: parole con la maiuscola A METÀ FRASE che tornano più volte nella pagina
// (Sailfish, Jolla, Android…), più quelle del titolo. Nei blocchi BREVI (titoli, voci
// d'indice, menù) il modello senza contesto li traduce («Sailfish OS SDK» → «Vela pesce
// OS SDK»): lì ogni nome diventa un numero, che il modello copia sempre, e al ritorno
// torna il nome. Nelle frasi lunghe no: il modello se la cava da solo e il numero
// peggiorerebbe la grammatica (misurato sul PC il 29 nov).
var CORTO = 60;
var NON_NOMI = ('January February March April May June July August September October November December ' +
    'Monday Tuesday Wednesday Thursday Friday Saturday Sunday English Italian French German Spanish ' +
    'Portuguese Russian Chinese Japanese Korean Arabic Dutch Polish Swedish Finnish Norwegian Danish ' +
    'Greek Turkish Hindi Ukrainian Czech Hungarian Romanian American European African Asian British ' +
    'Christian Catholic Muslim Jewish Internet Web The This That These Those It He She They We You ' +
    'His Her Their Our Its And But Or If In On At For With From By To Of As An').split(' ');

function vietato(e) {
    if (e.nodeType !== 1) return false;
    if (SKIP[e.tagName.toUpperCase()]) return true;
    if (e.isContentEditable) return true;
    if (e.getAttribute('translate') === 'no' || e.classList.contains('notranslate')) return true;
    return false;
}
var dispCache = new WeakMap();
function display(e) {
    var d = dispCache.get(e);
    if (d === undefined) { d = getComputedStyle(e).display; dispCache.set(e, d); }
    return d;
}
function eBlocco(e) {
    var d = display(e);
    return !(d.indexOf('inline') === 0 || d === 'contents' || d === 'ruby' || d === 'none');
}
function bloccoDi(n) {
    for (var e = n.parentElement; e; e = e.parentElement) if (eBlocco(e)) return e;
    return document.body;
}

function lib() {
    var S = {units: [], src: [], elems: [], par: [], saved: new Map(), nomiRe: null, sent: {}, sentRe: null, corto: false};

    // HTML ridotto del contenuto di un blocco. Gli elementi che non vanno tradotti, e i
    // blocchi annidati (tradotti per conto loro), diventano un segnaposto vuoto.
    function ser(el, unitSet) {
        var s = '';
        for (var c = el.firstChild; c; c = c.nextSibling) {
            if (c.nodeType === 3) {
                var tx = S.corto && S.nomiRe ? proteggi(c.nodeValue) : c.nodeValue;
                s += tx.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
            } else if (c.nodeType === 1) {
                var k = S.elems.length; S.elems.push(c); S.par.push(el);
                var tag = c.tagName.toUpperCase();
                if (vietato(c) || unitSet.has(c) || eBlocco(c) || tag === 'BR' || tag === 'IMG' || tag === 'WBR') {
                    s += '<img data-rt="' + k + '">';
                } else {
                    var t = NOTI[tag] ? tag.toLowerCase() : 'span';
                    s += '<' + t + ' data-rt="' + k + '">' + ser(c, unitSet) + '</' + t + '>';
                }
            }
        }
        return s;
    }

    function escRe(x) { return x.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
    function glossario(testo, tutto, lang) {
        if (!testo) return;
        var m, nomi = [];
        // in tedesco tutti i sostantivi hanno la maiuscola: lì la parola singola non dice niente
        if (lang !== 'de' && lang !== 'lb') {
            var conta = {}, re = /\p{Ll}[,;]? (\p{Lu}[\p{L}\d'’-]*)/gu;
            while ((m = re.exec(testo))) conta[m[1]] = (conta[m[1]] || 0) + 1;
            // …e che non si trovano quasi mai in minuscolo (i titoli dei riferimenti hanno
            // le Maiuscole All'Inglese: «Development» c'è, ma «development» c'è molto di più)
            var minus = {}, re2 = /[\p{Ll}][\p{L}\d'’-]*/gu;
            while ((m = re2.exec(tutto))) minus[m[0]] = (minus[m[0]] || 0) + 1;
            nomi = Object.keys(conta).filter(function (w) {
                return conta[w] >= 2 && w.length >= 2 && NON_NOMI.indexOf(w) < 0
                    && (minus[w.toLowerCase()] || 0) * 4 <= conta[w];
            });
        }
        // due o tre parole con la maiuscola di fila, a metà frase, ripetute («Sailfish OS»,
        // «Jolla Phone»): un nome in ogni lingua, ed è l'unico segnale che vale in tedesco
        // (lì davanti a un sostantivo comune c'è l'articolo minuscolo)
        var cc = {}, re3 = /\p{Ll}[,;]? (\p{Lu}[\p{L}\d'’-]*(?: (?:\p{Lu}[\p{L}\d'’-]*|\d+)){1,2})(?![\p{L}\d])/gu;
        while ((m = re3.exec(testo))) cc[m[1]] = (cc[m[1]] || 0) + 1;
        Object.keys(cc).forEach(function (w) {
            if (cc[w] >= 3 && NON_NOMI.indexOf(w.split(' ')[0]) < 0 && nomi.indexOf(w) < 0) nomi.push(w);
        });
        // il titolo della pagina («Sailfish OS - Wikipedia»): le sue parole con la maiuscola
        (document.title || '').split(/\s+[-–—|·:]\s+/)[0].split(/\s+/).forEach(function (w) {
            if (/^\p{Lu}[\p{L}\d]+$/u.test(w) && NON_NOMI.indexOf(w) < 0 && nomi.indexOf(w) < 0) nomi.push(w);
        });
        if (!nomi.length) return;
        nomi.sort(function (a, b) { return b.length - a.length; });
        var G = '(?:' + nomi.map(escRe).join('|') + ')', P = '(?:' + G + '|[\\p{Lu}\\d]{1,5})';
        S.nomiRe = new RegExp('(?<![\\p{L}\\d])' + P + '(?: ' + P + ')*(?![\\p{L}\\d])', 'gu');
        S.nomiG = new RegExp('(?<![\\p{L}\\d])' + G + '(?![\\p{L}\\d])', 'u');
        S.prossimo = 7341; S.testo = testo; S.nomiElenco = nomi;
    }
    function proteggi(t) {
        return t.replace(S.nomiRe, function (x) {
            if (!S.nomiG.test(x)) return x;              // solo sigle/numeri: si traducono
            for (var k in S.sent) if (S.sent[k] === x) return k;
            var n;
            do { n = String(S.prossimo); S.prossimo += 17; } while (S.testo.indexOf(n) >= 0);
            S.sent[n] = x;
            S.sentRe = new RegExp(Object.keys(S.sent).join('|'), 'g');
            return n;
        });
    }
    function rimetti(t) {
        return S.sentRe ? t.replace(S.sentRe, function (k) { return S.sent[k]; }) : t;
    }

    // ricostruisce i figli di «orig» seguendo il frammento tradotto «tr»
    function ricostruisci(orig, tr, usati) {
        if (!S.saved.has(orig)) S.saved.set(orig, Array.prototype.slice.call(orig.childNodes));
        var figli = [];
        for (var c = tr.firstChild; c; c = c.nextSibling) {
            if (c.nodeType === 3) { figli.push(document.createTextNode(rimetti(c.nodeValue))); continue; }
            if (c.nodeType !== 1) continue;
            var k = c.getAttribute('data-rt'), o = k !== null ? S.elems[+k] : null;
            if (!o) { if (c.textContent) figli.push(document.createTextNode(c.textContent)); continue; }
            if (usati.has(o)) {
                // il motore ha spezzato un tag in due (succede coi link): copia senza figli
                var copia = o.cloneNode(false);
                if (c.tagName !== 'IMG') ricostruisciIn(copia, c);
                figli.push(copia); continue;
            }
            usati.add(o);
            if (c.tagName === 'IMG') figli.push(o);            // segnaposto: l'originale intatto
            else { ricostruisci(o, c, usati); figli.push(o); }
        }
        riconcilia(orig, figli);
    }
    // Mette i figli di «el» nell'ordine di «figli» SENZA staccare quelli che restano dove
    // sono. replaceChildren staccava e riattaccava tutto: un elemento personalizzato
    // (react-partial di GitHub) ripartiva da zero e ridisegnava il testo originale, un
    // iframe si ricaricava, un video si fermava. Qui si tolgono solo i nodi che spariscono
    // (i vecchi testi) e si inseriscono i nuovi; un elemento si sposta solo se il motore
    // ne ha cambiato l'ordine.
    function riconcilia(el, figli) {
        var tieni = new Set(figli);
        Array.prototype.slice.call(el.childNodes).forEach(function (c) {
            if (!tieni.has(c)) el.removeChild(c);
        });
        var rif = el.firstChild;
        for (var i = 0; i < figli.length; i++) {
            var f = figli[i];
            if (f === rif) { rif = rif.nextSibling; continue; }
            el.insertBefore(f, rif);
        }
    }
    function ricostruisciIn(el, tr) {
        for (var c = tr.firstChild; c; c = c.nextSibling)
            el.appendChild(document.createTextNode(rimetti(c.textContent)));
    }
    // elementi originali che il motore ha perso per strada (staccati dal ricostruisci):
    // in coda al loro genitore, per non perdere un'immagine o una nota
    function recuperaPersi(unit, da, a, usati) {
        for (var k = da; k < a; k++) {
            var o = S.elems[k], p = S.par[k];
            if (usati.has(o) || o.parentNode) continue;
            if (p === unit || usati.has(p)) p.appendChild(o);
        }
    }

    return {
        collect: function (rtLingua) {
            if (!document.body) return JSON.stringify({n: 0});
            var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {acceptNode: function (n) {
                var t = n.nodeValue;
                if (!t || t.trim().length < 2 || !LETTERA.test(t)) return 2;
                for (var e = n.parentElement; e; e = e.parentElement) if (vietato(e)) return 2;
                return 1;
            }});
            var set = new Set(), lista = [], n;
            while ((n = w.nextNode()) && lista.length < 3000) {
                var b = bloccoDi(n);
                if (!set.has(b)) { set.add(b); lista.push(b); }
            }
            var vh = innerHeight, conD = lista.map(function (b) {
                var r = b.getBoundingClientRect();
                return {b: b, d: (r.bottom >= 0 && r.top <= vh) ? -1 : (r.top > vh ? r.top : 1e7 - r.bottom)};
            });
            conD.sort(function (x, y) { return x.d - y.d; });
            S.units = conD.map(function (o) { return o.b; });
            var lang = (document.documentElement.lang || '').toLowerCase().split(/[-_]/)[0];
            var testi = S.units.map(function (u) { return u.textContent; });
            var det = '';
            try { det = rtLingua ? rtLingua(testi.slice(0, 200).join(' ').slice(0, 20000)) : ''; } catch (e) {}
            try { glossario(testi.filter(function (t) { return t.trim().length > CORTO; }).join(' \n ').slice(0, 300000), testi.join(' \n ').slice(0, 300000), lang || det); } catch (e) { S.nomiRe = null; }
            S.range = [];
            S.src = S.units.map(function (u, i) {
                var da = S.elems.length;
                S.corto = testi[i].trim().length <= CORTO;
                var h = ser(u, set);
                S.range.push([da, S.elems.length]);
                return h;
            });
            S.corto = false;
            return JSON.stringify({n: S.units.length, lang: lang, det: det, nomi: (S.nomiElenco || []).slice(0, 40).join(' '), protetti: Object.keys(S.sent).length});
        },
        // un gruppo di blocchi a partire da i: al massimo maxN blocchi e ~maxC caratteri
        batch: function (i, maxN, maxC) {
            var a = [], c = 0;
            for (var k = i; k < S.src.length && a.length < maxN && (a.length === 0 || c + S.src[k].length <= maxC); k++) {
                a.push(S.src[k]); c += S.src[k].length;
            }
            return JSON.stringify(a);
        },
        apply: function (i, testi) {
            for (var k = 0; k < testi.length; k++) {
                var u = S.units[i + k], h = testi[k];
                if (!u || !h || !u.isConnected) continue;
                var tpl = document.createElement('template');
                tpl.innerHTML = h;
                var usati = new Set();
                try {
                    ricostruisci(u, tpl.content, usati);
                    var r = S.range[i + k];
                    recuperaPersi(u, r[0], r[1], usati);
                } catch (e) {}
            }
        },
        protetti: function () { return JSON.stringify(S.sent); },   // per il collaudo
        restore: function () {
            S.saved.forEach(function (figli, el) { try { riconcilia(el, figli); } catch (e) {} });
            S.saved = new Map();
        }
    };
}
window.__rtTrLib = lib();
})();
