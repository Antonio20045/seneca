import assert from "node:assert/strict";
import { test } from "node:test";
import { hole } from "../src/register/lesen.ts";
import { uebergang } from "../src/register/schreiben.ts";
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
