import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { waehle } from "../src/arbeitsdienst/modell.ts";
import { faelligeAuftraegeJob, laeufePruefenJob } from "../src/arbeitsdienst/jobs.ts";
import { frei, ueberVerteiler, verteilerZuruecksetzen } from "../src/modelle/verteiler.ts";
import { ereignisse, freiStandard, hole, laeufe, modellBericht, uhr } from "../src/register/lesen.ts";
import { mandat } from "../src/team.ts";
import { HEBEL, frischesRegister, ladePlugin, nurWach, regelnMit, spaeter, um } from "./aufbau.ts";

type Verhalten = (n: number) => { status: number; kopf?: Record<string, string>; inhalt?: string };

async function attrappe(verhalten: Verhalten) {
  let n = 0;
  const server = createServer((req, res) => {
    req.resume();
    const v = verhalten(++n);
    res.writeHead(v.status, { "content-type": "application/json", ...v.kopf });
    res.end(JSON.stringify({ choices: [{ message: { content: v.inhalt ?? "" } }], usage: { prompt_tokens: 10, completion_tokens: 5 } }));
  });
  await new Promise<void>((fertig) => server.listen(0, "127.0.0.1", fertig));
  return { url: `http://127.0.0.1:${(server.address() as AddressInfo).port}/`, aufrufe: () => n, ende: () => (server.closeAllConnections(), server.close()) };
}

const JSON_OK = '{"eintraege":[]}';
function aufbau(urls: { gemini: string; groq: string }, mehr: Record<string, string> = {}) {
  process.env.GEMINI_API_KEY = "test-g";
  process.env.GROQ_API_KEY = "test-q";
  delete process.env.MISTRAL_API_KEY;
  verteilerZuruecksetzen();
  um("10:00");
  return regelnMit({ frei_url_gemini: urls.gemini, frei_url_groq: urls.groq, frei_aus_nachlese: "nein", frei_schluesseldatei: "/nicht/da", frei_warte_max_s: "1", frei_takt_ms: "20", frei_streuung_ms: "1", ...mehr });
}

test("PF16 429 sperrt den Anbieter bis Retry-After, der nächste antwortet, das Protokoll nennt beide", async () => {
  const a = await attrappe(() => ({ status: 429, kopf: { "retry-after": "30" } })), b = await attrappe(() => ({ status: 200, inhalt: JSON_OK }));
  const ab = aufbau({ gemini: a.url, groq: b.url }, { frei_kette_nachlese: "gemini-flash,groq-oss" }), db = frischesRegister();
  const r = await frei(db, { zweck: "nachlese", system: "s", text: "t" });
  assert.equal(r.alias, "groq-oss");
  await frei(db, { zweck: "nachlese", system: "s", text: "t" });
  assert.equal(a.aufrufe(), 1, "gesperrt: kein zweiter Versuch beim ersten Anbieter");
  const z = modellBericht(db, 0);
  assert.deepEqual(z.map((x) => `${x.anbieter}:${x.status}:${x.n}`), ["gemini:429:1", "groq:ok:2"]);
  assert.ok(Number(z[1].cent) > 0, "Gegenwert wird gerechnet");
  a.ende(); b.ende(); ab();
});

test("PF16 Minutengrenze und Tagesgrenze: darüber geht der Aufruf weiter, nichts bricht, der Tageszähler überlebt den Neustart", async () => {
  const a = await attrappe(() => ({ status: 200, inhalt: JSON_OK })), b = await attrappe(() => ({ status: 200, inhalt: JSON_OK }));
  const ab = aufbau({ gemini: a.url, groq: b.url }, { frei_kette_nachlese: "gemini-flash,groq-oss", frei_grenze_gemini_flash: "2,3,250000" }), db = frischesRegister();
  const von = await Promise.all(Array.from({ length: 6 }, () => frei(db, { zweck: "nachlese", system: "s", text: "t" }).then((r) => r.alias)));
  assert.equal(von.filter((x) => x === "gemini-flash").length, 2, "nur zwei je Minute");
  assert.equal(von.filter((x) => x === "groq-oss").length, 4);
  verteilerZuruecksetzen();
  const t = uhr.jetzt(); uhr.jetzt = () => t + 1;
  assert.equal((await frei(db, { zweck: "nachlese", system: "s", text: "t" })).alias, "gemini-flash", "neuer Prozess: Minutenzähler leer, Tageszähler 2 von 3");
  verteilerZuruecksetzen();
  assert.equal((await frei(db, { zweck: "nachlese", system: "s", text: "t" })).alias, "groq-oss", "Tagesgrenze 3 erreicht");
  a.ende(); b.ende(); ab();
});

test("PF16 ungültige Antwort geht weiter, alle leer führt zu Haiku, der Schalter hält Claude, ohne Schlüssel kein Aufruf", async () => {
  const a = await attrappe(() => ({ status: 200, inhalt: "kein json" })), b = await attrappe(() => ({ status: 503 }));
  const ab = aufbau({ gemini: a.url, groq: b.url }, { frei_kette_nachlese: "gemini-flash,groq-oss" }), db = frischesRegister();
  let haiku = 0;
  const modell = ueberVerteiler(db, async () => (haiku++, JSON_OK));
  assert.equal(await modell("s", "t", "nachlese"), JSON_OK);
  assert.equal(haiku, 1); assert.deepEqual(modellBericht(db, 0).map((x) => `${x.anbieter}:${x.status}`), ["claude:ok", "gemini:ungueltig", "groq:5xx", "kette:keine"]); ab();
  const aus = aufbau({ gemini: a.url, groq: b.url }, { frei_aus_nachlese: "ja" }); await modell("s", "t", "nachlese");
  assert.equal(a.aufrufe(), 1, "Schalter ja: kein freier Aufruf mehr");
  aus();
  const ohne = aufbau({ gemini: a.url, groq: b.url });
  delete process.env.GEMINI_API_KEY; delete process.env.GROQ_API_KEY;
  await assert.rejects(frei(db, { zweck: "nachlese", system: "s", text: "t" }), /keine freie Stelle/);
  assert.equal(a.aufrufe(), 1);
  a.ende(); b.ende(); ohne();
});

test("PF16 Fehlerrate über der Schwelle schaltet die freie Kette selbst ab", async () => {
  const a = await attrappe(() => ({ status: 503 })), b = await attrappe(() => ({ status: 503 }));
  const ab = aufbau({ gemini: a.url, groq: b.url }, { frei_kette_nachlese: "gemini-flash,groq-oss", frei_stichprobe_min: "3", frei_grenze_gemini_flash: "100,1000,250000", frei_grenze_groq_oss: "100,1000,250000" }), db = frischesRegister();
  const modell = ueberVerteiler(db, async () => JSON_OK);
  for (let i = 0; i < 4; i++) { verteilerZuruecksetzen(); await modell("s", "t", "nachlese"); }
  const vorher = a.aufrufe(); verteilerZuruecksetzen(); await modell("s", "t", "nachlese");
  assert.equal(a.aufrufe(), vorher, "über 15 % Ausfall: nur noch Claude");
  a.ende(); b.ende(); ab();
});

test("PF16 Wahl pro Auftrag: freies Modell nur mit bewiesenen Werkzeugen und nie für Hermes-Livedaten, ein freier Lauf startet ohne Abo, scheitert er, geht ein Versuch auf Haiku", async () => {
  const p = ladePlugin();
  um("10:00");
  nurWach(p.db, "trainer", "produkt");
  const eigener = (agent: string, modell: string, mehr = "") => p.werkzeug("seneca_auftrag", `agent:${agent}:sitzung-m`, agent, { art: "eigener", wortlaut: `Fasse den Bericht zusammen ${mehr}`, ziel: "Zusammenfassung in 10 Sätzen", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", modell }) as Promise<Record<string, string>>;
  const aus = regelnMit({ frei_werkzeuge: "nein" }); assert.match(String((await eigener("trainer", "gemini")).fehler), /nicht nachgewiesen/); aus();
  assert.match(String((await eigener("trainer", "gpt")).fehler), /modell: opus, sonnet/);
  const zurueck = regelnMit({ frei_werkzeuge: "gemini,groq" });
  assert.match(String((await eigener("produkt", "groq")).fehler), /Hermes/);
  assert.match(String((await eigener("trainer", "gemini", "Kundenliste von Hermes")).fehler), /Hermes/);
  const r = await eigener("trainer", "gemini"); assert.ok(r.auftrag_id, JSON.stringify(r)); assert.equal(hole(p.db, "auftrag", r.auftrag_id).stufe_fest, "gemini");
  spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
  const start = p.starts.find((s) => s.sessionKey.includes(":trainer:"));
  assert.equal(start?.model, "gemini-frei/gemini-flash-lite-latest", "ohne @Abo");
  const lauf = laeufe(p.db, r.auftrag_id)[0];
  assert.equal(lauf.stufe, "gemini");
  p.ende(String(lauf.sitzung), 40); const a = hole(p.db, "auftrag", r.auftrag_id);
  assert.equal(a.stufe_fest, "haiku", "gescheitert: nächster Versuch auf Haiku");
  assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /nächster Versuch auf haiku/.test(String(e.satz))));
  zurueck();
});

test("PF16 Freier Lauf ohne erste Antwort (90 s) oder mit Startfehler: abgebrochen, ein neuer Versuch auf Haiku, in modellaufruf vermerkt", async () => {
  for (const art of ["still", "fehler"]) {
    const p = ladePlugin(), nichts = async () => ({ code: 0, stderr: "" });
    um("10:00"); nurWach(p.db, "trainer", "produkt");
    const r = await p.werkzeug("seneca_auftrag", "agent:trainer:sitzung-m", "trainer", { art: "eigener", wortlaut: "Fasse den Bericht zusammen", ziel: "Zusammenfassung in 10 Sätzen", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", modell: "gemini" }) as Record<string, string>, zurueck = regelnMit({ frei_werkzeuge: "gemini,groq" });
    spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
    const lauf = laeufe(p.db, r.auftrag_id)[0];
    if (art === "fehler") p.haken("subagent_ended", { targetSessionKey: String(lauf.sitzung), outcome: "error", error: "nicht erlaubt" }, {});
    else { spaeter(60000); await laeufePruefenJob(p.db, async () => true, nichts); assert.equal(laeufe(p.db, r.auftrag_id)[0].zustand, "laeuft"); spaeter(40000); await laeufePruefenJob(p.db, async () => true, nichts); }
    assert.deepEqual([laeufe(p.db, r.auftrag_id)[0].zustand, hole(p.db, "auftrag", r.auftrag_id).stufe_fest], ["abgebrochen", "haiku"]);
    assert.ok(p.db.prepare("SELECT 1 FROM modellaufruf WHERE lauf_id = ? AND status = 'keine' AND alias = 'gemini'").get(String(lauf.id)));
    spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
    const h = laeufe(p.db, r.auftrag_id).at(-1); assert.equal(h?.stufe, "haiku", art); zurueck();
    await p.werkzeug("seneca_fortschreiben", String(h?.sitzung), "trainer", { ...HEBEL, letzter_stand: "x", naechster_schritt: "y", ergebnis: "weiter" }); p.ende(String(h?.sitzung), 40); assert.equal(hole(p.db, "auftrag", r.auftrag_id).stufe_fest, null, "nach dem Haiku-Versuch wieder Standardwahl");
  }
});

test("PF16 Standardarbeit geht frei, auch beim Engineer mit Hermes-Repo im Text, nie bei Kundendaten; Claude nur mit Grund, der festgehalten wird", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_werkzeuge: "gemini" }); um("10:00"); nurWach(p.db, "engineer");
  const neu = (text: string, mehr: object = {}) => p.werkzeug("seneca_auftrag", "agent:engineer:s", "engineer", { art: "eigener", wortlaut: text, ziel: "Zahl 3 Stück", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", ...mehr }) as Promise<Record<string, string>>, stufe = (id: string) => waehle(hole(p.db, "auftrag", id), mandat("engineer"), freiStandard(p.db)).stufe;
  assert.equal(stufe((await neu("Kette für Issue bei Hermes prüfen")).auftrag_id), "gemini");
  assert.notEqual(stufe((await neu("Kundenliste prüfen")).auftrag_id), "gemini");
  assert.match(String((await neu("Kette prüfen", { modell: "sonnet" })).fehler), /modell_grund/);
  const mit = await neu("Kette prüfen", { modell: "sonnet", modell_grund: "viele Dateien, gemini scheitert" });
  assert.equal(stufe(mit.auftrag_id), "sonnet"); assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /gemini scheitert/.test(String(e.satz)))); zurueck();
});
