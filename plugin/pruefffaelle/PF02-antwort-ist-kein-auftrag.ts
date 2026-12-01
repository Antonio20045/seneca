import assert from "node:assert/strict";
import { test } from "node:test";
import { auftraege, hole, laeufe } from "../src/register/lesen.ts";
import { auftragVonAntonio, jaNeinFrage, ladePlugin, um } from "./aufbau.ts";

const ALLE = ["vorgeschlagen", "geparkt", "bereit", "laeuft", "wartet", "wartet_auf_abnahme", "erledigt", "verworfen"];

test("PF02 Sachfrage und „Ja“ legen keinen Auftrag an", async () => {
  const p = ladePlugin();
  um("10:00");
  const auftrag = auftragVonAntonio(p.db, "Instagram-Konto für Hermes anlegen"), frage = jaNeinFrage(p.db, auftrag, "Instagram-Konto anlegen?"), vorher = auftraege(p.db, ALLE).length;
  p.nachricht("agent:seneca:main", "m1", "Wie weit ist das Angebot?");
  assert.equal(auftraege(p.db, ALLE).length, vorher);
  p.nachricht("agent:seneca:main", "m2", "Ja");
  const r = await p.werkzeug("seneca_frage", "agent:seneca:main", "seneca", { art: "antwort", frage_id: frage, antwort: "ja", nachricht_kennung: "m2" });
  assert.equal(r.ergebnis, "angenommen");
  assert.equal(hole(p.db, "frage", frage).zustand, "beantwortet");
  const versuch = await p.werkzeug("seneca_auftrag", "agent:seneca:main", "seneca", { art: "auftrag", nachricht_kennung: "m2", wortlaut: "Ja", an: "produkt", ziel: "x", abnahme: "y" });
  assert.match(String(versuch.fehler), /schon eine Antwort/);
  const nochmal = await p.werkzeug("seneca_frage", "agent:seneca:main", "seneca", { art: "antwort", frage_id: frage, antwort: "nein", nachricht_kennung: "m2" });
  assert.equal(nochmal.ergebnis, "schon_beantwortet");
  assert.equal(auftraege(p.db, ALLE).length, vorher);
  assert.equal(laeufe(p.db, auftrag).length, 0);
});

test("PF02 Gute Fragen: schlechte gehen mit Grund zurück, gute kommen durch", async () => {
  const p = ladePlugin();
  um("10:00");
  const auftrag = auftragVonAntonio(p.db, "Staging umstellen");
  const gut = { art: "stellen", auftrag_id: auftrag, text: "Staging auf zwei Instanzen umstellen: machst du das?", was_passiert_ist: "Ich habe keinen Zugang zu Render.", wenn_nichts: "Staging bleibt, wie es ist.", empfehlung: "Du machst es",
    optionen: [{ wert: "du", text: "Du machst es", folge: "Du bekommst die Schritte" }, { wert: "zugang", text: "Zugang geben", folge: "Ich stelle selbst um" }] };
  const zurueck = async (mehr: Record<string, unknown>, grund: RegExp) => assert.match(String((await p.werkzeug("seneca_frage", "agent:seneca:main", "seneca", { ...gut, ...mehr })).fehler), grund);
  const so = (o: number) => Array.from({ length: o }, (_, i) => ({ wert: `w${i}`, text: `Weg ${i}`, folge: "Es geht weiter." }));
  await zurueck({ text: "Staging auf zwei Instanzen: wer?" }, /kein ganzer Satz/);
  await zurueck({ text: "Staging" }, /kein ganzer Satz/);
  await zurueck({ text: "Darf ich Auftrag 0mx0hlbtwa500d8fc neu hochladen?" }, /interne Nummer/);
  await zurueck({ was_passiert_ist: "Die Kette läuft noch nicht." }, /internes Wort/);
  await zurueck({ empfehlung: "Siehe A-1234" }, /internes Wort/);
  await zurueck({ was_passiert_ist: "Steht in ~/Ablage/bericht.md" }, /Dateipfad/);
  await zurueck({ optionen: [{ wert: "du", text: "Du machst es", folge: "Register wird neu geschrieben" }, gut.optionen[1]] }, /internes Wort/);
  await zurueck({ optionen: so(1) }, /Antworten/);
  await zurueck({ optionen: so(5) }, /Antworten/);
  await zurueck({ optionen: [{ wert: "du", text: "Du machst es", folge: "" }, gut.optionen[1]] }, /unvollständig/);
  assert.ok((await p.werkzeug("seneca_frage", "agent:seneca:main", "seneca", gut)).frage_id);
  assert.ok((await p.werkzeug("seneca_frage", "agent:seneca:main", "seneca", { ...gut, optionen: [...so(3), { wert: "spaeter", text: "Später", folge: "Es wartet." }] })).frage_id);
});

test("PF02 Hermes- und Bausystem-PRs prüft nur die Kette: Auftrag an den Prüfer wird abgewiesen", async () => {
  const p = ladePlugin();
  um("10:00");
  const vorher = auftraege(p.db, ALLE).length;
  for (const [i, text] of ["PR 6864 bei Hermes prüfen", "Drei Bausystem-PRs abnehmen: 65, 64, 62", "Hermes: Astro-Pull-Request freigeben"].entries()) {
    p.nachricht("agent:seneca:main", `h${i}`, text);
    const r = await p.werkzeug("seneca_auftrag", "agent:seneca:main", "seneca", { art: "auftrag", nachricht_kennung: `h${i}`, wortlaut: text, an: "pruefer", ziel: "Urteil", abnahme: "Urteil liegt vor" });
    assert.match(String(r.fehler), /prüft nur die Kette/);
  }
  assert.equal(auftraege(p.db, ALLE).length, vorher);
});
