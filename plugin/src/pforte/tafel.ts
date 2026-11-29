import { aktiveLaeufe, auftraege, eintraegeSeit, fragen, fragesteller, hole, kalenderTag, laufZielWoche, tafeln, uhr, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { anzeigeEntfernen, anzeigeSetzen, neueId } from "../register/schreiben.ts";
import { regelMs, regelZahl } from "../regeln.ts";
import { anzeigeName, mitarbeiter } from "../team.ts";
import { blaetter, projekte } from "./projekte.ts";
import { uebersicht } from "./stand.ts";

type Reihe = { id: string; titel: string; wer: string | null; projekt: string | null; zeichen: string; seit: number | null; grund: string | null };
type Stand = { id: unknown; titel: unknown; wer: unknown; seit: unknown; grund?: unknown };
type Filter = Record<string, string[]>;
type Quelle = { filter: string[]; zeilen: (db: Register, f: Filter, jetzt: number) => Reihe[] };

const ZEICHEN: Record<string, [string, string]> = { dich: ["wartet auf dich", "warten auf dich"], haelt: ["hält", "halten"], laeuft: ["läuft", "laufen"], naechstes: ["kommt als Nächstes", "kommen als Nächstes"], ruht: ["ruht", "ruhen"], fertig: ["ist fertig", "sind fertig"] };
const ZUSTAND: Record<string, string> = { geparkt: "ruht", bereit: "naechstes", laeuft: "laeuft", wartet: "haelt", wartet_auf_abnahme: "haelt", erledigt: "fertig" };
const OFFEN = ["geparkt", "bereit", "laeuft", "wartet", "wartet_auf_abnahme"];
const BAUSTEINE: Record<string, string[]> = { liste: ["stand", "auftraege", "projekt"], vergleich: ["stand", "auftraege"], verlauf: ["auftraege", "eintraege"], fortschritt: ["projekt"] };
const ZIELE = ["laufen_km", "kraft_mal", "lesen_min"], RECHNUNGEN = ["summe", "schnitt", "max", "min", "anzahl", "letzter", "tage"], ABGELEITET = ["1rm", "volumen", "pace_s", "h", "anzahl", "tage"], ZAHLWORT = ["kein", "ein", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn"];
const EINHEIT: Record<string, [string, string, string]> = { "lauf.km": ["ein", "Lauf", "Läufe"], "kraft.tage": ["eine", "Krafteinheit", "Krafteinheiten"] };
type Reihe12 = { wert: number | null; n?: number; reihe?: [string, number][]; fehler?: string } | null;
const NIE: Record<string, string[]> = { stand: ["fertig"] };
const grundVon = (db: Register, id: unknown, zeichen: string, wartet: unknown, stand: unknown) => (zeichen === "haelt" ? (/^(frage|auftrag):/.test(String(wartet)) ? stand : wartet || stand) : zeichen === "laeuft" ? aktiveLaeufe(db).find((l) => l.auftrag_id === id)?.letzter_schritt : null);
function kurzSatz(text: string, max: number): string {
  const t = text.replace(/\s+/g, " ").trim();
  if (t.length <= max) return t;
  const ganz = t.match(/^.*?[.!?](?=\s|$)/)?.[0];
  if (ganz && ganz.length <= max) return ganz;
  const ab = t.slice(0, max - 1), wort = ab.lastIndexOf(" ");
  return `${(wort > max / 2 ? ab.slice(0, wort) : ab).replace(/[\s,;:(–-]+$/, "")}…`;
}
const reihe = (zeichen: string, id: unknown, titel: unknown, wer: unknown, projekt: unknown, seit: unknown, grund?: unknown): Reihe =>
  ({ id: String(id), titel: String(titel), wer: wer ? String(wer) : null, projekt: projekt ? String(projekt) : null, zeichen, seit: Number(seit) || null, grund: grund ? kurzSatz(String(grund), regelZahl("titel_zeichen")) : null });

const QUELLEN: Record<string, Quelle> = {
  eintraege: { filter: [], zeilen: () => { throw new Error("Die Quelle eintraege liefert Zahlen und Verläufe, keine Zeilen."); } },
  stand: { filter: ["projekt", "wer", "zeichen"], zeilen: (db) => {
    const a = new Map(auftraege(db, OFFEN).map((x) => [String(x.id), x])), u = uebersicht(db), pj = (id: unknown) => a.get(String(id))?.projekt ?? a.get(String(id))?.bereich;
    return [...fragen(db, "offen").map((f) => reihe("dich", f.id, f.text, fragesteller(db, f), pj(f.auftrag_id), f.gestellt)),
      ...u.haelt.map((x: Stand) => reihe("haelt", x.id, x.titel, x.wer, pj(x.id), x.seit, x.grund)),
      ...aktiveLaeufe(db).filter((l) => l.zustand === "laeuft").map((l) => reihe("laeuft", l.auftrag_id, a.get(String(l.auftrag_id))?.titel, l.mitarbeiter, pj(l.auftrag_id), l.gestartet, l.letzter_schritt)),
      ...u.naechstes.map((x: Stand) => reihe("naechstes", x.id, x.titel, x.wer, pj(x.id), x.seit))];
  } },
  auftraege: { filter: ["projekt", "wer", "zustand", "zeichen"], zeilen: (db, f) => auftraege(db, f.zustand ?? (f.zeichen?.includes("fertig") ? [...OFFEN, "erledigt"] : OFFEN)).filter((a) => a.quelle !== "dauerauftrag" && !/^probe/.test(String(a.verantwortlich)))
    .map((a) => ((z) => reihe(z, a.id, a.titel, a.verantwortlich, a.projekt ?? a.bereich, a.geaendert, grundVon(db, a.id, z, a.wartet_auf, a.letzter_stand)))(a.zustand === "wartet_auf_abnahme" && a.abnahme_durch === "antonio" ? "dich" : ZUSTAND[String(a.zustand)])) },
  projekt: { filter: ["name", "wer", "zeichen"], zeilen: (db, f, jetzt) => {
    const bl = blaetter(db, jetzt), p = projekte(db, false, bl).liste.find((x) => x.name === f.name[0]);
    if (!p) throw new Error(`Das Projekt ${f.name[0]} gibt es nicht.`);
    const einheiten = p.phasen.flatMap((ph) => ph.eintraege ?? []);
    if (einheiten.length) return einheiten.map((e) => reihe(e.erledigt ? "fertig" : "naechstes", e.id, e.titel, null, p.name, e.wann));
    return bl.filter((a) => a.projekt === f.name[0]).map((a) => ((z) => reihe(z, a.id, a.titel, a.wer_id, a.projekt, a.geaendert, grundVon(db, a.id, z, a.wartet, a.stand)))(a.auf_dich ? "dich" : ZUSTAND[String(a.zustand)]));
  } },
};

const nur = (o: unknown, erlaubt: string[], was: string): Record<string, unknown> => {
  if (!o || typeof o !== "object" || Array.isArray(o)) throw new Error(`${was} fehlt oder ist keine Beschreibung.`);
  const x = Object.keys(o).find((k) => !erlaubt.includes(k));
  if (x) throw new Error(`${was}: das Feld ${x} gibt es nicht.`);
  return o as Record<string, unknown>;
};
const quelle = (q: unknown): string => {
  if (typeof q !== "string" || !Object.hasOwn(QUELLEN, q)) throw new Error(`Die Quelle ${q} gibt es nicht; es gibt ${Object.keys(QUELLEN).join(", ")}.`);
  return q;
};
function filterVon(db: Register, q: string, roh: unknown): Filter {
  const o = nur(roh ?? {}, QUELLEN[q].filter, `Der Filter von ${q}`);
  const f = Object.fromEntries(Object.entries(o).map(([k, v]) => [k, [v].flat().map((s) => { if (typeof s !== "string") throw new Error(`Der Filter von ${q}: ${k} ist Text.`); return s; })]));
  const falsch = (k: string, ok: string[]) => f[k]?.find((v) => !ok.includes(v)), x = falsch("zeichen", Object.keys(ZEICHEN)) ?? falsch("zustand", Object.keys(ZUSTAND));
  if (x) throw new Error(`Der Filter von ${q}: ${x} kennt ${q} nicht.`);
  const bekannt = new Set([...projekte(db, false, blaetter(db, uhr.jetzt())).liste.map((p) => p.name), ...auftraege(db, Object.keys(ZUSTAND)).flatMap((a) => [a.projekt, a.bereich].filter(Boolean).map(String))]);
  const fremd = f.projekt?.find((v) => !bekannt.has(v)) ?? f.wer?.find((v) => !mitarbeiter().includes(v)) ?? f.zeichen?.find((v) => NIE[q]?.includes(v));
  if (fremd) throw new Error(`Der Filter von ${q}: ${fremd} trifft bei ${q} nie (kein solches Projekt, kein solcher Mitarbeiter oder kein solches Zeichen).`);
  if (q === "projekt" && f.name?.length !== 1) throw new Error("Die Quelle projekt braucht im Filter genau einen name.");
  return f;
}
const zeilen = (db: Register, q: string, f: Filter, jetzt: number): Reihe[] =>
  (["projekt", "wer", "zeichen"] as const).reduce((r, k) => (f[k] ? r.filter((x) => f[k].includes(String(x[k]))) : r), QUELLEN[q].zeilen(db, f, jetzt));
const alter = (jetzt: number) => ({ frisch: jetzt, alt_s: 0 });

const MIN_JE_STUNDE = 60, stunden = (h: number) => `${Math.floor(Math.round(h * MIN_JE_STUNDE) / MIN_JE_STUNDE)}:${String(Math.round(h * MIN_JE_STUNDE) % MIN_JE_STUNDE).padStart(2, "0")}`;
const zielWert = (db: Register, z: unknown): number | null => {
  if (z === undefined) return null;
  if (typeof z === "number") return z;
  if (typeof z !== "string" || !ZIELE.includes(z)) throw new Error(`ziel ist eine Zahl oder ${ZIELE.join(", ")} (das Ziel, das Antonio in der App gesetzt hat).`);
  return z === "laufen_km" ? laufZielWoche(db, uhr.jetzt()) || null : Number(wert(db, `ziel:${z}`)?.wert) || null;
};

function eintrag(db: Register, o: Record<string, unknown>, id: string | undefined, i: number, jetzt: number) {
  const [art, feld] = String(o.metrik).split("."), rechnung = String(o.rechnung ?? "summe"), filter = o.filter ?? {};
  const roh = eintraegeSeit(db, 0).filter((e) => (art === "kraft" ? ["satz", "aktivitaet"].includes(String(e.art)) : e.art === art)).map((e) => JSON.parse(String(e.werte)) as Record<string, unknown>);
  if (!feld || !roh.length || !(ABGELEITET.includes(feld) || roh.some((w) => feld in w))) throw new Error(`Die Messgröße ${String(o.metrik)} gibt es in den Einträgen nicht (art.feld, zum Beispiel lauf.km, kraft.tage, nacht.gesamt_h).`);
  if (!RECHNUNGEN.includes(rechnung)) throw new Error(`rechnung ist ${RECHNUNGEN.join(", ")}.`);
  if (o.format !== undefined && o.format !== "stunden") throw new Error("format ist stunden oder fehlt.");
  if (feld === "tage" && rechnung !== "tage") throw new Error("Die Messgröße kraft.tage braucht die rechnung tage.");
  const treffer = Object.entries(nur(filter, Object.keys(filter as object), "Der Filter von eintraege")).every(([k, v]) => roh.some((w) => String(w[k]) === String(v)));
  if (!treffer) throw new Error("Der Filter von eintraege trifft in den Einträgen nie; er nennt Felder der Messgröße (zum Beispiel u: Kniebeuge), nie einen Zeitraum, die Woche ist fest.");
  const k = JSON.parse(wert(db, "statistik:kennzahlen")?.wert ?? "null") as { stand?: number; tafeln?: Record<string, Reihe12[]> } | null, r = id ? k?.tafeln?.[id]?.[i] : null;
  if (r?.fehler) throw new Error(`Die Messgröße ${String(o.metrik)} ließ sich nicht rechnen.`);
  const frisch = r && k?.stand ? k.stand : null, w = r?.wert ?? null, n = rechnung === "tage" ? w : r?.n ?? null;
  const text = w === null ? null : o.format === "stunden" ? stunden(w) : null, einheit = EINHEIT[String(o.metrik)];
  const satz = n === null && w === null ? "" : einheit && n !== null ? (n ? `${n === 1 ? einheit[0] : ZAHLWORT[n] ?? n} ${n === 1 ? einheit[1] : einheit[2]}` : "") : w === null ? "" : `${o.titel}${rechnung === "schnitt" && !/schnitt/i.test(String(o.titel)) ? " im Schnitt" : ""} ${text ?? w}`;
  return { titel: o.titel, wert: w, anzeige: text, einheit: o.einheit ?? null, ziel: ((z) => (String(o.metrik) === "lauf.km" && rechnung === "summe" && laufZielWoche(db, jetzt)) || z)(zielWert(db, o.ziel)), quelle: "eintraege", frisch, alt_s: frisch ? Math.max(0, Math.round((jetzt - frisch) / 1000)) : null, satz, reihe: (r?.reihe ?? []).map(([t, v]) => [t, v]), menge: !["schnitt", "letzter", "min", "max"].includes(rechnung) };
}

function statistik(zs: ReturnType<typeof eintrag>[], wochen: number, jetzt: number) {
  if (!zs.length || zs.some((z) => z.quelle !== "eintraege")) throw new Error("Der Verlauf aus eintraege braucht Zahlen aus eintraege.");
  if (!(wochen >= 1 && wochen <= regelZahl("tafel_wochen_max"))) throw new Error(`wochen liegt zwischen 1 und ${regelZahl("tafel_wochen_max")}.`);
  const frisch = zs.map((z) => z.frisch).filter((f): f is number => f !== null).reduce<number | null>((m, f) => (m === null ? f : Math.min(m, f)), null), teile = zs.map((z) => z.satz).filter(Boolean).join(", ");
  const aus = ({ reihe: _r, menge: _m, satz: _s, ...z }: ReturnType<typeof eintrag>) => z;
  return { satz: frisch === null ? "Die Zahlen werden beim nächsten Abgleich gerechnet." : teile ? `${teile.charAt(0).toUpperCase()}${teile.slice(1)}.` : "Diese Woche noch nichts.", ...(frisch === null ? {} : { frisch, alt_s: Math.max(0, Math.round((jetzt - frisch) / 1000)) }),
    zahlen: zs.map(aus), baustein: { art: "verlauf", quelle: "eintraege", frisch, alt_s: frisch === null ? null : Math.max(0, Math.round((jetzt - frisch) / 1000)), wochen, reihen: zs.map((z) => ({ form: z.menge ? "menge" : "zustand", punkte: z.reihe, ziel: z.ziel })) } };
}

function rechnen(db: Register, w: unknown, jetzt: number, id?: string) {
  const t = nur(w, ["zahlen", "baustein"], "Die Tafel"), zs = [t.zahlen ?? []].flat(), bs = [t.baustein].flat();
  if (zs.length > regelZahl("tafel_zahlen_max")) throw new Error(`Eine Tafel hat höchstens ${regelZahl("tafel_zahlen_max")} Zahlen.`);
  if (bs.length !== 1) throw new Error("Eine Tafel hat genau einen Hauptbaustein.");
  const zahlen = zs.map((x, i) => {
    const o = nur(x, ["titel", "quelle", "filter", "ziel", "einheit", "metrik", "rechnung", "format", "tage"], "Eine Zahl"), q = quelle(o.quelle);
    if (typeof o.titel !== "string" || (o.einheit !== undefined && typeof o.einheit !== "string")) throw new Error("Eine Zahl braucht einen Titel; einheit ist ein Text.");
    if (q === "eintraege") return eintrag(db, o, id, i, jetzt);
    if (o.ziel !== undefined && typeof o.ziel !== "number") throw new Error("ziel ist eine Zahl.");
    if (o.metrik !== undefined || o.rechnung !== undefined || o.format !== undefined) throw new Error(`metrik, rechnung und format gibt es nur bei der Quelle eintraege, nicht bei ${q}.`);
    const fz = filterVon(db, q, o.filter), tage = o.tage === undefined ? null : Number(o.tage);
    if (tage !== null && !(tage >= 1 && tage <= regelZahl("tafel_tage_max"))) throw new Error(`tage liegt zwischen 1 und ${regelZahl("tafel_tage_max")}.`);
    const treffer = zeilen(db, q, fz, jetzt).filter((r) => tage === null || Number(r.seit) >= jetzt - tage * regelMs("ein_tag_tage"));
    const alle = o.einheit === "%" ? zeilen(db, q, { ...fz, zeichen: undefined as never }, jetzt).length : 0;
    return { titel: o.titel, wert: o.einheit === "%" ? (alle ? Math.round((treffer.length / alle) * 100) : 0) : treffer.length, einheit: o.einheit ?? null, ziel: o.ziel ?? null, quelle: q, ...alter(jetzt) };
  });
  const b = nur(bs[0], ["art", "quelle", "filter", "gruppe", "tage", "wochen", "je"], "Der Hauptbaustein"), q = quelle(b.quelle), art = String(b.art), gruppe = String(b.gruppe ?? "zeichen"), tage = Number(b.tage ?? regelZahl("tafel_tage_standard"));
  if (!Object.hasOwn(BAUSTEINE, art)) throw new Error(`Den Baustein ${art} gibt es nicht; es gibt ${Object.keys(BAUSTEINE).join(", ")}.`);
  if (!BAUSTEINE[art].includes(q)) throw new Error(`Der Baustein ${art} nimmt die Quelle ${q} nicht.`);
  if (b.je !== undefined && (art !== "verlauf" || b.je !== "woche")) throw new Error("je ist woche und gibt es nur beim Verlauf.");
  if (!["wer", "zeichen", "projekt"].includes(gruppe) || !(tage >= 1 && tage <= regelZahl("tafel_tage_max"))) throw new Error(`gruppe ist wer, zeichen oder projekt; tage liegt zwischen 1 und ${regelZahl("tafel_tage_max")}.`);
  if (q === "eintraege") return statistik(zahlen as ReturnType<typeof eintrag>[], Number(b.wochen ?? regelZahl("tafel_wochen_standard")), jetzt);
  const f = filterVon(db, q, b.filter), tag = regelMs("ein_tag_tage"), max = regelZahl("tafel_zeilen_max");
  const rows = zeilen(db, q, art === "verlauf" ? { ...f, zustand: f.zustand ?? ["erledigt"] } : f, jetzt).filter((r) => art !== "verlauf" || Number(r.seit) >= jetzt - tage * tag);
  const inhalt: Record<string, () => object> = {
    liste: () => ({ zeilen: rows.slice(0, max).map((r) => ({ ...r, wer: r.wer && anzeigeName(r.wer) })), mehr: Math.max(0, rows.length - max) }),
    vergleich: () => ({ gruppe, balken: [...Map.groupBy(rows, (r) => String(r[gruppe as "wer" | "zeichen" | "projekt"] ?? "-"))].map(([k, l]) => ({ name: gruppe === "wer" ? anzeigeName(k) : gruppe === "zeichen" ? ZEICHEN[k][1] : k, wert: l.length })).sort((x, y) => y.wert - x.wert).slice(0, max) }),
    verlauf: () => b.je === "woche"
      ? { form: "menge", punkte: Array.from({ length: Math.max(1, Math.floor(tage / 7)) }, (_, i, n = Math.max(1, Math.floor(tage / 7))) => ((bis) => [kalenderTag(bis).slice("kalender:".length), rows.filter((r) => Number(r.seit) > bis - 7 * tag && Number(r.seit) <= bis).length])(jetzt - (n - 1 - i) * 7 * tag)) }
      : { form: "menge", punkte: Array.from({ length: tage }, (_, i) => kalenderTag(jetzt - (tage - 1 - i) * tag)).map((d) => [d.slice("kalender:".length), rows.filter((r) => kalenderTag(Number(r.seit)) === d).length]) },
    fortschritt: () => ({ fertig: rows.filter((r) => r.zeichen === "fertig").length, gesamt: rows.length, schritte: rows.map((r) => ({ name: r.titel, zeichen: r.zeichen, bis: r.seit })) }),
  };
  const satz = Object.entries(ZEICHEN).map(([z, [eins, viele]]) => ((n) => (n ? `${n} ${n === 1 ? eins : viele}` : ""))(rows.filter((r) => r.zeichen === z).length)).filter(Boolean).join(", ");
  return { satz: satz ? `${satz}.` : "Nichts zu zeigen.", ...alter(jetzt), zahlen, baustein: { art, quelle: q, ...alter(jetzt), ...inhalt[art]() } };
}

export function tafelSetzen(db: Register, k: { agent: string }, p: { id?: string; titel: string; werte: unknown; zustand?: string }): string {
  const alt = p.id ? hole(db, "anzeige", p.id) : undefined;
  if (alt && (alt.art !== "tafel" || alt.besitzer !== k.agent)) throw new Error(alt.art !== "tafel" ? "Das ist keine Tafel." : `Diese Tafel gehört ${anzeigeName(String(alt.besitzer))}.`);
  if (alt && p.zustand === "entfernt") return (anzeigeEntfernen(db, String(alt.id), k.agent), String(alt.id));
  if (p.titel.length > regelZahl("tafel_titel_zeichen")) throw new Error(`Der Titel hat höchstens ${regelZahl("tafel_titel_zeichen")} Zeichen.`);
  if (!alt && tafeln(db).length >= regelZahl("tafeln_max")) throw new Error(`Es gibt schon ${regelZahl("tafeln_max")} Tafeln, das ist die Grenze; nimm erst eine weg.`);
  rechnen(db, p.werte, uhr.jetzt());
  const id = p.id ?? neueId();
  const messgroessen = (w: unknown): string[] => [(w as { zahlen?: unknown })?.zahlen ?? []].flat().filter((z) => (z as { quelle?: string })?.quelle === "eintraege").map((z) => `${(z as { metrik: string }).metrik}|${(z as { rechnung?: string }).rechnung ?? "summe"}`);
  const neu = messgroessen(p.werte), vorhanden = tafeln(db).filter((t) => t.id !== id).map((t) => ({ titel: String(t.titel), m: messgroessen(JSON.parse(String(t.werte))) }));
  const doppelt = neu.length ? vorhanden.find((t) => neu.every((m) => t.m.includes(m))) : undefined;
  if (doppelt) throw new Error(`Die Tafel „${doppelt.titel}“ zeigt diese Zahl schon. Zeig nichts doppelt, ändere die vorhandene Tafel.`);
  return anzeigeSetzen(db, { id, projekt: String(alt?.projekt ?? `tafel:${id}`), art: "tafel", titel: p.titel, werte: p.werte as object, besitzer: k.agent });
}

export const tafelnSicht = (db: Register, jetzt: number) => ({
  jetzt,
  tafeln: tafeln(db).map((z) => {
    const kopf = { id: z.id, titel: z.titel, von: anzeigeName(String(z.besitzer)), geaendert: z.stand };
    try { return { ...kopf, ...rechnen(db, JSON.parse(String(z.werte)), jetzt, String(z.id)) }; } catch (e) { return { ...kopf, fehler: (e as Error).message }; }
  }).sort((a, b) => Number("baustein" in b && b.baustein.quelle === "eintraege") - Number("baustein" in a && a.baustein.quelle === "eintraege")),
});
