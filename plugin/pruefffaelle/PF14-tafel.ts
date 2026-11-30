import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { regelMs } from "../src/regeln.ts";
import { auftraege, ereignisse, hole } from "../src/register/lesen.ts";
import { auftragAnlegen, eintragSetzen, uebergang, wertSetzen } from "../src/register/schreiben.ts";
import { faelligeAuftraegeJob } from "../src/arbeitsdienst/jobs.ts";
import { auftragVonAntonio, ladePlugin, nurWach, spaeter, um } from "./aufbau.ts";

type Sicht = { jetzt: number; tafeln: { id: string; titel: string; fehler?: string; satz: string; zahlen: { wert: number; frisch: number; alt_s: number }[]; baustein: { art: string; zeilen: { titel: string }[] } }[] };
const tafel = (titel: string, mehr: object = {}) => ({ anzeigenart: "tafel", titel, werte: { zahlen: [{ titel: "Offen", quelle: "auftraege" }], baustein: { art: "liste", quelle: "auftraege", filter: { projekt: "Umbau" } }, ...mehr } });

test("PF14 gültige Tafel wird angelegt und rechnet frisch mit Alter, ungültige wird abgewiesen und die alte bleibt", async () => {
  const p = ladePlugin();
  um("09:00");
  nurWach(p.db, "produkt");
  auftragVonAntonio(p.db, "Server umbauen", { projekt: "Umbau" });
  const gut = await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel("Server-Umbau"));
  assert.ok(gut.anzeige_id);
  let s = p.methode("seneca.stand", { sicht: "tafel" }) as Sicht;
  assert.equal(s.tafeln.length, 1);
  assert.equal(s.tafeln[0].zahlen[0].wert, 1);
  assert.equal(s.tafeln[0].baustein.zeilen[0].titel, "Server umbauen");
  assert.deepEqual([s.tafeln[0].zahlen[0].frisch, s.tafeln[0].zahlen[0].alt_s], [s.jetzt, 0]);
  auftragVonAntonio(p.db, "Zweiter Schritt", { projekt: "Umbau" });
  spaeter(60000);
  s = p.methode("seneca.stand", { sicht: "tafel" }) as Sicht;
  assert.equal(s.tafeln[0].zahlen[0].wert, 2);
  assert.equal(s.tafeln[0].zahlen[0].frisch, s.jetzt);
  const vorher = hole(p.db, "anzeige", gut.anzeige_id);
  const falsche: [object, RegExp][] = [
    [{ baustein: { art: "tortendiagramm", quelle: "auftraege" } }, /gibt es nicht/],
    [{ baustein: [{ art: "liste", quelle: "stand" }, { art: "verlauf", quelle: "auftraege" }] }, /genau einen Hauptbaustein/],
    [{ zahlen: Array.from({ length: 4 }, () => ({ titel: "x", quelle: "stand" })) }, /höchstens 3 Zahlen/],
    [{ baustein: { art: "liste", quelle: "kosten" } }, /Quelle kosten/],
    [{ baustein: { art: "liste", quelle: "stand", filter: { farbe: "rot" } } }, /farbe gibt es nicht/],
    [{ baustein: { art: "fortschritt", quelle: "projekt", filter: { name: "Gibtsnicht" } } }, /Projekt Gibtsnicht/],
    [{ baustein: { art: "liste", quelle: "auftraege", filter: { projekt: "Gibtsnicht" } } }, /Gibtsnicht trifft bei auftraege nie/],
    [{ baustein: { art: "liste", quelle: "stand", filter: { wer: "niemand" } } }, /niemand trifft bei stand nie/],
    [{ baustein: { art: "liste", quelle: "stand", filter: { zeichen: "fertig" } } }, /fertig trifft bei stand nie/],
  ];
  for (const [mehr, muster] of falsche) {
    const r = await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { ...tafel("Server-Umbau", mehr), id: gut.anzeige_id });
    assert.match(r.fehler, muster);
  }
  uebergang(p.db, "auftrag", auftragVonAntonio(p.db, "Zugang klären", { projekt: "Umbau" }), "wartet", "test", { wartet_auf: "Antonios Zugangsdaten", folge: "weiter", naechster_anlass: um("23:00"), letzter_stand: "Zugang fehlt" });
  const h = await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { ...tafel("Hält", { baustein: { art: "liste", quelle: "stand", filter: { zeichen: "haelt" } } }) });
  assert.equal((p.methode("seneca.stand", { sicht: "tafel" }) as { tafeln: { id: string; baustein: { zeilen: { grund: string | null }[] } }[] }).tafeln.find((t) => t.id === h.anzeige_id)?.baustein.zeilen[0].grund, "Wartet auf: Zugangsdaten");
  assert.deepEqual(hole(p.db, "anzeige", gut.anzeige_id), vorher);
  assert.match((await p.werkzeug("seneca_anzeige", "agent:recherche:x", "recherche", { ...tafel("Meine"), id: gut.anzeige_id })).fehler, /gehört Produkt/);
  assert.match((await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel("T".repeat(41)))).fehler, /höchstens 40 Zeichen/);
  s = p.methode("seneca.stand", { sicht: "tafel" }) as Sicht;
  assert.deepEqual([s.tafeln.length, s.tafeln[0].titel, s.tafeln[0].fehler], [2, "Server-Umbau", undefined]);
});

test("PF14 höchstens sechs Tafeln, der Anleger nimmt eine weg", async () => {
  const p = ladePlugin();
  um("09:00");
  auftragVonAntonio(p.db, "Server umbauen", { projekt: "Umbau" });
  const ids = [];
  for (let i = 0; i < 6; i++) ids.push((await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel(`Tafel ${i}`))).anzeige_id);
  assert.match((await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel("Siebte"))).fehler, /Grenze/);
  await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { ...tafel("Tafel 0"), id: ids[0], zustand: "entfernt" });
  assert.ok((await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel("Siebte"))).anzeige_id);
});

test("PF14 Fortschritt kommt live aus den Aufträgen des Projekts, hält zählt mit Grund, ein Zustandswechsel erscheint ohne Zutun", async () => {
  const p = ladePlugin();
  um("09:00");
  const [a, b, c] = ["Erster Schritt", "Zweiter Schritt", "Dritter Schritt"].map((t) => auftragVonAntonio(p.db, t, { projekt: "Umbau" }));
  const warte = (id: string, grund: string) => uebergang(p.db, "auftrag", id, "wartet", "test", { wartet_auf: grund, folge: "weiter", naechster_anlass: um("23:00") });
  const zahlen = { zahlen: [{ titel: "Warten", quelle: "projekt", filter: { name: "Umbau", zeichen: "haelt" } }], baustein: { art: "fortschritt", quelle: "projekt", filter: { name: "Umbau" } } };
  const r = await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { anzeigenart: "tafel", titel: "Umbau", werte: zahlen });
  const sicht = () => (p.methode("seneca.stand", { sicht: "tafel" }) as { tafeln: { zahlen: { wert: number }[]; baustein: { gesamt: number; schritte: { name: string; zeichen: string }[] } }[] }).tafeln[0];
  assert.deepEqual([sicht().zahlen[0].wert, sicht().baustein.gesamt, sicht().baustein.schritte[0].name], [0, 3, "Erster Schritt"]);
  warte(a, "Antonios Zugang fehlt");
  assert.equal(sicht().zahlen[0].wert, 1);
  warte(b, "Antonios Freigabe");
  assert.equal(sicht().zahlen[0].wert, 2);
  uebergang(p.db, "auftrag", c, "geparkt", "test");
  assert.deepEqual([sicht().zahlen[0].wert, sicht().baustein.schritte.find((x) => x.name === "Dritter Schritt")?.zeichen], [2, "ruht"]);
  auftragVonAntonio(p.db, "Vierter Schritt", { projekt: "Umbau" });
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { anzeigenart: "tafel", titel: "Zeilen", werte: { zahlen: [{ titel: "Offen", quelle: "auftraege" }], baustein: { art: "liste", quelle: "projekt", filter: { name: "Umbau" } } } });
  const zeile = (p.methode("seneca.stand", { sicht: "tafel" }) as { tafeln: { titel: string; baustein: { zeilen: { zeichen: string; grund: string }[] } }[] }).tafeln.find((t) => t.titel === "Zeilen")?.baustein.zeilen.find((z) => z.zeichen === "laeuft");
  assert.match(zeile?.grund ?? "", /Vierter Schritt/, "die laufende Zeile zeigt ihren letzten Schritt");
  assert.ok(r.anzeige_id);
});

test("PF14 Statistik aus eintraege: Zahlen und Verlauf rechnet garmin.py aus denselben Einträgen, Alter steht dabei, ungültige Messgrößen werden abgewiesen", async () => {
  const ordner = mkdtempSync(join(tmpdir(), "seneca-stat-")), p = ladePlugin(ordner), t0 = um("09:00"), tag = (d: number) => new Date(`2026-11-${d}T12:00:00`).getTime();
  nurWach(p.db, "trainer");
  auftragVonAntonio(p.db, "Server umbauen", { projekt: "Umbau" });
  await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", tafel("Server-Umbau"));
  for (const [art, d, werte] of [["lauf", 25, { km: 5 }], ["lauf", 23, { km: 7 }], ["lauf", 17, { km: 10 }], ["satz", 24, { u: "K", kg: 50, w: 8 }], ["satz", 24, { u: "K", kg: 50, w: 8 }], ["satz", 26, { u: "K", kg: 50, w: 8 }], ["nacht", 25, { gesamt_h: 7.5 }], ["nacht", 26, { gesamt_h: 6.5 }]] as [string, number, object][]) eintragSetzen(p.db, { art, werte, zeit: tag(d), quelle: "garmin" });
  const zahl = (titel: string, metrik: string, mehr: object = {}) => ({ titel, quelle: "eintraege", metrik, ...mehr });
  const stat = (zahlen: object[], baustein: object = { art: "verlauf", quelle: "eintraege" }) => ({ anzeigenart: "tafel", titel: "Diese Woche", werte: { zahlen, baustein } });
  const gut = await p.werkzeug("seneca_anzeige", "agent:trainer:x", "trainer", stat([zahl("Laufen", "lauf.km", { ziel: "laufen_km", einheit: "km" }), zahl("Krafteinheiten", "kraft.tage", { rechnung: "tage" }), zahl("Schlaf", "nacht.gesamt_h", { rechnung: "schnitt", format: "stunden" })]));
  assert.ok(gut.anzeige_id);
  type Z = { wert: number | null; anzeige: string | null; ziel: number | null; frisch: number | null; alt_s: number | null };
  type S = { tafeln: { id: string; titel: string; satz: string; zahlen: Z[]; baustein: { reihen: { form: string; ziel: number | null; punkte: [string, number][] }[] } }[] };
  const sicht = () => p.methode("seneca.stand", { sicht: "tafel" }) as S;
  assert.deepEqual([sicht().tafeln[0].titel, sicht().tafeln[0].zahlen[0].wert, sicht().tafeln[0].satz], ["Diese Woche", null, "Die Zahlen werden beim nächsten Abgleich gerechnet."], "die Statistik steht vor den übrigen Tafeln, vor dem Abgleich ohne Werte");
  const stub = join(mkdtempSync(join(tmpdir(), "seneca-py-")), "garminconnect");
  mkdirSync(stub);
  writeFileSync(join(stub, "__init__.py"), "Garmin = exercises = None\n");
  const skript = `import json, sys; sys.path.insert(0, ${JSON.stringify(join(import.meta.dirname, "../../garmin"))}); import garmin as g\ne, _, t = g.register_lesen(${JSON.stringify(join(ordner, "register.sqlite"))})\nprint(json.dumps({"stand": ${t0}, "tafeln": {x["id"]: g.tafelrechnen(x, e, ${t0}) for x in t}}))`;
  wertSetzen(p.db, "statistik:kennzahlen", execFileSync("python3", ["-c", skript], { env: { ...process.env, PYTHONPATH: join(stub, "..") } }).toString(), "garmin");
  wertSetzen(p.db, "ziel:laufen_km", "25", "test");
  let t = sicht().tafeln[0];
  assert.deepEqual(t.zahlen.map((z) => [z.wert, z.anzeige, z.alt_s]), [[12, null, 0], [2, null, 0], [7, "7:00", 0]]);
  assert.equal(t.zahlen[0].ziel, 25);
  assert.equal(t.satz, "Zwei Läufe, zwei Krafteinheiten, Schlaf im Schnitt 7:00.");
  assert.deepEqual(t.baustein.reihen.map((r) => [r.form, r.punkte.length]), [["menge", 12], ["menge", 12], ["zustand", 1]]);
  assert.deepEqual(t.baustein.reihen[0].punkte.slice(-2).map((x) => x[1]), [10, 12]);
  spaeter(2 * 3600000);
  t = sicht().tafeln[0];
  assert.deepEqual([t.zahlen[0].alt_s, t.zahlen[0].frisch], [7200, t0], "ein hängender Abgleich zeigt sein Alter, die Zahlen bleiben");
  const falsch: [object[], object, RegExp][] = [
    [[zahl("x", "lauf.gibtsnicht")], {}, /Messgröße lauf.gibtsnicht/],
    [[zahl("x", "puls.km")], {}, /Messgröße puls.km/],
    [[zahl("x", "lauf.km", { rechnung: "median" })], {}, /rechnung ist/],
    [[zahl("x", "lauf.km", { filter: { tage: 7 } })], {}, /trifft in den Einträgen nie/],
    [[zahl("x", "kraft.tage", { rechnung: "anzahl" })], {}, /braucht die rechnung tage/],
    [[zahl("x", "lauf.km", { ziel: "tempo" })], {}, /ziel ist eine Zahl oder/],
    [[{ titel: "x", quelle: "auftraege" }], { art: "verlauf", quelle: "eintraege" }, /braucht Zahlen aus eintraege/],
    [[zahl("x", "lauf.km")], { art: "liste", quelle: "eintraege" }, /nimmt die Quelle eintraege nicht/],
    [[zahl("x", "lauf.km")], { art: "verlauf", quelle: "eintraege", wochen: 99 }, /wochen liegt zwischen/],
    [[{ titel: "x", quelle: "stand", metrik: "lauf.km" }], { art: "liste", quelle: "stand" }, /nur bei der Quelle eintraege/],
  ];
  for (const [zahlen, baustein, muster] of falsch) assert.match((await p.werkzeug("seneca_anzeige", "agent:trainer:x", "trainer", { ...stat(zahlen, { art: "verlauf", quelle: "eintraege", ...baustein }), id: gut.anzeige_id })).fehler, muster);
  assert.equal(sicht().tafeln[0].zahlen.length, 3, "die alte Fassung bleibt");
});

test("PF14 eine Wahrheit: Plan-Anteil aus den Einheiten, Zahl gleich letzter Woche, nichts doppelt, Laufziel aus dem Aufbauplan, Projekt ohne Namen und ohne Zählung", async () => {
  const p = ladePlugin(), S = "agent:trainer:x";
  um("09:00");
  nurWach(p.db, "trainer", "produkt");
  const projekt = (mehr: object) => p.werkzeug("seneca_projekt", S, "trainer", mehr);
  assert.match((await projekt({ worum: "x" })).fehler, /braucht einen Namen/);
  assert.match((await projekt({ name: "undefined" })).fehler, /braucht einen Namen/);
  assert.match((await projekt({ name: "Hermes", satz: "Vier Umbau-Pakete sind eingespielt." })).fehler, /zählt Aufträge/);
  await projekt({ name: "Plan", phasen: [{ name: "Aufbau", zustand: "jetzt", eintraege: [{ titel: "Lauf locker 25 min", wann: um("07:30", "2026-11-28"), dauer_min: 35, art: "lauf" }, { titel: "Gym", wann: um("18:00", "2026-11-28"), art: "kraft" }] }] });
  um("09:00");
  const fort = { zahlen: [{ titel: "Einheiten erledigt", quelle: "projekt", filter: { name: "Plan", zeichen: "fertig" }, ziel: 80, einheit: "%" }], baustein: { art: "fortschritt", quelle: "projekt", filter: { name: "Plan" } } };
  const tafelId = (await p.werkzeug("seneca_anzeige", S, "trainer", { anzeigenart: "tafel", titel: "Plan geschafft?", werte: fort })).anzeige_id;
  type T = { id: string; zahlen: { wert: number }[]; baustein: { gesamt: number; fertig: number; punkte: [string, number][]; schritte: { name: string }[] } };
  const sicht = (id: string) => (p.methode("seneca.stand", { sicht: "tafel" }) as { tafeln: T[] }).tafeln.find((t) => t.id === id) as T;
  assert.deepEqual([sicht(tafelId).baustein.gesamt, sicht(tafelId).baustein.fertig, sicht(tafelId).zahlen[0].wert, sicht(tafelId).baustein.schritte[0].name], [2, 0, 0, "Lauf locker"]);
  const plan = (p.methode("seneca.stand", { geraet: "mac" }) as { projekte: { liste: { name: string; phasen: { eintraege: { dauer_min: number }[] }[] }[] } }).projekte.liste.find((x) => x.name === "Plan");
  assert.equal(plan?.phasen[0].eintraege[0].dauer_min, 35);
  auftragVonAntonio(p.db, "Wartender Auftrag", { projekt: "Bausystem" });
  assert.equal((p.methode("seneca.stand", { geraet: "mac" }) as { projekte: { liste: { name: string; phasen: unknown[] }[] } }).projekte.liste.find((x) => x.name === "Bausystem")?.phasen.length, 1, "ohne Meilensteine zeigt das Projekt seine Aufträge");
  assert.equal((p.methode("seneca.stand", { geraet: "mac" }) as { projekte: { liste: { name: string; stand_satz: string }[] } }).projekte.liste.find((x) => x.name === "Bausystem")?.stand_satz, "0 von 1 Auftrag ist fertig. Nichts wartet auf dich.");
  const pakete = (tage: number) => ({ zahlen: [{ titel: "Fertige Pakete", quelle: "auftraege", filter: { wer: "produkt", zeichen: "fertig" }, tage }], baustein: { art: "verlauf", quelle: "auftraege", filter: { wer: "produkt", zeichen: "fertig" }, tage: 28, je: "woche" } });
  for (const t of ["eins", "zwei"]) uebergang(p.db, "auftrag", auftragVonAntonio(p.db, t), "erledigt", "abnahme.passt");
  const pid = (await p.werkzeug("seneca_anzeige", "agent:produkt:x", "produkt", { anzeigenart: "tafel", titel: "Pakete je Woche", werte: pakete(7) })).anzeige_id;
  assert.deepEqual([sicht(pid).zahlen[0].wert, sicht(pid).baustein.punkte.at(-1)?.[1], sicht(pid).baustein.punkte.length], [2, 2, 4], "die Zahl ist die letzte Woche des Verlaufs");
  eintragSetzen(p.db, { art: "lauf", werte: { km: 5 }, zeit: um("07:00"), quelle: "garmin" });
  eintragSetzen(p.db, { art: "nacht", werte: { gesamt_h: 7 }, zeit: um("07:00"), quelle: "garmin" });
  wertSetzen(p.db, "statistik:kennzahlen", JSON.stringify({ stand: um("09:00"), lauf: { aufbau: [["2026-11-23", 8, 15]] } }), "garmin");
  const km = { zahlen: [{ titel: "Lauf-km", quelle: "eintraege", metrik: "lauf.km", ziel: 30 }, { titel: "Schlaf im Schnitt", quelle: "eintraege", metrik: "nacht.gesamt_h", rechnung: "schnitt" }], baustein: { art: "verlauf", quelle: "eintraege" } };
  const kid = (await p.werkzeug("seneca_anzeige", S, "trainer", { anzeigenart: "tafel", titel: "Diese Woche", werte: km })).anzeige_id;
  assert.equal((sicht(kid) as unknown as { zahlen: { ziel: number }[] }).zahlen[0].ziel, 15, "ein Laufziel: der Aufbauplan, nicht die Zahl der Tafel");
  assert.match((await p.werkzeug("seneca_anzeige", S, "trainer", { anzeigenart: "tafel", titel: "Noch eine", werte: { zahlen: [{ titel: "Km", quelle: "eintraege", metrik: "lauf.km" }], baustein: { art: "verlauf", quelle: "eintraege" } } })).fehler, /zeigt diese Zahl schon/);
});

type Seiten = { jetzt: number; seiten: { id: string; titel: string; besitzer: string; von: string; ort: string; fassung: string; html?: string; neu: boolean }[] };
const seite = (weg = "team", mehr = "") => `<h1 id="t"></h1><script>seneca.abo("${weg}", {}, (a) => { document.getElementById("t").textContent = a.daten ? "ok" : "leer"; });${mehr}</script>`;
const neueSeite = (html: string, mehr: object = {}) => ({ aktion: "setzen", titel: "Hermes-Umbau", frage: "Wie weit ist der Umbau?", ort: "uebersichten", html, ...mehr });

test("PF14 Seite: Prüfung beim Anlegen, seneca.stand liefert sie, seneca.lesen liest Team jetzt, bei Fehler bleibt die alte Fassung", async () => {
  const p = ladePlugin();
  const jetzt = um("09:00");
  nurWach(p.db, "produkt");
  const gut = await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite(seite()));
  assert.ok(gut.seite_id);
  let s = p.methode("seneca.stand", { sicht: "seiten", bekannt: {} }) as Seiten;
  assert.deepEqual([s.seiten.length, s.seiten[0].titel, s.seiten[0].besitzer, s.seiten[0].von, s.seiten[0].ort, s.seiten[0].neu, s.seiten[0].html?.includes("seneca.abo")], [1, "Hermes-Umbau", "produkt", "Produkt", "uebersichten", true, true]);
  s = p.methode("seneca.stand", { sicht: "seiten", bekannt: { [gut.seite_id]: gut.fassung } }) as Seiten;
  assert.equal(s.seiten[0].html, undefined);
  p.methode("seneca.handeln", { kennung: "a1", geraet: "mac", art: "anzeige.angesehen", ziel: gut.seite_id });
  assert.equal((p.methode("seneca.stand", { sicht: "seiten" }) as Seiten).seiten[0].neu, false);
  const l = p.methode("seneca.lesen", { geraet: "mac", weg: "team", filter: {} }) as { daten: { mitarbeiter: { id: string }[] }; frisch: number; alt_s: number };
  assert.ok(l.daten.mitarbeiter.some((m) => m.id === "produkt"));
  assert.deepEqual([l.frisch, l.alt_s], [jetzt, 0]);
  assert.throws(() => p.methode("seneca.lesen", { geraet: "mac", weg: "gibtsnicht" }), /gibt es nicht/);
  assert.throws(() => p.methode("seneca.lesen", { geraet: "mac", weg: "auftraege", filter: { farbe: "rot" } }), /farbe gibt es nicht/);
  const vorher = hole(p.db, "anzeige", gut.seite_id).werte;
  const falsche: [string, RegExp][] = [
    ['<script>fetch("https://boese.de/x"); seneca.lesen("team");</script>', /fremde Adresse/],
    ['<script src="https://cdn.boese.de/x.js"></script><script>seneca.lesen("team");</script>', /fremde Adresse/],
    ['<iframe src="#"></iframe><script>seneca.lesen("team");</script>', /iframe/],
    ['<script>fetch("/x"); seneca.lesen("team");</script>', /Netz/],
    ['<img src="bild.png"><script>seneca.lesen("team");</script>', /lädt eine Datei/],
    ["<p>Nur Text</p>", /eingefroren/],
    [seite("gibtsnicht"), /Leseweg gibtsnicht/],
    [seite("team", 'seneca.tun("geraet.sperren", "uhr");'), /geraet\.sperren/],
    [seite("team", "seneca.stand();"), /seneca\.stand nicht/],
    [seite("eintraege"), /Produkt darf eintraege nicht lesen/],
    [`${seite()}${"x".repeat(301 * 1024)}`, /größer als 300 KB/],
  ];
  for (const [html, satz] of falsche) {
    const r = await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite(html, { id: gut.seite_id, titel: undefined }));
    assert.match(r.fehler, satz);
    assert.match(r.fehler, /bisherige Fassung bleibt/);
  }
  assert.equal(hole(p.db, "anzeige", gut.seite_id).werte, vorher);
  assert.match((await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite("<p>x</p>"))).fehler, /eingefroren/);
  assert.equal((p.methode("seneca.stand", { sicht: "seiten" }) as Seiten).seiten.length, 1);
});

test("PF14 Seite: nur der Besitzer ändert, zurueck, Grenzen, Garmin-Wege nur mit Zugang, seite.fehler gibt genau einen Nachbesserungsauftrag", async () => {
  const p = ladePlugin();
  um("09:00");
  const S = "agent:produkt:x";
  const a = await p.werkzeug("seneca_seite", S, "produkt", neueSeite(seite("auftraege")));
  const b = await p.werkzeug("seneca_seite", S, "produkt", neueSeite(seite("projekte"), { id: a.seite_id }));
  assert.notEqual(a.fassung, b.fassung);
  assert.match((await p.werkzeug("seneca_seite", "agent:trainer:x", "trainer", { aktion: "zurueck", id: a.seite_id })).fehler, /gehört Produkt/);
  const z = await p.werkzeug("seneca_seite", S, "produkt", { aktion: "zurueck", id: a.seite_id });
  assert.equal(z.fassung, a.fassung);
  assert.equal((p.methode("seneca.stand", { sicht: "seiten" }) as Seiten).seiten[0].fassung, a.fassung);
  assert.deepEqual(ereignisse(p.db, { art: "seite.fassung", schluessel: a.seite_id }).map((e) => JSON.parse(String(e.daten)).was).reverse(), ["setzen", "setzen", "zurueck"]);
  const t = await p.werkzeug("seneca_seite", "agent:trainer:x", "trainer", neueSeite(seite("eintraege"), { titel: "Training", frage: "Wie läuft das Training?" }));
  assert.ok(t.seite_id);
  assert.equal((p.methode("seneca.lesen", { geraet: "mac", weg: "eintraege", filter: { tage: "7" }, seite: t.seite_id }) as { daten: { mehr: number } }).daten.mehr, 0);
  assert.throws(() => p.methode("seneca.lesen", { geraet: "mac", weg: "eintraege", filter: { tage: "7" }, seite: a.seite_id }), /Produkt darf eintraege nicht lesen/);
  for (const n of [2, 3, 4]) assert.ok((await p.werkzeug("seneca_seite", S, "produkt", neueSeite(seite("fragen"), { titel: `Seite ${n}` }))).seite_id);
  assert.match((await p.werkzeug("seneca_seite", S, "produkt", neueSeite(seite("fragen"), { titel: "Fünfte" }))).fehler, /schon 4 Seiten/);
  assert.equal((await p.werkzeug("seneca_seite", S, "produkt", { aktion: "archivieren", id: a.seite_id })).seite_id, a.seite_id);
  assert.equal((p.methode("seneca.stand", { sicht: "seiten" }) as Seiten).seiten.some((x) => x.id === a.seite_id), false);
  const fehler = { kennung: "f1", geraet: "mac", art: "seite.fehler", ziel: t.seite_id, wert: { fassung: t.fassung, meldung: "ReferenceError: x is not defined" } };
  assert.equal((p.methode("seneca.handeln", fehler) as { ergebnis: string }).ergebnis, "angenommen");
  p.methode("seneca.handeln", { ...fehler, kennung: "f2", art: "seite.sperre" });
  const auftrag = auftraege(p.db, ["bereit", "laeuft", "wartet", "geparkt"]).filter((x) => /nachbessern/.test(String(x.titel)));
  assert.deepEqual([auftrag.length, auftrag[0].verantwortlich], [1, "trainer"]);
});

test("PF14 Seite: die Beispiele im Skill oberflaeche-bauen bestehen die feste Prüfung (Produkt: Hermes und Team, Trainer: Training)", async () => {
  const p = ladePlugin();
  nurWach(p.db, "produkt");
  const text = readFileSync(join(import.meta.dirname, "../../team/skills/oberflaeche-bauen/SKILL.md"), "utf8");
  const beispiele = [...text.matchAll(/```html\n([\s\S]*?)```/g)].map((m) => m[1]);
  assert.equal(beispiele.length, 3);
  const [hermes, training, team] = beispiele;
  assert.ok((await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite(hermes))).seite_id);
  assert.ok((await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite(team, { titel: "Team heute", frage: "Wer arbeitet gerade?" }))).seite_id);
  assert.ok((await p.werkzeug("seneca_seite", "agent:trainer:x", "trainer", neueSeite(training, { titel: "Training", frage: "Wie läuft das Training?" }))).seite_id);
  assert.match((await p.werkzeug("seneca_seite", "agent:produkt:x", "produkt", neueSeite(training, { titel: "Training 2", frage: "Wie läuft es?" }))).fehler, /kennzahlen nicht lesen/);
});

test("PF14 Leseweg widerlegt zählt Abnahmen des Prüfers, auf die später nachbessern folgte, je Zeitraum", async () => {
  const p = ladePlugin();
  um("09:00");
  const schritt = (id: string, nach: string, anlass: string, felder: Record<string, string | number> = {}) => (spaeter(regelMs("ein_tag_tage") / 24), uebergang(p.db, "auftrag", id, nach, anlass, felder));
  const abnahme = (titel: string, urteil: string) => {
    const a = auftragVonAntonio(p.db, titel);
    schritt(a, "laeuft", "starteLauf");
    const k = auftragAnlegen(p.db, { art: "unterauftrag", eltern_id: a, wortlaut: "Prüfe", wortlaut_quelle: "t", titel: `Prüfung ${titel}`, ziel: "Prüfen", abnahme: "Urteil", abnahme_durch: "beleg", pruefer_noetig: false, verantwortlich: "pruefer", auftraggeber: "produkt", quelle: "kollege", bereich: "Sundartha", arbeitsart: "pruefen" }).id;
    schritt(k, "laeuft", "starteLauf");
    schritt(k, "erledigt", "fertig", { ergebnis: JSON.stringify({ urteil }) });
    schritt(a, "erledigt", "fertig", { ergebnis: "{}" });
    return a;
  };
  const gut = abnahme("Bleibt gut", "passt"), falsch = abnahme("Später falsch", "passt"), abgelehnt = abnahme("Schon abgelehnt", "nachbessern");
  schritt(falsch, "bereit", "abnahme.nachbessern", { naechster_anlass: spaeter(0) });
  const lesen = (seit: string) => (p.methode("seneca.lesen", { geraet: "mac", weg: "widerlegt", filter: { seit } }) as { daten: { abnahmen: number; widerlegt: number; faelle: { auftrag_id: string }[] } }).daten;
  const alle = lesen("7t");
  assert.deepEqual([alle.abnahmen, alle.widerlegt, alle.faelle.map((f) => f.auftrag_id)], [2, 1, [falsch]]);
  assert.notEqual(gut, abgelehnt);
  assert.deepEqual([lesen("1min").abnahmen, lesen("1min").widerlegt], [0, 0]);
  assert.throws(() => p.methode("seneca.lesen", { geraet: "mac", weg: "widerlegt", filter: { tage: "7" } }), /tage gibt es nicht/);
});
