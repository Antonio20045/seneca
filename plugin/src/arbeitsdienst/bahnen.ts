import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync, statfsSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { auftraege, ereignisse, kinder, offeneFrage, uhr, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, auftragSetzen, befund, uebergang, wertSetzen } from "../register/schreiben.ts";
import { klartext, regelMs, regelText, regelZahl } from "../regeln.ts";
import { mandat } from "../team.ts";

type Bahn = { issue: string; ort: "Server" | "Mac"; zustand: "laeuft" | "halt" | "vergessen" | "fertig" | "wartet"; phase: string; grund: string; seit: number; schluessel: string; titel?: string; auf?: string; gemergt?: { pr: string; um: number }[] };

const lies = (d: string, f: string): string => { try { return readFileSync(join(d, f), "utf8").trim(); } catch { return ""; } }, zeit = (d: string, f: string): number => { try { return statSync(join(d, f)).mtimeMs; } catch { return 0; } };
const lebt = (pid: number): boolean => { try { return process.kill(pid, 0); } catch (e) { return (e as NodeJS.ErrnoException).code === "EPERM"; } };

export const macLaeuft = (macOrdner: string, jetzt: number): string[] | null => jetzt - zeit(macOrdner, "mac-prozesse.txt") > regelMs("bahnen_mac_min") ? null : [...lies(macOrdner, "mac-prozesse.txt").matchAll(/paket\.sh (\d+)/g)].map((m) => m[1]);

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
    if (p.phase === "halt") return bahn("halt", klartext(lies(d, "halt.txt").split("\n").filter((z) => !z.startsWith("Nächster Schritt")).at(-1) ?? "").slice(0, 200) || "ohne Grund");
    return bahn("halt", `Kette ist in der Phase ${p.phase} stehen geblieben`);
  });
}

const OFFEN = ["geparkt", "bereit", "laeuft", "wartet"];
const WORTLAUT = "Führe die Hermes-Bahnen: Liest du hier eine hängende oder beendete Kette, lies ihren Halt-Grund (~/bin/paket-start zeigt den Stand, Log in ~/.openclaw/seneca/ketten/paket-<Nr>). Jeder Halt ist Arbeit für dich, auch „Startgrenze“ (N Starts ohne Merge), Konflikt mit main und rote Prüfungen, nie „kein Mensch nötig“: Behebbares behebst du selbst (Plan im Issue nachschärfen oder das Paket neu schneiden, bei Startgrenze starts.txt der Kette erst nach der Änderung löschen), dann ~/bin/paket-start <Nr> neu starten; Code-Arbeit gibst du Engineering mit seneca_auftrag unterauftrag. Pro Kette, die steht, nennst du im Fortschreiben „#<Nr>: was du getan hast“, sonst nimmt Seneca das Fortschreiben nicht an. Alte Halts aus der Workboard-Zeit (Aufgabenkarte nicht bestätigt) setzt du einfach neu auf. Ist ein Paket erledigt oder steckt sein Inhalt schon in einem anderen PR, legst du die Bahn mit ~/bin/paket-start --ablegen <Nr> <Grund> ab. Danach startest du das nächste freie Paket, bis die Plätze voll sind; ein Paket ohne Antonios Freigabe hält der Ausgang an und fragt ihn selbst. Nur was Antonio entscheiden muss (Geld, Live, Zugang, Richtung), fragst du ihn kurz und in Alltagssprache. Ist nichts zu entscheiden, schreib mit ergebnis weiter fort und rechne keine Uhrzeit aus: Seneca weckt dich erst bei der nächsten Änderung an den Bahnen.";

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

const plattenVoll = (ordner: string): boolean => { try { const f = statfsSync(ordner); return (100 * f.bavail) / f.blocks < regelZahl("bahnen_platte_min"); } catch { return false; } };

const plaetze = (alle: Bahn[], mac: boolean, voll: boolean) => { const l = alle.filter((b) => b.zustand === "laeuft"), baut = l.filter((b) => b.phase === "bau"), amMac = baut.filter((b) => b.ort === "Mac").length, max = regelZahl("bahnen_max"), macMax = mac ? regelZahl("bahnen_mac_max") : 0;
  const zaehl = { bau: baut.length - amMac, mac_bau: amMac, ci: l.filter((b) => b.phase === "ci" || b.phase === "merge").length, wartet: l.filter((b) => b.phase === "wartet-pr" || b.phase === "wartet-platz").length, max, mac_max: macMax };
  return { frei: Math.max(0, (voll ? 0 : max) - (baut.length - amMac)) + Math.max(0, macMax - amMac), zaehl, satz: `baut ${baut.length - amMac} von ${max}${voll ? " (Server-Platte voll, er nimmt keine Ketten)" : ""} · wartet ${l.length - baut.length} · ${mac ? `Mac ${amMac} von ${macMax}` : "Mac aus"}` }; };

export function bahnenJob(db: Register, ordner = regelText("bahnen_ordner"), macOrdner = regelText("bahnen_mac_ordner"), holeTitel = ghTitel, voll = plattenVoll(ordner)): void {
  if (!existsSync(ordner)) return;
  const jetzt = uhr.jetzt(), mac = macLaeuft(macOrdner, jetzt), merke = (k: string, v: unknown) => { const t = JSON.stringify(v); if (t !== wert(db, k)?.wert) wertSetzen(db, k, t, "arbeitsdienst"); };
  let alle = bahnen(ordner, jetzt, macOrdner, mac); const fehlt = alle.filter((b) => !b.titel).slice(0, 3);
  for (const b of fehlt) { const t = holeTitel(b.issue); if (t) writeFileSync(join(ordner, `paket-${b.issue}`, "titel.txt"), t + "\n"); }
  if (fehlt.length) alle = bahnen(ordner, jetzt, macOrdner, mac);
  const { frei, satz, zaehl } = plaetze(alle, !!mac, voll), sicht = JSON.stringify({ mac: !!mac, plaetze: satz, zaehl, bahnen: alle.map(({ schluessel, ...b }) => b) });
  if (sicht !== wert(db, "bahnen:stand")?.wert) wertSetzen(db, "bahnen:stand", sicht, "arbeitsdienst");
  const verdacht: string[] = JSON.parse(wert(db, "bahnen:verdacht")?.wert ?? "[]"), stockt = alle.filter((b) => b.zustand === "halt" && b.phase !== "halt").map((b) => b.schluessel), kurz = (b: Bahn) => stockt.includes(b.schluessel) && !verdacht.includes(b.schluessel); merke("bahnen:verdacht", stockt);
  const lange = alle.filter((b) => frei > 0 && b.zustand === "wartet" && jetzt - b.seit >= regelMs("bahnen_platz_min")), laeuft = alle.filter((b) => b.zustand === "laeuft" || kurz(b)), offen = [...alle.filter((b) => (b.zustand === "halt" || b.zustand === "vergessen") && !kurz(b)), ...lange], jetztLaeuft = laeuft.map((b) => b.issue);
  const frueher: string[] = JSON.parse(wert(db, "bahnen:laufend")?.wert ?? "[]"), gemeldet = (JSON.parse(wert(db, "bahnen:gemeldet")?.wert ?? "[]") as string[]).filter((k) => alle.some((b) => b.schluessel === k)), zuletzt = (k: string) => jetzt - Number(wert(db, `bahnen:${k}`)?.wert ?? 0);
  const geendet = alle.filter((b) => frueher.includes(b.issue) && b.zustand !== "laeuft" && b.zustand !== "wartet" && !kurz(b) && zuletzt(`ende:${b.issue}`) >= regelMs("bahnen_nachfassen_min")), neu = offen.filter((b) => !gemeldet.includes(b.schluessel) && zuletzt(`halt:${b.issue}`) >= regelMs("bahnen_halt_min"));
  merke("bahnen:offen", offen.map((b) => b.issue)); merke("bahnen:gemeldet", gemeldet);
  if (!geendet.length && !neu.length && !(offen.length && zuletzt("geweckt") >= regelMs("bahnen_nachfassen_min"))) return merke("bahnen:laufend", jetztLaeuft);
  const text = [`Hermes-Bahnen: ${satz}${laeuft.length ? ` (${laeuft.map((b) => `#${b.issue} ${b.grund}`).join(", ")})` : ""}, ${frei} frei.`, ...geendet.map((b) => `Gerade zu Ende: #${b.issue}, ${b.zustand === "fertig" ? "fertig" : b.grund}.`), ...offen.map((b) => `Steht: #${b.issue}, ${b.grund}.`)].join("\n");
  if (!wecke(db, regelText("bahnen_von"), text, jetzt)) return;
  merke("bahnen:laufend", jetztLaeuft); merke("bahnen:gemeldet", [...new Set([...gemeldet, ...offen.map((b) => b.schluessel)])].slice(-200));
  for (const k of ["geweckt", ...geendet.map((b) => `ende:${b.issue}`), ...neu.map((b) => `halt:${b.issue}`)]) wertSetzen(db, `bahnen:${k}`, JSON.stringify(jetzt), "arbeitsdienst");
}

export function bahnenOffen(db: Register, lauf: Zeile, text: string): string[] {
  const a = String(lauf.auftrag_id), getan = [...ereignisse(db, { art: "lauf.werkzeug", lauf_id: String(lauf.id) }).map((e) => String(e.satz)).filter((z) => z.includes("paket-start")), ...kinder(db, a).filter((k) => Number(k.erstellt) >= Number(lauf.gestartet)).map((k) => `${k.titel} ${k.wortlaut}`), String(offeneFrage(db, a)?.text ?? "")].join("\n");
  return (JSON.parse(wert(db, "bahnen:offen")?.wert ?? "[]") as string[]).filter((n) => !new RegExp(`\\b${n}\\b`).test(getan) || !text.includes(`#${n}`));
}
