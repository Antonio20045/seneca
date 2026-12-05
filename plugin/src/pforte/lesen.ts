import { auftraege, eintraegeSeit, fragen, fragesteller, hole, kostenSeit, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { regelListe, regelMs, regelZahl, sekundenAusMs, wochenbeginn } from "../regeln.ts";
import { anzeigeName, mandat } from "../team.ts";
import { teamJetzt } from "./jetzt.ts";
import { meetingListe, meetingVoll } from "./meetings.ts";
import { blaetter, projekte } from "./projekte.ts";
import { seitAus, verlaufDaten } from "./rueckblick.ts";

type Filter = Record<string, unknown>;
type Weg = (db: Register, f: Filter, jetzt: number) => { daten: unknown; frisch?: number };

function nur(f: Filter, erlaubt: string[], weg: string): Record<string, string | undefined> {
  const x = Object.keys(f).find((k) => !erlaubt.includes(k));
  if (x) throw new Error(`Der Filter von ${weg}: das Feld ${x} gibt es nicht${erlaubt.length ? ` (es gibt ${erlaubt.join(", ")})` : ""}.`);
  const falsch = Object.entries(f).find(([, v]) => typeof v !== "string");
  if (falsch) throw new Error(`Der Filter von ${weg}: ${falsch[0]} ist Text.`);
  return f as Record<string, string>;
}
const kennzahlen = (db: Register) => JSON.parse(wert(db, "statistik:kennzahlen")?.wert ?? "null") as { stand?: number } | null;
const echt = (db: Register, jetzt: number) => blaetter(db, jetzt).filter((a) => !/^probe/.test(String(a.wer_id)));

const WEGE: Record<string, Weg> = {
  auftraege: (db, f, jetzt) => ((g) => ({ daten: echt(db, jetzt).filter((a) => (!g.projekt || a.projekt === g.projekt) && (!g.wer || a.wer_id === g.wer) && (!g.zustand || a.zustand === g.zustand)) }))(nur(f, ["projekt", "wer", "zustand"], "auftraege")),
  fragen: (db, f) => (nur(f, [], "fragen"), { daten: fragen(db, "offen").map((x) => ({ frage_id: x.id, auftrag_id: x.auftrag_id, von: anzeigeName(fragesteller(db, x)), text: x.text, art: x.art, seit: x.gestellt,
    optionen: (JSON.parse(String(x.optionen)) as { wert: string; text: string }[]).map((o) => ({ wert: o.wert, text: o.text })) })) }),
  projekte: (db, f, jetzt) => (nur(f, [], "projekte"), { daten: projekte(db, false, blaetter(db, jetzt)) }),
  projekt: (db, f, jetzt) => {
    const g = nur(f, ["name"], "projekt"), p = projekte(db, false, blaetter(db, jetzt)).liste.find((x) => x.name === g.name);
    if (!p) throw new Error(`Das Projekt ${g.name} gibt es nicht.`);
    return { daten: { ...p, auftraege: echt(db, jetzt).filter((a) => a.projekt === p.name) } };
  },
  team: (db, f, jetzt) => (nur(f, [], "team"), { daten: teamJetzt(db, jetzt) }),
  stand: (db, f, jetzt) => (nur(f, [], "stand"), ((t) => ({ daten: { zahlen: t.zahlen, abweichung: t.abweichung } }))(teamJetzt(db, jetzt))),
  eintraege: (db, f, jetzt) => {
    const g = nur(f, ["art", "tage"], "eintraege"), tage = Number(g.tage ?? regelZahl("tafel_tage_standard")), max = regelZahl("lesen_zeilen_max");
    if (!(tage >= 1 && tage <= regelZahl("lesen_tage_max"))) throw new Error(`tage liegt zwischen 1 und ${regelZahl("lesen_tage_max")}.`);
    const zeilen = eintraegeSeit(db, jetzt - tage * regelMs("ein_tag_tage")).filter((e) => !g.art || e.art === g.art);
    return { daten: { zeilen: zeilen.slice(-max).map((e) => ({ art: e.art, zeit: e.zeit, werte: JSON.parse(String(e.werte)) })), mehr: Math.max(0, zeilen.length - max) }, frisch: kennzahlen(db)?.stand };
  },
  verlauf: (db, f, jetzt) => ((g) => ({ daten: verlaufDaten(db, { wer: g.wer, projekt: g.projekt, seit: seitAus(g.seit, jetzt) }, jetzt) }))(nur(f, ["wer", "projekt", "seit"], "verlauf")),
  kosten: (db, f) => {
    nur(f, [], "kosten");
    const je = new Map<number, number[]>();
    for (const a of auftraege(db, ["erledigt"]).sort((x, y) => Number(x.geaendert) - Number(y.geaendert))) je.set(wochenbeginn(Number(a.geaendert)), [...(je.get(wochenbeginn(Number(a.geaendert))) ?? []), kostenSeit(db, 0, { auftrag_id: String(a.id) })]);
    const wochen = [...je].sort((a, b) => a[0] - b[0]).map(([beginn, k]) => ({ beginn, auftraege: k.length, kosten_cent: k.reduce((s, x) => s + x, 0), je_auftrag_cent: Math.round(k.reduce((s, x) => s + x, 0) / k.length) }));
    const ausgang = wochen.find((w) => w.je_auftrag_cent > 0)?.je_auftrag_cent ?? null;
    return { daten: { wochen, ausgang_cent: ausgang, ziel_cent: ausgang === null ? null : Math.round((ausgang * regelZahl("verbrauch_ziel_prozent")) / 100) } };
  },
  kennzahlen: (db, f) => (nur(f, [], "kennzahlen"), { daten: kennzahlen(db), frisch: kennzahlen(db)?.stand }),
  meetings: (db, f) => ((g) => ({ daten: meetingListe(db, g.suche) }))(nur(f, ["suche"], "meetings")),
  meeting: (db, f) => ((g) => ({ daten: meetingVoll(db, String(g.id)) }))(nur(f, ["id"], "meeting")),
};

export const WEGE_NAMEN = Object.keys(WEGE);

export const leseRecht = (agent: string, weg: string): boolean =>
  regelListe("lese_zugang").map((e) => e.split("/")).every(([w, zugang]) => w !== weg || agent === "seneca" || mandat(agent).zugaenge.includes(zugang));

export function lesen(db: Register, p: { weg?: unknown; filter?: unknown; seite?: unknown }, jetzt: number) {
  const weg = String(p.weg), filter = p.filter ?? {};
  if (!Object.hasOwn(WEGE, weg)) throw new Error(`Den Leseweg ${weg} gibt es nicht; es gibt ${WEGE_NAMEN.join(", ")}.`);
  if (typeof filter !== "object" || filter === null || Array.isArray(filter)) throw new Error("Der Filter ist eine Beschreibung mit Feldern.");
  const besitzer = p.seite === undefined ? undefined : String(hole(db, "anzeige", String(p.seite)).besitzer);
  if (besitzer && !leseRecht(besitzer, weg)) throw new Error(`${anzeigeName(besitzer)} darf ${weg} nicht lesen (Mandat).`);
  const r = WEGE[weg](db, filter as Filter, jetzt), frisch = r.frisch ?? jetzt, antwort = { daten: r.daten, frisch, alt_s: Math.max(0, sekundenAusMs(jetzt - frisch)) };
  if (JSON.stringify(antwort).length > regelZahl("lesen_antwort_kb") * 1024) throw new Error("Die Antwort ist zu groß; nimm einen Filter.");
  return antwort;
}
