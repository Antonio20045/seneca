import { aktiveLaeufe, auftraege, eintraegeSeit, fragen, kalenderTag, wert, werte } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { lebensbereich, regelMs, regelZahl } from "../regeln.ts";
import { anzeigeName } from "../team.ts";
import { ZAHLWORT } from "./heute.ts";

type Phase = { name: string; zustand: "fertig" | "jetzt" | "offen"; ziel?: string; bis?: number; eintraege?: { titel: string; wann: number; art?: string; dauer_min?: number; details?: string; id?: string; erledigt?: boolean }[] };
const mitErledigt = (db: Register, name: string, phasen: Phase[]): Phase[] => ((getan) => phasen.map((ph) => ({ ...ph, eintraege: ph.eintraege?.map((e) => ((id) => ({ ...e, id, erledigt: wert(db, `haken:${id}`)?.wert === "ja" || (e.art === "lauf" ? ["lauf"] : e.art === "kraft" ? ["satz", "training"] : ["aktivitaet"]).some((a) => getan.has(`${a}|${kalenderTag(e.wann)}`)) }))(`${name}|${e.wann}|${e.titel}`)) })))(new Set(eintraegeSeit(db, Math.min(...phasen.flatMap((ph) => (ph.eintraege ?? []).map((e) => e.wann))) - regelMs("ein_tag_tage")).map((x) => `${x.art}|${kalenderTag(Number(x.zeit))}`)));
type Projekt = { untertitel?: string; worum?: string; satz?: string; phasen?: Phase[]; start?: number; ruht?: string | boolean; nach?: string; bereich?: string };

export function blaetter(db: Register, jetzt: number) {
  const laeufe = new Map(aktiveLaeufe(db).map((l) => [String(l.auftrag_id), l]));
  const offen = new Map(fragen(db, "offen").map((f) => [String(f.auftrag_id), f]));
  return [...auftraege(db, ["geparkt", "bereit", "laeuft", "wartet", "wartet_auf_abnahme"]), ...auftraege(db, ["erledigt"]).filter((a) => Number(a.geaendert) > jetzt - 14 * regelMs("ein_tag_tage")).sort((x, y) => Number(y.geaendert) - Number(x.geaendert)).slice(0, regelZahl("blaetter_erledigt_max"))]
    .filter((a) => a.quelle !== "dauerauftrag").map((a) => {
      const l = laeufe.get(String(a.id)), f = offen.get(String(a.id)), fertig = a.zustand === "erledigt";
      return { id: a.id, titel: a.titel, ziel: fertig ? null : a.ziel, zustand: a.zustand, wer: anzeigeName(String(a.verantwortlich)), wer_id: a.verantwortlich, projekt: a.projekt ?? null,
        erstellt: a.erstellt, geaendert: a.geaendert, frist: a.frist ?? null, nr: a.schritt_nr ?? null, von: a.schritt_gesamt ?? null, wartet: f ? String(f.text) : a.wartet_auf || null,
        auf_dich: !!f, stand: String(a.letzter_stand || "").slice(0, fertig ? 160 : 400) || null, naechster: fertig ? null : a.naechster_schritt || null, frage: f?.id ?? null,
        lauf: l && a.zustand === "laeuft" ? { zustand: l.zustand, seit: l.gestartet, schritt_um: l.letzter_schritt_um, schritt: l.letzter_schritt ?? null } : null };
    });
}

const projektNameOk = (n: unknown): n is string => typeof n === "string" && n.trim().length > 0 && !/^(undefined|null)$/i.test(n.trim());

function ausAuftraegen(mine: ReturnType<typeof blaetter>): Phase[] {
  return mine.map((a) => ({ name: String(a.titel), zustand: a.zustand === "erledigt" ? "fertig" as const : ["laeuft", "wartet", "wartet_auf_abnahme"].includes(String(a.zustand)) ? "jetzt" as const : "offen" as const,
    ziel: a.zustand === "erledigt" ? undefined : String(a.wartet ?? a.stand ?? "") || undefined, bis: a.frist ? Number(a.frist) : undefined }));
}

function lage(mine: ReturnType<typeof blaetter>): string {
  const fertig = mine.filter((a) => a.zustand === "erledigt").length, lauf = mine.find((a) => a.zustand === "laeuft"), dich = mine.find((a) => a.auf_dich);
  return [mine.length ? `${fertig} von ${mine.length} ${mine.length === 1 ? "Auftrag ist" : "Aufträgen sind"} fertig.` : "", lauf ? `${lauf.wer} arbeitet gerade an „${lauf.titel}“.` : "", dich ? `Auf dich wartet: „${dich.wartet}“.` : "Nichts wartet auf dich."].filter(Boolean).join(" ");
}

export function projekte(db: Register, fokus: boolean, bl: ReturnType<typeof blaetter>) {
  const reg = new Map([...werte(db, "projekt:")].map(([k, v]) => [k.slice("projekt:".length), JSON.parse(v) as Projekt] as const).filter(([n]) => projektNameOk(n)));
  const ruhen = [...reg].filter(([, p]) => p.ruht).map(([n, p]) => (typeof p.ruht === "string" ? `${n} (${p.ruht})` : n));
  const liste = [...new Set([...reg.keys(), ...bl.map((a) => a.projekt).filter(projektNameOk)])].filter((n) => !reg.get(n)?.ruht).map((name) => {
    const p = reg.get(name) ?? {}, mine = bl.filter((a) => a.projekt === name);
    const zustand = mine.some((a) => a.auf_dich) ? "braucht" : mine.some((a) => a.zustand === "laeuft") ? "laeuft" : "wartet";
    return { name, bereich: lebensbereich(`${name} ${p.untertitel ?? ""} ${p.worum ?? ""}`, p.bereich), untertitel: p.untertitel ?? null, worum: p.worum ?? null, satz: p.satz ?? null, phasen: p.phasen?.length ? mitErledigt(db, name, p.phasen) : ausAuftraegen(mine), stand_satz: lage(mine), zustand, start: p.start ?? null };
  }).sort((a, b) => (a.start ?? Infinity) - (b.start ?? Infinity) || a.name.localeCompare(b.name, "de"));
  const n = liste.filter((p) => p.zustand === "braucht").length;
  const wort = n === 1 ? "Eins braucht" : `${(ZAHLWORT[n] ?? String(n)).replace(/^./, (c) => c.toUpperCase())} brauchen`, laeuft = liste.filter((p) => p.zustand === "laeuft").length, wartet = liste.length - n - laeuft, zw = (k: number) => (k === 1 ? "eins" : (ZAHLWORT[k] ?? String(k))), rest = !wartet ? (n && liste.length === n ? "" : n ? "Der Rest läuft ohne dich." : "Alles läuft ohne dich.") : !laeuft ? (wartet === 1 ? "Eins wartet." : n ? "Der Rest wartet." : "Alle warten.") : `${laeuft === 1 ? "Eins läuft" : `${zw(laeuft).replace(/^./, (c) => c.toUpperCase())} laufen`}, ${zw(wartet)} ${wartet === 1 ? "wartet" : "warten"}.`;
  return {
    kopf: `${liste.length} ${liste.length === 1 ? "Projekt" : "Projekte"} in Arbeit${ruhen.length ? ` · ${ruhen.length} ruhen` : ""}`,
    satz: [n ? `${wort} dich${fokus ? " nach dem Fokus" : ""}.` : "Keins braucht dich.", rest],
    liste, ruhen: ruhen.length ? `Ruhen: ${ruhen.join(" · ")}` : null,
  };
}

const ZAEHLT = /\b(\d+|ein|eine|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf)\s+(\p{L}+-)?(Pakete?|Aufträge?|Teile?|Schritte?)\b|\b\d+\s+von\s+\d+\b/iu;
const FELDER = ["name", "untertitel", "worum", "satz", "phasen", "start", "nach", "ruht"];

export function projektPruefen<T extends Record<string, unknown>>(p: T): T & { name: string } {
  if (!projektNameOk(p.name)) throw new Error("Ein Projekt braucht einen Namen (name).");
  const fremd = Object.keys(p).find((k) => !FELDER.includes(k));
  if (fremd) throw new Error(`Das Feld ${fremd} gibt es beim Projekt nicht. Es gibt: ${FELDER.join(", ")}.`);
  const phasen = (p.phasen as Phase[] | undefined)?.map((ph) => ({ ...ph, eintraege: ph.eintraege?.map((e) => ({ ...e, titel: e.dauer_min ? e.titel.replace(/\s+\d+\s*min\.?$/i, "") : e.titel })) }));
  const texte = [p.satz, p.worum, ...(phasen ?? []).flatMap((ph) => [ph.name, ph.ziel])].filter((t): t is string => typeof t === "string");
  const zahl = texte.map((t) => t.match(ZAEHLT)?.[0]).find(Boolean);
  if (zahl) throw new Error(`„${zahl}“ zählt Aufträge im Text. Das Register zählt sie selbst und die Zahl veraltet im Text. Schreib, worum es geht und was gerade hält, ohne Anzahl.`);
  return { ...p, ...(phasen ? { phasen } : {}), name: p.name };
}
