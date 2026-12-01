import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { setTimeout as schlafe } from "node:timers/promises";
import { EINHEIT_MS, regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";
import { modellFehlerrate, modellVerbrauch, uhr } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { modellaufrufSchreiben } from "../register/schreiben.ts";

export type Anfrage = { zweck: string; system: string; text: string; wer?: string; lauf_id?: string; kette?: string[]; max_aus?: number };
export type Haiku = (system: string, text: string) => Promise<string>;
export type Ergebnis = { text: string; alias: string; modell: string };
type Grenzen = { rpm: number; rpd: number; tpm: number };
type Stelle = { anbieter: string; modell: string; grenzen: Grenzen; alias?: string };
type Zustand = { starts: { zeit: number; tokens: number }[]; laufend: number; bis: number; wartend: number[]; tpm?: number; rpd?: number; rpm?: number };

const g = (l: string[]): Grenzen => ({ rpm: Number(l[0]), rpd: Number(l[1]), tpm: Number(l[2]) });
const STELLEN: Record<string, () => Stelle> = {
  "gemini-flash": () => ({ anbieter: "gemini", modell: regelText("frei_modell_gemini_flash"), grenzen: g(regelListe("frei_grenze_gemini_flash")) }),
  "gemini-lite": () => ({ anbieter: "gemini", modell: regelText("frei_modell_gemini_lite"), grenzen: g(regelListe("frei_grenze_gemini_lite")) }),
  "groq-oss": () => ({ anbieter: "groq", modell: regelText("frei_modell_groq_oss"), grenzen: g(regelListe("frei_grenze_groq_oss")) }),
  "gemini-3": () => ({ anbieter: "gemini", modell: regelText("frei_modell_gemini_3"), grenzen: g(regelListe("frei_grenze_gemini_3")) }),
  "groq-oss20": () => ({ anbieter: "groq", modell: regelText("frei_modell_groq_oss20"), grenzen: g(regelListe("frei_grenze_groq_oss20")) }),
  "groq-qwen": () => ({ anbieter: "groq", modell: regelText("frei_modell_groq_qwen"), grenzen: g(regelListe("frei_grenze_groq_qwen")) }),
  "mistral-small": () => ({ anbieter: "mistral", modell: regelText("frei_modell_mistral_small"), grenzen: g(regelListe("frei_grenze_mistral_small")) }),
  "mistral-medium": () => ({ anbieter: "mistral", modell: regelText("frei_modell_mistral_medium"), grenzen: g(regelListe("frei_grenze_mistral_medium")) }),
};
const ANBIETER: Record<string, { schluessel: string; zone: string; url: () => string; kopf: Record<string, string> }> = {
  gemini: { schluessel: "GEMINI_API_KEY", zone: "America/Los_Angeles", url: () => regelText("frei_url_gemini"), kopf: {} },
  groq: { schluessel: "GROQ_API_KEY", zone: "UTC", url: () => regelText("frei_url_groq"), kopf: { rpd: "x-ratelimit-limit-requests", tpm: "x-ratelimit-limit-tokens" } },
  mistral: { schluessel: "MISTRAL_API_KEY", zone: "UTC", url: () => regelText("frei_url_mistral"), kopf: { rpm: "x-ratelimit-limit-req-minute", tpm: "x-ratelimit-limit-tokens-minute" } },
};
const DENKEN: Record<string, Record<string, string>> = { "gemini-flash": { reasoning_effort: "none" }, "gemini-3": { reasoning_effort: "minimal" }, "groq-oss": { reasoning_effort: "low" }, "groq-oss20": { reasoning_effort: "low" }, "groq-qwen": { reasoning_effort: "none" } };
const KETTE: Record<string, () => string[]> = {
  nachlese: () => regelListe("frei_kette_nachlese"), sperre: () => regelListe("frei_kette_sperre"), sache: () => regelListe("frei_kette_sache"),
  orchestrator: () => regelListe("frei_kette_orchestrator"), lauf: () => regelListe("frei_kette_lauf"),
};
const AUS: Record<string, () => string> = {
  nachlese: () => regelText("frei_aus_nachlese"), sperre: () => regelText("frei_aus_sperre"), sache: () => regelText("frei_aus_sache"),
  orchestrator: () => regelText("frei_aus_orchestrator"), lauf: () => regelText("frei_aus_lauf"),
};
const PRIO: Record<string, number> = { orchestrator: 0, lauf: 1, sperre: 1, sache: 1, nachlese: 2 };
const GUELTIG: Record<string, (t: string) => boolean> = {
  nachlese: (t) => Array.isArray(JSON.parse(t.slice(t.indexOf("{"), t.lastIndexOf("}") + 1)).eintraege),
  sperre: (t) => /0m[a-z0-9]{10,}|\d+/.test(t),
  sache: (t) => /^\s*(ja|nein)/i.test(t),
};
function schluessel(name: string): string | undefined {
  const datei = regelText("frei_schluesseldatei"), z = process.env[name] ?? (existsSync(datei) ? readFileSync(datei, "utf8").split("\n").find((l) => l.startsWith(`${name}=`)) : undefined);
  return z?.replace(/^[^=]*=/, "").replace(/^["']|["']$/g, "") || undefined;
}
const zustand = new Map<string, Zustand>();
const zu = (alias: string): Zustand => zustand.get(alias) ?? (zustand.set(alias, { starts: [], laufend: 0, bis: 0, wartend: [0, 0, 0] }), zustand.get(alias) as Zustand);

export const verteilerZuruecksetzen = (): void => zustand.clear();
const grundzweck = (zweck: string): string => (zweck.startsWith("schatten:") ? zweck.slice(9) : zweck.split(":")[0]);

export function dauer(t: string | null | undefined): number | undefined {
  if (!t) return undefined;
  if (/^\d+(\.\d+)?$/.test(t)) return Number(t) * EINHEIT_MS.s;
  const m = t.match(/^(?:(\d+(?:\.\d+)?)h)?(?:(\d+(?:\.\d+)?)m(?!s))?(?:(\d+(?:\.\d+)?)s)?(?:(\d+(?:\.\d+)?)ms)?$/);
  return m ? Number(m[1] ?? 0) * EINHEIT_MS.h + Number(m[2] ?? 0) * EINHEIT_MS.min + Number(m[3] ?? 0) * EINHEIT_MS.s + Number(m[4] ?? 0) : undefined;
}

function tagesanfang(jetzt: number, zone: string): number {
  const t = Object.fromEntries(new Intl.DateTimeFormat("en-GB", { timeZone: zone, hour: "numeric", minute: "numeric", second: "numeric", hourCycle: "h23" }).formatToParts(jetzt).map((p) => [p.type, Number(p.value)]));
  return jetzt - (t.hour * EINHEIT_MS.h + t.minute * EINHEIT_MS.min + t.second * EINHEIT_MS.s) - (jetzt % EINHEIT_MS.s);
}

const schaetze = (t: string): number => Math.ceil(t.length / regelZahl("frei_zeichen_je_token"));

async function platz(db: Register, alias: string, s: Stelle, tokens: number, prio: number, bis: number): Promise<boolean> {
  const z = zu(alias), a = ANBIETER[s.anbieter], grenze = { rpm: z.rpm ?? s.grenzen.rpm, rpd: z.rpd ?? s.grenzen.rpd, tpm: z.tpm ?? s.grenzen.tpm };
  if (grenze.rpd > 0 && modellVerbrauch(db, alias, tagesanfang(uhr.jetzt(), a.zone)) >= grenze.rpd) return false;
  z.wartend[prio]++;
  try {
    for (;;) {
      const jetzt = Date.now();
      z.starts = z.starts.filter((x) => x.zeit > jetzt - EINHEIT_MS.min);
      const imFenster = z.starts.reduce((n, x) => n + x.tokens, 0);
      const vorn = z.wartend.slice(0, prio).some((n) => n > 0);
      const frei = z.bis - jetzt <= 0 && z.laufend < regelZahl("frei_parallel") && z.starts.length < grenze.rpm && (imFenster + tokens <= grenze.tpm || z.starts.length === 0) && !vorn;
      if (frei) return (z.laufend++, z.starts.push({ zeit: jetzt, tokens }), true);
      const warte = Math.max(z.bis - jetzt, z.starts.length >= grenze.rpm || imFenster + tokens > grenze.tpm ? z.starts[0].zeit + EINHEIT_MS.min - jetzt : 0, regelZahl("frei_takt_ms"));
      if (jetzt + warte > bis) return false;
      await schlafe(warte + Math.random() * regelZahl("frei_streuung_ms"));
    }
  } finally {
    z.wartend[prio]--;
  }
}

type Antwort = { status: number; kopf: Headers; text: string; ein?: number; aus?: number; inhalt: string };

async function sende(s: Stelle, a: Anfrage, kurz: boolean): Promise<Antwort> {
  const an = ANBIETER[s.anbieter], aus = Math.min(a.max_aus ?? (kurz ? regelZahl("frei_max_aus_kurz") : regelZahl("frei_max_aus")), regelZahl("frei_max_aus_max"));
  const r = await fetch(an.url(), {
    method: "POST", signal: AbortSignal.timeout(regelMs("frei_zeit_s")),
    headers: { "content-type": "application/json", authorization: `Bearer ${schluessel(an.schluessel)}` },
    body: JSON.stringify({ model: s.modell, temperature: regelZahl("frei_temperatur"), max_tokens: aus, ...(DENKEN[s.alias ?? ""] ?? {}), ...(a.zweck === "nachlese" ? { response_format: { type: "json_object" } } : {}),
      messages: [{ role: "system", content: a.system }, { role: "user", content: a.text }] }),
  });
  const roh = await r.text(), j = r.ok ? JSON.parse(roh) : {};
  return { status: r.status, kopf: r.headers, text: roh, ein: j.usage?.prompt_tokens, aus: j.usage?.completion_tokens, inhalt: String(j.choices?.[0]?.message?.content ?? "") };
}

function lerne(alias: string, s: Stelle, r: Antwort, tokens: number): void {
  const z = zu(alias), k = ANBIETER[s.anbieter].kopf, num = (n?: string) => (n && r.kopf.get(n) !== null ? Number(r.kopf.get(n)) : undefined);
  z.rpm = num(k.rpm) ?? z.rpm; z.rpd = num(k.rpd) ?? z.rpd; z.tpm = num(k.tpm) ?? z.tpm;
  const quota = r.status === 429 ? r.text.match(/"quotaId":\s*"([^"]*)"[\s\S]*?"quotaValue":\s*"(\d+)"/) : null;
  if (quota?.[1].includes("PerMinute")) z.rpm = Number(quota[2]);
  const reqRest = Number(r.kopf.get("x-ratelimit-remaining-requests") ?? r.kopf.get("x-ratelimit-remaining-req-minute") ?? Infinity), tokRest = Number(r.kopf.get("x-ratelimit-remaining-tokens") ?? Infinity);
  const sperre = quota?.[1].includes("PerDay") ? regelMs("frei_sperre_tag_h") : r.status === 429 ? (dauer(r.kopf.get("retry-after")) ?? Number(r.text.match(/"retryDelay":\s*"(\d+(?:\.\d+)?)s"/)?.[1]) * EINHEIT_MS.s) || regelMs("frei_sperre_429_s")
    : reqRest < 1 ? dauer(r.kopf.get("x-ratelimit-reset-requests")) : tokRest < tokens ? dauer(r.kopf.get("x-ratelimit-reset-tokens")) : r.status >= 500 ? regelMs("frei_sperre_5xx_s") : [401, 402, 403, 404].includes(r.status) ? regelMs("frei_sperre_auth_min") : undefined;
  if (sperre) z.bis = Math.max(z.bis, Date.now() + sperre);
}

const gegenwert = (ein: number, aus: number): number => (ein * regelZahl("gegenwert_ein_cent_je_mio") + aus * regelZahl("gegenwert_aus_cent_je_mio")) / regelZahl("mio_token");

function freiErlaubt(db: Register, zweck: string): boolean {
  const z = grundzweck(zweck), f = modellFehlerrate(db, zweck, uhr.jetzt() - regelMs("frei_fehler_fenster_h"));
  return AUS[z]?.() === "nein" && !(f.n >= regelZahl("frei_stichprobe_min") && (f.schlecht * regelZahl("prozent")) / f.n > regelZahl("frei_fehler_max_pct"));
}

export async function frei(db: Register, a: Anfrage): Promise<Ergebnis> {
  const z = grundzweck(a.zweck), kurz = z === "sperre" || z === "sache", t0 = Date.now(), tokens = schaetze(a.system + a.text) + regelZahl("frei_aus_schaetzung"), versucht = new Set<string>();
  let von: string | undefined;
  for (const [alias, bis] of [regelMs("frei_warte_kurz_s"), regelMs("frei_warte_max_s")].flatMap((w) => (a.kette ?? KETTE[z]?.() ?? []).map((x) => [x, t0 + w] as const))) {
    const s = STELLEN[alias]?.(); if (s) s.alias = alias;
    if (versucht.has(alias) || !s || !schluessel(ANBIETER[s.anbieter].schluessel) || zu(alias).bis > bis || !(await platz(db, alias, s, tokens, PRIO[z] ?? 2, bis))) continue;
    versucht.add(alias);
    const start = Date.now(), zeile = { zweck: a.zweck, anbieter: s.anbieter, modell: s.modell, alias, wer: a.wer, lauf_id: a.lauf_id, wartezeit_ms: start - t0, rueckfall_von: von };
    let r: Antwort | undefined, fehler = "";
    try {
      r = await sende(s, a, kurz);
    } catch (f) {
      fehler = (f as Error).message;
    }
    zu(alias).laufend--;
    if (r) lerne(alias, s, r, tokens);
    const ein = r?.ein ?? tokens, aus = r?.aus ?? schaetze(r?.inhalt ?? ""), status = !r ? "5xx" : r.status === 429 ? "429" : r.status >= 500 ? "5xx" : r.status >= 400 ? ([401, 402, 403, 404].includes(r.status) ? "auth" : "ungueltig") : !r.inhalt.trim() ? "leer" : undefined;
    const taugt = status === undefined && (() => { try { return GUELTIG[z]?.(r?.inhalt ?? "") ?? true; } catch { return false; } })();
    modellaufrufSchreiben(db, { ...zeile, tokens_ein: ein, tokens_aus: aus, latenz_ms: Date.now() - start, status: status ?? (taugt ? "ok" : "ungueltig"), fehler: fehler || (status && r ? r.text : undefined), gegenwert_cent: taugt ? gegenwert(ein, aus) : 0 });
    if (taugt && r) return { text: r.inhalt, alias, modell: s.modell };
    von = alias;
  }
  modellaufrufSchreiben(db, { zweck: a.zweck, anbieter: "kette", modell: "-", alias: "-", tokens_ein: 0, tokens_aus: 0, latenz_ms: Date.now() - t0, wartezeit_ms: 0, status: "keine", rueckfall_von: von, wer: a.wer });
  throw new Error("keine freie Stelle hat geantwortet");
}

export const ueberVerteiler = (db: Register, haiku: Haiku) => async (system: string, text: string, zweck = "nachlese"): Promise<string> => {
  if (freiErlaubt(db, zweck)) {
    const r = await frei(db, { zweck, system, text }).catch(() => undefined);
    if (r) return r.text;
  }
  const start = Date.now(), antwort = await haiku(system, text);
  modellaufrufSchreiben(db, { zweck, anbieter: "claude", modell: regelText("modell_haiku"), alias: "haiku", tokens_ein: schaetze(system + text), tokens_aus: schaetze(antwort), latenz_ms: Date.now() - start, wartezeit_ms: 0, status: "ok", rueckfall_von: freiErlaubt(db, zweck) ? "kette" : "schalter" });
  return antwort;
};

export async function modellMethode(db: Register, p: Record<string, unknown>, haiku: Haiku): Promise<{ text: string; modell: string }> {
  const ordner = resolve(regelText("frei_ordner")), pfad = p.datei ? resolve(String(p.datei)) : "";
  if (pfad && !pfad.startsWith(`${ordner}/`)) throw new Error("Datei nur aus dem Ordner der freien Modelle");
  const daten = pfad ? readFileSync(pfad, "utf8") : String(p.text ?? ""), aufgabe = String(p.frage ?? "Fasse zusammen."), stueck = regelZahl("frei_stueck_zeichen");
  const teile = Array.from({ length: Math.max(1, Math.ceil(daten.length / stueck)) }, (_, i) => daten.slice(i * stueck, (i + 1) * stueck));
  const eins = (system: string, text: string): Promise<Ergebnis> => frei(db, { zweck: "orchestrator", system, text, kette: p.kette ? String(p.kette).split(",") : undefined, max_aus: regelZahl("frei_max_aus_orchestrator") })
    .catch(async (f: Error) => ({ text: await haiku(system, text), alias: "haiku", modell: `${regelText("modell_haiku")} (${f.message})` }));
  const system = "Du liest Material für den Orchestrator eines Entwicklungsteams und antwortest knapp, sachlich und auf Deutsch. Nenne nur, was im Material steht; erfinde keine Zahlen, Namen oder Pfade. Fehlt etwas, sag es.";
  const r = teile.length === 1 ? await eins(system, `Aufgabe: ${aufgabe}\n\nMaterial:\n${daten}`)
    : await eins(system, `Aufgabe: ${aufgabe}\n\nTeilantworten zu ${teile.length} Teilen des Materials:\n${(await Promise.all(teile.map((t, i) => eins(system, `Aufgabe (nur Teil ${i + 1} von ${teile.length}): ${aufgabe}\n\nMaterial:\n${t}`)))).map((x, i) => `Teil ${i + 1}: ${x.text}`).join("\n\n")}\n\nFasse zu einer Antwort zusammen.`);
  return { text: r.text, modell: r.modell };
}
