import assert from "node:assert/strict";
import { test } from "node:test";
import { ereignisse, fragen, hole, revision } from "../src/register/lesen.ts";
import { faelligeAuftraegeJob, faelligeWirkungenJob, wahrheitPruefen } from "../src/arbeitsdienst/jobs.ts";
import { frageBeantworten, handlung, uebergang } from "../src/register/schreiben.ts";
import { auftragVonAntonio, frischesRegister, jaNeinFrage, ladePlugin, nurWach, spaeter, um } from "./aufbau.ts";

test("PF03 Uhr zuerst, iPhone zwei Sekunden später: genau eine Antwort wirkt", () => {
  const db = frischesRegister();
  um("13:50");
  const frage = jaNeinFrage(db, auftragVonAntonio(db, "Instagram-Konto anlegen"), "Instagram anlegen?");
  const vorher = revision(db);
  const uhrAntwort = () => frageBeantworten(db, { frage_id: frage, antwort: "ja", geraet: "uhr", kennung: "u1", lokal: true }).ergebnis;
  assert.equal(handlung(db, { kennung: "u1", geraet: "uhr", art: "frage.antwort", ziel: frage }, uhrAntwort), "angenommen");
  assert.equal(handlung(db, { kennung: "u1", geraet: "uhr", art: "frage.antwort", ziel: frage }, uhrAntwort), "doppelt");
  spaeter(2000);
  const zweite = frageBeantworten(db, { frage_id: frage, antwort: "nein", geraet: "iphone", kennung: "i1" });
  assert.deepEqual(zweite, { ergebnis: "schon_beantwortet", wahl: "ja", geraet: "uhr", um: um("13:50") });
  assert.equal(hole(db, "frage", frage).antwort, "ja");
  assert.ok(revision(db) > vorher);
  assert.equal(fragen(db, "offen").length, 0);
});

test("PF03 Frage eines erledigten Auftrags bleibt nicht offen", () => {
  const db = frischesRegister();
  um("09:00");
  const auftrag = auftragVonAntonio(db, "Angebot schreiben");
  const frage = jaNeinFrage(db, auftrag, "Angebot so senden?");
  const neue = jaNeinFrage(db, auftrag, "Angebot mit Rabatt senden?");
  assert.equal(hole(db, "frage", frage).zustand, "ersetzt");
  uebergang(db, "auftrag", auftrag, "verworfen", "auftrag.verwerfen");
  assert.equal(hole(db, "frage", neue).zustand, "zurueckgezogen");
  assert.ok(String(hole(db, "frage", neue).grund).length > 0);
});

test("PF03 Geparkter Auftrag schließt seine Frage mit Grund; Auftrag ohne Lauf fällt aus läuft heraus", () => {
  const db = frischesRegister();
  um("09:00");
  const parkt = auftragVonAntonio(db, "Staging umstellen");
  const frage = jaNeinFrage(db, parkt, "Staging umstellen?");
  uebergang(db, "auftrag", parkt, "geparkt", "auftrag.anhalten");
  assert.equal(hole(db, "frage", frage).zustand, "zurueckgezogen");
  assert.match(String(hole(db, "frage", frage).grund), /^Erledigt, weil/);
  const traeumt = auftragVonAntonio(db, "Bericht schreiben");
  uebergang(db, "auftrag", traeumt, "laeuft", "starteLauf");
  wahrheitPruefen(db, spaeter(60000));
  assert.equal(hole(db, "auftrag", traeumt).zustand, "laeuft");
  wahrheitPruefen(db, spaeter(11 * 60000));
  assert.equal(hole(db, "auftrag", traeumt).zustand, "bereit");
});

test("PF03 Antwort mit Bezug: Wortlaut am Auftrag, Weckruf trägt Frage und Worte, Weiterarbeit erst nach „verstanden“, Stimmt nicht öffnet wieder", async () => {
  const p = ladePlugin();
  um("10:00");
  nurWach(p.db, "produkt");
  const a = auftragVonAntonio(p.db, "Staging umstellen");
  const f = jaNeinFrage(p.db, a, "Staging auf zwei Instanzen umstellen: machst du das, oder bekommen wir Zugang?");
  uebergang(p.db, "auftrag", a, "wartet", "frage", { wartet_auf: `frage:${f}`, folge: "wartet", naechster_anlass: um("18:00") });
  um("10:01");
  const handle = (kennung: string, geraet: string, art: string, wert?: object) => (p.methode("seneca.handeln", { kennung, geraet, art, ziel: f, wert }) as { ergebnis: string }).ergebnis;
  const antworte = (kennung: string, geraet: string, wahl: string, text?: string) => handle(kennung, geraet, "frage.antwort", { wahl, text });
  assert.equal(antworte("k1", "mac", "anders", "Mach du es lieber morgen"), "angenommen");
  assert.match(antworte("k2", "iphone", "ja"), /^schon_beantwortet:anders,mac,/);
  spaeter(3000);
  assert.equal(handle("r1", "mac", "rueckgaengig"), "angenommen");
  assert.equal(hole(p.db, "frage", f).zustand, "offen");
  assert.equal(antworte("k3", "uhr", "anders", "Mach du es lieber morgen"), "angenommen");
  const wort = ereignisse(p.db, { art: "entscheidung", frage_id: f })[0];
  assert.deepEqual([wort.auftrag_id, wort.geraet, wort.satz, wort.schluessel], [a, "uhr", "Mach du es lieber morgen", "k3"]);
  spaeter(6000);
  faelligeWirkungenJob(p.db);
  await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = p.starts[0].sessionKey;
  assert.match(p.kontext(sitzung) ?? "", new RegExp(`Kennung ${f}.*Staging umstellen.*machst du das.*Antonio sagt „Mach du es lieber morgen“.*Das war .* am Gerät uhr.*seneca_verstanden`));
  assert.match(p.aufruf(sitzung, "seneca_lesen", { was: "status" })?.blockReason ?? "", /Mach du es lieber morgen/);
  assert.ok((await p.werkzeug("seneca_verstanden", sitzung, "produkt", { deutung: " ", satz: "Ich warte." })).fehler);
  assert.match(String(await p.werkzeug("seneca_verstanden", sitzung, "produkt", { deutung: "Antonio stellt morgen selbst um.", satz: "Ich bereite die Zugänge vor." })), /Bestätigt/);
  assert.equal(p.aufruf(sitzung, "seneca_lesen", { was: "status" }), undefined);
  assert.equal(ereignisse(p.db, { art: "antwort.verstanden", auftrag_id: a })[0].satz, "verstanden: Antonio stellt morgen selbst um. Ich bereite die Zugänge vor.");
  assert.equal(handle("s1", "mac", "frage.stimmt_nicht"), "angenommen");
  assert.equal(handle("s2", "iphone", "frage.stimmt_nicht"), "abgelehnt:keine_antwort");
  assert.equal(hole(p.db, "frage", f).zustand, "offen");
  spaeter(1000);
  assert.equal(antworte("k4", "iphone", "ja"), "angenommen");
  spaeter(6000);
  faelligeWirkungenJob(p.db);
  assert.match(p.aufruf(sitzung, "seneca_lesen", { was: "status" })?.blockReason ?? "", /wählt „Ja“/);
});
