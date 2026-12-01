import { geltendeEintraege, termineAm } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { msAusMinuten, naechsteUhrzeit, regelListe, regelMs, regelText, regelZahl, sekundenAusMs } from "../regeln.ts";
import { uhrzeit } from "./heute.ts";
import { WEG, wegRoh } from "./wochenplan.ts";

type Termin = ReturnType<typeof termineAm>[number];
type Weg = { ziel?: string; wohin?: string; art?: string; min?: number };
type Erinnerung = { t: number; titel: string; text: string; k: string };

export function wegSoll(db: Register, t: Termin): { art: string; min: number | null; wohin: string; nr: number } | null {
  const text = `${t.titel} ${t.ort ?? ""}`.toLowerCase();
  for (const e of geltendeEintraege(db, regelText("dauerauftraege_von"), regelZahl("weg_eintraege"))) {
    const w = (JSON.parse(String(e.daten)).weg ?? {}) as Weg, ziel = String(w.ziel ?? "").split(",").map((z) => z.trim()).find((z) => z && text.includes(z.toLowerCase()));
    if (ziel && w.art && WEG[w.art]) return { art: w.art, min: Number(w.min) || null, wohin: w.wohin ?? `zum ${ziel}`, nr: Number(e.nr) };
  }
  return null;
}

const nachts = (t: number): boolean => naechsteUhrzeit(regelText("nachtruhe_von"), t) > naechsteUhrzeit(regelText("nachtruhe_bis"), t);

function fuer(db: Register, t: Termin): Erinnerung[] {
  const { w, da, los } = wegRoh(db, t), abstand = regelMs("uhr_wecken_abstand_min"), wohin = wegSoll(db, t)?.wohin ?? `bis ${String(t.ort ?? t.titel).split(",")[0]}`;
  const geh = w && los !== null ? { t: los, titel: `Jetzt los ${WEG[w.art] ?? WEG.fuss}`, text: `${w.min} Min ${wohin} (an ${uhrzeit(da ?? t.start)})`, k: w.iphone ? "li" : "l" } : null;
  const vor = regelListe("uhr_erinnern_min").map(Number).map((m) => ({ t: t.start - msAusMinuten(m), titel: `In ${m} Min: ${t.titel}`, text: [uhrzeit(t.start), t.ort].filter(Boolean).join(" · "), k: "e" }));
  return [...vor.filter((e) => !geh || e.t < geh.t || e.t - geh.t >= abstand), ...(geh ? [geh] : [])];
}

function vorrat(db: Register, jetzt: number): Termin[] {
  const bis = jetzt + regelMs("uhr_vorlauf_h");
  return [...new Map([...termineAm(db, jetzt), ...termineAm(db, bis)].map((t) => [t.uid, t])).values()].filter((t) => !t.ganztag && t.start > jetzt && t.start <= bis);
}

export const wegeVorlauf = (db: Register, jetzt: number) => vorrat(db, jetzt).filter((t) => t.ort).map((t) => {
  const { w, da } = wegRoh(db, t);
  return { uid: t.uid, titel: t.titel, start: t.start, ort: t.ort, ankunft: da, weg_min: w?.min ?? null, weg_art: w?.art ?? null, weg_soll: wegSoll(db, t) };
});

export function uhrErinnerungen(db: Register, jetzt: number): [number, string, string, string][] {
  const abstand = regelMs("uhr_wecken_abstand_min");
  const alle = vorrat(db, jetzt).flatMap((t) => fuer(db, t)).filter((e) => e.t > jetzt - abstand && !nachts(e.t)).sort((a, b) => a.t - b.t);
  const zusammen = alle.reduce<Erinnerung[]>((l, e) => {
    const v = l.at(-1);
    if (!v || e.t - v.t >= abstand) return [...l, e];
    const geh = e.k.startsWith("l") ? e : v, rest = geh === e ? v : e;
    return [...l.slice(0, -1), { t: v.t, titel: geh.titel, text: `${geh.text} · ${rest.titel}`, k: v.k === "e" && e.k === "e" ? "e" : "l" }];
  }, []);
  return zusammen.slice(0, regelZahl("uhr_erinnerungen")).map((e) => [sekundenAusMs(e.t), e.titel, e.text, e.k]);
}
