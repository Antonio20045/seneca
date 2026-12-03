import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync, statfsSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { uhr, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { wertSetzen } from "../register/schreiben.ts";
import { klartext, regelMs, regelText, regelZahl } from "../regeln.ts";

export type Bahn = { issue: string; ort: "Server" | "Mac"; zustand: "laeuft" | "halt" | "vergessen" | "fertig" | "wartet"; phase: string; grund: string; seit: number; schluessel: string; titel?: string; auf?: string; gemergt?: { pr: string; um: number }[] };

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

const plattenVoll = (ordner: string): boolean => { try { const f = statfsSync(ordner); return (100 * f.bavail) / f.blocks < regelZahl("bahnen_platte_min"); } catch { return false; } };

const plaetze = (alle: Bahn[], mac: boolean, voll: boolean) => { const l = alle.filter((b) => b.zustand === "laeuft"), baut = l.filter((b) => b.phase === "bau"), amMac = baut.filter((b) => b.ort === "Mac").length, max = regelZahl("bahnen_max"), macMax = mac ? regelZahl("bahnen_mac_max") : 0;
  const zaehl = { bau: baut.length - amMac, mac_bau: amMac, ci: l.filter((b) => b.phase === "ci" || b.phase === "merge").length, wartet: l.filter((b) => b.phase === "wartet-pr" || b.phase === "wartet-platz").length, max, mac_max: macMax };
  return { frei: Math.max(0, (voll ? 0 : max) - (baut.length - amMac)) + Math.max(0, macMax - amMac), zaehl, satz: `baut ${baut.length - amMac} von ${max}${voll ? " (Server-Platte voll, er nimmt keine Ketten)" : ""} · wartet ${l.length - baut.length} · ${mac ? `Mac ${amMac} von ${macMax}` : "Mac aus"}` }; };

export function bahnenStand(db: Register, ordner = regelText("bahnen_ordner"), macOrdner = regelText("bahnen_mac_ordner"), holeTitel = ghTitel, voll = plattenVoll(ordner)): Bahn[] | undefined {
  if (!existsSync(ordner)) return undefined;
  const jetzt = uhr.jetzt(), mac = macLaeuft(macOrdner, jetzt);
  let alle = bahnen(ordner, jetzt, macOrdner, mac); const fehlt = alle.filter((b) => !b.titel).slice(0, 3);
  for (const b of fehlt) { const t = holeTitel(b.issue); if (t) writeFileSync(join(ordner, `paket-${b.issue}`, "titel.txt"), t + "\n"); }
  if (fehlt.length) alle = bahnen(ordner, jetzt, macOrdner, mac);
  const { satz, zaehl } = plaetze(alle, !!mac, voll), sicht = JSON.stringify({ mac: !!mac, plaetze: satz, zaehl, bahnen: alle.map(({ schluessel, ...b }) => b) });
  if (sicht !== wert(db, "bahnen:stand")?.wert) wertSetzen(db, "bahnen:stand", sicht, "arbeitsdienst");
  const verdacht: string[] = JSON.parse(wert(db, "bahnen:verdacht")?.wert ?? "[]"), stockt = alle.filter((b) => b.zustand === "halt" && b.phase !== "halt").map((b) => b.schluessel);
  if (JSON.stringify(stockt) !== JSON.stringify(verdacht)) wertSetzen(db, "bahnen:verdacht", JSON.stringify(stockt), "arbeitsdienst");
  return alle.map((b) => stockt.includes(b.schluessel) && !verdacht.includes(b.schluessel) ? { ...b, zustand: "laeuft" } : b);
}
