import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { faelligeAuftraegeJob } from "../src/arbeitsdienst/jobs.ts";
import { rundgangVorbereiten } from "../src/arbeitsdienst/rundgang.ts";
import { anlaesseJob } from "../src/lernen/anlass.ts";
import { auftraege, fragen, hole, laeufe } from "../src/register/lesen.ts";
import { regelListe, regelText } from "../src/regeln.ts";
import { anzeigeSetzen, eintragSetzen } from "../src/register/schreiben.ts";
import { HEBEL, auftragVonAntonio, ladePlugin, nurWach, spaeter, um } from "./aufbau.ts";

const S = "agent:seneca:main";

test("PF09 Skill und Satz beim Nachbessern stehen im Kontext des Laufs", async () => {
  const p = ladePlugin();
  um("10:00");
  nurWach(p.db, "produkt");
  const zustand = mkdtempSync(join(tmpdir(), "seneca-zustand-")), werkstatt = join(zustand, "agents", "produkt", "agent", "workshop-skills", "recherchieren");
  mkdirSync(werkstatt, { recursive: true });
  writeFileSync(join(werkstatt, "SKILL.md"), "Schritt 3: kurz, immer mit Link.");
  process.env.OPENCLAW_STATE_DIR = zustand;
  const a = auftragVonAntonio(p.db, "Recherche zu Boardinghouse-Preisen", { arbeitsart: "recherchieren" });
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  const erster = String(laeufe(p.db, a)[0].sitzung);
  assert.ok(p.kontext(erster)?.includes("Schritt 3: kurz, immer mit Link."));
  await p.werkzeug("seneca_fortschreiben", erster, "produkt", { ...HEBEL, letzter_stand: "Preise gesammelt", naechster_schritt: "Abnahme", ergebnis: "fertig", beleg: "Ablage/preise.md" });
  p.ende(erster);
  assert.equal(hole(p.db, "auftrag", a).zustand, "wartet_auf_abnahme");
  p.methode("seneca.handeln", { kennung: "nb1", geraet: "mac", art: "abnahme.nachbessern", ziel: a, wert: "Bitte immer mit Quellenangabe" });
  await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, a).at(-1)?.sitzung);
  assert.match(String(p.kontext(sitzung)), /Kennung nb1\): „Bitte immer mit Quellenangabe“/);
});

test("PF09 Statistik von selbst: zweite Standfrage, neue Datenart und neues Projekt werden ein Auftrag; ungesehen wird grau, Ansehen macht sie wieder aktiv", async () => {
  const p = ladePlugin();
  um("10:00");
  const statistikAuftraege = () => auftraege(p.db, ["bereit"]).filter((a) => a.arbeitsart === "oberflaeche_bauen");
  const frage = (satz: string) => p.werkzeug("seneca_statistik", S, "seneca", { art: "frage", thema: "Kniebeuge", satz, an: "trainer" });
  assert.match(String((await frage("Wie läuft die Kniebeuge?")).satz), /^Gemerkt/);
  assert.equal(statistikAuftraege().length, 0);
  spaeter(3 * 86400000);
  assert.match(String((await frage("Und, wie weit bin ich bei der Kniebeuge?")).satz), /Ich lege dir dafür eine Übersicht an/);
  assert.deepEqual(statistikAuftraege().map((a) => [a.verantwortlich, a.quelle]), [["trainer", "eigene_idee"]]);
  await frage("Kniebeuge?");
  assert.equal(statistikAuftraege().length, 1);
  eintragSetzen(p.db, { art: "lauf", werte: { km: 5 }, zeit: um("07:00"), quelle: "iphone" });
  anlaesseJob(p.db);
  assert.equal(statistikAuftraege().length, 1);
  eintragSetzen(p.db, { art: "satz", werte: { u: "Kniebeuge", kg: 80, w: 5 }, zeit: um("08:00"), quelle: "garmin" });
  eintragSetzen(p.db, { art: "lauf", werte: { km: 6 }, zeit: um("09:00"), quelle: "iphone" });
  anlaesseJob(p.db);
  assert.deepEqual(statistikAuftraege().map((a) => a.titel).sort(), ["Übersicht: Und, wie weit bin ich bei der Kniebeuge?", "Übersicht: neue Daten satz aus garmin"]);
  await p.werkzeug("seneca_projekt", S, "seneca", { name: "Ultra", worum: "100 km am Stück bis Juni", phasen: [{ name: "Basis", zustand: "jetzt", eintraege: [{ titel: "Lauf", wann: um("07:30"), art: "lauf" }, { titel: "Gym", wann: um("18:00"), art: "kraft" }, { titel: "Dehnen", wann: um("20:00"), art: "mobilitaet" }] }] }); await p.werkzeug("seneca_projekt", S, "seneca", { name: "Ultra", satz: "läuft" });
  p.methode("seneca.handeln", { kennung: "pa1", geraet: "mac", art: "projekt.abhaken", ziel: `Ultra|${um("18:00")}|Gym` }); assert.deepEqual((p.methode("seneca.stand", { geraet: "mac" }) as { projekte: { liste: { name: string; phasen: { eintraege: { erledigt: boolean }[] }[] }[] } }).projekte.liste.find((x) => x.name === "Ultra")?.phasen[0].eintraege.map((e) => e.erledigt), [true, true, false]); assert.match(String(await p.werkzeug("seneca_lesen", S, "seneca", { was: "projekt", id: "Ultra" })), /Ultra: 100 km am Stück bis Juni\. Stand: läuft\n.*Meilenstein „Basis“ \(jetzt\)[\s\S]*Gym · \? min · kraft · erledigt[\s\S]*Dehnen · \? min · mobilitaet · offen/);
  assert.equal(statistikAuftraege().filter((a) => a.titel === "Übersicht: 100 km am Stück bis Juni").length, 1);
  const id = anzeigeSetzen(p.db, { projekt: "Training", art: "statistik", titel: "Wochen-km", werte: { metrik: "lauf.km", grund: "Weg zu 100 km" }, besitzer: "trainer" });
  assert.match(String((await p.werkzeug("seneca_statistik", S, "seneca", { art: "sicht" })).satz), /Wochen-km“ \(Training, von trainer, aktiv\): Weg zu 100 km; angesehen nie/);
  rundgangVorbereiten(p.db, { verantwortlich: "seneca" }, spaeter(15 * 86400000));
  assert.equal(hole(p.db, "anzeige", id).zustand, "grau");
  assert.ok(fragen(p.db, "offen").some((f) => f.text === "Kann die Anzeige „Wochen-km“ weg?"));
  p.methode("seneca.handeln", { kennung: "sa1", geraet: "mac", art: "anzeige.angesehen", ziel: id });
  assert.equal(hole(p.db, "anzeige", id).zustand, "aktiv");
});

test("PF09 Sperre: jede Alltagsaufgabe hat genau einen Weg; ein weiterer Weg und der Griff in die Registerdatei sind zu", () => {
  const p = ladePlugin(), wege = regelListe("alltag_wege").map((e) => e.split(":")), eigene = wege.map((w) => w[1]).filter((n) => n.startsWith("seneca_"));
  assert.deepEqual([new Set(wege.map((w) => w[0])).size, new Set(wege.map((w) => w[1])).size, wege.filter((w) => w[2] === "ausgang").every((w) => regelText("aussen_werkzeuge").includes(w[1]))], [wege.length, wege.length, true]);
  assert.deepEqual(p.namen().filter((n) => n.startsWith("seneca_")).sort(), eigene.sort());
  const zu = (werkzeug: string, params = {}) => p.aufruf(S, werkzeug, params)?.block;
  assert.deepEqual([zu("seneca_zweiter_weg"), zu("write", { path: "/h/.openclaw/seneca/register.sqlite" }), zu("exec", { command: "python3 -c 'x' /h/.openclaw/seneca/register.sqlite" }), zu("mcp__openclaw__seneca_todo"), zu("mcp__fremd__seneca_todo"), zu("seneca_zweiter_seneca_todo")], [true, true, true, undefined, true, true]);
});
