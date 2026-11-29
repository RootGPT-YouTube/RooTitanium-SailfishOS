// RooTitanium — «Traduci pagina»: riconoscimento leggero della lingua di un testo,
// per le pagine che non dichiarano <html lang> (o dichiarano «en» per abitudine
// del modello di sito). Prima l'alfabeto, poi, per il latino, le parole
// funzionali più frequenti. Provato sul PC il 29 nov: 14 frasi su 14.
// Iniettato nella pagina da test.qml insieme alla raccolta dei nodi di testo.
function rtLingua(txt) {
  const t = txt.slice(0, 6000);
  const conta = re => (t.match(re) || []).length;
  const lett = conta(/\p{L}/gu) || 1;
  const s = [['ja', conta(/[぀-ヿ]/g)], ['ko', conta(/[가-힯]/g)], ['zh', conta(/[一-鿿]/g)],
             ['ru', conta(/\p{Script=Cyrillic}/gu)], ['el', conta(/\p{Script=Greek}/gu)], ['ar', conta(/\p{Script=Arabic}/gu)],
             ['he', conta(/\p{Script=Hebrew}/gu)], ['th', conta(/\p{Script=Thai}/gu)], ['hi', conta(/\p{Script=Devanagari}/gu)]];
  // il giapponese usa anche gli ideogrammi: kana presenti = giapponese
  if (s[0][1] > lett * 0.05) return 'ja';
  for (const [l, n] of s.slice(1)) if (n > lett * 0.3) {
    if (l === 'ru') return /[іїєґ]/i.test(t) ? 'uk' : (/[ўі]/i.test(t) && !/[ы]/i.test(t) ? 'be' : (/[ъ]/.test(t) && !/[ыэ]/.test(t) ? 'bg' : 'ru'));
    if (l === 'ar') return /[پچژگ]/.test(t) ? 'fa' : 'ar';
    return l;
  }
  const P = {
    en: 'the of and to in is that for it with as was on are this be by from at or have not',
    it: 'di il che la è e per un una non sono del della con si da le gli nel al anche più',
    de: 'der die und das ist nicht ein eine zu den mit sich von auf für im dem des auch wird',
    fr: 'le la les de des et est un une que pour dans qui pas sur au du avec ce sont',
    es: 'el la los las de y que en un una es por con para no se del al como más',
    pt: 'o a os as de do da e que em um uma é para com não se no na por mais',
    nl: 'de het een en van is dat niet op te zijn met voor er die aan ook als bij',
    pl: 'i w nie na się z że jest do to jak o co ale od dla tak po przez',
    cs: 'a v se na je že to s z do jako o ale by pro jsou tak které také',
    sv: 'och i att det som är en på för med av till inte den har de ett om',
    da: 'og i at det er en til på for med af som de den ikke har et om',
    nb: 'og i å det er en til på for med av som ikke den har et om ble',
    fi: 'ja on ei se että oli kun mutta niin myös hän joka ovat tai kuin',
    ro: 'și în de la a cu este că pe nu o un mai din care pentru sunt',
    hu: 'a az és hogy nem is egy de van meg el csak már még ez mint',
    tr: 've bir bu da de için ile çok ne ama gibi olan daha en var',
    ca: 'el la els les de i que és en un una per amb no del al com',
  };
  const parole = t.toLowerCase().match(/\p{L}+/gu) || [];
  let best = 'en', top = 0;
  for (const [l, lista] of Object.entries(P)) {
    const set = new Set(lista.split(' '));
    let n = 0; for (const w of parole) if (set.has(w)) n++;
    if (n > top) { top = n; best = l; }
  }
  return top >= 3 ? best : '';
}
