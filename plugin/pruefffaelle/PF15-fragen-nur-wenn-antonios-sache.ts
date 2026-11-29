import assert from "node:assert/strict";
import { test } from "node:test";
import { aboGesetzt } from "../src/arbeitsdienst/abo.ts";
import { faelligeAuftraegeJob } from "../src/arbeitsdienst/jobs.ts";
import { auftraege, fragen } from "../src/register/lesen.ts";
import { entscheidungFesthalten } from "../src/register/schreiben.ts";
import { auftragVonAntonio, ladePlugin, nurWach, um } from "./aufbau.ts";

const GRUNDSATZ = "Du entscheidest und handelst wie ein echter Mitarbeiter selbst. Antonio fragst du nur, wenn es wirklich seine Sache ist: Geld, Sicherheit, Wirkung auf Live oder Kunden, neue Konten oder Zugänge, Richtung und Ziele, oder wenn du bei einer Priorität echt unsicher bist, dann sofort und nie auf Termin.";
const festhalten = (db: Parameters<typeof entscheidungFesthalten>[0]) => entscheidungFesthalten(db, { wer: "alle", geraet: "gespraech", kennung: "grundsatz:fragen", wortlaut: "Mitarbeiter handeln wie echte Mitarbeiter und fragen mich nur, wenn es wirklich meine Sache ist.", art: "regel", kern: GRUNDSATZ });

test("PF15 Antonios Grundsatz zum Fragen steht in jedem Kontext zuerst, auch nach vielen neuen Einträgen", () => {
  const p = ladePlugin();
  um("10:00");
  festhalten(p.db);
  for (let i = 0; i < 12; i++) entscheidungFesthalten(p.db, { wer: "produkt", geraet: "gespraech", kennung: `m-${i}`, wortlaut: `Vorliebe Nummer ${i}`, art: "vorliebe", kern: `Kern ${i}` });
  for (const wer of ["produkt", "trainer", "engineer"]) assert.match(p.kontext(`agent:${wer}:sitzung-x`) ?? "", /Was gilt[^\n]*\n- [^\n]*\(regel\)[^\n]*Antonio fragst du nur, wenn es wirklich seine Sache ist/);
});

test("PF15 Frage, die nicht Antonios Sache ist, geht mit einem Satz zurück: Neu versuchen und Passt es so ohne Modell, der Rest nach dem Grundsatz", async () => {
  const p = ladePlugin();
  um("10:00");
  nurWach(p.db, "produkt");
  festhalten(p.db);
  const a = auftragVonAntonio(p.db, "Wartezeit nach eigener Empfehlung"), sitzung = "agent:produkt:sitzung-f";
  const stellen = (text: string, urteil?: string) => (urteil && p.llm.antworten.push(urteil), p.werkzeug("seneca_frage", sitzung, "produkt", { art: "stellen", auftrag_id: a, text, was_passiert_ist: "Kontext", wenn_nichts: "Es wartet.", empfehlung: "Ja", optionen: [{ wert: "ja", text: "Ja", folge: "Weiter." }, { wert: "nein", text: "Nein", folge: "Stopp." }] }));
  for (const text of ["Der Start von Recherche ist gescheitert. Neu versuchen?", "Die Statistik ist fertig, passt es so?"]) assert.match(String((await stellen(text)).fehler), /Entscheide selbst und handle/);
  assert.equal(p.llm.aufrufe.length, 0, "diese beiden Wendungen brauchen kein Modell");
  assert.match(String((await stellen("Soll ich die Training-Karte der Plan-Karte weichen lassen?", "nein")).fehler), /Entscheide selbst und handle.*Grundsatz/);
  assert.equal(p.llm.aufrufe.length, 1);
  assert.match(p.llm.aufrufe[0].messages[0].content, /Antonio fragst du nur, wenn es wirklich seine Sache ist[\s\S]*Training-Karte/);
  assert.deepEqual(fragen(p.db, "offen"), []);
  assert.ok(!(await stellen("Darf ich für die Freigabe ein zweites GitHub-Konto anlegen?", "ja")).fehler);
  assert.equal(fragen(p.db, "offen").length, 1);
});

test("PF15 Gescheiterter Start fragt nie Antonio: neuer Versuch mit Abstand, genau ein Auftrag an Engineering je Fehlermeldung", async () => {
  const p = ladePlugin();
  um("09:00");
  const a = auftragVonAntonio(p.db, "Rundgang Recherche", { verantwortlich: "recherche" }), b = auftragVonAntonio(p.db, "Hermes-Bahnen führen", { verantwortlich: "produkt" });
  const fehler = "Abo-Reihenfolge nicht gesetzt: Gateway owning /home/ubuntu/.openclaw on local port 18789 could not complete config.patch";
  let versuche = 0;
  const abgelehnt = async () => {
    versuche++;
    throw new Error(fehler);
  };
  for (let min = 1; min <= 180; min += 2) {
    um(`${String(9 + Math.floor((min + 0) / 60)).padStart(2, "0")}:${String(min % 60).padStart(2, "0")}`);
    await faelligeAuftraegeJob(p.db, abgelehnt);
  }
  assert.deepEqual(fragen(p.db, "offen"), []);
  assert.ok(versuche > 4, "Seneca versucht es selbst weiter");
  assert.deepEqual([a, b].map((x) => auftraege(p.db, ["bereit", "laeuft"]).some((o) => o.id === x)), [true, true]);
  const bau = auftraege(p.db, ["bereit", "laeuft", "wartet"]).filter((o) => String(o.wortlaut_quelle).startsWith("startfehler:"));
  assert.equal(bau.length, 1, "zwei Mitarbeiter mit derselben Fehlermeldung ergeben einen Auftrag, keine Dublette");
  assert.deepEqual([bau[0].verantwortlich, /Abo-Reihenfolge nicht gesetzt.*could not complete config\.patch/.test(String(bau[0].wortlaut))], ["engineer", true]);
});

test("PF15 Abo-Reihenfolge: gespeichert und im Gateway wirksam gilt als gesetzt, andere Fehler bleiben Fehler", () => {
  aboGesetzt(undefined);
  aboGesetzt({ code: 0, stderr: "" });
  aboGesetzt({ code: 1, stderr: "Gateway owning /home/ubuntu/.openclaw on local port 18789 could not complete config.patch for auth.order.anthropic: config.patch persisted and updated the active Gateway, but a recovery restart is req" });
  assert.throws(() => aboGesetzt({ code: 1, stderr: "Gateway not reachable" }), /Abo-Reihenfolge nicht gesetzt: Gateway not reachable/);
});
