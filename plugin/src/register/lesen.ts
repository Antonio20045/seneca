import type { SQLInputValue, SQLOutputValue } from "node:sqlite";
import type { Register } from "./schema.ts";
import { EINHEIT_MS, letzteUhrzeit, regelListe, regelMs, regelText, regelUhrzeitNach, regelZahl } from "../regeln.ts";

export type Zeile = Record<string, SQLOutputValue>;
export type Tabelle = "auftrag" | "lauf" | "frage" | "todo" | "eintrag" | "anzeige";

export const uhr = { jetzt: (): number => Date.now() };

const AKTIV = "('startet','laeuft','haengt')";

const alle = (db: Register, sql: string, ...p: SQLInputValue[]): Zeile[] => db.prepare(sql).all(...p);

export function hole(db: Register, tabelle: Tabelle, id: string): Zeile {
  const z = db.prepare(`SELECT * FROM ${tabelle} WHERE id = ?`).get(id);
  if (!z) throw new Error(`${tabelle} ${id} fehlt`);
  return z;
}

export function revision(db: Register): number {
  return Number(db.prepare("SELECT COALESCE(MAX(nr), 0) AS r FROM ereignis").get()?.r);
}

export function offeneFrage(db: Register, auftragId: string): Zeile | undefined {
  return alle(db, "SELECT * FROM frage WHERE auftrag_id = ? AND zustand = 'offen'", auftragId)[0];
}

export const wartetAufAntonio = (text: unknown): boolean => /^(auf\s+)?Antonio/i.test(String(text ?? "").trim());

export function fragtAntonio(db: Register, auftragId: string): boolean {
  return [auftragId, ...alle(db, "SELECT id FROM auftrag WHERE eltern_id = ?", auftragId).map((k) => String(k.id))].some((id) => !!offeneFrage(db, id));
}

export function fragen(db: Register, zustand: string): Zeile[] {
  return alle(db, "SELECT * FROM frage WHERE zustand = ? ORDER BY gestellt", zustand);
}

export function kinder(db: Register, elternId: string): Zeile[] {
  return alle(db, "SELECT * FROM auftrag WHERE eltern_id = ?", elternId);
}

export function auftraege(db: Register, zustaende: string[]): Zeile[] {
  return alle(db, `SELECT * FROM auftrag WHERE zustand IN (${zustaende.map(() => "?").join(",")}) ORDER BY erstellt`, ...zustaende);
}

export function faelligeAuftraege(db: Register, jetzt: number): Zeile[] {
  return alle(db, "SELECT * FROM auftrag a WHERE (zustand IN ('bereit','wartet','wartet_auf_abnahme') AND naechster_anlass <= ?) OR (zustand = 'wartet' AND coalesce(wartet_auf, '') NOT LIKE 'frage:%' AND geaendert < (SELECT MAX(geaendert) FROM auftrag WHERE eltern_id = a.id AND zustand = 'wartet' AND wartet_auf LIKE 'frage:%')) ORDER BY arbeitsart IN ('eingang', 'ziel') DESC, coalesce(anlass, '') IN ('nachfassen', 'ereignis', 'antwort', 'freigabe', 'kind_antwort', 'termin') DESC, naechster_anlass", jetzt);
}

export function aktiveLaeufe(db: Register): Zeile[] {
  return alle(db, `SELECT * FROM lauf WHERE zustand IN ${AKTIV} ORDER BY gestartet`);
}

export function beendeteLaeufe(db: Register, mitarbeiter: string, seit: number): Zeile[] {
  return alle(db, `SELECT lauf.*, auftrag.titel, auftrag.arbeitsart FROM lauf JOIN auftrag ON auftrag.id = lauf.auftrag_id WHERE mitarbeiter = ? AND lauf.zustand NOT IN ${AKTIV} AND beendet_um >= ? ORDER BY beendet_um DESC`, mitarbeiter, seit);
}

export function laeufeSeit(db: Register, mitarbeiter: string, seit: number): Zeile[] {
  return alle(db, "SELECT * FROM lauf WHERE mitarbeiter = ? AND gestartet >= ? ORDER BY gestartet", mitarbeiter, seit);
}

export function anzeigen(db: Register, besitzer?: string, projekt?: string): Zeile[] {
  return alle(db, `SELECT * FROM anzeige WHERE ${projekt ? "projekt = ?" : besitzer ? "besitzer = ? AND projekt NOT LIKE 'gespraech:%' AND art != 'seite'" : "art = 'statistik'"} AND zustand != 'entfernt'`, ...[projekt ?? besitzer].filter((x) => x !== undefined));
}

export const seiten = (db: Register): Zeile[] => alle(db, "SELECT * FROM anzeige WHERE art = 'seite' AND zustand != 'entfernt' ORDER BY stand DESC");
export const fassungen = (db: Register, seite: string): Zeile[] => alle(db, "SELECT hash, von, zeit, probe FROM seite_fassung WHERE seite = ? ORDER BY nr DESC", seite);
export const fassungHtml = (db: Register, seite: string, hash: string): string | undefined => db.prepare("SELECT html FROM seite_fassung WHERE seite = ? AND hash = ?").get(seite, hash)?.html as string | undefined;

export const tafeln = (db: Register): Zeile[] => alle(db, "SELECT * FROM anzeige WHERE art = 'tafel' AND zustand != 'entfernt' ORDER BY id");

export function laeufe(db: Register, auftragId: string): Zeile[] {
  return alle(db, "SELECT * FROM lauf WHERE auftrag_id = ? ORDER BY gestartet", auftragId);
}

export type Uebergabe = { id: string; an: string; titel: string; zustand: string; seit: number; aufgenommen: boolean; bewegt: number; haengt: boolean; nachgefasst: number };

export function uebergaben(db: Register, eltern: Zeile, jetzt: number): Uebergabe[] {
  return kinder(db, String(eltern.id)).filter((k) => k.verantwortlich !== eltern.verantwortlich && ["bereit", "laeuft", "wartet", "geparkt"].includes(String(k.zustand))).map((k) => {
    const l = laeufe(db, String(k.id)), nach = alle(db, "SELECT zeit FROM ereignis WHERE art = 'befund' AND auftrag_id = ? AND json_extract(daten, '$.art') = 'nachgefasst'", String(k.id)), nachgefasst = nach.length;
    const bewegt = l.length ? Math.max(Number(k.geaendert), ...l.map((x) => Number(x.letzter_schritt_um ?? x.gestartet))) : Math.max(Number(k.erstellt), ...nach.map((x) => Number(x.zeit)));
    const still = jetzt - Math.max(bewegt, Number(eltern.geaendert));
    return { id: String(k.id), an: String(k.verantwortlich), titel: String(k.titel), zustand: String(k.zustand), seit: Number(k.erstellt), aufgenommen: l.length > 0, bewegt, nachgefasst,
      haengt: k.zustand === "geparkt" || (k.zustand !== "laeuft" && still >= regelMs("halt_wiedervorlage_min")) };
  }).sort((x, y) => Number(y.haengt) - Number(x.haengt) || x.seit - y.seit);
}

export function laufZurSitzung(db: Register, sitzung: string): Zeile | undefined {
  return alle(db, "SELECT * FROM lauf WHERE sitzung = ? ORDER BY gestartet DESC", sitzung)[0];
}

export function wert(db: Register, schluessel: string): { wert: string; gueltig_bis?: number } | undefined {
  const z = db.prepare("SELECT daten FROM ereignis WHERE art = 'wert.gesetzt' AND schluessel = ? ORDER BY nr DESC LIMIT 1").get(schluessel);
  return z ? JSON.parse(String(z.daten)) : undefined;
}

export const fragesteller = (db: Register, f: Zeile): string => (f.von === "ausgang" ? String(hole(db, "auftrag", String(f.auftrag_id)).verantwortlich) : String(f.von));

export function laufZielWoche(db: Register, jetzt: number): number {
  const tag = letzteUhrzeit(regelText("tag_grenze"), jetzt), m = new Date(tag - ((new Date(tag).getDay() + 6) % 7) * regelMs("ein_tag_tage")), iso = `${m.getFullYear()}-${String(m.getMonth() + 1).padStart(2, "0")}-${String(m.getDate()).padStart(2, "0")}`;
  const k = JSON.parse(wert(db, "statistik:kennzahlen")?.wert ?? "null") as { lauf?: { aufbau?: [string, number, number][] } } | null;
  return Number(wert(db, "ziel:laufen_km")?.wert) || Math.round(k?.lauf?.aufbau?.find((r) => r[0] === iso)?.[2] ?? 0);
}

export const ruht = (db: Register, wer: string, jetzt: number): boolean => ((r) => r?.wert === "ja" && (r.gueltig_bis ?? Infinity) > jetzt)(wert(db, `ruht:${wer}`));

export function werte(db: Register, praefix: string): Map<string, string> {
  const zeilen = alle(db, "SELECT schluessel, daten FROM ereignis WHERE art = 'wert.gesetzt' AND schluessel LIKE ? ORDER BY nr", `${praefix}%`);
  return new Map(zeilen.map((z) => [String(z.schluessel), JSON.parse(String(z.daten)).wert]));
}

export function ereignisse(db: Register, f: { art?: string; auftrag_id?: string; frage_id?: string; schluessel?: string; lauf_id?: string; wer?: string; seit?: number; nach?: number; grenze?: number }): Zeile[] {
  const bed = (["art", "auftrag_id", "frage_id", "schluessel", "lauf_id", "wer"] as const).filter((k) => f[k] !== undefined);
  const p: SQLInputValue[] = bed.map((k) => f[k] ?? null);
  return alle(db, `SELECT * FROM ereignis WHERE ${[...bed.map((k) => `${k} = ?`), "zeit >= ?", "nr > ?"].join(" AND ")} ORDER BY nr DESC LIMIT ?`, ...p, f.seit ?? 0, f.nach ?? 0, f.grenze ?? -1);
}

export function wiederholungenSeit(db: Register, seit: number): number {
  return ereignisse(db, { art: "korrektur", seit }).filter((e) => JSON.parse(String(e.daten)).wiederholung && !zurueckgenommen(db, Number(e.nr))).length;
}

export function zurueckgenommen(db: Register, nr: number): boolean {
  return !!db.prepare("SELECT 1 FROM ereignis WHERE art = 'korrektur.zurueckgenommen' AND json_extract(daten, '$.korrektur_nr') = ?").get(nr);
}

export function vorschlagDaten(db: Register, auftragId: string): { herkunft?: string; wirkung?: Record<string, unknown> } {
  return JSON.parse(String(ereignisse(db, { art: "auftrag.angelegt", auftrag_id: auftragId, grenze: 1 })[0]?.daten ?? "{}"));
}

export function vorschlaege(db: Register, herkunft: string): Zeile[] {
  return alle(db, `SELECT a.erstellt, a.zustand, a.titel FROM auftrag a JOIN ereignis e ON e.auftrag_id = a.id AND e.art = 'auftrag.angelegt'
    WHERE a.quelle = 'vorschlag' AND json_extract(e.daten, '$.herkunft') = ? ORDER BY a.erstellt`, herkunft);
}

export function kostenSeit(db: Register, seit: number, f: { mitarbeiter?: string; quelle?: string; auftrag_id?: string }): number {
  const z = db.prepare(`SELECT COALESCE(SUM(l.kosten_cent), 0) AS k FROM lauf l JOIN auftrag a ON a.id = l.auftrag_id
    WHERE l.gestartet >= ? AND (? IS NULL OR l.mitarbeiter = ?) AND (? IS NULL OR a.quelle = ?) AND (? IS NULL OR l.auftrag_id = ?)`)
    .get(seit, f.mitarbeiter ?? null, f.mitarbeiter ?? null, f.quelle ?? null, f.quelle ?? null, f.auftrag_id ?? null, f.auftrag_id ?? null);
  return Number(z?.k);
}

export function tokensJeAbo(db: Register, seit: number): Map<string, number> {
  const zeilen = alle(db, "SELECT abo, SUM(tokens_ein + tokens_aus) AS t FROM lauf WHERE gestartet >= ? AND abo IS NOT NULL GROUP BY abo", seit);
  return new Map(zeilen.map((z) => [String(z.abo), Number(z.t)]));
}

export function todos(db: Register, zustand: string): Zeile[] {
  return alle(db, "SELECT * FROM todo WHERE zustand = ? ORDER BY wichtig DESC, bis_wann", zustand);
}

export function naechsteFaelligkeit(db: Register): number | undefined {
  const z = db.prepare(`SELECT MIN(t) AS t FROM (SELECT MIN(naechster_anlass) AS t FROM auftrag WHERE zustand IN ('bereit','wartet','wartet_auf_abnahme')
    UNION ALL SELECT MIN(wirkt_ab) FROM frage WHERE zustand = 'beantwortet' AND id NOT IN (SELECT frage_id FROM ereignis WHERE art = 'frage.wirkt'))`).get();
  return z?.t === null || z?.t === undefined ? undefined : Number(z.t);
}

export function faelligeWirkungen(db: Register, jetzt: number): Zeile[] {
  return alle(db, "SELECT * FROM frage WHERE zustand = 'beantwortet' AND wirkt_ab <= ? AND NOT EXISTS (SELECT 1 FROM ereignis e WHERE e.art = 'frage.wirkt' AND e.frage_id = frage.id AND e.zeit >= frage.antwort_um)", jetzt);
}

export function unbestaetigt(db: Register, auftragId: string): Zeile | undefined {
  return alle(db, "SELECT w.* FROM ereignis w WHERE w.art = 'antwort.erwartet' AND w.auftrag_id = ? AND NOT EXISTS (SELECT 1 FROM ereignis v WHERE v.art = 'antwort.verstanden' AND v.frage_id = w.frage_id AND v.nr > w.nr) ORDER BY w.nr DESC LIMIT 1", auftragId)[0];
}

export function antwortSatz(db: Register, frageId: string): string {
  const f = hole(db, "frage", frageId), o = JSON.parse(String(f.optionen)) as { wert: string; titel?: string; text: string; folge: string }[];
  const name = (x: (typeof o)[number]) => [x.titel, x.text].filter(Boolean).join(": "), wahl = o.find((x) => x.wert === f.antwort), wort = ereignisse(db, { art: "entscheidung", frage_id: frageId, schluessel: String(f.antwort_kennung), grenze: 1 })[0]?.satz;
  const um = new Date(Number(f.antwort_um)).toTimeString().slice(0, 5);
  return `Antwort auf deine Frage (Kennung ${frageId}, Auftrag „${hole(db, "auftrag", String(f.auftrag_id)).titel}“): „${f.text}“. Angeboten hattest du: ${o.map((x) => `„${name(x)}“`).join(", ")}. Antonio ${wort ? `sagt „${wort}“` : wahl ? `wählt „${name(wahl)}“` : `antwortet „${f.antwort}“`}.${wahl ? ` Folge laut deiner Frage: ${wahl.folge}` : ""} Das war ${um} am Gerät ${f.antwort_geraet}. Bestätige das zuerst mit seneca_verstanden (deutung: was du verstanden hast, satz: was du jetzt tust), bevor du weiterarbeitest.`;
}

export function kalenderTag(t: number): string {
  const d = new Date(t);
  return `kalender:${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export function spaeterBis(db: Register, frageId: string, jetzt: number): number {
  const fenster = regelUhrzeitNach("fenster", jetzt);
  const frist = hole(db, "frage", frageId).frist;
  return frist !== null && Number(frist) - regelMs("spaeter_vor_frist_min") < fenster ? Number(frist) - regelMs("spaeter_vor_frist_min") : fenster;
}

export function termineAm(db: Register, t: number): { uid: string; start: number; ende: number; titel: string; ort?: string; teilnehmer: string[]; ganztag: boolean; kalender?: string }[] {
  return JSON.parse(wert(db, kalenderTag(t))?.wert ?? "[]");
}

export function letztesTraining(db: Register, seit: number): number | undefined {
  const z = db.prepare("SELECT MAX(zeit) AS zeit FROM eintrag WHERE art IN ('satz', 'training') AND zeit >= ?").get(seit);
  return z?.zeit === null || z?.zeit === undefined ? undefined : Number(z.zeit);
}

export const laeufeVon = (db: Register, wer: string[], seit: number): Zeile[] => alle(db, `SELECT * FROM lauf WHERE mitarbeiter IN (${wer.map(() => "?").join(",")}) AND gestartet >= ? ORDER BY gestartet`, ...wer, seit);
export const bewegteAuftraege = (db: Register, seit: number): Zeile[] => alle(db, "SELECT * FROM auftrag WHERE id IN (SELECT auftrag_id FROM lauf WHERE gestartet >= ? UNION SELECT auftrag_id FROM ereignis WHERE zeit >= ? AND art IN ('uebergang', 'fortschreibung', 'auftrag.angelegt'))", seit, seit);
export const entscheidungenSeit = (db: Register, wer: string[], seit: number): Zeile[] => alle(db, `SELECT * FROM ereignis WHERE art = 'entscheidung' AND daten IS NOT NULL AND zeit >= ? AND schluessel NOT LIKE '%probe%' AND wer IN (${wer.map(() => "?").join(",")}, 'alle') ORDER BY nr`, seit, ...wer);
export const fragenSeit = (db: Register, seit: number): Zeile[] => alle(db, "SELECT f.*, a.verantwortlich, a.projekt FROM frage f JOIN auftrag a ON a.id = f.auftrag_id WHERE f.gestellt >= ? ORDER BY f.gestellt", seit);

export function eintraegeSeit(db: Register, seit: number): Zeile[] {
  return alle(db, "SELECT * FROM eintrag WHERE zustand = 'gueltig' AND art != 'meeting' AND zeit >= ? ORDER BY zeit", seit);
}
export const meetingZeilen = (db: Register): Zeile[] => alle(db, "SELECT * FROM eintrag WHERE art = 'meeting' AND zustand = 'gueltig' ORDER BY zeit DESC");
export const meetingTodos = (db: Register, id: string): Zeile[] => alle(db, "SELECT * FROM todo WHERE herkunft = ? ORDER BY id", `meeting:${id}`);
export const meetingAuswertung = (db: Register, id: string): Zeile | undefined => alle(db, "SELECT * FROM auftrag WHERE titel = 'Meeting auswerten' AND wortlaut LIKE ? ORDER BY erstellt DESC LIMIT 1", `%${id}%`)[0];

const woerter = (t: string, stopp: string[], min: number): Set<string> => new Set((t.toLowerCase().match(/[\p{L}\d]+/gu) ?? []).filter((w) => w.length >= min && !stopp.includes(w)));
export function zustaendig(db: Register, text: string, kandidaten: string[]): { wer: string; punkte: number; beleg: string }[] {
  const stopp = regelListe("zustaendig_stopp"), wmin = regelZahl("zustaendig_wort_min"), q = woerter(text, stopp, wmin), gemeinsam = (t: unknown): number => [...woerter(String(t ?? ""), stopp, wmin)].filter((w) => q.has(w)).length;
  const seit = uhr.jetzt() - regelMs("zustaendig_h"), min = regelZahl("zustaendig_treffer_min"), stand = new Map<string, { punkte: number; zeit: number; beleg: string }>();
  const zaehle = (wer: unknown, treffer: number, gewicht: number, zeit: unknown, beleg: string) => {
    if (treffer < min || !kandidaten.includes(String(wer))) return;
    const alt = stand.get(String(wer)) ?? { punkte: 0, zeit: 0, beleg: "" };
    stand.set(String(wer), { punkte: alt.punkte + treffer * gewicht, zeit: Math.max(alt.zeit, Number(zeit)), beleg: Number(zeit) >= alt.zeit ? beleg : alt.beleg });
  };
  for (const e of alle(db, "SELECT wer, zeit, daten FROM ereignis WHERE art IN ('nachlese', 'entscheidung') AND zeit >= ?", seit)) zaehle(e.wer, gemeinsam(e.daten), regelZahl("zustaendig_gespraech_gewicht"), e.zeit, `zuletzt im Gespräch ${wann(e.zeit)}`);
  for (const a of alle(db, "SELECT verantwortlich, titel, ziel, projekt, ergebnis, geaendert FROM auftrag WHERE geaendert >= ? AND quelle != 'dauerauftrag' AND arbeitsart != 'eingang' AND coalesce(eltern_id, '') NOT IN (SELECT id FROM auftrag WHERE arbeitsart = 'eingang')", seit)) zaehle(a.verantwortlich, gemeinsam(`${a.titel} ${a.ziel} ${a.projekt} ${a.ergebnis}`), 1, a.geaendert, `Auftrag „${String(a.titel).slice(0, regelZahl("titel_zeichen"))}“ ${wann(a.geaendert)}`);
  return [...stand].map(([wer, s]) => ({ wer, punkte: s.punkte, beleg: s.beleg })).sort((x, y) => y.punkte - x.punkte);
}

const GILT = `e.art = 'entscheidung' AND e.daten IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ereignis x WHERE x.art = 'entscheidung' AND x.daten IS NOT NULL AND json_extract(x.daten, '$.ersetzt') = e.nr)`;
const wann = (t: unknown) => new Date(Number(t)).toLocaleString("de-DE", { day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" });

export function geltendeEintraege(db: Register, wer: string, grenze: number): Zeile[] {
  return alle(db, `SELECT * FROM ereignis e WHERE ${GILT} AND json_extract(e.daten, '$.art') IN ('entscheidung', 'vorliebe', 'korrektur', 'regel') AND e.wer IN (?, 'alle')
    AND NOT EXISTS (SELECT 1 FROM frage g WHERE g.id = e.frage_id AND g.zustand IN ('offen')) ORDER BY e.schluessel LIKE 'grundsatz:%' DESC, e.nr DESC LIMIT ?`, wer, grenze);
}

export function offeneNachlesen(db: Register): Zeile[] {
  return alle(db, "SELECT * FROM ereignis e WHERE art = 'nachlese' AND NOT EXISTS (SELECT 1 FROM ereignis x WHERE x.art = 'nachlese.fertig' AND x.schluessel = e.schluessel) ORDER BY nr LIMIT 5");
}

export function eigeneOffeneFragen(db: Register, wer: string): Zeile[] {
  return alle(db, "SELECT f.*, a.titel FROM frage f JOIN auftrag a ON a.id = f.auftrag_id WHERE f.zustand IN ('offen') AND (f.von = ? OR (f.von = 'ausgang' AND a.verantwortlich = ?)) ORDER BY f.gestellt", wer, wer);
}

export function wasGilt(db: Register, wer: string, grenze = regelZahl("kontext_gilt"), mitRegeln = true): string {
  const zeigen = (x: string) => /^(paket|thema):/.test(x), liste = (z: Zeile[], f: (x: Zeile) => string) => z.map(f).join("\n") || "Keine.";
  const eintrag = (e: Zeile) => {
    const d = JSON.parse(String(e.daten)) as { art: string; bezug?: string[]; kern?: string }, b = d.bezug ?? [];
    const weg = b.filter((x) => x.startsWith("frage:")).flatMap((x) => alle(db, "SELECT a.titel FROM frage f JOIN auftrag a ON a.id = f.auftrag_id WHERE f.id = ? AND f.zustand IN ('zurueckgezogen')", x.slice(6)).map((z) => `Frage am Auftrag „${z.titel}“`));
    return `- ${wann(e.zeit)} (${d.art}): „${String(e.satz).slice(0, regelZahl("kontext_eltern_zeichen"))}“${d.kern ? ` ${d.kern}` : ""}${b.some(zeigen) ? ` Betrifft: ${b.filter(zeigen).map((x) => x.replace(/^paket:/, "Paket ").replace(/^thema:/, "")).join(", ")}.` : ""}${weg.length ? ` Deswegen erledigt: ${weg.join("; ")} zurückgezogen.` : ""}`;
  };
  const frage = (f: Zeile) => `- ${f.id}: „${f.text}“ (Auftrag „${f.titel}“, seit ${wann(f.gestellt)}${f.von === "ausgang" ? `; die Ausgang-Sperre hat deinen Aufruf angehalten und fragt Antonio: ${String(f.was_passiert_ist).slice(0, regelZahl("kontext_eltern_zeichen"))}` : ""})`;
  const auftraege = alle(db, "SELECT id, titel, zustand FROM auftrag WHERE verantwortlich = ? AND quelle != 'dauerauftrag' AND zustand IN ('bereit', 'laeuft', 'wartet', 'wartet_auf_abnahme', 'geparkt') ORDER BY erstellt", wer).slice(0, regelZahl("kontext_offene"));
  return [`Was gilt (Antonios Wort, gilt über jede neue Sitzung):\n${liste(geltendeEintraege(db, wer, grenze), eintrag)}`, `Deine offenen Fragen an Antonio, auch die der Ausgang-Sperre zu deinen Aufrufen (nur diese, nichts anderes aus dem Gedächtnis):\n${liste(eigeneOffeneFragen(db, wer), frage)}`,
    `Deine offenen Aufträge:\n${liste(auftraege, (a) => `- ${a.id}: „${a.titel}“ (${a.zustand})`)}`,
    ...(mitRegeln ? [
    "Termine und Wege macht das System selbst, ohne dass Antonio es sagen muss: Die Uhr meldet sich 10 und 5 Minuten vor jedem Termin mit Uhrzeit (nachts nie), bei Terminen mit Ort kommt auf Uhr und iPhone „Jetzt los“ mit der Wegzeit vom Ort, an dem Antonio gerade ist, und mit seinem üblichen Weg (Rad, Bahn, zu Fuß). Sagt Antonio, wie er wohin kommt, merkt die Nachlese es sich; frag ihn nie nach Erinnerungen oder danach, wie er hinkommt.",
    "Meetings: Jedes Meeting Antonios (Zusammenfassung, Entscheidungen, Aufgaben, ganze Mitschrift) liest du mit seneca_lesen was meetings (Liste, jüngstes zuerst) und was meeting mit id. Sagt Antonio „das Meeting“, „heute im Meeting“ oder „was ich gesagt habe“, liest du zuerst die Liste, nimmst das passende (meist das jüngste von heute) und liest es ganz, bevor du antwortest oder fragst. Du hast dafür immer Zugriff; „kein Zugang“ ist nie die Antwort.",
    "Modellwahl: Wer einen Auftrag anlegt, wählt dafür das Modell (seneca_auftrag, modell): das billigste, das die Arbeit gut kann. gemini, mistral und groq sind kostenlos und gut für Zusammenfassen, Entwürfe, Sortieren, Stand und einfache Recherche. Claude (haiku, sonnet) nur, wo Qualität zählt: wichtige Recherche, Code, Entscheidungen mit Wirkung; opus selten. Live-Kundendaten von Hermes gehen nie an ein freies Modell. Scheitert ein Lauf auf einem freien Modell, geht ein Versuch auf haiku.",
    "Dein Verlauf: Fragt Antonio, was du oder das Team seit einer Zeit getan habt (letzte Stunden, gestern, seit Montag), liest du zuerst seneca_lesen was verlauf mit seit (id: du selbst, ein Mitarbeiter, team oder ein Projekt). Deine Sitzung kann neu sein, das Register hält jeden Lauf, jeden fertigen Auftrag, jedes Paket und jeden PR. Antworte daraus knapp mit den Ergebnissen und ihrer Quelle (Auftrag, PR), sag, was noch hält und warum, und rate nie; „meine Sitzung wurde zurückgesetzt“ ist nie die Antwort."
    ] : []),
  ].join("\n\n");
}

export function modellVerbrauch(db: Register, alias: string, seit: number): number {
  return Number(db.prepare("SELECT count(*) AS n FROM modellaufruf WHERE alias = ? AND zeit >= ? AND status != 'auth'").get(alias, seit)?.n);
}

export function modellFehlerrate(db: Register, zweck: string, seit: number): { n: number; schlecht: number } {
  const z = db.prepare("SELECT count(*) AS n, COALESCE(SUM(status = 'keine'), 0) AS schlecht FROM modellaufruf WHERE zweck = ? AND zeit >= ? AND (status = 'keine' OR (status = 'ok' AND anbieter != 'claude'))").get(zweck, seit);
  return { n: Number(z?.n), schlecht: Number(z?.schlecht) };
}

const FREIE_STUFEN = "('gemini', 'mistral', 'groq')";

export function freiStandard(db: Register): string[] {
  return (wert(db, "frei:standard")?.wert ?? regelText("frei_standard_arbeitsarten")).split(",");
}

function modellAnteile(db: Register, seit: number): { wer: string; frei: boolean; laeufe: number; tokens: number }[] {
  return alle(db, `SELECT mitarbeiter AS wer, stufe IN ${FREIE_STUFEN} AS frei, count(*) AS laeufe, COALESCE(SUM(tokens_ein + tokens_aus), 0) AS tokens FROM lauf WHERE gestartet >= ? AND zustand IN ('beendet', 'abgebrochen') GROUP BY 1, 2 ORDER BY 1, 2`, seit)
    .map((z) => ({ wer: String(z.wer), frei: z.frei === 1, laeufe: Number(z.laeufe), tokens: Number(z.tokens) }));
}

export function modellSicht(db: Register, jetzt: number): { stunden: number; frei_laeufe: number; claude_laeufe: number; anteil_laeufe_pct: number; anteil_tokens_pct: number; je_mitarbeiter: { wer: string; frei: number; claude: number; tokens_frei: number; tokens_claude: number }[]; je_tag: { tag: string; frei_laeufe: number; claude_laeufe: number; tokens_frei: number; tokens_claude: number }[]; gegenwert_usd: number; frei_aufrufe: number } {
  const z = modellAnteile(db, jetzt - regelMs("frei_anteil_pruefen_h")), summe = (f: (x: (typeof z)[number]) => number, frei: boolean) => z.filter((x) => x.frei === frei).reduce((n, x) => n + f(x), 0);
  const pct = (a: number, b: number) => (a + b ? Math.round((a * regelZahl("prozent")) / (a + b)) : 0);
  return { stunden: regelZahl("frei_anteil_pruefen_h"), frei_laeufe: summe((x) => x.laeufe, true), claude_laeufe: summe((x) => x.laeufe, false), anteil_laeufe_pct: pct(summe((x) => x.laeufe, true), summe((x) => x.laeufe, false)), anteil_tokens_pct: pct(summe((x) => x.tokens, true), summe((x) => x.tokens, false)),
    je_mitarbeiter: [...new Set(z.map((x) => x.wer))].map((wer) => { const m = z.filter((x) => x.wer === wer), s = (frei: boolean, f: (x: (typeof z)[number]) => number) => m.filter((x) => x.frei === frei).reduce((n, x) => n + f(x), 0); return { wer, frei: s(true, (x) => x.laeufe), claude: s(false, (x) => x.laeufe), tokens_frei: s(true, (x) => x.tokens), tokens_claude: s(false, (x) => x.tokens) }; }),
    je_tag: alle(db, `SELECT date(gestartet / ${EINHEIT_MS.s}, 'unixepoch') AS tag, SUM(stufe IN ${FREIE_STUFEN}) AS fl, SUM(stufe NOT IN ${FREIE_STUFEN}) AS cl, COALESCE(SUM(CASE WHEN stufe IN ${FREIE_STUFEN} THEN tokens_ein + tokens_aus END), 0) AS tf, COALESCE(SUM(CASE WHEN stufe NOT IN ${FREIE_STUFEN} THEN tokens_ein + tokens_aus END), 0) AS tc FROM lauf WHERE gestartet >= ? AND zustand IN ('beendet', 'abgebrochen') GROUP BY 1 ORDER BY 1`, jetzt - regelZahl("frei_tage_sicht") * EINHEIT_MS.tage)
      .map((t) => ({ tag: String(t.tag), frei_laeufe: Number(t.fl), claude_laeufe: Number(t.cl), tokens_frei: Number(t.tf), tokens_claude: Number(t.tc) })),
    ...((g) => ({ gegenwert_usd: Math.round(Number(g.cent ?? 0) * regelZahl("prozent")) / (regelZahl("prozent") * regelZahl("prozent")), frei_aufrufe: Number(g.n) }))(alle(db, "SELECT COALESCE(SUM(gegenwert_cent), 0) AS cent, count(*) AS n FROM modellaufruf WHERE zeit >= ? AND status = 'ok' AND anbieter != 'claude'", jetzt - regelZahl("frei_tage_sicht") * EINHEIT_MS.tage)[0]) };
}

export function claudeLaeufeNachArt(db: Register, seit: number): { art: string; n: number }[] {
  return alle(db, `SELECT a.arbeitsart AS art, count(*) AS n FROM lauf l JOIN auftrag a ON a.id = l.auftrag_id WHERE l.gestartet >= ? AND l.stufe NOT IN ${FREIE_STUFEN} AND a.stufe_fest IS NULL GROUP BY 1 ORDER BY 2 DESC`, seit).map((z) => ({ art: String(z.art), n: Number(z.n) }));
}

export function modellBericht(db: Register, seit: number): Zeile[] {
  return alle(db, "SELECT zweck, anbieter, modell, status, count(*) AS n, SUM(tokens_ein) AS ein, SUM(tokens_aus) AS aus, CAST(AVG(latenz_ms) AS INTEGER) AS latenz, SUM(gegenwert_cent) AS cent FROM modellaufruf WHERE zeit >= ? GROUP BY 1, 2, 3, 4 ORDER BY 1, 2, 3, 4", seit);
}
