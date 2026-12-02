import type { Zeile } from "../register/lesen.ts";
import { regelListe, regelText } from "../regeln.ts";
import type { Mandat, Ort, Stufe } from "../team.ts";

export const FREI: Stufe[] = ["gemini", "mistral", "groq"];

const MODELL: Record<Exclude<Stufe, "lokal">, () => string> = {
  haiku: () => regelText("modell_haiku"),
  sonnet: () => regelText("modell_sonnet"),
  opus: () => regelText("modell_opus"),
  fable: () => regelText("modell_fable"),
  gemini: () => regelText("modell_gemini"),
  mistral: () => regelText("modell_mistral"),
  groq: () => regelText("modell_groq"),
};

export function freiGrund(stufe: string, verantwortlich: string, text: string, arbeitsart = ""): string | undefined {
  if (!FREI.includes(stufe as Stufe)) return undefined;
  if (!regelListe("frei_werkzeuge").includes(stufe)) return `${stufe} kann in Läufen mit Werkzeugen noch nicht eingesetzt werden (nicht nachgewiesen). Wähle haiku, sonnet oder opus.`;
  if (regelListe("frei_ohne_pruefung_arbeitsarten").includes(arbeitsart)) return undefined;
  if (regelListe("frei_verboten_mitarbeiter").includes(verantwortlich) || new RegExp(regelListe("frei_code_mitarbeiter").includes(verantwortlich) ? regelText("frei_verboten_wort_code") : regelText("frei_verboten_wort"), "i").test(text)) return "Live-Kundendaten von Hermes gehen nie an ein freies Modell. Wähle sonnet.";
  return undefined;
}

export const freiMoeglich = (art: string, wer: string, text: string, frei: string[]): boolean => (frei.includes(art) || (art === "standard" && regelListe("frei_standard_mitarbeiter").includes(wer))) && !freiGrund("gemini", wer, text, art);

export function waehle(a: Zeile, m: Mandat, frei: string[] = []): { stufe: Exclude<Stufe, "lokal">; modell: string; ort: Ort; lokal: boolean } {
  const eintrag = m.modellstufen.arbeitsarten[String(a.arbeitsart)] ?? m.modellstufen.standard, mandatStufe = typeof eintrag === "string" ? eintrag : eintrag.stufe;
  const standard = !a.stufe_fest && freiMoeglich(String(a.arbeitsart), String(a.verantwortlich), `${a.wortlaut} ${a.ziel}`, frei) ? "gemini" : mandatStufe;
  const gewuenscht = (a.stufe_fest ?? standard) as Stufe, ort = typeof eintrag === "string" ? "server" : eintrag.ort;
  const stufe = gewuenscht === "lokal" ? "haiku" : gewuenscht === "fable" && !a.fable_ja ? "opus" : gewuenscht;
  return { stufe, modell: MODELL[stufe](), ort: FREI.includes(stufe) ? "server" : ort, lokal: gewuenscht === "lokal" };
}
