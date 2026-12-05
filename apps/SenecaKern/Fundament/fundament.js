(() => {
  const start = window.__sn || { gemerkt: {}, thema: "dunkel" };
  document.documentElement.dataset.thema = start.thema;
  const post = (m) => window.webkit.messageHandlers.seneca.postMessage(m);
  let abos = [], offen = 0, gelesen = 0, geladen = document.readyState === "complete", gesendet = false, uhr = 0;
  let gemerkt = Object.assign({}, start.gemerkt);

  const bereit = () => {
    clearTimeout(uhr);
    if (gesendet || !geladen || offen > 0 || gelesen === 0) return;
    uhr = setTimeout(() => {
      if (gesendet || offen > 0) return;
      gesendet = true;
      post({ t: "bereit", inhalt: document.body.innerText.trim().length + document.querySelectorAll("svg,canvas,img,table").length });
    }, 200);
  };
  addEventListener("load", () => { geladen = true; bereit(); });

  const lesen = async (weg, filter = {}) => {
    offen++;
    try { const a = await post({ t: "lesen", weg: String(weg), filter }); gelesen++; return a; }
    finally { offen--; bereit(); }
  };
  const abo = (weg, filter, fn) => {
    if (typeof filter === "function") { fn = filter; filter = {}; }
    const a = { lauf: async () => { try { fn(await lesen(weg, filter)); } catch (e) { fn(null, e); } } };
    abos.push(a);
    a.lauf();
    return () => { abos = abos.filter((x) => x !== a); };
  };

  window.seneca = Object.freeze({
    lesen, abo,
    aenderung: () => abos.forEach((a) => a.lauf()),
    tun: (art, ziel, wert) => post({ t: "tun", art: String(art), ziel: ziel == null ? null : String(ziel), wert: wert == null ? null : wert }),
    sagen: (text) => post({ t: "sagen", text: String(text) }),
    oeffne: (ziel) => post({ t: "oeffne", ziel: String(ziel) }),
    merken: (obj) => { Object.assign(gemerkt, obj); return post({ t: "merken", wert: gemerkt }); },
    get gemerkt() { return Object.assign({}, gemerkt); },
  });

  const h = (tag, attr, ...kinder) => {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attr || {})) {
      if (k === "klasse") e.className = v;
      else if (k.startsWith("auf")) e.addEventListener(k.slice(3).toLowerCase(), v);
      else if (v !== false && v != null) e.setAttribute(k, v === true ? "" : v);
    }
    e.append(...kinder.flat().filter((k) => k != null && k !== false));
    return e;
  };
  const zahlText = (n, nk = 0) => (n == null || Number.isNaN(n) ? "–" : Number(n).toLocaleString("de-DE", { maximumFractionDigits: nk, minimumFractionDigits: 0 }));
  const tagKurz = (d) => { const t = d instanceof Date ? d : new Date(d); return t.getUTCDate() + "." + (t.getUTCMonth() + 1) + "."; };
  const uhrText = (ms) => new Date(ms).toLocaleTimeString("de-DE", { hour: "2-digit", minute: "2-digit" });
  const zeige = (ziel, ...kinder) => (typeof ziel === "string" ? document.querySelector(ziel) : ziel).replaceChildren(...kinder.flat().filter(Boolean));

  const zahl = ({ wert, einheit, titel, ton, nk = 0 }) =>
    h("div", { klasse: "zahl" + (ton ? " " + ton : "") },
      h("div", {}, h("span", { klasse: "wert" }, typeof wert === "number" ? zahlText(wert, nk) : wert ?? "–"), einheit ? h("span", { klasse: "einheit" }, einheit) : null),
      titel ? h("div", { klasse: "titel" }, titel) : null);

  const umschalter = (optionen, aktuell, fn) => {
    const knoepfe = optionen.map((o) => h("button", { type: "button", "aria-pressed": o.id === aktuell ? "true" : "false", aufClick: () => {
      knoepfe.forEach((k, i) => k.setAttribute("aria-pressed", optionen[i].id === o.id ? "true" : "false"));
      fn(o.id);
    } }, o.text));
    return h("div", { klasse: "umschalter", role: "group" }, knoepfe);
  };

  const tabelle = (spalten, zeilen, o = {}) => {
    let sortiert = o.sortiert || null, abwaerts = true;
    const kopf = h("tr", {}), koerper = h("tbody", {});
    const zeichne = () => {
      const z = sortiert ? [...zeilen].sort((a, b) => (a[sortiert] > b[sortiert] ? 1 : a[sortiert] < b[sortiert] ? -1 : 0) * (abwaerts ? -1 : 1)) : zeilen;
      koerper.replaceChildren(...z.map((r) => h("tr", {}, spalten.map((s) => h("td", { klasse: s.zahl ? "zahl" : "" }, s.fmt ? s.fmt(r[s.key], r) : r[s.key] ?? "–")))));
    };
    spalten.forEach((s) => kopf.append(h("th", { klasse: s.zahl ? "zahl" : "", style: "cursor:pointer", aufClick: () => { abwaerts = sortiert === s.key ? !abwaerts : true; sortiert = s.key; zeichne(); } }, s.titel)));
    zeichne();
    return h("table", {}, h("thead", {}, kopf), koerper);
  };

  const farbe = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
  const datum = (d) => (typeof d === "string" ? new Date(d.length <= 10 ? d + "T00:00:00Z" : d) : d);
  const grund = (o, hoehe) => ({
    width: o.breite || Math.max(280, Math.min(900, document.documentElement.clientWidth - 64)),
    height: o.hoehe || hoehe, marginTop: 24, marginRight: 24, marginBottom: 28, marginLeft: o.links || 36,
    style: { background: "transparent", color: farbe("--leise"), fontFamily: "inherit", fontSize: "12px", overflow: "visible" },
  });
  const zielMarken = (o) => (o.ziel == null ? [] : [
    Plot.ruleY([o.ziel], { stroke: farbe("--gruen"), strokeDasharray: "2,5", strokeOpacity: 0.8 }),
    Plot.text([o.ziel], { y: (d) => d, frameAnchor: "right", dy: -9, text: () => o.zielText || "Ziel " + zahlText(o.ziel, 1), fill: farbe("--gruen"), fontSize: 12 }),
  ]);
  const stufe = { fertig: "--akzent", laeuft: "--text", haelt: "--bernstein", naechstes: "--aus" };

  const diagramm = {
    balken(daten, o = {}) {
      const x = o.x || "x", y = o.y || "y", hebe = o.hebe || (() => true), ak = farbe("--akzent"), aus = farbe("--aus");
      return Plot.plot({ ...grund(o, 220),
        x: { label: null, tickSize: 0, tickFormat: o.tag ? tagKurz : undefined, type: o.tag ? "band" : undefined },
        y: { label: null, grid: false, ticks: 4, axis: o.achse === false ? null : "left", tickSize: 0 },
        marks: [Plot.ruleY([0], { stroke: farbe("--linie") }),
          Plot.barY(daten.map((d) => ({ ...d, [x]: o.tag ? datum(d[x]) : d[x] })), { x, y, fill: (d) => (hebe(d) ? ak : aus), rx: 3 }),
          Plot.text(daten.map((d) => ({ ...d, [x]: o.tag ? datum(d[x]) : d[x] })), { x, y, text: (d) => (d[y] ? zahlText(d[y], o.nk || 0) : ""), dy: -8, fill: farbe("--text"), fontSize: 12 }),
          ...zielMarken(o)] });
    },
    linie(daten, o = {}) {
      const x = o.x || "x", y = o.y || "y", d2 = daten.map((d) => ({ ...d, [x]: datum(d[x]) })), letzte = d2.slice(-1);
      return Plot.plot({ ...grund(o, 220),
        x: { label: null, tickFormat: tagKurz, type: "utc", tickSize: 0 },
        y: { label: null, grid: false, ticks: 4, tickSize: 0, zero: o.null === true },
        marks: [Plot.areaY(d2, { x, y, fill: farbe("--akzent"), fillOpacity: 0.08, curve: "monotone-x" }),
          Plot.lineY(d2, { x, y, stroke: farbe("--akzent"), strokeWidth: 2, curve: "monotone-x" }),
          Plot.dot(letzte, { x, y, fill: farbe("--akzent"), r: 4 }),
          Plot.text(letzte, { x, y, text: (d) => zahlText(d[y], o.nk || 1) + (o.einheit ? " " + o.einheit : ""), dy: -14, fill: farbe("--text"), fontSize: 12 }),
          ...zielMarken(o)] });
    },
    streifen(daten, o = {}) {
      const x = o.x || "x", y = o.y || "y";
      return Plot.plot({ ...grund(o, 56), marginTop: 6, marginBottom: 22, marginLeft: 6,
        x: { label: null, tickFormat: tagKurz, tickSize: 0, type: "band" }, y: { axis: null },
        color: { type: "linear", range: [farbe("--flaeche-hover"), farbe("--akzent")] },
        marks: [Plot.cell(daten.map((d) => ({ ...d, [x]: datum(d[x]) })), { x, fill: y, inset: 1.5, rx: 3, title: (d) => zahlText(d[y], 1) })] });
    },
    etappen(daten) {
      return h("ol", { klasse: "etappen" }, daten.map((e) => h("li", { klasse: e.status || "naechstes" }, e.name, e.bis || e.grund ? h("small", {}, e.grund || e.bis) : null)));
    },
    gantt(daten, o = {}) {
      const name = o.name || "name", von = o.von || "von", bis = o.bis || "bis", d2 = daten.map((d) => ({ ...d, [von]: datum(d[von]), [bis]: datum(d[bis]) }));
      return Plot.plot({ ...grund(o, 48 + daten.length * 34), links: o.links || 130, marginLeft: o.links || 130,
        x: { type: "utc", label: null, tickFormat: tagKurz, tickSize: 0, grid: true }, y: { label: null, domain: daten.map((d) => d[name]), tickSize: 0 },
        marks: [Plot.barX(d2, { y: name, x1: von, x2: bis, fill: (d) => farbe(stufe[d.status] || "--akzent"), rx: 4, inset: 7 }),
          Plot.ruleX([new Date()], { stroke: farbe("--koralle"), strokeDasharray: "2,4" })] });
    },
    kalender(daten, o = {}) {
      const x = o.x || "tag", y = o.y || "wert", wert = new Map(daten.map((d) => [String(d[x]).slice(0, 10), d[y]]));
      const ende = datum(daten.length ? String(daten[daten.length - 1][x]).slice(0, 10) : new Date().toISOString().slice(0, 10));
      const m = new Date(Date.UTC(ende.getUTCFullYear(), ende.getUTCMonth(), 1)), tage = [];
      for (let t = new Date(m); t.getUTCMonth() === m.getUTCMonth(); t.setUTCDate(t.getUTCDate() + 1)) {
        const wd = (t.getUTCDay() + 6) % 7, woche = Math.floor((t.getUTCDate() - 1 + (m.getUTCDay() + 6) % 7) / 7);
        tage.push({ nr: t.getUTCDate(), wd: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][wd], woche, wert: wert.get(t.toISOString().slice(0, 10)) ?? null });
      }
      return Plot.plot({ ...grund(o, 220), marginLeft: 6, marginRight: 6,
        x: { label: null, tickSize: 0, domain: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], axis: "top" }, y: { axis: null, reverse: true },
        color: { type: "linear", range: [farbe("--flaeche-hover"), farbe("--akzent")] },
        marks: [Plot.cell(tage, { x: "wd", y: "woche", fill: (d) => d.wert ?? 0, fillOpacity: (d) => (d.wert == null ? 0.35 : 1), inset: 2, rx: 5 }),
          Plot.text(tage, { x: "wd", y: "woche", text: "nr", fill: farbe("--text"), fontSize: 11 })] });
    },
    verteilung(daten, o = {}) {
      const w = o.wert || "wert", werte = daten.map((d) => d[w]).sort((a, b) => a - b), med = werte[Math.floor(werte.length / 2)];
      return Plot.plot({ ...grund(o, 180),
        x: { label: null, tickSize: 0 }, y: { label: null, ticks: 3, tickSize: 0 },
        marks: [Plot.rectY(daten, Plot.binX({ y: "count" }, { x: w, thresholds: o.klassen || 10, fill: farbe("--akzent"), rx: 2, inset: 1 })),
          Plot.ruleX([med], { stroke: farbe("--text"), strokeDasharray: "2,4" }),
          Plot.text([med], { x: (d) => d, frameAnchor: "top", dy: -12, text: () => "Mitte " + zahlText(med, 1), fill: farbe("--text"), fontSize: 12 })] });
    },
  };

  window.sn = Object.freeze({ h, zahl, umschalter, tabelle, zeige, text: zahlText, tagKurz, uhr: uhrText });
  window.diagramm = Object.freeze(diagramm);
})();
