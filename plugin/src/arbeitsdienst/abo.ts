import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { aktiveLaeufe, auftraege, hole, offeneFrage, tokensJeAbo, uhr, wert, werte } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { frageStellen, uebergang, wertSetzen } from "../register/schreiben.ts";
import { msAusSekunden, regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";
import { wochenbeginn } from "./kosten.ts";

const LIMIT = /limit\b.{0,40}?resets (?:([A-Z][a-z]{2} \d{1,2}), )?(\d{1,2})(?::(\d\d))?\s*(am|pm)/i, OHNE_ZEIT = /hit your (?:\w+ )?limit|usage limit|rate_limit_error/i, ZUGANG = /authentication_error|invalid (?:api key|bearer token|x-api-key)|oauth token (?:has )?(?:expired|been revoked)|not logged in|please run \/login|invalid_grant/i;
const pause = (db: Register, abo: string) => Number(wert(db, `abo_pause:${abo}`)?.gueltig_bis ?? 0), konto = (abo: string) => regelListe("abo_konten").indexOf(abo) + 1, lies = (f: string): string => { try { return readFileSync(f, "utf8"); } catch { return ""; } };
const sperre = (db: Register, a: string, wer: string): number => Math.max(pause(db, a), wer ? Math.max(pause(db, `${a}:${wer}`), pause(db, `eigen:${wer}`)) : 0);
const zeit = (t: number) => new Date(t).toLocaleString("de-DE", { weekday: "short", day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" });
let kettenGelesen = 0;

export function aboReihenfolge(db: Register, jetzt: number, probe = false, wer = ""): string[] {
  const verbraucht = tokensJeAbo(db, wochenbeginn(jetzt)), alle = regelListe("abos"), p = (a: string) => sperre(db, a, wer), rest = (abo: string) => Number(wert(db, `abo_limit:${abo}`)?.wert ?? regelZahl("abo_limit_start_tokens")) - (verbraucht.get(abo) ?? 0);
  const frei = alle.filter((a) => p(a) <= jetzt).sort((a, b) => rest(b) - rest(a)), naechste = alle.filter((a) => Number(wert(db, `abo_probe:${a}${wer && `:${wer}`}`)?.wert ?? 0) + regelMs("abo_pruefen_h") <= jetzt).sort((a, b) => p(a) - p(b))[0];
  return frei.length || !probe || !naechste ? frei : (wertSetzen(db, `abo_probe:${naechste}${wer && `:${wer}`}`, String(jetzt), "arbeitsdienst"), [naechste]);
}

export function aboFehler(db: Register, abo: string, text: string, jetzt: number, wer = ""): string | undefined {
  const m = LIMIT.exec(text), art = m || OHNE_ZEIT.test(text) ? "am Limit" : ZUGANG.test(text) ? "ohne gültige Anmeldung" : undefined, t = new Date(m?.[1] ? `${m[1]} ${new Date(jetzt).getFullYear()}` : jetzt);
  if (!art || !abo) return undefined;
  if (m) t.setHours((Number(m[2]) % 12) + (m[4].toLowerCase() === "pm" ? 12 : 0), Number(m[3] ?? 0), 0, 0);
  if (m && t.getTime() <= jetzt) m[1] ? t.setFullYear(t.getFullYear() + 1) : t.setDate(t.getDate() + 1);
  const bis = m ? t.getTime() : jetzt + regelMs("abo_pruefen_h"), andere = [...werte(db, `abo_pause:${abo}:`)].some(([k, v]) => k !== `abo_pause:${abo}:${wer}` && v !== "frei" && Number(wert(db, k)?.gueltig_bis ?? 0) > jetzt);
  const echt = m && wer ? regelListe("abos").find((a) => a !== abo && pause(db, a) > jetzt && pause(db, a) === bis) : undefined;
  if (echt) return (wertSetzen(db, `abo_pause:eigen:${wer}`, `Konto ${konto(echt)} am Limit`, "arbeitsdienst", bis), `Konto ${konto(echt)} am Limit`);
  for (const k of [...(wer ? [`${abo}:${wer}`] : []), ...(!wer || andere ? [abo] : [])]) { wertSetzen(db, `abo_pause:${k}`, art, "arbeitsdienst", bis); wertSetzen(db, `abo_probe:${k}`, String(jetzt), "arbeitsdienst"); }
  return (aboStand(db, uhr.jetzt()), `Konto ${konto(abo)} ${art}`);
}

export const aboFrei = (db: Register, abo: string, jetzt: number, wer: string): void => void [`${abo}:${wer}`, abo, `eigen:${wer}`].filter((k) => pause(db, k) > jetzt).map((k) => (wertSetzen(db, `abo_pause:${k}`, "frei", "arbeitsdienst", jetzt), aboStand(db, jetzt)));

export const aboHalt = (db: Register, jetzt: number, wer: string, bis = Math.min(...regelListe("abos").map((a) => sperre(db, a, wer)))): string =>
  aboStand(db, jetzt) || (bis > jetzt && !aboReihenfolge(db, jetzt, false, wer).length ? (pause(db, `eigen:${wer}`) > jetzt ? `${wert(db, `abo_pause:eigen:${wer}`)?.wert} bis ${zeit(bis)} (eigene Konto-Reihenfolge)` : `alle Konten am Limit bis ${zeit(bis)}`) : "");

export function aboStand(db: Register, jetzt: number): string {
  for (const a of regelListe("abos")) for (const [k, v] of werte(db, `abo_pause:${a}:`)) {
    const bis = pause(db, k.slice("abo_pause:".length)), echt = regelListe("abos").find((b) => b !== a && pause(db, b) > jetzt && pause(db, b) === bis);
    if (v !== "frei" && bis > jetzt && pause(db, a) <= jetzt && echt) (wertSetzen(db, k, "frei", "arbeitsdienst", jetzt), wertSetzen(db, `abo_pause:eigen:${k.slice(`abo_pause:${a}:`.length)}`, `Konto ${konto(echt)} am Limit`, "arbeitsdienst", bis));
  }
  const voll = regelListe("abos").filter((a) => pause(db, a) > jetzt).sort((a, b) => pause(db, a) - pause(db, b)), frei = aboReihenfolge(db, jetzt), bis = pause(db, voll[0] ?? ""), grund = (a: string) => `Konto ${konto(a)} ${wert(db, `abo_pause:${a}`)?.wert === "ohne gültige Anmeldung" ? "ohne gültige Anmeldung" : "am Limit"} bis ${zeit(pause(db, a))}`;
  const pruefbar = voll.some((a) => Number(wert(db, `abo_probe:${a}`)?.wert ?? 0) + regelMs("abo_pruefen_h") <= jetzt) || aktiveLaeufe(db).some((l) => voll.includes(String(l.abo))), halt = frei.length || pruefbar ? "" : `alle Konten am Limit bis ${zeit(bis)}`, satz = !voll.length ? "" : frei.length ? `${regelListe("abos").sort((x, y) => konto(x) - konto(y)).map((a) => (voll.includes(a) ? grund(a) : `Konto ${konto(a)} frei`)).join(", ")}; Läufe und Ketten nutzen Konto ${frei.map(konto).join(", ")}.` : `Alle Claude-Konten sind am Limit (${voll.map(grund).join(", ")}). Die Mitarbeiter machen ab ${zeit(bis)} von selbst weiter.`;
  if ((wert(db, "hinweis:abos")?.wert ?? "") !== satz) wertSetzen(db, "hinweis:abos", satz, "arbeitsdienst", voll.length ? pause(db, voll.at(-1) ?? "") : undefined);
  const datei = regelText("konto_wahl_datei"), wahl = `bestes=${konto(frei[0] ?? voll[0])}\nmeiden=${voll.map(konto).join(" ")}\n`, gemeldet = wert(db, "abos:gemeldet")?.wert ?? "", s = regelText("dauerauftraege_von");
  if (existsSync(dirname(datei)) && !lies(datei).endsWith(wahl)) writeFileSync(datei, `# Seneca ${new Date(jetzt).toISOString()}: aus den echten Fehlern der Läufe und Ketten\n${wahl}`);
  const an = auftraege(db, ["bereit"]).sort((x, y) => Number(y.verantwortlich === s) - Number(x.verantwortlich === s)).find((x) => !offeneFrage(db, String(x.id)));
  if (halt && !gemeldet && an) wertSetzen(db, "abos:gemeldet", frageStellen(db, { auftrag_id: String(an.id), von: s, art: "mitteilung", text: `Alle Claude-Konten sind am Limit, ab ${zeit(bis)} arbeiten die Mitarbeiter von selbst weiter.`, was_passiert_ist: satz, wenn_nichts: "Die Läufe starten von selbst, sobald ein Konto frei ist.", empfehlung: "Nichts tun.", optionen: [{ wert: "gut", text: "Gut", folge: "Seneca meldet sich wieder, wenn ein Konto frei ist." }] }), "arbeitsdienst");
  if (!halt && gemeldet) { if (hole(db, "frage", gemeldet).zustand === "offen") uebergang(db, "frage", gemeldet, "zurueckgezogen", "abo_frei", { grund: "Ein Konto ist wieder frei." }); wertSetzen(db, "abos:gemeldet", "", "arbeitsdienst"); }
  return halt;
}

export function kontenJob(db: Register, ordner = regelText("bahnen_ordner")): void {
  const jetzt = uhr.jetzt(), seit = kettenGelesen || jetzt - regelMs("abo_pruefen_h"), neu = (d: string, x: string) => /^paket-\d+$/.test(x) && existsSync(join(d, x, "verbrauch.jsonl")) && statSync(join(d, x, "verbrauch.jsonl")).mtimeMs > seit;
  for (const d of [ordner, join(regelText("bahnen_mac_ordner"), "mac-ketten")].filter(existsSync)) for (const n of readdirSync(d).filter((x) => neu(d, x))) for (const z of lies(join(d, n, "verbrauch.jsonl")).split("\n").filter((x) => x.includes('"limit":true'))) {
    const e = ((): { sitzung?: string; konto?: string; ende?: number } => { try { return JSON.parse(z); } catch { return {}; } })(), um = msAusSekunden(Number(e.ende ?? 0));
    if (um > seit) aboFehler(db, regelListe("abo_konten")[Number(e.konto) - 1] ?? "", [".json", ".err"].map((x) => lies(join(d, n, `${e.sitzung}${x}`))).join(" "), um);
  }
  aboStand(db, (kettenGelesen = jetzt));
}

export const aboGesetzt = (r: { code: number | null; stderr: string } | undefined): void => { if (r && r.code !== 0 && !/persisted and updated the active Gateway/.test(r.stderr)) throw new Error(`Abo-Reihenfolge nicht gesetzt: ${r.stderr.slice(0, 200)}`); };
