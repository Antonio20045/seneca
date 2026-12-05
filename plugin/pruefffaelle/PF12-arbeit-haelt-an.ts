import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, symlinkSync, utimesSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { aboFehler, aboFrei, kontenJob } from "../src/arbeitsdienst/abo.ts";
import { knotenJob, signiere } from "../src/arbeitsdienst/rechenknoten.ts";
import { lageJob } from "../src/arbeitsdienst/lage.ts";
import { faelligeAuftraegeJob, faelligeWirkungenJob, laeufePruefenJob, pflegenJob } from "../src/arbeitsdienst/jobs.ts";
import { regelMs, regelZahl } from "../src/regeln.ts";
import { rolle } from "../src/team.ts";
import { auftraege, ereignisse, fragen, hole, laeufe, uhr, wert } from "../src/register/lesen.ts";
import { auftragSetzen, frageStellen, uebergang, wertSetzen } from "../src/register/schreiben.ts";
import { auftragVonAntonio, github, jaNeinFrage, ladePlugin, nurWach, regelnMit, spaeter, um } from "./aufbau.ts";

test("PF12 Jeder Lauf und jede Chat-Antwort beginnt informiert: Lage mit Datum, Uhrzeit, Dauerziel und Ketten, dann Rolle, Ziel, Abnahme und letzter Stand ungekürzt, Altes als ALT, Regelblöcke nur wo sie gelten", async () => {
  const p = ladePlugin(), jetzt = um("10:00"), ordner = mkdtempSync(join(tmpdir(), "bahnen-")); nurWach(p.db, "produkt");
  mkdirSync(join(ordner, "paket-9")); writeFileSync(join(ordner, "paket-9", "phase"), JSON.stringify({ phase: "halt", seit: 1, pid: 999999 })); writeFileSync(join(ordner, "paket-9", "halt.txt"), "Konflikt mit main"); utimesSync(join(ordner, "paket-9", "phase"), new Date(jetzt - 100 * 60000), new Date(jetzt - 100 * 60000));
  await lageJob(p.db, github({ ziel: [{ number: 11, createdAt: "2026-11-20T10:00:00Z", closedAt: null }, { number: 12, createdAt: "2026-11-20T10:00:00Z", closedAt: "2026-11-26T10:00:00Z" }] }), ordner, undefined, () => "");
  const a = auftragVonAntonio(p.db, "Hermes-Datenbank umbauen", { ziel: "Datenbank umgebaut", abnahme: "Bericht Plan gegen Stand mit Belegen" });
  spaeter(6000); await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, a)[0].sitzung), k = String(p.kontext(sitzung)), stelle = (t: string | RegExp) => k.search(t);
  assert.match(k, /^Jetzt: Freitag, 27\.11\.2026, \d\d:\d\d Uhr \(Berlin\)/);
  assert.match(k, /Dauerziel \(der Code misst, nicht du\): Offene Umbau-Pakete[^\n]*bis 20\.12\.2026\.\nGemessen um \d\d:\d\d: 1 offene Pakete \(vor 24 Std 2, vor 7 Tagen 0\)\. Nötig 0,3 je Woche, geschafft -1,0 je Woche: dahinter\./);
  assert.match(k, /Kette 9: Halt seit 1 Std 40 Min \(Konflikt mit main\)/); assert.match(k, /Hauptzweig: grün/);
  assert.ok(stelle("Jetzt:") < stelle("Ich baue Antonios Produkte") && stelle("Ich baue Antonios Produkte") < stelle("Ziel: Datenbank umgebaut\nAbnahme: Bericht Plan gegen Stand") && stelle("Abnahme: Bericht") < stelle("Letzter Stand: noch nichts"));
  assert.doesNotMatch(k, /Meetings: Jedes Meeting|Modellwahl: Wer einen Auftrag/);
  const klein = regelnMit({ kontext_zeichen: "300" }), kurz = String(p.kontext(sitzung)); klein();
  assert.match(kurz, /Ich baue Antonios Produkte[\s\S]*Abnahme: Bericht Plan gegen Stand[\s\S]*Letzter Stand: noch nichts/, "Rolle, Ziel, Abnahme und Stand fallen nie weg");
  const chat = String(p.kontext("agent:produkt:main"));
  assert.match(chat, /^Jetzt: Freitag[\s\S]*Kette 9: Halt[\s\S]*Ich baue Antonios Produkte[\s\S]*Meetings: Jedes Meeting/);
  await p.werkzeug("seneca_fortschreiben", sitzung, "produkt", { letzter_stand: "Schritt 1 fertig", naechster_schritt: "Schritt 2", ergebnis: "weiter" }); p.ende(sitzung);
  spaeter(25 * 3600000); await faelligeAuftraegeJob(p.db, p.starte);
  assert.match(String(p.kontext(String(laeufe(p.db, a)[1].sitzung))), /Letzter Stand \(ALT, vor 1 Tagen 1 Std; kein Fakt, prüfe es neu\): Schritt 1 fertig/);
  assert.match(String(p.kontext(String(laeufe(p.db, a)[1].sitzung))), /Gemessen um \d\d:\d\d \(ALT, vor 1 Tagen 1 Std[^)]*\)/);
  for (const wer of ["produkt", "engineer", "seneca"]) assert.ok(rolle(wer).length <= regelZahl("kontext_zeichen"), `${wer}: Rolle passt in den Kontext`);
});

test("PF12 ruhender Mitarbeiter wird nie geweckt und wacht nach dem Ende von selbst auf", async () => {
  const p = ladePlugin(); um("09:00");
  const bis = um("12:00");
  um("09:00");
  wertSetzen(p.db, "ruht:produkt", "ja", "seneca", bis);
  const a = auftragVonAntonio(p.db, "Telco-Radar soll nichts machen");
  for (const t of ["09:01", "09:30", "10:00", "11:59"]) {
    um(t);
    await faelligeAuftraegeJob(p.db, p.starte);
  }
  assert.equal(p.starts.length, 0);
  um("12:00");
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(p.starts.length, 1);
  assert.equal(hole(p.db, "auftrag", a).zustand, "laeuft");
  const sperre = join(mkdtempSync(join(tmpdir(), "sperre-")), "startsperre"), b = auftragVonAntonio(p.db, "Zweiter Auftrag, startet erst nach der Sperre", { verantwortlich: "engineer" });
  writeFileSync(sperre, String(spaeter(10000) + 60000));
  assert.equal(await faelligeAuftraegeJob(p.db, p.starte, sperre), uhr.jetzt() + regelMs("takt_s"));
  assert.deepEqual([p.starts.length, hole(p.db, "auftrag", b).zustand], [1, "bereit"], "Startsperre: laufende Arbeit bleibt, nichts Neues startet");
  spaeter(61000);
  await faelligeAuftraegeJob(p.db, p.starte, sperre);
  assert.deepEqual([p.starts.length, hole(p.db, "auftrag", b).zustand], [2, "laeuft"], "Sperre abgelaufen: der Auftrag startet");
  const zurueck = regelnMit({});
  writeFileSync(`${process.env.SENECA_REGELN}.lokal`, "anstoss_min 30\nlauf_fehlt_min 11\n");
  assert.deepEqual([regelZahl("anstoss_min"), regelZahl("lauf_fehlt_min")], [30, 11], "lokale Zeilen ergänzen und überschreiben die versionierten");
  zurueck();
});

test("PF12 Hohe Kosten halten nichts an: keine Kostenfrage, der Auftrag läuft weiter", async () => {
  const p = ladePlugin(); um("09:00");
  const teuer = auftragVonAntonio(p.db, "Teure Recherche");
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, teuer)[0].sitzung);
  await p.werkzeug("seneca_fortschreiben", sitzung, "produkt", { letzter_stand: "halb", naechster_schritt: "weiter", ergebnis: "weiter" });
  p.ende(sitzung, 4000000);
  assert.ok(Number(laeufe(p.db, teuer)[0].kosten_cent) > 1000);
  await faelligeAuftraegeJob(p.db, p.starte);
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(fragen(p.db, "offen").length, 0);
  assert.equal(hole(p.db, "auftrag", teuer).zustand, "laeuft");
  assert.equal(laeufe(p.db, teuer).length, 2);
});

test("PF12 Übergabe ohne ziel und abnahme wird abgeleitet, ohne wortlaut und titel abgelehnt, „undefined“ wird nie gespeichert", async () => {
  const p = ladePlugin(); um("09:00");
  const a = auftragVonAntonio(p.db, "Datenbank umbauen"); spaeter(6000); await faelligeAuftraegeJob(p.db, p.starte);
  const gib = (mehr: object) => p.werkzeug("seneca_auftrag", String(laeufe(p.db, a)[0].sitzung), "produkt", { art: "unterauftrag", eltern_id: a, an: "trainer", ...mehr });
  assert.match(String((await gib({ ziel: "undefined", titel: "null" })).fehler), /wortlaut.*titel.*ziel.*abnahme/);
  const k = hole(p.db, "auftrag", (await gib({ wortlaut: "Plan prüfen", ziel: "undefined", abnahme: "null" })).auftrag_id);
  assert.deepEqual([k.titel, k.wortlaut, k.ziel, k.abnahme], ["Plan prüfen", "Plan prüfen", "Plan prüfen", "Ergebnis mit Beleg"]);
});

test("PF12 Alte Kostenfrage wird zurückgezogen, der Auftrag läuft von selbst weiter", async () => {
  const p = ladePlugin(); um("09:00");
  const a = auftragVonAntonio(p.db, "Alter Rahmenfall");
  const frage = frageStellen(p.db, { auftrag_id: a, von: "arbeitsdienst:kostenrahmen", art: "auswahl", text: "Weitermachen bis 1,00 €?", was_passiert_ist: "x", wenn_nichts: "y", empfehlung: "z",
    optionen: [{ wert: "weiter", text: "Weiter", folge: "a" }, { wert: "anhalten", text: "Anhalten", folge: "b" }] });
  uebergang(p.db, "auftrag", a, "wartet", "kostenrahmen", { wartet_auf: `frage:${frage}`, folge: "ruht", naechster_anlass: uhr.jetzt() + 86400000 });
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(hole(p.db, "frage", frage).zustand, "zurueckgezogen");
  assert.equal(hole(p.db, "auftrag", a).zustand, "laeuft");
});

test("PF12 Aufwachen zum Nachfassen zieht Antonios Frage nicht zurück, Verwerfen schon", () => {
  const p = ladePlugin(); um("09:00");
  const a = auftragVonAntonio(p.db, "Staging-Name klären"), f = jaNeinFrage(p.db, a, "Staging-Name festlegen?");
  uebergang(p.db, "auftrag", a, "wartet", "frage", { wartet_auf: `frage:${f}`, folge: "Ruht.", naechster_anlass: uhr.jetzt() });
  uebergang(p.db, "auftrag", a, "bereit", "nachfassen", { naechster_anlass: uhr.jetzt() });
  assert.equal(hole(p.db, "frage", f).zustand, "offen");
  uebergang(p.db, "auftrag", a, "verworfen", "antonio");
  assert.equal(hole(p.db, "frage", f).zustand, "zurueckgezogen");
});

test("PF12 Konto am Limit: sofort das nächste Konto; alle voll: ein Satz an Antonio, Team jetzt zeigt den Grund", async () => {
  const datei = join(mkdtempSync(join(tmpdir(), "konto-")), "konto-wahl"), zurueck = regelnMit({ konto_wahl_datei: datei }), p = ladePlugin(), auf = (i: number) => p.starts[i].model.split("@")[1];
  um("09:00"); const id = auftragVonAntonio(p.db, "Etwas bauen"), zwei = auftragVonAntonio(p.db, "Etwas prüfen", { verantwortlich: "engineer" }), job = () => faelligeAuftraegeJob(p.db, p.starte);
  const limit = (...i: number[]) => i.forEach((n) => p.haken("agent_end", { messages: [], success: false, error: `All models failed (2): anthropic/claude-sonnet-5-5: You've hit your weekly limit · resets Dec ${6 + ["anthropic:antonio", "anthropic:sundartha", "anthropic:regius"].indexOf(auf(n))}, 12am (Europe/Berlin) (rate_limit)` }, { sessionKey: p.starts[n].sessionKey }));
  spaeter(6000); await job(); limit(0); assert.deepEqual([wert(p.db, "hinweis:abos")?.wert ?? "", readFileSync(datei, "utf8").split("\n").slice(1).join(" ")], ["", "bestes=1 meiden= "]);
  limit(1); await job(); assert.deepEqual([0, 1, 2, 3].map(auf), ["anthropic:antonio", "anthropic:antonio", "anthropic:sundartha", "anthropic:sundartha"]);
  assert.equal(wert(p.db, "hinweis:abos")?.wert, "Konto 1 am Limit bis So., 6.12., 00:00, Konto 2 frei, Konto 3 frei; Läufe und Ketten nutzen Konto 3, 2.");
  assert.match(readFileSync(datei, "utf8"), /\nbestes=3\nmeiden=1\n$/);
  limit(2, 3); await job(); limit(4, 5); spaeter(regelMs("team_luecke_s") + 1000); await job();
  assert.deepEqual([p.starts.length, laeufe(p.db, id).map((l) => l.grund), hole(p.db, "auftrag", zwei).fehlversuche], [6, ["Konto 1 am Limit", "Konto 3 am Limit", "Konto 2 am Limit"], 0]);
  assert.deepEqual(fragen(p.db, "offen").map((f) => [f.art, f.text]), [["mitteilung", "Alle Claude-Konten sind am Limit, ab So., 6.12., 00:00 arbeiten die Mitarbeiter von selbst weiter."]]);
  const team = p.methode("seneca.stand", { geraet: "mac" }) as { mitarbeiter: { id: string; haelt: { satz: string }[] }[] };
  assert.deepEqual(["produkt", "engineer"].map((n) => team.mitarbeiter.find((m) => m.id === n)?.haelt[0]?.satz), Array(2).fill("hält: alle Konten am Limit bis So., 6.12., 00:00"));
  assert.match(readFileSync(datei, "utf8"), /\nmeiden=1 3 2\n$/);
  spaeter(regelMs("abo_pruefen_h")); await job(); assert.deepEqual([p.starts.length, auf(6), fragen(p.db, "offen").length], [8, "anthropic:antonio", 1]);
  aboFrei(p.db, "anthropic:antonio", uhr.jetzt(), "produkt"); assert.deepEqual([fragen(p.db, "offen").length, wert(p.db, "hinweis:abos")?.wert], [0, "Konto 1 frei, Konto 2 am Limit bis Di., 8.12., 00:00, Konto 3 am Limit bis Mo., 7.12., 00:00; Läufe und Ketten nutzen Konto 1."]); zurueck();
});

test("PF12 Fremde Konto-Reihenfolge: Limit von Konto 2 trifft nur Konto 2, falsche Sperren von 1 und 3 verschwinden, Antonio hört nichts", async () => {
  const datei = join(mkdtempSync(join(tmpdir(), "konto-")), "konto-wahl"), zurueck = regelnMit({ konto_wahl_datei: datei }), p = ladePlugin(), s = (a: string) => wert(p.db, `abo_pause:${a}`)?.wert, bis = Date.UTC(2026, 11, 5, 23);
  um("09:00");
  auftragVonAntonio(p.db, "Etwas bauen"); spaeter(6000);
  for (const k of ["regius", "sundartha:engineer", "antonio:engineer", "regius:engineer"]) wertSetzen(p.db, `abo_pause:anthropic:${k}`, "am Limit", "arbeitsdienst", bis);
  spaeter(1000); kontenJob(p.db, dirname(datei));
  const echt = "You've hit your weekly limit · resets Dec 6, 12am (Europe/Berlin)";
  aboFehler(p.db, "anthropic:regius", echt, uhr.jetzt()); wertSetzen(p.db, "abo_pause:eigen:engineer", "frei", "arbeitsdienst", uhr.jetzt());
  assert.equal(aboFehler(p.db, "anthropic:antonio", echt, uhr.jetzt(), "engineer"), "Konto 2 am Limit", "derselbe Reset-Zeitpunkt gehört zu Konto 2, nicht zum gewählten Konto 1");
  assert.deepEqual([s("anthropic:antonio:engineer"), s("anthropic:antonio")], ["frei", undefined]);
  assert.deepEqual(["sundartha:engineer", "antonio:engineer", "regius:engineer", "eigen:engineer"].map((k) => s(k.startsWith("eigen") ? k : `anthropic:${k}`)), ["frei", "frei", "am Limit", "Konto 2 am Limit"]);
  assert.match(readFileSync(datei, "utf8"), /\nbestes=[13]\nmeiden=2\n$/);
  assert.equal(fragen(p.db, "offen").length, 0);
  assert.match(String(wert(p.db, "hinweis:abos")?.wert), /^Konto 1 frei, Konto 2 am Limit bis So\., 6\.12\., 00:00, Konto 3 frei;/);
  zurueck();
});

test("PF12 Dauerauftrag läuft 10 Tage ohne Rahmen-Frage", async () => {
  const p = ladePlugin(); um("07:00", "2026-11-30");
  nurWach(p.db, "produkt");
  pflegenJob(p.db, `${process.env.TMPDIR ?? "/tmp"}/seneca-pf12-sicherung`);
  const rundgang = auftraege(p.db, ["bereit"]).find((a) => a.verantwortlich === "produkt" && a.arbeitsart === "rundgang");
  assert.ok(rundgang); auftragSetzen(p.db, String(rundgang.id), { stufe_fest: "haiku" }, "Test: nach gescheitertem freiem Lauf");
  for (let tag = 0; tag < 10; tag++) {
    um("09:00", `2026-12-${String(tag + 1).padStart(2, "0")}`);
    await faelligeAuftraegeJob(p.db, p.starte);
    const l = laeufe(p.db, String(rundgang.id)).at(-1);
    assert.equal(l?.zustand, "laeuft");
    await p.werkzeug("seneca_fortschreiben", String(l?.sitzung), "produkt", { letzter_stand: "Rundgang", naechster_schritt: "morgen", ergebnis: "weiter" });
    p.ende(String(l?.sitzung), 26000);
    faelligeWirkungenJob(p.db);
  }
  assert.equal(laeufe(p.db, String(rundgang.id)).length, 10); assert.equal(hole(p.db, "auftrag", String(rundgang.id)).stufe_fest, null);
  assert.equal(fragen(p.db, "offen").length, 0);
});

const abbruch = async () => ({ code: 0, stderr: "" });
const stupseNie = async () => false;

test("PF12 Anstupsen von selbst: still seit 30 min wird gestupst, ohne Schritt danach beendet und neu angesetzt, geht Steuern nicht, sofort; Werkzeuge zählen als Schritt", async () => {
  const q = ladePlugin(); um("09:00");
  const lang = auftragVonAntonio(q.db, "Wartet auf die Kette");
  spaeter(6000);
  await faelligeAuftraegeJob(q.db, q.starte);
  const warte = String(laeufe(q.db, lang)[0].sitzung);
  um("09:05");
  q.aufruf(warte, "exec", { command: "sleep 1200" });
  for (const [t, zustand] of [["09:25", "laeuft"], ["09:34", "laeuft"], ["09:40", "haengt"]]) {
    um(t);
    await laeufePruefenJob(q.db, async () => true, async () => ({ code: 0, stderr: "" }));
    assert.equal(laeufe(q.db, lang)[0].zustand, zustand, `${t}: ein Werkzeug läuft, hängt erst nach werkzeug_max_min Stille`);
  }
  for (const geht of [true, false]) {
    const p = ladePlugin(); um("09:00");
    const a = auftragVonAntonio(p.db, "Lange Recherche");
    spaeter(6000);
    await faelligeAuftraegeJob(p.db, p.starte);
    const sitzung = String(laeufe(p.db, a)[0].sitzung), gestupst: string[] = [], befehle: string[][] = [], stupse = async (s: string, text: string) => (gestupst.push(`${s}: ${text}`), geht);
    const abbruchMerken = async (argv: string[]) => (befehle.push(argv), { code: 0, stderr: "" });
    um("09:25");
    p.haken("after_tool_call", { toolName: "exec", params: { command: "gh pr checks 1" }, toolCallId: `w-${geht}`, durationMs: 5 }, { sessionKey: sitzung });
    um("09:45");
    await laeufePruefenJob(p.db, stupse, abbruchMerken);
    assert.deepEqual([gestupst.length, laeufe(p.db, a)[0].zustand], [0, "haengt"]);
    um("09:56");
    await laeufePruefenJob(p.db, stupse, abbruchMerken);
    assert.equal(fragen(p.db, "offen").filter((x) => x.von === "arbeitsdienst:haengt").length, 0);
    assert.equal(gestupst.length, 1);
    assert.equal(laeufe(p.db, a)[0].zustand === "abgebrochen", !geht);
    if (geht) {
      um("10:01");
      await laeufePruefenJob(p.db, stupse, abbruchMerken);
      assert.notEqual(laeufe(p.db, a)[0].zustand, "abgebrochen");
      um("10:07");
      await laeufePruefenJob(p.db, stupse, abbruchMerken);
      assert.equal(gestupst.length, 1);
    }
    assert.deepEqual([laeufe(p.db, a)[0].zustand, hole(p.db, "auftrag", a).zustand], ["abgebrochen", "bereit"]);
    assert.deepEqual(befehle.map((b) => [b[3], JSON.parse(b[6]).sessionKey]), [["chat.abort", sitzung]]);
  }
});

test("PF12 Auftrag verworfen oder geparkt, Stopp von außen: Lauf bricht ab und steht abgebrochen im Register, keine Hängt-Frage; Fehler-Ende wird auch im Gateway beendet", async () => {
  for (const art of ["auftrag.verwerfen", "auftrag.anhalten"]) {
    const p = ladePlugin(); um("09:00");
    const a = auftragVonAntonio(p.db, "Probe");
    spaeter(6000); await faelligeAuftraegeJob(p.db, p.starte);
    const sitzung = String(laeufe(p.db, a)[0].sitzung);
    p.methode("seneca.handeln", { kennung: art, geraet: "iphone", art, ziel: a });
    const befehle: string[][] = [];
    um("09:01");
    await laeufePruefenJob(p.db, stupseNie, async (argv) => (befehle.push(argv), { code: 0, stderr: "" }));
    assert.deepEqual(befehle.map((b) => b.slice(1, 4).concat(JSON.parse(b[6]).sessionKey)), [["gateway", "call", "chat.abort", sitzung]]);
    assert.equal(laeufe(p.db, a)[0].zustand, "abgebrochen");
    assert.equal(laeufe(p.db, a)[0].grund, art === "auftrag.verwerfen" ? "Auftrag verworfen" : "Auftrag geparkt");
    um("10:00");
    await laeufePruefenJob(p.db, stupseNie, abbruch);
    assert.equal(fragen(p.db, "offen").length, 0);
    assert.equal(befehle.length, 1);
  }
  const p = ladePlugin(); um("09:00"); const a = auftragVonAntonio(p.db, "Probe 2");
  spaeter(6000); await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, a)[0].sitzung);
  p.haken("run_stopped", { source: "client", sessions: [{ agentId: "produkt", sessionKey: sitzung }], runIds: ["run-1"] }, {});
  assert.deepEqual([laeufe(p.db, a)[0].zustand, laeufe(p.db, a)[0].grund, hole(p.db, "auftrag", a).zustand], ["abgebrochen", "gestoppt", "geparkt"]);
  p.ende(sitzung);
  assert.equal(laeufe(p.db, a)[0].grund, "gestoppt");
  const b = auftragVonAntonio(p.db, "Probe 3"), fehler = { messages: [{ role: "assistant", stopReason: "error" }], success: false, error: "429" }; spaeter(6000); await faelligeAuftraegeJob(p.db, p.starte);
  const s2 = String(laeufe(p.db, b)[0].sitzung); p.haken("agent_end", fehler, { sessionKey: s2 }); p.haken("agent_end", fehler, { sessionKey: s2 }); await new Promise((r) => setImmediate(r));
  assert.deepEqual(p.befehle.filter((x) => x[3] === "chat.abort").map((x) => JSON.parse(x[6]).sessionKey), [s2, s2], "Fehler-Ende auch im Gateway beenden, sonst wiederholt OpenClaw ohne Ende");
});

test("PF12 Rechenknoten: AWS-Signatur nach Vorgabe, Start nur bei Bedarf, Stopp nach Leerlauf, ohne Zugang still aus", async () => {
  const beispiel = signiere({ zugang: "AKIDEXAMPLE", geheimnis: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY" },
    { host: "iam.amazonaws.com", region: "us-east-1", dienst: "iam", zeit: Date.UTC(2015, 7, 30, 12, 36), query: { Action: "ListUsers", Version: "2010-05-08" } });
  assert.match(beispiel.kopf.authorization, /Signature=5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7$/);
  const aufrufe: string[] = [], aws = createServer((req, res) => (aufrufe.push(new URL(String(req.url), "http://x").searchParams.get("Action") ?? ""), res.end("<ok/>")));
  await new Promise<void>((fertig) => aws.listen(0, "127.0.0.1", fertig));
  const zurueck = regelnMit({ rechenknoten_aws_url: `http://127.0.0.1:${(aws.address() as AddressInfo).port}/` }), p = ladePlugin(), zugang = { zugang: "AKIDTEST", geheimnis: "geheim-test" };
  const keine = async () => [];
  um("09:00");
  await knotenJob(p.db, zugang, keine);
  assert.deepEqual(aufrufe, []);
  const a = auftragVonAntonio(p.db, "Formular im Browser ausfüllen", { arbeitsart: "browser" });
  spaeter(6000);
  await knotenJob(p.db, {}, keine);
  assert.deepEqual(aufrufe, []);
  await knotenJob(p.db, zugang, keine);
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.deepEqual(aufrufe, ["StartInstances"]);
  assert.equal(p.starts.length, 0);
  await knotenJob(p.db, zugang, async () => [{ name: "rechenknoten", ollama: false }]);
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(laeufe(p.db, a)[0].ort, "rechenknoten");
  assert.match(p.starts[0].message, /exec host=rechenknoten/);
  p.ende(String(laeufe(p.db, a)[0].sitzung), 100);
  p.methode("seneca.handeln", { kennung: "v1", geraet: "iphone", art: "auftrag.verwerfen", ziel: a });
  um("09:20");
  await knotenJob(p.db, zugang, keine);
  assert.deepEqual(aufrufe, ["StartInstances"]);
  um("09:45");
  await knotenJob(p.db, zugang, keine);
  await knotenJob(p.db, zugang, keine);
  assert.deepEqual(aufrufe, ["StartInstances", "StopInstances"]);
  zurueck();
  aws.close();
});

test("PF12 Arbeitsdateien verfallen nach Frist, verknüpfte bleiben; Sicherung einmal am Tag", async () => {
  const ablage = mkdtempSync(join(tmpdir(), "ablage-")), passwort = join(ablage, "passwort");
  writeFileSync(passwort, "x");
  const zurueck = regelnMit({ ablage_pfad: ablage, sicherung_passwort: passwort }), p = ladePlugin();
  um("09:00", "2026-12-10");
  const datei = (rel: string, alt: boolean) => {
    mkdirSync(dirname(join(ablage, rel)), { recursive: true });
    writeFileSync(join(ablage, rel), rel);
    const zeit = new Date(alt ? "2026-12-02" : "2026-12-09");
    utimesSync(join(ablage, rel), zeit, zeit);
  };
  datei("_arbeit/produkt/tmp/roh.txt", true);
  datei("_arbeit/produkt/ergebnis.md", true);
  datei("_arbeit/produkt/neu.txt", false);
  datei("sundartha/alt.md", true); symlinkSync(join(ablage, "sundartha"), join(ablage, "_arbeit/produkt/verweis")); symlinkSync(join(ablage, "_arbeit"), join(ablage, "_arbeit/produkt/schleife"));
  const a = auftragVonAntonio(p.db, "Etwas bauen");
  auftragSetzen(p.db, a, { ergebnis: "Siehe _arbeit/produkt/ergebnis.md" });
  const befehle: string[][] = [], befehl = async (argv: string[]) => (befehle.push(argv), { code: 0, stderr: "" });
  await pflegenJob(p.db, join(ablage, "sicherung"), befehl);
  assert.deepEqual(["_arbeit/produkt/tmp/roh.txt", "_arbeit/produkt/ergebnis.md", "_arbeit/produkt/neu.txt", "sundartha/alt.md"].map((r) => existsSync(join(ablage, r))), [false, true, true, true]);
  assert.equal(existsSync(join(ablage, "_arbeit/produkt/tmp")), false);
  assert.deepEqual(befehle.map((b) => b.includes("restic") ? b[5] : b[1]), ["backup", "backup", "forget"]);
  assert.ok(befehle[1].some((x) => x.endsWith(".sqlite")));
  spaeter(3600000);
  await pflegenJob(p.db, join(ablage, "sicherung"), befehl);
  assert.equal(befehle.length, 3);
  um("09:00", "2026-12-11");
  await assert.rejects(pflegenJob(p.db, join(ablage, "sicherung"), async () => ({ code: 1, stderr: "kaputt" })), /kaputt/);
  zurueck();
});

test("PF12 Ablage: Fertiges wandert in den Projektordner, Unbekanntes bleibt; Eingang wird nach einem Tag einsortiert, Unsicheres bleibt", async () => {
  const ablage = mkdtempSync(join(tmpdir(), "ablage-")), zurueck = regelnMit({ ablage_pfad: ablage }), p = ladePlugin();
  um("09:00", "2026-12-10");
  const datei = (rel: string, tage: number) => {
    mkdirSync(dirname(join(ablage, rel)), { recursive: true });
    writeFileSync(join(ablage, rel), "Gesellschaftsvertrag der Sundartha UG");
    utimesSync(join(ablage, rel), new Date(uhr.jetzt() - tage * 86400000), new Date(uhr.jetzt() - tage * 86400000));
  };
  for (const ordner of ["sundartha/allgemein", "vodafone/projekte/services-review"]) mkdirSync(join(ablage, ordner), { recursive: true });
  datei("_arbeit/produkt/bericht.md", 0);
  datei("_arbeit/produkt/geheim.md", 0);
  const fertig = async (wortlaut: string, bereich: string, rel: string) => {
    const a = auftragVonAntonio(p.db, wortlaut, { bereich, projekt: `Projekt ${bereich}` });
    spaeter(6000);
    await faelligeAuftraegeJob(p.db, p.starte);
    await p.werkzeug("seneca_fortschreiben", String(laeufe(p.db, a)[0].sitzung), "produkt", { letzter_stand: "fertig", naechster_schritt: "keiner", ergebnis: "fertig", beleg: rel });
    p.ende(String(laeufe(p.db, a)[0].sitzung));
    return a;
  };
  const a = await fertig("Bericht schreiben", "Sundartha", "_arbeit/produkt/bericht.md"), b = await fertig("Geheimes ablegen", "Unbekannt", "_arbeit/produkt/geheim.md");
  assert.equal(hole(p.db, "auftrag", a).zustand, "wartet_auf_abnahme");
  datei("_eingang/Gesellschaftsvertrag.md", 2);
  datei("_eingang/Vodafone Services-Review.md", 2);
  datei("_eingang/Gesellschaftsvertrag neu.md", 0);
  datei("_eingang/Notiz.pdf", 2);
  await pflegenJob(p.db, join(ablage, "sicherung"));
  const da = (rel: string) => existsSync(join(ablage, rel));
  assert.deepEqual(["sundartha/projekte/projekt-sundartha/bericht.md", "_arbeit/produkt/bericht.md", "_arbeit/produkt/geheim.md"].map(da), [true, false, true]);
  assert.match(String(hole(p.db, "auftrag", a).ergebnis), /sundartha\/projekte\/projekt-sundartha\/bericht\.md/);
  assert.doesNotMatch(String(hole(p.db, "auftrag", a).ergebnis), /_arbeit/);
  assert.match(String(hole(p.db, "auftrag", b).ergebnis), /_arbeit\/produkt\/geheim\.md/);
  assert.deepEqual(["sundartha/allgemein/Gesellschaftsvertrag.md", "vodafone/projekte/services-review/Vodafone Services-Review.md", "_eingang/Gesellschaftsvertrag neu.md", "_eingang/Notiz.pdf"].map(da), [true, true, true, true]);
  assert.equal(ereignisse(p.db, { art: "ablage.abgelegt" }).length, 3);
  const hinweise = (p.methode("seneca.stand", { geraet: "mac" }) as { hinweise: string[] }).hinweise.filter((h) => h.includes("habe ich nach"));
  assert.deepEqual(hinweise.sort(), ["Gesellschaftsvertrag.md habe ich nach sundartha/allgemein gelegt.", "Vodafone Services-Review.md habe ich nach vodafone/projekte/services-review gelegt."]);
  zurueck();
});
