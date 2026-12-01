import { meetingAuswertung, meetingZeilen, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { regelZahl } from "../regeln.ts";

type Beitrag = { wer: string; t: number; text: string };
type Werte = { aufnahme: string; titel: string; dauer_s: number; sprecher: string[]; stand: string; worum: string; entscheidungen: string[]; aufgaben: { text: string; antonio: boolean }[]; offen: string[]; mitschrift: Beitrag[] };

const werte = (z: Zeile): Werte => ({ sprecher: [], entscheidungen: [], aufgaben: [], offen: [], mitschrift: [], worum: "", ...JSON.parse(String(z.werte)) });
const auswertung = (db: Register, id: string) => ((a) => a ? { auftrag_id: a.id, zustand: a.zustand, satz: a.ergebnis || a.letzter_stand || null } : null)(meetingAuswertung(db, id));

function treffer(w: Werte, q: string): string | null {
  const stellen = [w.titel, w.worum, ...w.entscheidungen, ...w.aufgaben.map((a) => a.text), ...w.offen, ...w.mitschrift.map((b) => b.text)];
  const s = stellen.find((x) => x.toLowerCase().includes(q));
  if (s === undefined) return null;
  const i = s.toLowerCase().indexOf(q), rand = regelZahl("meeting_treffer_zeichen");
  return `${i > rand ? "…" : ""}${s.slice(Math.max(0, i - rand), i + q.length + rand)}${i + q.length + rand < s.length ? "…" : ""}`;
}

export function meetingListe(db: Register, suche?: string) {
  const q = suche?.trim().toLowerCase();
  return meetingZeilen(db).flatMap((z) => {
    const w = werte(z), fund = q ? treffer(w, q) : null;
    if (q && fund === null) return [];
    return [{ id: z.id, aufnahme: w.aufnahme, titel: w.titel, beginn: z.zeit, dauer_s: w.dauer_s, sprecher: w.sprecher, stand: w.stand, worum: w.worum,
      entscheidungen: w.entscheidungen.length, aufgaben: w.aufgaben.length, treffer: fund, seneca: auswertung(db, String(z.id)) }];
  });
}

export function meetingVoll(db: Register, id: string) {
  const z = meetingZeilen(db).find((x) => x.id === id);
  if (!z) throw new Error(`Das Meeting ${id} gibt es nicht.`);
  return { ...werte(z), id, beginn: z.zeit, seneca: auswertung(db, id) };
}

export function meetingText(db: Register, id?: string): string {
  if (!id) return meetingListe(db).map((m) => `${m.id} ${new Date(Number(m.beginn)).toLocaleString("de-DE")} „${m.titel}“ (${Math.round(m.dauer_s / 60)} min): ${m.worum}`).join("\n") || "Keine Meetings.";
  const m = meetingVoll(db, id), liste = (t: string, l: string[]) => l.length ? [`${t}:`, ...l.map((x) => `- ${x}`)] : [];
  return [`„${m.titel}“, ${new Date(Number(m.beginn)).toLocaleString("de-DE")}, ${Math.round(m.dauer_s / 60)} min, Sprecher: ${m.sprecher.join(", ")}`, `Worum: ${m.worum}`,
    ...liste("Entscheidungen", m.entscheidungen), ...liste("Aufgaben", m.aufgaben.map((a) => `${a.antonio ? "[Antonio] " : ""}${a.text}`)), ...liste("Offene Fragen", m.offen),
    "Mitschrift:", ...m.mitschrift.map((b) => `${b.wer} [${Math.floor(b.t / 60)}:${String(Math.floor(b.t % 60)).padStart(2, "0")}] ${b.text}`)].join("\n");
}
