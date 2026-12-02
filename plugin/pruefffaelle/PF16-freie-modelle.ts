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
  return regelnMit({ frei_kette: KETTE.join(","), frei_url_gemini: urls.gemini, frei_url_groq: urls.groq, frei_aus_nachlese: "nein", frei_schluesseldatei: "/nicht/da", frei_warte_max_s: "1", frei_takt_ms: "20", frei_streuung_ms: "1", ...mehr });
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

const KETTE = ["gemini-frei/gemini-3.5-flash-lite", "gemini-frei/gemini-3.1-flash-lite", "gemini-frei/gemini-flash-lite-latest"];
const FEHLER_429 = (s: number) => ({ role: "assistant", content: [], stopReason: "error", errorMessage: `429 {"error":{"code":429,"message":"You exceeded your current quota. Quota exceeded for metric: free_tier_input_token_count. Please retry in ${s}s.","status":"RESOURCE_EXHAUSTED"}}` });

async function freierAuftrag(p: ReturnType<typeof ladePlugin>, titel = "Fasse den Bericht zusammen") {
  const r = await p.werkzeug("seneca_auftrag", "agent:trainer:sitzung-m", "trainer", { art: "eigener", wortlaut: titel, ziel: "Zusammenfassung in 10 Sätzen", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", modell: "gemini" }) as Record<string, string>;
  return r.auftrag_id;
}

async function naechsterLauf(p: ReturnType<typeof ladePlugin>, id: string) {
  spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
  return laeufe(p.db, id).at(-1)!;
}

test("PF16 Wahl pro Auftrag: freies Modell nur mit bewiesenen Werkzeugen und nie für Hermes-Livedaten, ein freier Lauf startet ohne Abo mit dem ersten der Kette", async () => {
  const p = ladePlugin();
  um("10:00");
  nurWach(p.db, "trainer", "produkt");
  const eigener = (agent: string, modell: string, mehr = "") => p.werkzeug("seneca_auftrag", `agent:${agent}:sitzung-m`, agent, { art: "eigener", wortlaut: `Fasse den Bericht zusammen ${mehr}`, ziel: "Zusammenfassung in 10 Sätzen", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", modell }) as Promise<Record<string, string>>;
  const aus = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "nein" }); assert.match(String((await eigener("trainer", "gemini")).fehler), /nicht nachgewiesen/); aus();
  assert.match(String((await eigener("trainer", "gpt")).fehler), /modell: opus, sonnet/);
  const zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq" });
  assert.match(String((await eigener("produkt", "groq")).fehler), /Hermes/);
  assert.match(String((await eigener("trainer", "gemini", "Kundenliste von Hermes")).fehler), /Hermes/);
  const r = await eigener("trainer", "gemini"); assert.ok(r.auftrag_id, JSON.stringify(r)); assert.equal(hole(p.db, "auftrag", r.auftrag_id).stufe_fest, "gemini");
  spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
  const start = p.starts.find((s) => s.sessionKey.includes(":trainer:"));
  assert.equal(start?.model, KETTE[0], "ohne @Abo");
  assert.equal(laeufe(p.db, r.auftrag_id)[0].stufe, "gemini");
  zurueck();
});

test("PF16 Kette: jeder gescheiterte Lauf geht auf das nächste Modell in der Reihenfolge, erst nach dem letzten kommt Haiku, danach keine Schleife", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq" }); um("10:00"); nurWach(p.db, "trainer", "produkt");
  const id = await freierAuftrag(p), modelle: string[] = [];
  for (let i = 0; i < KETTE.length; i++) {
    const l = await naechsterLauf(p, id); modelle.push(String(l.modell)); p.ende(String(l.sitzung), 40); p.ende(String(l.sitzung), 40);
    assert.equal(laeufe(p.db, id)[i].zustand, "abgebrochen"); assert.equal(hole(p.db, "auftrag", id).stufe_fest, "gemini");
  }
  assert.deepEqual(modelle, KETTE);
  const h = await naechsterLauf(p, id); assert.equal(h.stufe, "haiku"); assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /dieser Lauf auf haiku/.test(String(e.satz))));
  p.ende(String(h.sitzung), 40); p.ende(String(h.sitzung), 40);
  const noch = await naechsterLauf(p, id); assert.equal(noch.stufe, "haiku", "die Kette beginnt nicht von vorn, solange kein Lauf gelungen ist");
  assert.equal(laeufe(p.db, id).filter((x) => x.stufe === "gemini").length, KETTE.length);
  await p.werkzeug("seneca_fortschreiben", String(noch.sitzung), "trainer", { ...HEBEL, letzter_stand: "x", naechster_schritt: "y", ergebnis: "weiter" }); p.ende(String(noch.sitzung), 40);
  assert.equal((await naechsterLauf(p, id)).modell, KETTE[0], "nach gelungenem Lauf beginnt die Kette wieder vorn");
  zurueck();
});

test("PF16 429 mitten im Lauf sperrt das Modell bis Retry-After, andere Aufträge überspringen es, danach ist es wieder dran, modellaufruf nennt Status, Fehler und Modell", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq", parallel_max: "9" }); um("10:00"); nurWach(p.db, "trainer", "produkt");
  const eins = await freierAuftrag(p), l1 = await naechsterLauf(p, eins); assert.equal(l1.modell, KETTE[0]);
  p.haken("agent_end", { messages: [FEHLER_429(90)], success: false }, { sessionKey: String(l1.sitzung) });
  const z = p.db.prepare("SELECT status, fehler, modell FROM modellaufruf WHERE lauf_id = ?").get(String(l1.id));
  assert.deepEqual([z?.status, z?.modell], ["429", KETTE[0]]); assert.match(String(z?.fehler), /retry in 90s/);
  const zwei = await freierAuftrag(p, "Fasse den zweiten Bericht zusammen"), l2 = await naechsterLauf(p, zwei);
  assert.equal(l2.modell, KETTE[2], "gesperrtes Modell wird übersprungen, das Modell des Nachbarn ist belegt");
  assert.deepEqual(laeufe(p.db, eins).map((x) => x.modell), [KETTE[0], KETTE[1]], "der gescheiterte Auftrag geht sofort aufs nächste Modell");
  spaeter(100000);
  const drei = await freierAuftrag(p, "Fasse den dritten Bericht zusammen"); assert.equal((await naechsterLauf(p, drei)).modell, KETTE[0], "nach Retry-After wieder frei");
  zurueck();
});

test("PF16 Startfehler (Modell beim Gateway unbekannt) und Zeitablauf ohne erste Antwort sperren das Modell ohne Retry-After nach Regel und gehen auf das nächste Modell", async () => {
  for (const art of ["still", "fehler"]) {
    const p = ladePlugin(), nichts = async () => ({ code: 0, stderr: "" });
    um("10:00"); nurWach(p.db, "trainer", "produkt");
    const zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq" }), id = await freierAuftrag(p), lauf = await naechsterLauf(p, id);
    if (art === "fehler") p.haken("subagent_ended", { targetSessionKey: String(lauf.sitzung), outcome: "error", error: "Unknown model" }, {});
    else { spaeter(60000); await laeufePruefenJob(p.db, async () => true, nichts); assert.equal(laeufe(p.db, id)[0].zustand, "laeuft"); spaeter(40000); await laeufePruefenJob(p.db, async () => true, nichts); }
    assert.equal(laeufe(p.db, id)[0].zustand, "abgebrochen");
    assert.ok(p.db.prepare("SELECT 1 FROM modellaufruf WHERE lauf_id = ? AND status = 'keine' AND alias = 'gemini' AND modell = ?").get(String(lauf.id), KETTE[0]));
    assert.equal((await naechsterLauf(p, id)).modell, KETTE[1], art);
    zurueck();
  }
});

test("PF16 Standardarbeit geht frei, auch beim Engineer mit Hermes-Repo im Text, nie bei Kundendaten; Claude nur mit Grund, der festgehalten wird", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini" }); um("10:00"); nurWach(p.db, "engineer");
  const neu = (text: string, mehr: object = {}) => p.werkzeug("seneca_auftrag", "agent:engineer:s", "engineer", { art: "eigener", wortlaut: text, ziel: "Zahl 3 Stück", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", ...mehr }) as Promise<Record<string, string>>, stufe = (id: string) => waehle(hole(p.db, "auftrag", id), mandat("engineer"), freiStandard(p.db)).stufe;
  assert.equal(stufe((await neu("Kette für Issue bei Hermes prüfen")).auftrag_id), "gemini");
  assert.notEqual(stufe((await neu("Kundenliste prüfen")).auftrag_id), "gemini");
  assert.match(String((await neu("Kette prüfen", { modell: "sonnet" })).fehler), /modell_grund/);
  const mit = await neu("Kette prüfen", { modell: "sonnet", modell_grund: "viele Dateien, gemini scheitert" });
  assert.equal(hole(p.db, "auftrag", mit.auftrag_id).stufe_fest, "sonnet"); assert.equal(stufe(mit.auftrag_id), "gemini", "Claude nur als Rückfall"); assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /gemini scheitert/.test(String(e.satz)))); zurueck();
});

const FEHLER_503 = { role: "assistant", content: [], stopReason: "error", errorMessage: '503 {"error":{"code":503,"message":"This model is currently experiencing high demand.","status":"UNAVAILABLE"}}' };

test("PF16 503 und kurzes 429: dasselbe Modell wird nach der Pause einmal wiederholt, beim zweiten Fehler geht es weiter; langes 429 sperrt sofort", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq", parallel_max: "9" }); um("10:00"); nurWach(p.db, "trainer", "produkt");
  const id = await freierAuftrag(p), l1 = await naechsterLauf(p, id);
  p.haken("agent_end", { messages: [FEHLER_503], success: false }, { sessionKey: String(l1.sitzung) });
  assert.ok(Number(hole(p.db, "auftrag", id).naechster_anlass) - uhr.jetzt() <= 5000, "kurze Pause");
  const l2 = await naechsterLauf(p, id); assert.equal(l2.modell, KETTE[0], "503: dasselbe Modell nochmal");
  p.haken("agent_end", { messages: [FEHLER_503], success: false }, { sessionKey: String(l2.sitzung) });
  const l3 = await naechsterLauf(p, id); assert.equal(l3.modell, KETTE[1], "nach dem zweiten 503 das nächste Modell");
  p.haken("agent_end", { messages: [FEHLER_429(30)], success: false }, { sessionKey: String(l3.sitzung) });
  assert.equal((await naechsterLauf(p, id)).modell, KETTE[1], "429 mit 30 s: Retry-After abwarten, dasselbe Modell");
  const lang = await freierAuftrag(p, "Fasse den langen Bericht zusammen"), l4 = await naechsterLauf(p, lang);
  p.haken("agent_end", { messages: [FEHLER_429(900)], success: false }, { sessionKey: String(l4.sitzung) });
  assert.notEqual((await naechsterLauf(p, lang)).modell, l4.modell, "langes 429: Modell gesperrt");
  zurueck();
});

test("PF16 Je Modell höchstens ein freier Lauf: parallele Aufträge verteilen sich, ist die Kette belegt, wartet der Auftrag", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq", parallel_max: "9" }); um("10:00"); nurWach(p.db, "trainer", "produkt");
  const ids = [await freierAuftrag(p, "Bericht eins"), await freierAuftrag(p, "Bericht zwei"), await freierAuftrag(p, "Bericht drei"), await freierAuftrag(p, "Bericht vier")];
  spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
  const modelle = ids.flatMap((i) => laeufe(p.db, i).map((l) => String(l.modell)));
  assert.deepEqual([...modelle].sort(), [...KETTE].sort(), "drei Modelle, drei Läufe, der vierte wartet");
  zurueck();
});

test("PF16 Freier Lauf ohne Fortschreibung bekommt im selben Lauf einmal den Hinweis mit Beispiel, erst danach endet er und der nächste Lauf nimmt das nächste Modell; Ablehnungen nennen das fehlende Feld mit Beispiel", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini,groq" }); um("10:00"); nurWach(p.db, "trainer", "produkt");
  const id = await freierAuftrag(p), l = await naechsterLauf(p, id), vorher = p.starts.length;
  const abgelehnt = await p.werkzeug("seneca_fortschreiben", String(l.sitzung), "trainer", { letzter_stand: "x", naechster_schritt: "y", ergebnis: "weiter", hebel_bei: "ich" });
  assert.match(String(abgelehnt.fehler), /schneller fehlt.*Nächster Lauf startet/);
  p.ende(String(l.sitzung), 40);
  assert.equal(laeufe(p.db, id)[0].zustand, "laeuft", "nicht beendet");
  assert.equal(p.starts.length, vorher + 1); assert.match(p.starts.at(-1)!.message, /seneca_fortschreiben.*"engpass"/);
  p.ende(String(l.sitzung), 40);
  assert.equal(laeufe(p.db, id)[0].zustand, "abgebrochen"); assert.equal(p.starts.length, vorher + 1, "nur einmal nachgehakt");
  assert.equal((await naechsterLauf(p, id)).modell, KETTE[1]);
  zurueck();
});

test("PF16 Festes sonnet des Erstellers gilt erst nach der freien Kette, genau dieses Modell statt Haiku; opus, Kundendaten und bauen bleiben sofort bei Claude", async () => {
  const p = ladePlugin(), zurueck = regelnMit({ frei_kette: KETTE.join(","), frei_werkzeuge: "gemini", parallel_max: "9" }); um("10:00"); nurWach(p.db, "engineer");
  const neu = async (text: string, mehr: object) => ((await p.werkzeug("seneca_auftrag", "agent:engineer:s", "engineer", { art: "eigener", wortlaut: text, ziel: "Zahl 3 Stück", frist: uhr.jetzt() + 86400000, abnahme: "liegt vor", modell_grund: "viele Dateien, gemini scheitert", ...mehr })) as Record<string, string>).auftrag_id;
  const id = await neu("Kette prüfen", { modell: "sonnet" }), opus = await neu("Kette zwei prüfen", { modell: "opus" }), bau = await neu("Kette drei bauen", { modell: "sonnet", arbeitsart: "bauen" });
  spaeter(60000); await faelligeAuftraegeJob(p.db, p.starte);
  assert.equal(laeufe(p.db, id)[0].modell, KETTE[0]); assert.equal(laeufe(p.db, opus)[0].stufe, "opus"); assert.equal(laeufe(p.db, bau)[0].stufe, "sonnet");
  assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /Ersteller wollte sonnet; frei zuerst/.test(String(e.satz))));
  for (let i = 0; i < KETTE.length; i++) { const l = i ? await naechsterLauf(p, id) : laeufe(p.db, id)[0]; p.ende(String(l.sitzung), 40); p.ende(String(l.sitzung), 40); }
  const h = await naechsterLauf(p, id); assert.equal(h.stufe, "sonnet"); assert.ok(ereignisse(p.db, { art: "befund" }).some((e) => /dieser Lauf auf sonnet/.test(String(e.satz))));
  zurueck();
});
