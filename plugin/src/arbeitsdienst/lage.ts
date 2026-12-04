import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { auftraege, offeneFrage, uhr, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, auftragSetzen, befund, frageStellen, uebergang, wertSetzen } from "../register/schreiben.ts";
import { EINHEIT_MS, regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";
import { mandat, mitarbeiter, type Mandat } from "../team.ts";
import { bahnenStand, titelKurz, type Bahn } from "./bahnen.ts";

type Pr = { nr: number; titel: string; um: number };
type Github = { zeit: number; ziel: { nr: number; erstellt: number; zu: number | null }[]; gemergt: Pr[]; offen: Pr[]; master: string };
type Holer = (args: string[]) => Promise<string>;
type Schnapp = { zeit: number; bahnen: Record<string, { z: string; g: string; t?: string }>; gemergt: number[]; offen: number[]; titel: Record<number, string>; master: string; ziel: number | null };
type Gesehen = { sitzung: string; stand: Schnapp; vorher?: Schnapp };
type Hinweis = [text: string, art: "sofort" | "merge" | "info"];

const OFFEN = ["geparkt", "bereit", "laeuft", "wartet"], WORT: Record<string, string> = { laeuft: "läuft", halt: "Halt", vergessen: "vergessen", fertig: "fertig", wartet: "wartet auf einen Platz" };
const MESSUNG = /^Messung: (\w+) <= (\d+)/;

const ghAufruf: Holer = async (a) => (await promisify(execFile)("gh", a, { encoding: "utf8", timeout: regelMs("lage_gh_s") })).stdout;
const uhrzeit = (t: number): string => new Date(t).toLocaleTimeString("de-DE", { timeZone: "Europe/Berlin", hour: "2-digit", minute: "2-digit" });
const berlin = (t: number): string => `${new Date(t).toLocaleDateString("de-DE", { timeZone: "Europe/Berlin", weekday: "long", day: "2-digit", month: "2-digit", year: "numeric" })}, ${uhrzeit(t)} Uhr`;
const zahl = (n: number): string => n.toFixed(1).replace(".", ",");

function dauer(ms: number): string {
  const h = Math.floor(ms / EINHEIT_MS.h), t = Math.floor(ms / EINHEIT_MS.tage), min = Math.floor((ms % EINHEIT_MS.h) / EINHEIT_MS.min);
  return t ? `${t} Tagen ${Math.floor((ms % EINHEIT_MS.tage) / EINHEIT_MS.h)} Std` : h ? `${h} Std ${min} Min` : `${min} Min`;
}

export const altHinweis = (zeit: number, jetzt: number): string => jetzt - zeit > regelMs("lage_alt_h") ? ` (ALT, vor ${dauer(jetzt - zeit)}; kein Fakt, prüfe es neu)` : "";

async function githubLesen(holer: Holer, jetzt: number): Promise<Github> {
  const repo = regelText("github_repo"), j = async (...a: string[]) => JSON.parse(await holer(a)), zeit = (t: string | null) => (t ? Date.parse(t) : null);
  const [ziel, gemergt, offen, pruefungen] = await Promise.all([
    Promise.all(regelListe("ziel_labels").map((l) => j("issue", "list", "-R", repo, "--state", "all", "--label", l, "--limit", "500", "--json", "number,createdAt,closedAt"))),
    j("pr", "list", "-R", repo, "--state", "merged", "--limit", "30", "--json", "number,title,mergedAt"), j("pr", "list", "-R", repo, "--state", "open", "--limit", "100", "--json", "number,title,createdAt"),
    j("api", `repos/${repo}/commits/${regelText("github_hauptzweig")}/check-runs`, "--jq", "[.check_runs[].conclusion]"),
  ]);
  const issues = new Map((ziel.flat() as { number: number; createdAt: string; closedAt: string | null }[]).map((i) => [i.number, { nr: i.number, erstellt: Date.parse(i.createdAt), zu: zeit(i.closedAt) }]));
  const stand = pruefungen as (string | null)[];
  return { zeit: jetzt, ziel: [...issues.values()], gemergt: gemergt.map((p: { number: number; title: string; mergedAt: string }) => ({ nr: p.number, titel: p.title, um: Date.parse(p.mergedAt) })),
    offen: offen.map((p: { number: number; title: string; createdAt: string }) => ({ nr: p.number, titel: p.title, um: Date.parse(p.createdAt) })), master: stand.some((c) => c === "failure" || c === "timed_out") ? "rot" : stand.includes(null) ? "laeuft" : "gruen" };
}

const holeGithub = (db: Register): Github | null => JSON.parse(wert(db, "lage:github")?.wert ?? "null");
const offenAm = (g: Github, t: number): number => g.ziel.filter((i) => i.erstellt <= t && (i.zu === null || i.zu > t)).length;

function schnapp(g: Github | null, bahnen: Bahn[], jetzt: number): Schnapp {
  return { zeit: jetzt, bahnen: Object.fromEntries(bahnen.map((b) => [b.issue, { z: b.zustand, g: b.grund, t: b.titel }])), gemergt: g?.gemergt.map((p) => p.nr) ?? [], offen: g?.offen.map((p) => p.nr) ?? [],
    titel: Object.fromEntries([...(g?.gemergt ?? []), ...(g?.offen ?? [])].map((p) => [p.nr, titelKurz(p.titel)])), master: g?.master ?? "unbekannt", ziel: g ? offenAm(g, jetzt) : null };
}

const lesenSchnapp = (db: Register, jetzt: number): Schnapp => schnapp(holeGithub(db), (JSON.parse(wert(db, "bahnen:stand")?.wert ?? "{}").bahnen ?? []) as Bahn[], jetzt);

function diff(a: Schnapp, n: Schnapp): Hinweis[] {
  const pr = (x: number) => `PR ${x}${n.titel[x] ? ` „${n.titel[x]}“` : ""}`;
  return [
    ...Object.entries(n.bahnen).filter(([i, b]) => a.bahnen[i]?.z !== b.z).map(([i, b]): Hinweis => [`Kette ${i}${b.t ? ` „${b.t}“` : ""}: ${a.bahnen[i] ? WORT[a.bahnen[i].z] : "neu"} → ${WORT[b.z]}${b.g ? ` (${b.g})` : ""}`, ["halt", "vergessen", "fertig"].includes(b.z) ? "sofort" : "info"]),
    ...Object.keys(a.bahnen).filter((i) => !n.bahnen[i]).map((i): Hinweis => [`Kette ${i}: nicht mehr in den Bahnen (abgelegt oder alt)`, "info"]),
    ...n.gemergt.filter((x) => !a.gemergt.includes(x)).map((x): Hinweis => [`${pr(x)} gemergt`, "merge"]),
    ...n.offen.filter((x) => !a.offen.includes(x) && !a.gemergt.includes(x)).map((x): Hinweis => [`${pr(x)} neu geöffnet`, "info"]),
    ...(a.master !== n.master ? [[`Hauptzweig: ${a.master} → ${n.master}`, n.master === "rot" ? "sofort" : "info"] as Hinweis] : []),
    ...(a.ziel !== null && n.ziel !== null && a.ziel !== n.ziel ? [[`Offene Pakete: ${a.ziel} → ${n.ziel}`, "info"] as Hinweis] : []),
  ];
}

function seitLetztem(db: Register, wer: string, sitzung: string, neu: Schnapp, jetzt: number): string {
  const k = `lage:gesehen:${wer}`, g: Gesehen | null = JSON.parse(wert(db, k)?.wert ?? "null"), gleich = !!g && g.sitzung === sitzung && jetzt - g.stand.zeit < regelMs("lage_gesehen_min");
  if (!gleich) wertSetzen(db, k, JSON.stringify({ sitzung, stand: neu, vorher: g?.stand } satisfies Gesehen), wer);
  const basis = gleich ? g.vorher ?? g.stand : g?.stand;
  if (!basis) return "Seit deinem letzten Blick: Es gibt noch keinen Vergleichsstand, das ist die erste Lage.";
  const d = diff(basis, neu);
  return `Seit deinem letzten Blick (vor ${dauer(jetzt - basis.zeit)}):${d.length ? "" : " nichts hat sich bewegt."}${d.map(([t]) => `\n- ${t}`).join("")}`;
}

function zielZeilen(z: NonNullable<Mandat["dauerziel"]>, g: Github | null, jetzt: number): string[] {
  const bis = Date.parse(`${z.bis}T23:59:59`), rest = (bis - jetzt) / EINHEIT_MS.tage, kopf = `Dauerziel (der Code misst, nicht du): ${z.satz}, bis ${new Date(bis).toLocaleDateString("de-DE", { timeZone: "Europe/Berlin" })}.`;
  if (!g || z.messung !== "pakete") return [kopf, "Messung fehlt (ALT): prüfe die Pakete selbst."];
  const n = offenAm(g, jetzt), tage = regelZahl("lage_trend_tage"), n1 = offenAm(g, jetzt - EINHEIT_MS.tage), nT = offenAm(g, jetzt - tage * EINHEIT_MS.tage), tempo = (nT - n) / tage, noetig = rest > 0 ? n / rest : Infinity;
  return [kopf, `Gemessen um ${uhrzeit(g.zeit)}${altHinweis(g.zeit, jetzt)}: ${n} offene Pakete (vor 24 Std ${n1}, vor ${tage} Tagen ${nT}). Nötig ${n ? zahl(noetig * tage) : "0"} je Woche, geschafft ${zahl(tempo * tage)} je Woche: ${n === 0 ? "erreicht" : rest <= 0 ? "Frist vorbei" : tempo >= noetig ? "im Plan" : "dahinter"}.`];
}

export function lageKopf(db: Register, wer: string, sitzung: string, jetzt: number): string {
  const z = mandat(wer).dauerziel, g = holeGithub(db), zeilen = [`Jetzt: ${berlin(jetzt)} (Berlin). Was älter als ${regelText("lage_alt_h")} Stunden ist, ist als alt markiert und kein Fakt.`, ...(z ? zielZeilen(z, g, jetzt) : [])];
  if (wer !== regelText("bahnen_von")) return zeilen.join("\n");
  const s = JSON.parse(wert(db, "bahnen:stand")?.wert ?? '{"bahnen":[]}') as { plaetze?: string; bahnen: Bahn[] }, neu = lesenSchnapp(db, jetzt);
  zeilen.push(`Bahnen${s.plaetze ? ` (${s.plaetze})` : ""}, Stand ${g ? uhrzeit(g.zeit) + altHinweis(g.zeit, jetzt) : "unbekannt (ALT)"}:`, ...(s.bahnen.some((b) => b.zustand !== "fertig") ? s.bahnen.filter((b) => b.zustand !== "fertig").slice(0, regelZahl("lage_zeilen")).map((b) => `- Kette ${b.issue}${b.titel ? ` „${b.titel}“` : ""}: ${WORT[b.zustand]}${["halt", "vergessen", "wartet"].includes(b.zustand) ? ` seit ${dauer(jetzt - b.seit)}` : ""}${b.zustand === "laeuft" ? `, Phase ${b.phase}` : ""}${b.grund && b.grund !== b.phase ? ` (${b.grund})` : ""}`) : ["- keine offene Kette"]), `- ${s.bahnen.filter((b) => b.zustand === "fertig").length} Ketten fertig`);
  if (g) zeilen.push(`Hauptzweig: ${{ gruen: "grün", rot: "ROT", laeuft: "Prüfung läuft" }[g.master] ?? g.master}. Offene PRs: ${g.offen.length}. Zuletzt gemergt: ${g.gemergt.slice(0, 3).map((p) => `${p.nr} (vor ${dauer(jetzt - p.um)})`).join(", ") || "nichts"}.`);
  return [...zeilen, seitLetztem(db, wer, sitzung, neu, jetzt)].join("\n");
}

export function messungFehlt(db: Register, abnahme: string, jetzt: number): string | undefined {
  const m = MESSUNG.exec(abnahme);
  if (!m) return undefined;
  const g = holeGithub(db), n = m[1] === "pakete" && g && jetzt - g.zeit <= regelMs("lage_alt_h") ? offenAm(g, jetzt) : undefined;
  return n !== undefined && n <= Number(m[2]) ? undefined : `Fertig ist, was der Code misst, nicht was du schreibst: ${n === undefined ? "die Messung fehlt oder ist älter als 24 Stunden" : `${m[1]} steht bei ${n}, verlangt ist höchstens ${m[2]}`}. Arbeite weiter; der Code schließt den Auftrag, sobald die Messung stimmt.`;
}

const dauerauftrag = (db: Register, wer: string): Zeile | undefined => auftraege(db, OFFEN).find((a) => a.verantwortlich === wer && a.arbeitsart === "ziel");

function weckeBesitzer(db: Register, wer: string, text: string, jetzt: number): boolean {
  const a = dauerauftrag(db, wer);
  if (!a || !["wartet", "bereit"].includes(String(a.zustand))) return false;
  befund(db, { art: "ereignis", auftrag_id: String(a.id), satz: text });
  if (a.zustand === "wartet") uebergang(db, "auftrag", String(a.id), "bereit", "ereignis", { naechster_anlass: jetzt });
  else auftragSetzen(db, String(a.id), { naechster_anlass: jetzt, anlass: "ereignis" }, "Ereignis weckt.");
  return true;
}

function dauerziele(db: Register, g: Github | null, jetzt: number): void {
  for (const a of auftraege(db, OFFEN).filter((x) => x.arbeitsart === "bahnen")) uebergang(db, "auftrag", String(a.id), "verworfen", "ersetzt durch Ereignisse");
  for (const wer of mitarbeiter()) {
    const z = mandat(wer).dauerziel, a = dauerauftrag(db, wer);
    if (!z || !g) continue;
    if (!a && offenAm(g, jetzt) > 0) auftragAnlegen(db, { art: "eigener", quelle: "eigene_idee", wortlaut: `${z.satz}, bis ${z.bis}. Der Code misst die Zahl und zeigt sie oben in jedem Lauf. Zieh jedes Mal den größten Hebel: Kette starten oder neu starten, Paket neu schneiden, PR schieben, Hänger übergeben.`,
      wortlaut_quelle: `dauerziel:${wer}`, titel: `Dauerziel: ${z.satz}`.slice(0, regelZahl("titel_zeichen")), ziel: `${z.satz}, bis ${z.bis}`, abnahme: `Messung: ${z.messung} <= 0`, abnahme_durch: "beleg", verantwortlich: wer, auftraggeber: wer, bereich: mandat(wer).bereich[0], arbeitsart: "ziel", naechster_anlass: jetzt });
    else if (a && !messungFehlt(db, String(a.abnahme), jetzt) && !["laeuft", "wartet_auf_abnahme"].includes(String(a.zustand))) {
      if (a.zustand === "wartet") uebergang(db, "auftrag", String(a.id), "geparkt", "messung");
      uebergang(db, "auftrag", String(a.id), "erledigt", "messung");
    }
  }
}

function eskalieren(db: Register, bahnen: Bahn[], jetzt: number): void {
  const wer = regelText("bahnen_von"), a = dauerauftrag(db, wer);
  if (!a) return;
  for (const b of bahnen.filter((x) => ["halt", "vergessen"].includes(x.zustand))) {
    const k = `lage:eskaliert:${b.issue}:${b.seit}`, stufe = Number(wert(db, k)?.wert ?? 0), alter = jetzt - b.seit, an = regelText("bausystem"), titel = b.titel ?? `Kette ${b.issue}`;
    if (stufe < 1 && alter >= regelMs("lage_kollege_min")) {
      auftragAnlegen(db, { art: "unterauftrag", quelle: "kollege", eltern_id: String(a.id), wortlaut: `Bausystem: Kette ${b.issue} „${titel}“ steht seit ${dauer(alter)}, Produkt kam nicht weiter. Beleg: ${b.grund || "ohne Grund"}. Finde die Ursache und löse sie.`, wortlaut_quelle: k,
        titel: `Kette ${b.issue} steht`, ziel: "Die Kette läuft wieder oder ist begründet abgelegt", abnahme: "Kette läuft oder ist abgelegt, mit Beleg", abnahme_durch: "beleg", verantwortlich: an, auftraggeber: wer, bereich: mandat(an).bereich[0], arbeitsart: "bauen" });
      wertSetzen(db, k, "1", "lage");
    } else if (stufe < 2 && alter >= regelMs("lage_antonio_h") && !offeneFrage(db, String(a.id))) {
      frageStellen(db, { auftrag_id: String(a.id), von: wer, text: `Die Kette „${titel}“ steht seit ${dauer(alter)}. Ablegen?`, was_passiert_ist: `Produkt und Engineering kamen nicht weiter: ${b.grund || "ohne Grund"}.`, wenn_nichts: "Sie bleibt stehen.", empfehlung: "Ablegen, wenn der Inhalt schon anderswo steckt.", art: "ja_nein",
        optionen: [{ wert: "ja", text: "Ablegen", folge: "Produkt legt die Kette ab." }, { wert: "nein", text: "Weiter versuchen", folge: "Produkt versucht es weiter." }] });
      wertSetzen(db, k, "2", "lage");
    }
  }
}

export async function lageJob(db: Register, holer: Holer = ghAufruf, ordner?: string, macOrdner?: string, holeTitel?: (n: string) => string, voll?: boolean): Promise<void> {
  const jetzt = uhr.jetzt(), bahnen = bahnenStand(db, ordner, macOrdner, holeTitel, voll) ?? [], g = await githubLesen(holer, jetzt).catch(() => holeGithub(db)), alt = holeGithub(db);
  if (g && (!alt || g.zeit - alt.zeit >= regelMs("lage_schreiben_min") || JSON.stringify({ ...g, zeit: 0 }) !== JSON.stringify({ ...alt, zeit: 0 }))) wertSetzen(db, "lage:github", JSON.stringify(g), "lage");
  dauerziele(db, g, jetzt); eskalieren(db, bahnen, jetzt);
  const neu = schnapp(g, bahnen, jetzt), gemeldet: Schnapp | null = JSON.parse(wert(db, "lage:gemeldet")?.wert ?? "null"), speichern = () => wertSetzen(db, "lage:gemeldet", JSON.stringify(neu), "lage");
  if (!gemeldet) return void speichern();
  const d = diff(gemeldet, neu), sofort = d.some(([, art]) => art === "sofort"), merge = d.some(([, art]) => art === "merge") && jetzt - Number(wert(db, "lage:geweckt")?.wert ?? 0) >= regelMs("lage_merge_min");
  if (sofort || merge) {
    if (weckeBesitzer(db, regelText("bahnen_von"), d.map(([t]) => t).join("\n"), jetzt)) { wertSetzen(db, "lage:geweckt", String(jetzt), "lage"); speichern(); }
  } else if (d.length && !d.some(([, art]) => art === "merge")) speichern();
}
