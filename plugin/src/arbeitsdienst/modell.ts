import { laeufe, uhr, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { wertSetzen } from "../register/schreiben.ts";
import { EINHEIT_MS, regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";
import type { Mandat, Ort, Stufe } from "../team.ts";

export const FREI: Stufe[] = ["gemini", "mistral", "groq"];

const MODELL: Record<Exclude<Stufe, "lokal">, () => string> = {
  haiku: () => regelText("modell_haiku"),
  sonnet: () => regelText("modell_sonnet"),
  opus: () => regelText("modell_opus"),
  fable: () => regelText("modell_fable"),
  gemini: () => regelListe("frei_kette")[0],
  mistral: () => regelText("modell_mistral"),
  groq: () => regelText("modell_groq"),
};

function fehllaeufe(db: Register, a: Zeile): Zeile[] {
  const r: Zeile[] = [];
  for (const l of laeufe(db, String(a.id)).reverse()) if (l.zustand === "beendet") break; else if (l.grund !== "gestoppt") r.push(l);
  return r;
}

export function freiKette(db: Register, a: Zeile): string[] {
  const probiert = new Set(fehllaeufe(db, a).map((l) => String(l.modell))), nochmal = wert(db, `frei_wieder:${a.id}`)?.wert;
  if (nochmal) probiert.delete(nochmal);
  return regelListe("frei_kette").filter((k) => !probiert.has(k) && Number(wert(db, `frei_pause:${k}`)?.gueltig_bis ?? 0) <= uhr.jetzt());
}

function freiDauer(fehler: string, immer: boolean): { status: string; ms: number } | undefined {
  const quota = /\b429\b|quota|RESOURCE_EXHAUSTED|rate limit/i.test(fehler), laut = /\b50[0234]\b|UNAVAILABLE|overloaded/i.test(fehler), sek = Number(/(?:retry in|retry-after|retryDelay)\W*(\d+(?:\.\d+)?)/i.exec(fehler)?.[1]);
  if (!quota && !laut && !immer) return undefined;
  const ms = /per ?day/i.test(fehler) ? regelMs("frei_sperre_tag_h") : sek ? Math.ceil(sek * EINHEIT_MS.s) : quota ? regelMs("frei_sperre_429_s") : laut ? regelMs("frei_sperre_5xx_s") : regelMs("frei_sperre_lauf_min");
  return { status: quota ? "429" : laut ? "5xx" : "keine", ms };
}

export function freiSperren(db: Register, modell: string, fehler: string, immer: boolean): string | undefined {
  const d = freiDauer(fehler, immer);
  if (d) wertSetzen(db, `frei_pause:${modell}`, fehler.slice(0, regelZahl("frei_fehler_zeichen")), "arbeitsdienst", uhr.jetzt() + d.ms);
  return d?.status;
}

export function freiWieder(db: Register, a: Zeile, modell: string, fehler: string): number {
  const d = freiDauer(fehler, false);
  if (!d || d.ms > regelMs("frei_wiederholen_max_s") || fehllaeufe(db, a).filter((l) => l.modell === modell).length > 1) return 0;
  wertSetzen(db, `frei_wieder:${a.id}`, modell, "arbeitsdienst");
  return d.ms;
}

export const freiWiederVerbraucht = (db: Register, a: Zeile): void => { if (wert(db, `frei_wieder:${a.id}`)?.wert) wertSetzen(db, `frei_wieder:${a.id}`, "", "arbeitsdienst"); };

export function freiGrund(stufe: string, verantwortlich: string, text: string, arbeitsart = ""): string | undefined {
  if (!FREI.includes(stufe as Stufe)) return undefined;
  if (!regelListe("frei_werkzeuge").includes(stufe)) return `${stufe} kann in Läufen mit Werkzeugen noch nicht eingesetzt werden (nicht nachgewiesen). Wähle haiku, sonnet oder opus.`;
  if (regelListe("frei_ohne_pruefung_arbeitsarten").includes(arbeitsart)) return undefined;
  if (regelListe("frei_verboten_mitarbeiter").includes(verantwortlich) || new RegExp(regelListe("frei_code_mitarbeiter").includes(verantwortlich) ? regelText("frei_verboten_wort_code") : regelText("frei_verboten_wort"), "i").test(text)) return "Live-Kundendaten von Hermes gehen nie an ein freies Modell. Wähle sonnet.";
  return undefined;
}

export const freiMoeglich = (art: string, wer: string, text: string, frei: string[]): boolean => (frei.includes(art) || (art === "standard" && regelListe("frei_standard_mitarbeiter").includes(wer))) && !freiGrund("gemini", wer, text, art);

export const weichFest = (a: Zeile, frei: string[]): string | undefined => (["haiku", "sonnet"].includes(String(a.stufe_fest)) && (a.arbeitsart === "standard" || !regelListe("frei_nie_arbeitsarten").includes(String(a.arbeitsart))) && freiMoeglich(String(a.arbeitsart), String(a.verantwortlich), `${a.wortlaut} ${a.ziel}`, frei) ? String(a.stufe_fest) : undefined);

export function waehle(a: Zeile, m: Mandat, frei: string[] = [], hart = false): { stufe: Exclude<Stufe, "lokal">; modell: string; ort: Ort; lokal: boolean } {
  const eintrag = m.modellstufen.arbeitsarten[String(a.arbeitsart)] ?? m.modellstufen.standard, mandatStufe = typeof eintrag === "string" ? eintrag : eintrag.stufe, fest = hart ? a.stufe_fest : weichFest(a, frei) ? null : a.stufe_fest;
  const standard = !fest && freiMoeglich(String(a.arbeitsart), String(a.verantwortlich), `${a.wortlaut} ${a.ziel}`, frei) ? "gemini" : mandatStufe;
  const gewuenscht = (fest ?? standard) as Stufe, ort = typeof eintrag === "string" ? "server" : eintrag.ort;
  const stufe = gewuenscht === "lokal" ? "haiku" : gewuenscht === "fable" && !a.fable_ja ? "opus" : gewuenscht;
  return { stufe, modell: MODELL[stufe](), ort: FREI.includes(stufe) ? "server" : ort, lokal: gewuenscht === "lokal" };
}
