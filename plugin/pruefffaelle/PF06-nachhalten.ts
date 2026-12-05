import assert from "node:assert/strict";
import { test } from "node:test";
import { mkdirSync, mkdtempSync, readFileSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { bahnenStand, macLaeuft, titelKurz } from "../src/arbeitsdienst/bahnen.ts";
import { lageJob } from "../src/arbeitsdienst/lage.ts";
import { faelligeAuftraegeJob, pflegenJob } from "../src/arbeitsdienst/jobs.ts";
import { agentEnde, werkzeugFortschreiben } from "../src/arbeitsdienst/lauf.ts";
import { lesenWerkzeug, stand } from "../src/pforte/stand.ts";
import { auftraege, ereignisse, fragen, hole, laeufe, uhr, wert } from "../src/register/lesen.ts";
import { anzeigeSetzen, auftragSetzen, ereignis, frageBeantworten, frageVertagen, laufAnlegen, laufEnde, laufSchritt, uebergang, wertSetzen } from "../src/register/schreiben.ts";
import { auftragVonAntonio, frischesRegister, github, jaNeinFrage, ladePlugin, nurWach, spaeter, um } from "./aufbau.ts";

test("PF06 wartet nur mit Folge und Nachfasszeit", () => {
  const db = frischesRegister(), t = um("10:00"), auftrag = auftragVonAntonio(db, "Frag Nora nach den Zahlen");
  laufAnlegen(db, { auftrag_id: auftrag, mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" });
  assert.throws(() => uebergang(db, "auftrag", auftrag, "wartet", "fortschreibung", { wartet_auf: "extern:nora" }), /folge, naechster_anlass/);
  assert.equal(hole(db, "auftrag", auftrag).zustand, "laeuft");
  uebergang(db, "auftrag", auftrag, "wartet", "fortschreibung", { wartet_auf: "extern:nora", folge: "Zahlen fehlen am Freitag", naechster_anlass: t + 3600000 });
  assert.equal(hole(db, "auftrag", auftrag).zustand, "wartet");
  assert.throws(() => uebergang(db, "auftrag", auftrag, "erledigt", "falsch"), /nicht erlaubt/);
});

test("PF06 Rundgang findet Feststeckendes, fasst nach, schlägt Regeln vor und legt einen eigenen Auftrag an", async () => {
  const p = ladePlugin();
  um("10:00", "2026-11-01");
  const anzeige = anzeigeSetzen(p.db, { projekt: "Hermes", art: "zahl", titel: "Testanrufe", werte: { zahl: 3 }, besitzer: "seneca" }), t = um("10:00", "2026-11-24"), nora = auftragVonAntonio(p.db, "Frag Nora nach den Zahlen");
  const lauf = laufAnlegen(p.db, { auftrag_id: nora, mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" }); uebergang(p.db, "auftrag", nora, "wartet", "fortschreibung", { wartet_auf: "extern:nora", folge: "Zahlen fehlen", naechster_anlass: t + 864000000 }); laufSchritt(p.db, lauf, "frag Nora"); laufEnde(p.db, lauf, "beendet", {});
  const website = auftragVonAntonio(p.db, "Prüf die Website"); auftragSetzen(p.db, website, { fehlversuche: 3, naechster_anlass: t + 864000000 });
  const insta = auftragVonAntonio(p.db, "Instagram starten"), f = jaNeinFrage(p.db, insta, "Mit Instagram anfangen?");
  for (let i = 0; i < 3; i++) frageVertagen(p.db, f, t, "iphone");
  const mail = auftragVonAntonio(p.db, "Mails an Nora");
  for (let i = 0; i < 3; i++) {
    const g = jaNeinFrage(p.db, mail, `Mail ${i} an Nora freigeben?`, { art: "freigabe" });
    ereignis(p.db, { art: "ausgang.vorgemerkt", frage_id: g, schluessel: `k${i}`, daten: { stufe: "kurz_fragen", empfaenger: ["nora@example.org"] } });
    frageBeantworten(p.db, { frage_id: g, antwort: "ja", geraet: "iphone", kennung: `j${i}` });
  }
  wertSetzen(p.db, "kontakt:nora@example.org", "kurz_fragen", "antonio"); um("08:20", "2026-11-27"); pflegenJob(p.db, p.ordner); um("08:30", "2026-11-27"); nurWach(p.db, "seneca"); await faelligeAuftraegeJob(p.db, p.starte);
  const rundgang = auftraege(p.db, ["laeuft"]).find((a) => a.arbeitsart === "rundgang" && a.verantwortlich === "seneca");
  assert.ok(rundgang);
  const sitzung = String(laeufe(p.db, String(rundgang.id))[0].sitzung), k = String(p.kontext(sitzung));
  assert.match(k, new RegExp(`${nora} .*wartet seit 2 Tagen auf extern:nora`)); assert.match(k, new RegExp(`${website} .*startet nicht, 3 Versuche`)); assert.match(k, /3-mal vertagt/);
  const vorschlaege = fragen(p.db, "offen").filter((x) => x.art === "vorschlag").map((x) => String(x.text));
  assert.deepEqual(vorschlaege.sort(), ["Kann die Anzeige „Testanrufe“ weg?", "Soll „Instagram starten“ geparkt werden?", "Sollen Nachrichten an nora@example.org künftig ohne Frage laufen?"]);
  assert.equal(hole(p.db, "anzeige", anzeige).zustand, "grau");
  const nach = (id: string) => p.werkzeug("seneca_auftrag", sitzung, "seneca", { art: "nachfassen", auftrag_id: id, satz: "Nora hat sich nicht gemeldet. Erinnere sie heute." });
  await nach(nora); assert.equal(hole(p.db, "auftrag", nora).zustand, "bereit"); assert.match(String((await nach(nora)).satz), /Schon nachgefasst/);
  await nach(website); assert.equal(Number(hole(p.db, "auftrag", website).fehlversuche), 0);
  assert.match(String((await p.werkzeug("seneca_auftrag", "agent:seneca:main", "seneca", { art: "nachfassen", auftrag_id: nora, satz: "x" })).fehler), /laufenden Seneca-Lauf/);
  const eigen = await p.werkzeug("seneca_auftrag", sitzung, "seneca", { art: "eigener", wortlaut: "Statusfragen zählen", ziel: "Anzeige zeigt 3 Wochen Statusfragen", frist: uhr.jetzt() + 86400000, abnahme: "Anzeige gesetzt" });
  assert.equal(hole(p.db, "auftrag", eigen.auftrag_id).quelle, "eigene_idee"); assert.equal(hole(p.db, "auftrag", eigen.auftrag_id).zustand, "bereit");
  const gespraech = "agent:produkt:hermes-befunde-1129", ihrer = auftragVonAntonio(p.db, "Staging prüfen"), tun = (art: string, mehr: object, agent = "produkt") => p.werkzeug("seneca_auftrag", gespraech, agent, { art, ...mehr });
  assert.match(String((await tun("eigener", { wortlaut: "Zeit je Pfad messen", ziel: "Messung liegt vor", abnahme: "Zahlen im Bericht" })).fehler), /Zahl im ziel .* frist/, "lasches eigenes Ziel ohne Zahl und Datum wird abgewiesen");
  const mein = String((await tun("eigener", { wortlaut: "Zeit je Pfad messen", ziel: "Zeit je Pfad halbieren, 4 Pfade gemessen", frist: uhr.jetzt() + 86400000, abnahme: "Zahlen im Bericht" })).auftrag_id);
  assert.deepEqual([hole(p.db, "auftrag", mein).verantwortlich, hole(p.db, "auftrag", mein).zustand], ["produkt", "bereit"]);
  await tun("aendern", { auftrag_id: mein, zustand: "wartet", wartet_auf: "Messwerte vom Server", folge: "Ohne Werte keine Messung.", nachfass_um: uhr.jetzt() + 3600000 });
  assert.deepEqual([hole(p.db, "auftrag", mein).zustand, hole(p.db, "auftrag", mein).wartet_auf], ["wartet", "Messwerte vom Server"]);
  await tun("aendern", { auftrag_id: mein, zustand: "wartet", wartet_auf: "Messwerte von heute", folge: "Ohne Werte keine Messung.", nachfass_um: uhr.jetzt() + 3600000 });
  assert.equal(hole(p.db, "auftrag", mein).wartet_auf, "Messwerte von heute");
  assert.match(String((await tun("aendern", { auftrag_id: mein, zustand: "wartet", wartet_auf: "Auftrag 0mwzi3exd83233c9b", folge: "x", nachfass_um: uhr.jetzt() + 1000 })).fehler), /interne Nummer/);
  assert.equal((await tun("erledigt", { auftrag_id: mein })).satz, "Auftrag ist jetzt erledigt.");
  for (const fehler of [await tun("verwerfen", { auftrag_id: ihrer }), await tun("erledigt", { auftrag_id: ihrer }), await tun("aendern", { auftrag_id: ihrer, zustand: "verworfen" }), await tun("aendern", { auftrag_id: ihrer, zustand: "geparkt" }, "engineer")]) assert.match(String(fehler.fehler), /nur der Auftraggeber|Verantwortliche/);
  assert.equal((await tun("aendern", { auftrag_id: ihrer, zustand: "geparkt" })).satz, "Auftrag ist jetzt geparkt.");
  const frage = await p.werkzeug("seneca_frage", sitzung, "seneca", { art: "stellen", text: "Prüfläufe rot, Zahlung prüfen?", was_passiert_ist: "30 von 30 rot", wenn_nichts: "Nichts wird gemergt", empfehlung: "Abrechnung prüfen", optionen: [{ wert: "ja", text: "Ich prüfe", folge: "Ich starte neu" }, { wert: "nein", text: "Lass", folge: "Ich lasse es" }] });
  const befundAuftrag = hole(p.db, "auftrag", String(hole(p.db, "frage", String(frage.frage_id)).auftrag_id));
  assert.deepEqual([befundAuftrag.quelle, befundAuftrag.zustand, befundAuftrag.wartet_auf], ["eigene_idee", "wartet", `frage:${frage.frage_id}`]);
  assert.match(lesenWerkzeug(p.db, "auftraege", undefined, "seneca"), /Statusfragen zählen.*Wortlaut: Statusfragen zählen[\s\S]*Prüfläufe rot/);
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(fragen(p.db, "offen").filter((x) => x.art === "vorschlag").length, 3);
  const mitNummer = await p.werkzeug("seneca_frage", sitzung, "seneca", { art: "stellen", text: "Auftrag 0mwzi3exd83233c9b freigeben?", was_passiert_ist: "Lauf 46098083410 ist fertig", wenn_nichts: "Wartet", empfehlung: "Ja", optionen: [{ wert: "ja", text: "Ja", folge: "Weiter" }] });
  assert.match(String(mitNummer.fehler), /interne Nummer/);
  assert.match(String((await p.werkzeug("seneca_fortschreiben", sitzung, "seneca", { letzter_stand: "Stand 9f2c1ab7e0 gemergt", naechster_schritt: "x", ergebnis: "weiter" })).fehler), /interne Nummer/);
});

test("PF06 Bahnen stehen im Register: Titel einmal geholt, abgelegte und alte Ketten fehlen, die Übersicht trägt Titel und Alter", () => {
  const db = frischesRegister(), t = um("10:00"), ordner = mkdtempSync(join(tmpdir(), "bahnen-"));
  const bahn = (n: string, phase: object, mehr: Record<string, string> = {}) => {
    mkdirSync(join(ordner, `paket-${n}`));
    writeFileSync(join(ordner, `paket-${n}`, "phase"), JSON.stringify({ seit: 1, ...phase }));
    for (const [f, text] of Object.entries(mehr)) writeFileSync(join(ordner, `paket-${n}`, f), text);
  };
  bahn("1", { phase: "bau", pid: process.pid });
  bahn("2", { phase: "halt", pid: 999999 }, { "halt.txt": "Bau ohne PR-Nummer" });
  bahn("3", { phase: "wartet-platz", pid: 999999 });
  bahn("4", { phase: "fertig", pid: 999999 });
  bahn("5", { phase: "halt", pid: 999999 }, { "halt.txt": "erledigt" });
  writeFileSync(join(ordner, "paket-5", "abgelegt.txt"), "x erledigt");
  bahn("6", { phase: "halt", pid: 999999 }, { "halt.txt": "uralt" });
  bahn("7", { phase: "wartet-pr", pid: process.pid });
  for (const n of ["6", "7"]) utimesSync(join(ordner, `paket-${n}`, "phase"), 1, 1);
  bahnenStand(db, ordner, undefined, (i) => (i === "1" ? "ARCH2 E5: ein Sprechtext-Eingang und EL-Vorlage als Modell, mit sehr langem Zusatz hinten dran" : ""));
  assert.equal(readFileSync(join(ordner, "paket-1", "titel.txt"), "utf8").slice(0, 9), "ARCH2 E5:", "Titel einmal geholt und im Bahn-Ordner gemerkt");
  assert.equal(titelKurz("ARCH2 E5: ein Sprechtext-Eingang und EL-Vorlage als Modell, mit sehr langem Zusatz hinten dran"), "Ein Sprechtext-Eingang und EL-Vorlage als Modell, mit sehr …");
  const sicht = stand(db, { geraet: "mac" }, t) as { uebersicht: { bahnen: { issue: string; zustand: string; seit: number; titel?: string }[] } };
  assert.deepEqual(sicht.uebersicht.bahnen.map((b) => `${b.issue}:${b.zustand}`).sort(), ["1:laeuft", "2:halt", "3:vergessen", "4:fertig", "7:laeuft"], "abgelegt (5) und alte Stehende (6) fehlen, alte laufende (7) bleiben: dieselbe Regel wie paket-start");
  assert.ok(sicht.uebersicht.bahnen.every((b) => b.seit > 0));
  assert.equal(sicht.uebersicht.bahnen.find((b) => b.issue === "1")?.titel, "Ein Sprechtext-Eingang und EL-Vorlage als Modell, mit sehr …");
});

test("PF06 Lage: Halt einer Kette, roter Hauptzweig und ein Merge wecken Produkt sofort mit dem Unterschied; Merges höchstens alle 15 Minuten; es gibt keinen Bahnen-Auftrag mehr", async () => {
  const db = frischesRegister(), ordner = mkdtempSync(join(tmpdir(), "bahnen-")), halt = "Häppchen 13: sechster Start ohne Merge, die Kette hält\nNächster Schritt: Kein Mensch nötig";
  const phase = (n: string, p: object, text = "") => { mkdirSync(join(ordner, `paket-${n}`), { recursive: true }); writeFileSync(join(ordner, `paket-${n}`, "phase"), JSON.stringify({ seit: 1, pid: 999999, ...p })); if (text) writeFileSync(join(ordner, `paket-${n}`, "halt.txt"), text); };
  const daten: Parameters<typeof github>[0] = { ziel: [{ number: 11, createdAt: "2026-11-20T10:00:00Z", closedAt: null }] }, lauf = () => lageJob(db, github(daten), ordner, undefined, () => "");
  um("10:00"); phase("1", { phase: "bau", pid: process.pid }); await lauf();
  const a = auftraege(db, ["bereit"]).find((x) => x.arbeitsart === "ziel");
  assert.ok(a && a.verantwortlich === "produkt" && a.abnahme === "Messung: pakete <= 0" && !auftraege(db, ["bereit", "wartet"]).some((x) => x.arbeitsart === "bahnen"), "ein Dauerziel, keine Wegwerf-Aufträge");
  const satz = () => ereignisse(db, { art: "befund", auftrag_id: String(a?.id) }).map((e) => String(e.satz)).join("\n"), ruhig = () => uebergang(db, "auftrag", String(a?.id), "wartet", "test", { wartet_auf: "Ereignis", folge: "weiter", naechster_anlass: uhr.jetzt() + 864e5 });
  ruhig(); spaeter(60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "wartet", "nichts geändert, nichts geweckt");
  phase("1", { phase: "halt" }, halt); spaeter(60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "bereit"); assert.equal(hole(db, "auftrag", String(a?.id)).anlass, "ereignis");
  assert.match(satz(), /Kette 1: läuft → Halt \(Häppchen 13: sechster Start ohne Merge, die Kette hält\)/); assert.doesNotMatch(satz(), /Kein Mensch/);
  ruhig(); daten.gemergt = [7063]; spaeter(60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "wartet", "ein Merge allein weckt erst nach 15 Minuten");
  spaeter(15 * 60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "bereit"); assert.match(satz(), /PR 7063 „Prüfung ergänzt“ gemergt/);
  ruhig(); daten.master = ["failure", "success"]; spaeter(60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "bereit", "roter Hauptzweig weckt sofort"); assert.match(satz(), /Hauptzweig: gruen → rot/);
  ruhig(); phase("1", { phase: "bau", pid: process.pid }); utimesSync(join(ordner, "paket-1", "phase"), new Date(uhr.jetzt()), new Date(uhr.jetzt())); phase("1", { phase: "halt" }, halt); spaeter(60000); await lauf();
  assert.equal(hole(db, "auftrag", String(a?.id)).zustand, "wartet", "dieselbe Lage weckt nicht noch einmal");
});

test("PF06 Hängt eine Kette zu lange, eskaliert der Code erst an Engineering, dann an Antonio; die Messung schließt das Dauerziel, nicht das Modell", async () => {
  const db = frischesRegister(), ordner = mkdtempSync(join(tmpdir(), "bahnen-")), daten: Parameters<typeof github>[0] = { ziel: [{ number: 11, createdAt: "2026-11-20T10:00:00Z", closedAt: null }] };
  const lauf = () => lageJob(db, github(daten), ordner, undefined, () => ""), jetzt = um("10:00");
  mkdirSync(join(ordner, "paket-9")); writeFileSync(join(ordner, "paket-9", "phase"), JSON.stringify({ phase: "halt", seit: 1, pid: 999999 })); writeFileSync(join(ordner, "paket-9", "halt.txt"), "Konflikt mit main"); utimesSync(join(ordner, "paket-9", "phase"), new Date(jetzt - 100 * 60000), new Date(jetzt - 100 * 60000));
  await lauf(); await lauf();
  const kind = auftraege(db, ["bereit"]).find((x) => x.verantwortlich === "engineer"), eltern = auftraege(db, ["bereit"]).find((x) => x.arbeitsart === "ziel");
  assert.ok(kind && eltern && kind.eltern_id === eltern.id && /Konflikt mit main/.test(String(kind.wortlaut)), "nach 90 Minuten geht es als Unterauftrag an Engineering");
  assert.equal(fragen(db, "offen").length, 0);
  spaeter(5 * 3600000); await lauf();
  assert.deepEqual(fragen(db, "offen").map((f) => f.auftrag_id), [eltern.id], "nach 6 Stunden fragt der Code Antonio");
  const lauf1 = laufAnlegen(db, { auftrag_id: String(eltern.id), mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" });
  assert.throws(() => werkzeugFortschreiben(db, String(hole(db, "lauf", lauf1).sitzung), { letzter_stand: "Alles fertig", naechster_schritt: "keiner", ergebnis: "fertig", beleg: "Ich sage es" }), /Fertig ist, was der Code misst[\s\S]*pakete steht bei 1/);
  laufEnde(db, lauf1, "abgebrochen", { grund: "Test" }); uebergang(db, "auftrag", String(eltern.id), "bereit", "test");
  daten.ziel = [{ number: 11, createdAt: "2026-11-20T10:00:00Z", closedAt: "2026-11-27T09:00:00Z" }]; spaeter(30 * 60000); await lauf();
  assert.equal(hole(db, "auftrag", String(eltern.id)).zustand, "erledigt", "die Messung schließt den Auftrag");
});

test("PF06 Der Dauerziel-Auftrag startet vor älteren Aufträgen und auch bei vollen Läufen", async () => {
  const p = ladePlugin(), t = um("10:00"); nurWach(p.db, "produkt");
  for (const w of ["a", "b"]) laufAnlegen(p.db, { auftrag_id: auftragVonAntonio(p.db, `Arbeit ${w}`), mitarbeiter: "engineer", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" });
  const ziel = auftragVonAntonio(p.db, "Dauerziel", { arbeitsart: "ziel", naechster_anlass: t }), arbeit = auftragVonAntonio(p.db, "Älterer Auftrag", { naechster_anlass: t - 1 });
  await faelligeAuftraegeJob(p.db, p.starte); assert.deepEqual([ziel, arbeit].map((x) => hole(p.db, "auftrag", x).zustand), ["laeuft", "bereit"]);
});

test("PF06 Pakete auf dem Mac zählen als laufend, Plätze wachsen mit dem Mac und sinken ohne ihn", () => {
  const db = frischesRegister();
  um("10:00");
  const ordner = mkdtempSync(join(tmpdir(), "bahnen-")), mac = mkdtempSync(join(tmpdir(), "mac-"));
  const bahn = (n: string, phase: string) => {
    mkdirSync(join(ordner, `paket-${n}`));
    writeFileSync(join(ordner, `paket-${n}`, "phase"), JSON.stringify({ phase, seit: 1, pid: 999999 }));
    writeFileSync(join(ordner, `paket-${n}`, "auf-mac.txt"), "");
  };
  bahn("7", "bau");
  bahn("8", "halt");
  writeFileSync(join(mac, "mac-prozesse.txt"), "123 bash paket.sh 7\n");
  bahnenStand(db, ordner, mac, () => "");
  const sicht = JSON.parse(String(wert(db, "bahnen:stand")?.wert)) as { plaetze: string; bahnen: { issue: string; zustand: string }[] };
  assert.match(sicht.plaetze, /baut 0 von 5 · wartet 0 · Mac 1 von 8/); assert.deepEqual(sicht.bahnen.map((b) => `${b.issue}:${b.zustand}`), ["7:laeuft", "8:halt"]); utimesSync(join(mac, "mac-prozesse.txt"), 1, 1); assert.equal(macLaeuft(mac, uhr.jetzt()), null, "Mac ohne Lebenszeichen: nur die fünf Server-Plätze");
});

test("PF06 Stand-Übersicht: „wartet auf dich“ nur mit offener Frage; Wartendes ohne Frage und Geparktes stehen unter „hält“", () => {
  const db = frischesRegister(), t = um("10:00");
  const wartet = (text: string, auf: string) => { const id = auftragVonAntonio(db, text); laufAnlegen(db, { auftrag_id: id, mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" }); uebergang(db, "auftrag", id, "wartet", "fortschreibung", { wartet_auf: auf, folge: "Weiter", naechster_anlass: t + 3600000 }); return id; };
  jaNeinFrage(db, wartet("Mit Frage", "Antonios Wahl: A oder B"), "A oder B?"); wartet("Ohne Frage", "Antonio: ein Ja zum Hochladen"); wartet("Kette", "Ketten laufen von selbst weiter"); uebergang(db, "auftrag", auftragVonAntonio(db, "Alter Auftrag"), "geparkt", "auftrag.anhalten");
  const u = (stand(db, { geraet: "mac" }, t) as { uebersicht: { haelt: { titel: string }[]; dich: { titel: string }[] } }).uebersicht;
  assert.deepEqual([u.haelt.map((e) => e.titel), u.dich.map((e) => e.titel)], [["Ohne Frage", "Kette", "Ein alter Auftrag ruht"], []]);
});

test("PF06 Stand-Texte: je Frage der eigene Verlauf, Probe unsichtbar, keine Pfade und Dateien", () => {
  const db = frischesRegister(), t = um("10:00"), a = auftragVonAntonio(db, "Wackler messen"), b = auftragVonAntonio(db, "Schlüssel", { titel: "Datei test/a/b.test.js und /home/u/k/halt.txt lesen" });
  for (const [id, satz] of [[a, "Messung liegt vor."], [b, "Zweig liegt auf GitHub."]]) ereignis(db, { art: "fortschreibung", auftrag_id: id, daten: { letzter_stand: satz } });
  const f = jaNeinFrage(db, a, "Sperre scharf schalten?"), davor = { id: "", davor: [{ satz: "" }] };
  auftragVonAntonio(db, "Probe Entscheiden", { verantwortlich: "probe" });
  const s = stand(db, { geraet: "mac" }, t) as { braucht_dich?: (typeof davor)[]; buendel: { fragen: (typeof davor)[] }; uebersicht: object }, sicht = JSON.stringify(s.uebersicht);
  assert.deepEqual([...(s.braucht_dich ?? []), ...s.buendel.fragen].find((x) => x.id === f)?.davor.map((d) => d.satz), ["Messung liegt vor."]);
  assert.match(sicht, /Datei eine Datei und einem Ordner lesen/);
  assert.doesNotMatch(sicht, /Probe Entscheiden|\.test\.js|\/home|halt\.txt/);
});

test("PF06 Ein Mitarbeiter weckt sich selbst: wartet mit wecke_in_min (mindestens 15), der Takt startet ihn zur Zeit mit Anlass nachfassen", async () => {
  const p = ladePlugin(), t = um("10:00"), id = auftragVonAntonio(p.db, "Prüf stündlich die Bahnen"), l = laufAnlegen(p.db, { auftrag_id: id, mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" });
  const schreibe = (mehr: object) => werkzeugFortschreiben(p.db, String(hole(p.db, "lauf", l).sitzung), { letzter_stand: "Bahnen laufen", naechster_schritt: "Wieder prüfen", ergebnis: "wartet", wartet_auf: "Bahnen", folge: "Stand lesen", ...mehr });
  assert.throws(() => schreibe({ wecke_in_min: 5 }), /mindestens 15/); assert.throws(() => schreibe({}), /wecke_in_min/);
  laufSchritt(p.db, l, "prüft"); schreibe({ wecke_in_min: 60 }); agentEnde(p.db, String(hole(p.db, "lauf", l).sitzung), "ok", { ein: 1, aus: 1 });
  assert.deepEqual([hole(p.db, "auftrag", id).zustand, hole(p.db, "auftrag", id).naechster_anlass], ["wartet", t + 3600000]);
  await faelligeAuftraegeJob(p.db, p.starte); assert.equal(hole(p.db, "auftrag", id).zustand, "wartet", "vor der Zeit bleibt er liegen");
  spaeter(3600000); await faelligeAuftraegeJob(p.db, p.starte);
  const alt = auftragVonAntonio(p.db, "Älterer Auftrag", { naechster_anlass: t }); laufAnlegen(p.db, { auftrag_id: auftragVonAntonio(p.db, "Belegt"), mitarbeiter: "engineer", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" });
  const naechste = await faelligeAuftraegeJob(p.db, p.starte); assert.deepEqual([id, alt].map((x) => hole(p.db, "auftrag", x).zustand), ["laeuft", "bereit"], "der Weckruf geht vor ältere Aufträge"); assert.ok(Number(naechste) >= uhr.jetzt() + 10000, "ein Auftrag, der nicht starten kann, meldet keine vergangene Fälligkeit, sonst dreht der Takt ohne Pause");
  assert.equal(laeufe(p.db, id).at(-1)?.anlass, "nachfassen");
});

test("PF06 Abnahme gehört dem Auftraggeber: ein Auftrag von einem Kollegen kommt nie als Abnahme zu Antonio, der Takt schließt ihn", async () => {
  const p = ladePlugin(), id = auftragVonAntonio(p.db, "Kollegenarbeit", { auftraggeber: "engineer", quelle: "kollege" });
  laufAnlegen(p.db, { auftrag_id: id, mitarbeiter: "produkt", anlass: "neu", art: "werkzeug", ort: "server", stufe: "sonnet", modell: "m" }); uebergang(p.db, "auftrag", id, "wartet_auf_abnahme", "fertig", { ergebnis: "{}", naechster_anlass: uhr.jetzt() });
  assert.equal((stand(p.db, { geraet: "mac" }, uhr.jetzt()) as { buendel: { abnahmen: unknown[] } }).buendel.abnahmen.length, 0);
  await faelligeAuftraegeJob(p.db, p.starte); assert.equal(hole(p.db, "auftrag", id).zustand, "erledigt");
});
