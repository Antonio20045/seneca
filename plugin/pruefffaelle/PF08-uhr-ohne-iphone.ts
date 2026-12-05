import assert from "node:assert/strict";
import { test } from "node:test";
import { nachleseJob, ueberUnteragent } from "../src/lernen/nachlese.ts";
import { ruhe, uhrStand } from "../src/pforte/stand.ts";
import { ereignisse } from "../src/register/lesen.ts";
import { wertSetzen } from "../src/register/schreiben.ts";
import { schluesselHash, uhrAbgleich, uhrAbholen, uhrKoppeln } from "../src/zugang/uhr.ts";
import { auftragVonAntonio, jaNeinFrage, ladePlugin, um } from "./aufbau.ts";

test("PF08 Uhr allein: 14 Sätze, zweimal gesendet, genau 14 Einträge; Außen-Frage nur als Hinweis; gesperrt abgewiesen", () => {
  const p = ladePlugin(), t = um("07:30");
  wertSetzen(p.db, "uhr:uhr1", schluesselHash("geheim-uhr1"), "iphone");
  jaNeinFrage(p.db, auftragVonAntonio(p.db, "Angebot senden"), "Angebot an Kunden senden?", { wirkung_aussen: "mail", frist: um("12:00") });
  um("08:30");
  const saetze = Array.from({ length: 14 }, (_, i) => ({ id: `s${i}`, t: Math.floor(t / 1000) + i, a: "eintrag.neu", p: { k: "satz", u: "kniebeuge", kg: 60, w: 8, n: i + 1 }, lokal: true }));
  const kopf = { authorization: "Bearer geheim-uhr1" };
  const senden = (h: typeof saetze) => uhrAbgleich(p.db, Buffer.from(JSON.stringify({ v: 1, g: "uhr1", r: 0, h, zs: "training", k: { bb: [64, Math.floor(t / 1000) + 3600], st: 20, sc: 4000 } })), kopf, (j) => uhrStand(p.db, j));
  for (const stapel of [saetze.slice(0, 7), saetze.slice(7), saetze.slice(0, 7), saetze.slice(7)]) assert.equal(senden(stapel).status, 200);
  const antwort = senden([]).inhalt as { s: { q: unknown; h: string; reg: { q: number } } };
  const eintraege = p.db.prepare("SELECT werte FROM eintrag ORDER BY zeit").all().map((z) => JSON.parse(String(z.werte)).n);
  assert.deepEqual(eintraege, Array.from({ length: 14 }, (_, i) => i + 1));
  assert.equal(antwort.s.q, null);
  assert.match(antwort.s.h, /am Mac/);
  assert.equal(antwort.s.reg.q, 500);
  assert.equal(ereignisse(p.db, { art: "wert.gesetzt", schluessel: "aktivitaet" }).length, 1);
  p.methode("seneca.handeln", { kennung: "schlaf1", geraet: "iphone", art: "koerper", wert: { schlaf_min: 431, bis: t } });
  assert.deepEqual((p.methode("seneca.stand", { geraet: "mac" }) as { koerper: unknown }).koerper, { body_battery: 64, zeit: (Math.floor(t / 1000) + 3600) * 1000, stress: 20, schritte: 4000, morgens: 64, titel: "Body Battery nach dem Training", hinweis: null, schlaf: { minuten: 431, bis: t } });
  p.methode("seneca.handeln", { kennung: "sp1", geraet: "iphone", art: "geraet.sperren", ziel: "uhr1", wert: "gesperrt" });
  assert.equal(senden(saetze).status, 401);
});

test("PF08 Koppeln mit Zahlenvergleich: Schlüssel nur nach Bestätigung, genau einmal", () => {
  const p = ladePlugin();
  um("09:00");
  const json = (o: object) => Buffer.from(JSON.stringify(o));
  assert.equal(uhrKoppeln(p.db, json({ g: "uhr2" })).status, 403);
  p.methode("seneca.handeln", { kennung: "k1", geraet: "iphone", art: "geraet.uhr_koppeln" });
  const k = uhrKoppeln(p.db, json({ g: "uhr2", m: "fēnix 9 Pro · Seneca 1.1" })).inhalt as { zahl: string; abholen: string };
  assert.match(k.zahl, /^\d{4}$/);
  assert.deepEqual((p.methode("seneca.stand", { geraet: "iphone" }) as { kopplung: object[] }).kopplung, [{ geraet: "uhr2", zahl: k.zahl, modell: "fēnix 9 Pro · Seneca 1.1" }]);
  assert.equal(uhrAbholen(p.db, json({ g: "uhr2", abholen: k.abholen })).status, 403);
  assert.match((p.methode("seneca.handeln", { kennung: "k2", geraet: "iphone", art: "geraet.uhr_bestaetigen", ziel: "uhr2", wert: "0000x" }) as { ergebnis: string }).ergebnis, /zahl_passt_nicht/);
  p.methode("seneca.handeln", { kennung: "k3", geraet: "iphone", art: "geraet.uhr_bestaetigen", ziel: "uhr2", wert: k.zahl });
  const lauf = "l".repeat(48), a = uhrAbholen(p.db, json({ g: "uhr2", abholen: k.abholen, lauf }));
  assert.equal(a.status, 200);
  assert.equal((p.methode("seneca.stand", { geraet: "iphone" }) as { uhr_gekoppelt: boolean }).uhr_gekoppelt, true);
  assert.equal(uhrAbholen(p.db, json({ g: "uhr2", abholen: k.abholen })).status, 403);
  const schluessel = (a.inhalt as { schluessel: string }).schluessel, abgleich = uhrAbgleich(p.db, json({ v: 1, g: "uhr2", r: 0, h: [] }), { authorization: `Bearer ${schluessel}` }, (j) => uhrStand(p.db, j));
  assert.equal(abgleich.status, 200);
  const trail = (o: object) => uhrAbgleich(p.db, json({ v: 1, g: "trail", r: 0, h: [], ...o }), { authorization: `Bearer ${lauf}` }, (j) => uhrStand(p.db, j)).status;
  assert.equal(trail({ zs: "trail" }), 200);
  assert.equal(trail({ zs: "leer" }), 403);
  assert.equal(trail({ zs: "trail", h: [{ id: "t1", t: 1, a: "todo.anlegen", p: { x: "x" } }] }), 403);
  p.methode("seneca.handeln", { kennung: "k4", geraet: "iphone", art: "geraet.uhr_koppeln" });
  uhrKoppeln(p.db, json({ g: "uhr3" }));
  um("11:00");
  assert.deepEqual((p.methode("seneca.stand", { geraet: "iphone" }) as { kopplung: object[] }).kopplung, []);
});

test("PF08 Frage an der Uhr: Herkunft und Später-Zeit im Stand, am iPhone schon beantwortet meldet Wahl, Gerät, Zeit", () => {
  const p = ladePlugin(), frist = um("18:00", "2026-11-28");
  um("13:40");
  wertSetzen(p.db, "uhr:uhr3", schluesselHash("geheim-uhr3"), "iphone");
  const frage = jaNeinFrage(p.db, auftragVonAntonio(p.db, "Instagram"), "Soll Hermes mit Instagram anfangen?", { frist });
  const senden = (h: object[]) => uhrAbgleich(p.db, Buffer.from(JSON.stringify({ v: 1, g: "uhr3", r: 0, h })), { authorization: "Bearer geheim-uhr3" }, (j) => uhrStand(p.db, j)).inhalt as { q: string[][]; s: { q: { id: string; v: string; s: number; sb: number } } };
  const stand = senden([]).s.q;
  assert.equal(stand.id, frage);
  assert.equal(typeof stand.v, "string");
  assert.equal(stand.sb, new Date("2026-11-27T16:00:00").getTime() / 1000);
  assert.ok(stand.sb > stand.s);
  const am = um("13:49");
  p.methode("seneca.handeln", { kennung: "a1", geraet: "iphone", art: "frage.antwort", ziel: frage, wert: { wahl: "ja" } });
  um("13:51");
  assert.deepEqual(senden([{ id: "u1", t: Math.floor(am / 1000) + 60, a: "frage.antwort", p: { f: frage, w: "nein" } }]).q, [["u1", `sb:ja,iphone,${am}`]]);
});

test("PF08 Lauf-Ruhe: Trail-Datenfeld hält Seneca still, die App im Hintergrund hebt das nicht auf, nach 12 Min ohne Meldung endet sie", () => {
  const p = ladePlugin();
  um("10:00");
  wertSetzen(p.db, "uhr:uhr4", schluesselHash("geheim-uhr4"), "iphone");
  const senden = (zs: string) => uhrAbgleich(p.db, Buffer.from(JSON.stringify({ v: 1, g: "uhr4", r: -1, h: [], zs })), { authorization: "Bearer geheim-uhr4" }, (j) => uhrStand(p.db, j)).inhalt as { s?: object };
  assert.equal(senden("trail").s, undefined);
  um("10:04");
  senden("leer");
  assert.equal(ruhe(p.db, um("10:05"))?.grund, "trail");
  assert.equal(ruhe(p.db, um("10:13")), undefined);
});

test("PF08 Termine von selbst: Weg aus Antonios Satz, Los vom iPhone, Uhr erinnert 10 und 5 Min vorher über Mitternacht, nachts nie", async () => {
  const p = ladePlugin(), satz = "Zum Campus fahre ich mit dem Rad.", sitzung = "agent:seneca:main";
  um("20:00");
  const termin = (uid: string, tag: string, von: string, titel: string, ort?: string) => ({ uid, start: um(von, tag), ende: um(von, tag) + 3600000, titel, ort, teilnehmer: [], ganztag: false });
  wertSetzen(p.db, "kalender:2026-11-27", JSON.stringify([termin("n", "2026-11-27", "23:30", "Spät")]), "kalender");
  wertSetzen(p.db, "kalender:2026-11-28", JSON.stringify([termin("c", "2026-11-28", "07:30", "Workshop", "Ferdinand-Braun-Platz 1, 40549 Düsseldorf")]), "kalender");
  um("20:00");
  p.nachricht(sitzung, "w-1", satz);
  p.llm.antworten.push(JSON.stringify({ eintraege: [{ art: "vorliebe", wortlaut: satz, kern: "Zum Campus mit dem Rad.", weg: { ziel: "Campus, Ferdinand-Braun-Platz", wohin: "zum Campus", art: "rad" } }] }));
  p.haken("agent_end", { messages: [{ role: "assistant", content: "Gemerkt." }], success: true }, { sessionKey: sitzung });
  await nachleseJob(p.db, ueberUnteragent(p.unteragent as never));
  const stand = () => (p.methode("seneca.stand", { geraet: "iphone" }) as { wege: { uid: string; weg_soll: { art: string } | null }[] }).wege;
  assert.equal(stand().find((t) => t.uid === "c")?.weg_soll?.art, "rad");
  p.methode("seneca.handeln", { kennung: "w1", geraet: "iphone", art: "termin.weg", ziel: "c", wert: { weg_min: 14, entfernung_m: 3900, art: "rad" } });
  p.methode("seneca.handeln", { kennung: "w2", geraet: "mac", art: "termin.weg", ziel: "c", wert: { weg_min: 40, entfernung_m: 3900, art: "fuss" } });
  const er = (uhrStand(p.db, um("20:00")).er as [number, string, string, string][]).map(([t, titel, text, k]) => [new Date(t * 1000).toTimeString().slice(0, 5), titel, text, k]);
  assert.deepEqual(er, [["07:13", "Jetzt los mit dem Rad", "14 Min zum Campus (an 07:30)", "li"], ["07:20", "In 10 Min: Workshop", "07:30 · Ferdinand-Braun-Platz 1, 40549 Düsseldorf", "e"], ["07:25", "In 5 Min: Workshop", "07:30 · Ferdinand-Braun-Platz 1, 40549 Düsseldorf", "e"]]);
  assert.match(p.kontext(sitzung) ?? "", /Die Uhr meldet sich 10 und 5 Minuten vor jedem Termin/);
});
