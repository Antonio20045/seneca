import { existsSync, readFileSync, statSync } from "node:fs";

export const EINHEIT_MS: Record<string, number> = { s: 1000, min: 60000, h: 3600000, tage: 86400000 };

function datei(): string {
  return process.env.SENECA_REGELN ?? new URL("../../regeln", import.meta.url).pathname;
}

let zwischen: { schluessel: string; zeilen: string[]; werte: Map<string, string> } | undefined;
const lesen = (dateien = [`${datei()}.lokal`, datei()].filter(existsSync), schluessel = dateien.map((f) => `${f}:${((st) => `${st.mtimeNs}:${st.size}`)(statSync(f, { bigint: true }))}`).join("|")) => zwischen?.schluessel === schluessel ? zwischen : (zwischen = ((z) => ({ schluessel, zeilen: z, werte: new Map(z.map((x) => x.trim().split(/\s+/)).filter((t) => t[0]).reverse().map((t) => [t[0], t[1]])) }))(dateien.flatMap((f) => readFileSync(f, "utf8").split("\n"))));
export function regelText(name: string): string {
  const wert = lesen().werte.get(name); if (wert === undefined) throw new Error(`regeln: ${name} fehlt`); return wert;
}

export function appRegeln(): Record<string, number> {
  return Object.fromEntries(lesen().zeilen.map((z) => z.trim().split(/\s+/)).filter((t) => t.includes("app")).map((t) => [t[0], Number(t[1])]));
}

export function regelZahl(name: string): number {
  const wert = Number(regelText(name));
  if (Number.isNaN(wert)) throw new Error(`regeln: ${name} ist keine Zahl`);
  return wert;
}

export function regelMs(name: string): number {
  const faktor = EINHEIT_MS[name.slice(name.lastIndexOf("_") + 1)];
  if (!faktor) throw new Error(`regeln: ${name} hat keine Zeiteinheit`);
  return regelZahl(name) * faktor;
}

export function lebensbereich(text: string, vorschlag?: unknown): string {
  const v = String(vorschlag ?? "").toLowerCase(), passt = (r: string) => new RegExp(r, "i").test(text);
  return ["soziales", "wachstum", "unternehmertum"].includes(v) ? v : passt(regelText("bereich_wachstum")) ? "wachstum" : passt(regelText("bereich_soziales")) ? "soziales" : regelText("bereich_standard");
}

export const regelListe = (name: string): string[] => regelText(name).split(",");

export function naechsteUhrzeit(text: string, jetzt: number): number {
  const [h, m] = text.split(":").map(Number);
  const d = new Date(jetzt);
  d.setHours(h, m, 0, 0);
  if (d.getTime() <= jetzt) d.setDate(d.getDate() + 1);
  return d.getTime();
}

export function regelUhrzeitNach(name: string, jetzt: number): number {
  return naechsteUhrzeit(regelText(name), jetzt);
}

export function letzteUhrzeit(text: string, jetzt: number): number {
  const d = new Date(naechsteUhrzeit(text, jetzt));
  d.setDate(d.getDate() - 1);
  return d.getTime();
}

export function wochenbeginn(t: number, wochen = 0): number {
  const d = new Date(letzteUhrzeit(regelText("tag_grenze"), t));
  d.setDate(d.getDate() - ((d.getDay() + 6) % 7) + wochen * 7);
  return d.getTime();
}

export function msAusSekunden(sekunden: number): number {
  return sekunden * EINHEIT_MS.s;
}

export const inMs = (zeit?: number): number | null => (zeit == null ? null : zeit < 1e12 ? msAusSekunden(zeit) : zeit);

export function msAusMinuten(minuten: number): number {
  return minuten * EINHEIT_MS.min;
}

export function sekundenAusMs(ms: number): number {
  return Math.floor(ms / EINHEIT_MS.s);
}

export function kalenderSpanne(jetzt: number): { von: number; wochen: number } {
  const d = new Date(jetzt);
  d.setHours(0, 0, 0, 0);
  const heute = d.getTime(), woche = 7 * EINHEIT_MS.tage, monatsEnde = new Date(heute).setMonth(d.getMonth() + 1, 1);
  d.setMonth(d.getMonth() - regelZahl("kal_monate_zurueck"), 1);
  d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
  const von = d.getTime();
  return { von, wochen: Math.max(Math.floor((heute - von + EINHEIT_MS.h) / woche) + 1 + regelZahl("kal_wochen_vor"), Math.ceil((monatsEnde - von) / woche)) };
}

export const klartext = (t: string): string => t.replace(/(?<!\w)(?:~|\/[\w.-]*)(?:\/[\w.@-]+)+\/?/g, "einem Ordner").replace(/[\w./-]*[\w-]?\.(?:test\.)?(?:tsx?|jsx?|mjs|json|md|sh|py|swift|txt|ya?ml)\b/g, "eine Datei").replace(/(?<!\w)_?[A-Za-z]+(?:_[A-Za-z]+)+\b|\b[a-z]{3,}[A-Z]\w+\b/g, "ein Feld").replace(/\b[A-Z][A-Z0-9]*\d[A-Z0-9]*\b/g, "").replace(/\s*\((?:CI|nach|ab)?\s*\)/g, "").replace(/\s{2,}/g, " ").replace(/\s+([,.:;?!])/g, "$1").trim();
