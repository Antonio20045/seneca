import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { auftraege, uhr, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, auftragSetzen, befund, uebergang, wertSetzen } from "../register/schreiben.ts";
import { klartext, regelMs, regelText, regelZahl } from "../regeln.ts";
import { mandat } from "../team.ts";

type Bahn = { issue: string; ort: "Server" | "Mac"; zustand: "laeuft" | "halt" | "vergessen" | "fertig" | "wartet"; phase: string; grund: string; seit: number; schluessel: string; titel?: string; auf?: string; gemergt?: { pr: string; um: number }[] };

const lies = (d: string, f: string): string => { try { return readFileSync(join(d, f), "utf8").trim(); } catch { return ""; } };
const zeit = (d: string, f: string): number => { try { return statSync(join(d, f)).mtimeMs; } catch { return 0; } };
const lebt = (pid: number): boolean => { try { return process.kill(pid, 0); } catch (e) { return (e as NodeJS.ErrnoException).code === "EPERM"; } };

export function macLaeuft(macOrdner: string, jetzt: number): string[] | null {
  const alt = jetzt - zeit(macOrdner, "mac-prozesse.txt");
  return alt > regelMs("bahnen_mac_min") ? null : [...lies(macOrdner, "mac-prozesse.txt").matchAll(/paket\.sh (\d+)/g)].map((m) => m[1]);
}

export const titelKurz = (t: string): string => { const k = klartext(t.replace(/^\s*[A-Z][A-Z0-9-]*(\s+[A-Z]\d+)?\s*:\s*/, "")), w = k.length > 60 ? k.slice(0, 60).replace(/\s+\S*$/, "") + " …" : k; return w.charAt(0).toUpperCase() + w.slice(1); };
const ghTitel = (issue: string): string => { try { return execFileSync("gh", ["issue", "view", issue, "-R", "sundartha/hermes", "--json", "title", "-q", ".title"], { encoding: "utf8", timeout: 8000 }).trim(); } catch { return ""; } };

export function bahnen(ordner: string, jetzt: number, macOrdner: string, mac: string[] | null): Bahn[] {
  const schlange = lies(ordner, "paket-warteschlange.txt").split("\n").map((z) => z.split(" ")[0]);
  return readdirSync(ordner).filter((n) => /^paket-\d+$/.test(n)).flatMap((n): Bahn[] => {
    const s = join(ordner, n), m = join(macOrdner, "mac-ketten", n), issue = n.slice(6);
    const aufMac = zeit(m, "phase") > zeit(s, "phase") || (zeit(s, "auf-mac.txt") > 0 && zeit(s, "auf-mac.txt") >= zeit(s, "phase")), d = zeit(m, "phase") > zeit(s, "phase") ? m : s, seit = zeit(d, "phase");
    let p: { phase?: string; pid?: number; wartet_auf?: string };
    try { p = JSON.parse(lies(d, "phase")); } catch { return []; }
    if (!p.phase) return [];
    const ort = aufMac ? "Mac" : "Server", titel = lies(s, "titel.txt") ? titelKurz(lies(s, "titel.txt")) : undefined, auf = p.phase === "wartet-pr" ? p.wartet_auf : undefined, gemergt = lies(s, "gemergt.txt").split("\n").map((z) => z.split(" ")).filter(([pr, t]) => /^\d+$/.test(pr) && t).map(([pr, t]) => ({ pr, um: Date.parse(t) })),
      bahn = (zustand: Bahn["zustand"], grund: string): Bahn[] => [{ issue, ort, zustand, phase: String(p.phase), grund, seit, schluessel: `${issue}:${p.phase}:${grund}`, titel, auf, ...(gemergt.length && { gemergt }) }];
    if (aufMac ? mac?.includes(issue) : p.pid && lebt(p.pid)) return bahn("laeuft", String(p.phase));
    if (jetzt - seit > regelMs("bahnen_alt_tage") || zeit(s, "abgelegt.txt") >= seit) return [];
    if (p.phase === "fertig") return bahn("fertig", "");
    if (p.phase === "wartet-platz") return schlange.includes(issue) || aufMac ? bahn("wartet", "wartet auf einen Platz") : bahn("vergessen", "wartet auf einen Platz, steht aber nicht in der Warteschlange");
    if (p.phase === "halt") return bahn("halt", klartext(lies(d, "halt.txt").split("\n").at(-1) ?? "").slice(0, 200) || "ohne Grund");
    return bahn("halt", `Kette ist in der Phase ${p.phase} stehen geblieben`);
  });
}

const OFFEN = ["geparkt", "bereit", "laeuft", "wartet"];
const WORTLAUT = "Führe die Hermes-Bahnen: Liest du hier eine hängende oder beendete Kette, lies ihren Halt-Grund (~/bin/paket-start zeigt den Stand, Log in ~/.openclaw/seneca/ketten/paket-<Nr>). Behebbares behebst du selbst: Plan im Issue nachschärfen oder das Paket neu schneiden, dann ~/bin/paket-start <Nr> neu starten. Alte Halts aus der Workboard-Zeit (Aufgabenkarte nicht bestätigt) setzt du einfach neu auf. Ist ein Paket erledigt oder steckt sein Inhalt schon in einem anderen PR, legst du die Bahn mit ~/bin/paket-start --ablegen <Nr> <Grund> ab. Danach startest du das nächste freie Paket, bis die Plätze voll sind; ein Paket ohne Antonios Freigabe hält der Ausgang an und fragt ihn selbst. Nur was Antonio entscheiden muss (Geld, Live, Zugang, Richtung), fragst du ihn kurz und in Alltagssprache. Ist nichts zu entscheiden, schreib mit ergebnis weiter fort und rechne keine Uhrzeit aus: Seneca weckt dich erst bei der nächsten Änderung an den Bahnen.";

function wecke(db: Register, wer: string, text: string, jetzt: number): boolean {
  const a = auftraege(db, OFFEN).find((x) => x.verantwortlich === wer && x.arbeitsart === "bahnen");
  if (a && !["wartet", "bereit"].includes(String(a.zustand))) return false;
  const id = a ? String(a.id) : auftragAnlegen(db, {
    art: "eigener", quelle: "eigene_idee", wortlaut: WORTLAUT, wortlaut_quelle: "bahnen", titel: "Hermes-Bahnen führen", ziel: "Alle Hermes-Pakete laufen, halten mit Grund oder sind abgelegt; die Plätze sind voll, solange Pakete offen sind.",
    abnahme: "Stand der Bahnen mit Beleg", abnahme_durch: "beleg", verantwortlich: wer, auftraggeber: wer, bereich: mandat(wer).bereich[0], arbeitsart: "bahnen", naechster_anlass: jetzt,
  }).id;
  befund(db, { art: "bahnen", auftrag_id: id, satz: text });
  if (a?.zustand === "wartet") uebergang(db, "auftrag", id, "bereit", "bahnen", { naechster_anlass: jetzt });
  else if (a) auftragSetzen(db, id, { naechster_anlass: jetzt }, "Bahnen: sofort dran.");
  return true;
}

const plaetze = (alle: Bahn[], mac: boolean) => { const l = alle.filter((b) => b.zustand === "laeuft"), baut = l.filter((b) => b.phase === "bau"), amMac = baut.filter((b) => b.ort === "Mac").length, max = regelZahl("bahnen_max"), macMax = mac ? regelZahl("bahnen_mac_max") : 0;
  const zaehl = { bau: baut.length - amMac, mac_bau: amMac, ci: l.filter((b) => b.phase === "ci" || b.phase === "merge").length, wartet: l.filter((b) => b.phase === "wartet-pr" || b.phase === "wartet-platz").length, max, mac_max: macMax };
  return { frei: Math.max(0, max + macMax - baut.length), zaehl, satz: `baut ${baut.length - amMac} von ${max} · wartet ${l.length - baut.length} · ${mac ? `Mac ${amMac} von ${macMax}` : "Mac aus"}` }; };

export function bahnenJob(db: Register, ordner = regelText("bahnen_ordner"), macOrdner = regelText("bahnen_mac_ordner"), holeTitel = ghTitel): void {
  if (!existsSync(ordner)) return;
  const jetzt = uhr.jetzt(), mac = macLaeuft(macOrdner, jetzt);
  let alle = bahnen(ordner, jetzt, macOrdner, mac);
  const fehlt = alle.filter((b) => !b.titel).slice(0, 3);
  for (const b of fehlt) { const t = holeTitel(b.issue); if (t) writeFileSync(join(ordner, `paket-${b.issue}`, "titel.txt"), t + "\n"); }
  if (fehlt.length) alle = bahnen(ordner, jetzt, macOrdner, mac);
  const { frei, satz, zaehl } = plaetze(alle, !!mac), sicht = JSON.stringify({ mac: !!mac, plaetze: satz, zaehl, bahnen: alle.map(({ schluessel, ...b }) => b) });
  if (sicht !== wert(db, "bahnen:stand")?.wert) wertSetzen(db, "bahnen:stand", sicht, "arbeitsdienst");
  const verdacht: string[] = JSON.parse(wert(db, "bahnen:verdacht")?.wert ?? "[]"), stockt = alle.filter((b) => b.zustand === "halt" && b.phase !== "halt").map((b) => b.schluessel), kurz = (b: Bahn) => stockt.includes(b.schluessel) && !verdacht.includes(b.schluessel);
  if (JSON.stringify(stockt) !== JSON.stringify(verdacht)) wertSetzen(db, "bahnen:verdacht", JSON.stringify(stockt), "arbeitsdienst");
  const laeuft = alle.filter((b) => b.zustand === "laeuft" || kurz(b)), offen = alle.filter((b) => (b.zustand === "halt" || b.zustand === "vergessen") && !kurz(b)), jetztLaeuft = laeuft.map((b) => b.issue);
  const frueher: string[] = JSON.parse(wert(db, "bahnen:laufend")?.wert ?? "[]"), gemeldet: string[] = JSON.parse(wert(db, "bahnen:gemeldet")?.wert ?? "[]");
  const geendet = alle.filter((b) => frueher.includes(b.issue) && b.zustand !== "laeuft" && b.zustand !== "wartet" && !kurz(b) && jetzt - Number(wert(db, `bahnen:ende:${b.issue}`)?.wert ?? 0) >= regelMs("bahnen_nachfassen_min")), neu = offen.filter((b) => !gemeldet.includes(b.schluessel));
  const nachfassen = frei > 0 && offen.length > 0 && jetzt - Number(wert(db, "bahnen:geweckt")?.wert ?? 0) >= regelMs("bahnen_nachfassen_min");
  if (!geendet.length && !neu.length && !nachfassen) return void (JSON.stringify(jetztLaeuft) === JSON.stringify(frueher) || wertSetzen(db, "bahnen:laufend", JSON.stringify(jetztLaeuft), "arbeitsdienst"));
  const text = [`Hermes-Bahnen: ${satz}${laeuft.length ? ` (${laeuft.map((b) => `#${b.issue} ${b.grund}`).join(", ")})` : ""}, ${frei} frei.`,
    ...geendet.map((b) => `Gerade zu Ende: #${b.issue}, ${b.zustand === "fertig" ? "fertig" : b.grund}.`),
    ...offen.map((b) => `Steht: #${b.issue}, ${b.grund}.`)].join("\n");
  if (!wecke(db, regelText("bahnen_von"), text, jetzt)) return;
  wertSetzen(db, "bahnen:laufend", JSON.stringify(jetztLaeuft), "arbeitsdienst");
  wertSetzen(db, "bahnen:gemeldet", JSON.stringify([...new Set([...gemeldet, ...offen.map((b) => b.schluessel)])].slice(-200)), "arbeitsdienst");
  for (const k of ["geweckt", ...geendet.map((b) => `ende:${b.issue}`)]) wertSetzen(db, `bahnen:${k}`, String(jetzt), "arbeitsdienst");
}
