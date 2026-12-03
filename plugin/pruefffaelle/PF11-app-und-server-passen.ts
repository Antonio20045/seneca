import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { bahnenJob } from "../src/arbeitsdienst/bahnen.ts";
import { faelligeAuftraegeJob, gespraecheJob } from "../src/arbeitsdienst/jobs.ts";
import { werkzeugAuftrag } from "../src/arbeitsdienst/lauf.ts";
import { leseRecht } from "../src/pforte/lesen.ts";
import { lesenWerkzeug } from "../src/pforte/stand.ts";
import { abgleichJob } from "../src/pforte/jetzt.ts";
import { auftraege, eintraegeSeit, ereignisse, fragen, hole, laeufe, meetingZeilen, uhr, wert } from "../src/register/lesen.ts";
import { eingangJob } from "../src/quellen/eingang.ts";
import { ergebnisAblegen } from "../src/arbeitsdienst/ablage.ts";
import { eintragSetzen, ereignis, todoSetzen, uebergang, wertSetzen } from "../src/register/schreiben.ts";
import { regelMs, regelZahl } from "../src/regeln.ts";
import { HEBEL, auftragVonAntonio, jaNeinFrage, ladePlugin, nurWach, regelnMit, spaeter, um } from "./aufbau.ts";

test("PF11 große Historie: Stand bleibt klein, trägt Schema und Revision, unveränderte Revision liefert nichts", () => {
  const p = ladePlugin(), t = um("06:42");
  for (let i = 0; i < 10000; i++) eintragSetzen(p.db, { art: "satz", werte: { n: i }, zeit: t, quelle: "uhr", handlung_kennung: `h${i}` }); for (let i = 0; i < 90; i++) uebergang(p.db, "auftrag", auftragVonAntonio(p.db, `alt ${i} ${"x".repeat(500)}`), "erledigt", "abnahme.passt");
  const stand = p.methode("seneca.stand", { geraet: "iphone" }) as { schema: number; revision: number; jetzt: number; blaetter: { zustand: string }[] };
  assert.ok(JSON.stringify(stand).length < regelZahl("stand_max_kb") * 1024 && stand.blaetter.filter((b) => b.zustand === "erledigt").length === regelZahl("blaetter_erledigt_max"));
  assert.equal(stand.schema, 1);
  assert.equal(stand.jetzt, t);
  assert.deepEqual(p.methode("seneca.stand", { geraet: "iphone", revision: stand.revision }), { schema: 1, revision: stand.revision, jetzt: t, unveraendert: true });
});

test("PF11 Neu beginnen: die App schickt eine Handlung, der Server setzt die Sitzung genau einmal zurück", async () => {
  const p = ladePlugin();
  um("10:00");
  const befehle: string[][] = [], befehl = async (argv: string[]) => (befehle.push(argv), { code: 0, stderr: "" });
  assert.match((p.methode("seneca.handeln", { kennung: "n0", geraet: "mac", art: "gespraech.neu", ziel: "irgendwas; rm" }) as { ergebnis: string }).ergebnis, /sitzung_unbekannt/);
  p.methode("seneca.handeln", { kennung: "n1", geraet: "mac", art: "gespraech.neu", ziel: "agent:engineer:main" });
  await gespraecheJob(p.db, befehl);
  await gespraecheJob(p.db, befehl);
  assert.equal(befehle.length, 1);
  assert.deepEqual(befehle[0].slice(1, 5), ["gateway", "call", "sessions.reset", "--json"]);
  assert.deepEqual(JSON.parse(befehle[0][6]), { key: "agent:engineer:main", reason: "new" });
});

test("PF11 Datei aus dem Gespräch: Vorschau nur aus der Ablage, Text als Inhalt, PDF als Daten, nie außerhalb", () => {
  const p = ladePlugin(), ablage = mkdtempSync(join(tmpdir(), "ablage-"));
  mkdirSync(join(ablage, "sundartha"));
  mkdirSync(join(ablage, "_sicherung"));
  writeFileSync(join(ablage, "sundartha/plan.md"), "# Plan");
  writeFileSync(join(ablage, "sundartha/angebot.pdf"), "%PDF-1.4");
  writeFileSync(join(ablage, "_sicherung/geheim.txt"), "x");
  const zurueck = regelnMit({ ablage_pfad: ablage }), datei = (pfad: string) => p.methode("seneca.stand", { geraet: "iphone", sicht: "datei", pfad }) as Record<string, string>;
  assert.deepEqual(datei("~/Ablage/sundartha/plan.md"), { name: "plan.md", pfad: "sundartha/plan.md", art: "md", inhalt: "# Plan" });
  assert.equal(datei("/Users/antonio/Ablage/sundartha/plan.md").inhalt, "# Plan");
  assert.match(datei("sundartha/angebot.pdf").data, /^data:application\/octet-stream;base64,JVBERi0xLjQ=$/);
  for (const weg of ["../../etc/passwd", "/etc/hosts", "_sicherung/geheim.txt", "sundartha"]) assert.equal(datei(weg).inhalt, undefined);
  zurueck();
});

test("PF11 Trainer liest Körperdaten: was die App aus Health meldet, steht in seneca_lesen koerper mit Alter, Größe, Gewicht und allen Läufen", async () => {
  const p = ladePlugin(), melde = (k: string, art: string, werte: object, zeit: string) => p.methode("seneca.handeln", { kennung: k, geraet: "iphone", art: "eintrag.neu", wert: { art, werte, zeit: new Date(zeit).getTime() } });
  um("10:00", "2026-11-29");
  for (const [art, werte, zeit] of [["profil", { geboren: "1985-12-24", groesse_cm: 182 }, "2026-11-29T09:00"], ["gewicht", { kg: 84.5 }, "2026-11-20T07:00"], ["lauf", { km: 10, dauer_s: 3000, puls: 150 }, "2025-10-25T06:00"], ["lauf", { km: 5, dauer_s: 1500, puls: 140 }, "2026-11-28T06:00"]] as const) melde(`k-${zeit}`, art, werte, zeit);
  const sicht = JSON.parse(String(await p.werkzeug("seneca_lesen", "agent:trainer:main", "trainer", { was: "koerper" })));
  assert.deepEqual([sicht.alter, sicht.groesse_cm, sicht.gewicht_kg.kg, sicht.laeufe_gesamt, sicht.erster_lauf, sicht.summe_km], [40, 182, 84.5, 2, "2025-10-25", 15]);
  assert.deepEqual([sicht.letzte_laeufe[0].datum, sicht.pro_monat["2026-11"]], ["2026-11-28", { laeufe: 1, km: 5 }]);
});

test("PF11 Antwortet ein Mitarbeiter im Gespräch oder im Hintergrund, steht er im Stand als arbeitend, bis das Ende kommt", () => {
  const p = ladePlugin(), z = () => (p.methode("seneca.stand", { geraet: "iphone" }) as { team: { id: string; zustand: string }[] }).team.find((t) => t.id === "trainer")?.zustand, s = (k: string) => `agent:trainer:${k}`;
  p.kontext(s("main")); p.kontext(s("subagent:x")); p.ende(s("main")); const mitHintergrund = z(); p.ende(s("subagent:x")); assert.deepEqual([mitHintergrund, z()], ["arbeitet", "frei"]);
});

type Zeile = { id: string; punkt: string; jetzt: { titel: string; seit: number } | null; haelt: { auftrag_id: string; grund: string; ohne_frage: boolean; satz: string | null }[]; dich: { frage_id: string }[]; pakete: { satz: string } | null };
type Jetzt = { mitarbeiter: Zeile[]; zahlen: { fragen: number; fertig: number; mitarbeiter: { arbeiten: number } }; heute_erledigt: unknown[]; abweichung: string | null };

test("PF11 Team jetzt: Haltegrund aus wartet_auf, seit ab Arbeitsbeginn, Warten auf Antonio nur mit Frage, veralteter Grund geht zurück, eine Zählung", async () => {
  const p = ladePlugin(), t = um("09:00"), s = () => p.methode("seneca.stand", { geraet: "mac" }) as Jetzt, zeile = (id: string) => s().mitarbeiter.find((m) => m.id === id) as Zeile;
  nurWach(p.db, "produkt", "engineer");
  const bau = auftragVonAntonio(p.db, "Server umbauen");
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, bau)[0].sitzung), gestartet = Number(laeufe(p.db, bau)[0].gestartet);
  const warte = (titel: string, grund: string, mehr: object = {}) => { const id = auftragVonAntonio(p.db, titel, { verantwortlich: "engineer" }); uebergang(p.db, "auftrag", id, "wartet", "test", { wartet_auf: grund, folge: "weiter", naechster_anlass: t + 86400000, letzter_stand: "Ursache gefunden: ein langer Bericht", ...mehr }); return id; };
  warte("Abnahme offen", "Abnahme durch den Prüfer");
  const ohne = warte("Tafel wählen", "Antonios Antwort, welche Tafel Platz macht");
  assert.deepEqual([zeile("produkt").punkt, zeile("produkt").jetzt?.titel, zeile("produkt").jetzt?.seit], ["arbeitet", "Server umbauen", gestartet]);
  assert.equal(zeile("engineer").punkt, "haelt");
  assert.deepEqual(zeile("engineer").haelt.map((h) => h.grund), ["Abnahme durch den Prüfer", "Antonios Antwort, welche Tafel Platz macht"], "der echte Grund, nicht der letzte Bericht");
  assert.deepEqual([zeile("engineer").haelt[1].ohne_frage, s().zahlen.fragen, zeile("engineer").dich.length], [true, 0, 0], "ohne Frage wartet nichts auf dich");
  const abgelehnt = await p.werkzeug("seneca_fortschreiben", sitzung, "produkt", { ...HEBEL, letzter_stand: "Stand", naechster_schritt: "weiter", ergebnis: "wartet", wartet_auf: "Antonio entscheidet", folge: "Es geht weiter.", nachfass_um: t + 86400000 });
  assert.match(String(abgelehnt.fehler), /nichts gefragt/);
  spaeter(11 * 60000);
  abgleichJob(p.db);
  assert.equal(hole(p.db, "auftrag", ohne).zustand, "bereit", "Warten ohne Frage geht an den Mitarbeiter zurück");
  const frage = jaNeinFrage(p.db, bau, "Soll der Umbau live gehen?");
  assert.deepEqual([zeile("produkt").dich.map((d) => d.frage_id), zeile("produkt").punkt, s().zahlen.fragen, fragen(p.db, "offen").length], [[frage], "dich", 1, 1]);
  assert.equal(s().zahlen.fertig, s().heute_erledigt.length);
  const alt = warte("Abgleich", "Serverabgleich (ca. 20 Minuten)");
  spaeter(5 * 3600000);
  assert.equal(zeile("engineer").haelt.find((h) => h.auftrag_id === alt)?.satz, "hält seit 5 h, keiner schaut");
  abgleichJob(p.db);
  assert.equal(hole(p.db, "auftrag", alt).zustand, "bereit", "veralteter Haltegrund wird Wiedervorlage");
  assert.equal(s().abweichung, null, "Anzeige und Register stimmen");
});

test("PF11 Übergabe: Engineer gibt Produkt die Arbeit selbst, Team jetzt zeigt sie, Stille weckt ihn zum Nachfassen, die Aufnahme weckt ihn wieder", async () => {
  const p = ladePlugin(), t = um("09:00"), zeile = (id: string) => (p.methode("seneca.stand", { geraet: "mac" }) as Jetzt).mitarbeiter.find((m) => m.id === id) as Zeile;
  nurWach(p.db, "engineer", "produkt");
  const eltern = auftragVonAntonio(p.db, "Wackler an der Wurzel beheben", { verantwortlich: "engineer" }), befund = () => String(ereignisse(p.db, { art: "befund", auftrag_id: eltern, grenze: 1 })[0]?.satz);
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  const lauf = (n: number) => String(laeufe(p.db, eltern)[n].sitzung), warte = async (n: number) => { await p.werkzeug("seneca_fortschreiben", lauf(n), "engineer", { ...HEBEL, letzter_stand: "Übergeben", naechster_schritt: "messen", ergebnis: "wartet", wartet_auf: "Produkt repariert die Tests", folge: "Dann messe ich neu.", nachfass_um: t + 7 * 86400000 }); p.ende(lauf(n)); }, gib = (an: string) => p.werkzeug("seneca_auftrag", lauf(0), "engineer", { art: "unterauftrag", eltern_id: eltern, an, titel: "Testreparatur", wortlaut: "Geld-Wache-Datei zuerst", ziel: "Tests stabil", abnahme: "PR gemergt" }) as Promise<{ auftrag_id?: string; fehler?: string }>;
  assert.match(String((await gib("antonio")).fehler), /an einen Kollegen/);
  const kind = String((await gib("produkt")).auftrag_id);
  assert.deepEqual([hole(p.db, "auftrag", kind).verantwortlich, hole(p.db, "auftrag", kind).auftraggeber], ["produkt", "engineer"], "keine Mandatssperre, kein Umweg über Seneca");
  await warte(0);
  wertSetzen(p.db, "ruht:produkt", "ja", "seneca", t + 30 * 86400000);
  spaeter(3 * 86400000);
  assert.deepEqual([zeile("engineer").haelt[0].grund, zeile("engineer").haelt[0].satz], ["Wartet auf Produkt: Testreparatur, seit 3 Tagen nicht aufgenommen", "Übergabe an Produkt hängt"]);
  abgleichJob(p.db);
  assert.equal(hole(p.db, "auftrag", eltern).zustand, "bereit", "Stille weckt den Übergebenden, kein fester Takt");
  assert.match(befund(), /Fass jetzt bei Produkt nach.*Antonios Auftrag/);
  spaeter(60000);
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.match(String((await p.werkzeug("seneca_auftrag", lauf(1), "engineer", { art: "nachfassen", auftrag_id: kind, satz: "Geld-Wache eilt" })).satz), /wieder dran/);
  await warte(1);
  spaeter(5 * 3600000);
  abgleichJob(p.db);
  assert.match(befund(), /Gib es jetzt Seneca/, "zweite Stille: Seneca");
  await faelligeAuftraegeJob(p.db, p.starte);
  await warte(2);
  wertSetzen(p.db, "ruht:produkt", "nein", "seneca");
  spaeter(regelMs("ruht_pruefen_h"));
  await faelligeAuftraegeJob(p.db, p.starte);
  assert.deepEqual([hole(p.db, "auftrag", kind).zustand, hole(p.db, "auftrag", eltern).anlass], ["laeuft", "uebergabe"], "Aufnahme weckt den Übergebenden");
  assert.match(befund(), /produkt hat deine Übergabe „Testreparatur“ aufgenommen/);
  const sackgasse = auftragVonAntonio(p.db, "Alte Tests", { verantwortlich: "engineer" });
  uebergang(p.db, "auftrag", sackgasse, "wartet", "test", { wartet_auf: "Seneca gibt die Übergabe an Produkt weiter", folge: "weiter", naechster_anlass: t + 30 * 86400000 });
  spaeter(11 * 60000);
  abgleichJob(p.db);
  assert.deepEqual([hole(p.db, "auftrag", sackgasse).zustand, /nichts übergeben/.test(String(ereignisse(p.db, { art: "befund", auftrag_id: sackgasse, grenze: 1 })[0]?.satz))], ["bereit", true], "Warten ohne Übergabe geht zurück");
});

test("PF11 Bauplätze: nur die Phase bau belegt einen Platz, CI und Merge zählen als Prüfung, Pakete stehen als ein Satz unter Produkt", () => {
  const p = ladePlugin(), ordner = mkdtempSync(join(tmpdir(), "bahnen-"));
  um("10:00");
  nurWach(p.db, "produkt");
  for (const [n, phase] of [["1", "bau"], ["2", "ci"], ["3", "merge"], ["4", "wartet-pr"], ["5", "fertig"]]) {
    mkdirSync(join(ordner, `paket-${n}`));
    writeFileSync(join(ordner, `paket-${n}`, "phase"), JSON.stringify({ phase, seit: 1, pid: process.pid }));
  }
  bahnenJob(p.db, ordner, undefined, () => "");
  const z = p.methode("seneca.stand", { geraet: "mac" }) as { uebersicht: { plaetze: string }; mitarbeiter: { id: string; pakete: { satz: string; plaetze: { bau: number; max: number } } | null }[] };
  assert.match(z.uebersicht.plaetze, /^baut 1 von 5 · wartet 4 · Mac aus/);
  assert.deepEqual([z.mitarbeiter.find((m) => m.id === "produkt")?.pakete?.satz, z.mitarbeiter.find((m) => m.id === "produkt")?.pakete?.plaetze], ["1 bauen, 2 in Prüfung, 1 warten", { bau: 1, max: 5, mac_bau: 0, mac_max: 0 }]);
});

test("PF11 Meeting: die App legt es ab, beide Apps lesen Liste, Suche und Mitschrift, Seneca wertet es genau einmal aus", () => {
  const p = ladePlugin(), t = um("10:44"), handle = (k: string, wert: object) => (p.methode("seneca.handeln", { kennung: k, geraet: "mac", art: "meeting.ablegen", wert }) as { ergebnis: string }).ergebnis;
  const m = { aufnahme: "20261201-104453", titel: "KI-Workshop", beginn: t, dauer_s: 1203, sprecher: ["Du"], stand: "vollstaendig", worum: "Agenda", entscheidungen: ["Agenda an Robert"],
    aufgaben: [{ text: "Agenda erstellen", antonio: true }], offen: [], mitschrift: [{ wer: "Du", t: 6, text: "Wir passen die Agenda an und schicken sie an Robert." }] };
  assert.match(handle("m0", { ...m, aufnahme: "kaputt" }), /meeting_unvollstaendig/);
  assert.equal(handle("m1", m), "angenommen");
  assert.equal(handle("m2", { ...m, titel: "KI-Workshop: Agenda" }), "angenommen");
  assert.equal(handle("m3", { ...m, aufnahme: "20261118-152753", beginn: t - 1, nachgetragen: true }), "angenommen");
  eingangJob(p.db);
  const lies = (weg: string, filter: object) => (p.methode("seneca.lesen", { geraet: "iphone", weg, filter }) as { daten: { id: string; titel: string; treffer: string | null; seneca: { zustand: string } | null; mitschrift: unknown[] }[] }).daten;
  const liste = lies("meetings", {});
  assert.deepEqual(liste.map((x) => x.titel), ["KI-Workshop: Agenda", "KI-Workshop"]);
  assert.equal(auftraege(p.db, ["bereit"]).filter((a) => a.titel === "Meeting auswerten").length, 1);
  assert.ok(liste[0].seneca && !liste[1].seneca);
  assert.match(String(lies("meetings", { suche: "robert" })[0].treffer), /an Robert/);
  assert.equal(lies("meetings", { suche: "gibt es nicht" }).length, 0);
  assert.equal((lies("meeting", { id: liste[0].id }) as unknown as { mitschrift: unknown[] }).mitschrift.length, 1);
  assert.equal(eintraegeSeit(p.db, 0).length, 0);
  assert.ok(leseRecht("produkt", "meeting") && leseRecht("produkt", "meetings"));
  assert.match(lesenWerkzeug(p.db, "meeting", liste[0].id, "produkt"), /Wir passen die Agenda an/);
  assert.match(lesenWerkzeug(p.db, "meetings", undefined, "produkt"), /KI-Workshop: Agenda/);
  const auswertung = auftraege(p.db, ["bereit"]).find((a) => a.titel === "Meeting auswerten")!;
  assert.throws(() => werkzeugAuftrag(p.db, { sitzung: "chat", agent: "seneca" }, { art: "erledigt", auftrag_id: String(auswertung.id) }), /nur der eigene Lauf/);
  todoSetzen(p.db, { aktion: "anlegen", geraet: "seneca", felder: { titel: "Agenda verschicken", herkunft: `meeting:${liste[0].id}` } });
  const punkte = (lies("meeting", { id: liste[0].id }) as unknown as { seneca: { punkte: { art: string; wer: string; status: string }[] } }).seneca.punkte;
  assert.deepEqual(punkte.map((x) => [x.art, x.wer, x.status]), [["todo", "Antonio", "offen"]]);
  uebergang(p.db, "auftrag", String(auswertung.id), "laeuft", "starteLauf");
  uebergang(p.db, "auftrag", String(auswertung.id), "erledigt", "fertig", { ergebnis: JSON.stringify({ satz: "Drei Aufträge gestartet.", links: ["x"] }) });
  assert.equal((lies("meeting", { id: liste[0].id }) as unknown as { seneca: { satz: string } }).seneca.satz, "Drei Aufträge gestartet.");
});

test("PF11 Meeting nach Besitz: der Besitzer aus dem Register führt die Aufgabe, Termine plant Seneca selbst, das Ergebnis liegt im Projektordner und der Punkt führt dorthin", async () => {
  const p = ladePlugin(), t = um("14:00", "2026-12-01"), ablage = mkdtempSync(join(tmpdir(), "ablage-")), zurueck = regelnMit({ ablage_pfad: ablage });
  for (const d of ["vodafone/projekte/ki-workshop", "privat", "_arbeit/trainer/ki-workshop/ergebnis"]) mkdirSync(join(ablage, d), { recursive: true });
  writeFileSync(join(ablage, "_arbeit/trainer/ki-workshop/agenda.md"), "# Agenda");
  writeFileSync(join(ablage, "_arbeit/trainer/ki-workshop/ergebnis/b.md"), "# B");
  nurWach(p.db, "seneca", "trainer", "produkt");
  ereignis(p.db, { art: "nachlese", wer: "produkt", daten: { gesagt: "die Untertitel der Agenda in der HTML-Präsentation vom KI-Workshop nimm raus", antwort: "Erledigt, die Präsentation hat jetzt keine Untertitel mehr." } });
  ereignis(p.db, { art: "nachlese", wer: "trainer", daten: { gesagt: "wie war der Lauf", antwort: "Fünf Kilometer, Puls 150." } });
  const m = { aufnahme: "20261201-140000", titel: "KI-Workshop: Agenda", beginn: t, dauer_s: 600, sprecher: ["Du"], stand: "vollstaendig", worum: "Agenda", entscheidungen: [], aufgaben: [{ text: "Agenda für Tag 1 und Tag 2 in der Präsentation ändern", antonio: false }], offen: [], mitschrift: [] };
  p.methode("seneca.handeln", { kennung: "b1", geraet: "mac", art: "meeting.ablegen", wert: m });
  eingangJob(p.db);
  const eltern = auftraege(p.db, ["bereit"]).find((a) => a.titel === "Meeting auswerten")!, id = String(eltern.id);
  assert.match(String(eltern.wortlaut), /Agenda für Tag 1 und Tag 2[^\n]* → produkt \(/);
  assert.doesNotMatch(String(eltern.wortlaut), /→ trainer/);
  assert.equal(String(auftraege(p.db, ["bereit"])[0].id), id, "Eingänge starten vor älterer Arbeit");
  spaeter(6000);
  await faelligeAuftraegeJob(p.db, p.starte);
  const sitzung = String(laeufe(p.db, id)[0].sitzung), termin = { titel: "Agenda mit Wolfgang", start: uhr.jetzt() + 86400000, ende: uhr.jetzt() + 90000000 };
  assert.equal(((await p.werkzeug("seneca_auftrag", sitzung, "seneca", { art: "termin", eltern_id: id, termin })) as { auftrag_id: string }).auftrag_id, id);
  assert.equal(JSON.parse(String(wert(p.db, `kalender:schreiben:${id}:${termin.start}`)?.wert)).titel, "Agenda mit Wolfgang");
  assert.equal(fragen(p.db, "offen").length, 0, "kein Ja nötig");
  assert.match(String(((await p.werkzeug("seneca_auftrag", "agent:produkt:main", "produkt", { art: "termin", termin })) as { fehler: string }).fehler), /Seneca|laufenden/);
  const kind = String(((await p.werkzeug("seneca_auftrag", sitzung, "seneca", { art: "unterauftrag", eltern_id: id, an: "trainer", wortlaut: "Agenda ändern", ziel: "Agenda geändert", abnahme: "Datei", bereich: "Privat" })) as { auftrag_id: string }).auftrag_id);
  uebergang(p.db, "auftrag", kind, "laeuft", "starteLauf");
  uebergang(p.db, "auftrag", kind, "erledigt", "fertig", { ergebnis: JSON.stringify({ satz: "Fertig.", links: ["/home/ubuntu/Ablage/_arbeit/trainer/ki-workshop/agenda.md", "Dateien in /home/ubuntu/Ablage/_arbeit/trainer/ki-workshop/ergebnis/: b.md"] }) });
  ergebnisAblegen(p.db);
  assert.ok(existsSync(join(ablage, "vodafone/projekte/ki-workshop/agenda.md")) && existsSync(join(ablage, "vodafone/projekte/ki-workshop/b.md")) && !existsSync(join(ablage, "privat/projekte")), "im Projektordner, nicht je Auftragstitel");
  const punkte = (p.methode("seneca.lesen", { geraet: "mac", weg: "meeting", filter: { id: String(meetingZeilen(p.db)[0].id) } }) as { daten: { seneca: { punkte: { ziel: { art: string; pfad: string } }[] } } }).daten.seneca.punkte;
  assert.deepEqual(punkte[0].ziel, { art: "datei", pfad: "vodafone/projekte/ki-workshop/agenda.md" });
  zurueck();
});
