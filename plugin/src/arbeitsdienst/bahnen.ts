import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { auftraege, uhr, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, auftragSetzen, befund, uebergang, wertSetzen } from "../register/schreiben.ts";
import { regelMs, regelText, regelZahl } from "../regeln.ts";
import { mandat } from "../team.ts";

type Bahn = { issue: string; zustand: "laeuft" | "halt" | "vergessen" | "fertig"; grund: string; schluessel: string };

const lies = (d: string, f: string): string => { try { return readFileSync(join(d, f), "utf8").trim(); } catch { return ""; } };
const zeit = (d: string, f: string): number => { try { return statSync(join(d, f)).mtimeMs; } catch { return 0; } };
const lebt = (pid: number): boolean => { try { return process.kill(pid, 0); } catch (e) { return (e as NodeJS.ErrnoException).code === "EPERM"; } };

export function bahnen(ordner: string, jetzt: number): Bahn[] {
  const schlange = lies(ordner, "paket-warteschlange.txt").split("\n").map((z) => z.split(" ")[0]);
  return readdirSync(ordner).filter((n) => /^paket-\d+$/.test(n)).flatMap((n): Bahn[] => {
    const d = join(ordner, n), issue = n.slice(6), seit = zeit(d, "phase");
    let p: { phase?: string; pid?: number };
    try { p = JSON.parse(lies(d, "phase")); } catch { return []; }
    if (!p.phase || jetzt - seit > regelMs("bahnen_alt_tage") || zeit(d, "abgelegt.txt") >= seit) return [];
    const bahn = (zustand: Bahn["zustand"], grund: string): Bahn[] => [{ issue, zustand, grund, schluessel: `${issue}:${p.phase}:${seit}` }];
    if (p.pid && lebt(p.pid)) return bahn("laeuft", String(p.phase));
    if (p.phase === "fertig") return bahn("fertig", "");
    if (p.phase === "wartet-platz") return schlange.includes(issue) ? [] : bahn("vergessen", "wartet auf einen Platz, steht aber nicht in der Warteschlange");
    if (p.phase === "halt") return bahn("halt", lies(d, "halt.txt").split("\n").at(-1)?.slice(0, 200) || "ohne Grund");
    return bahn("halt", `Kette ist in der Phase ${p.phase} stehen geblieben`);
  });
}

const OFFEN = ["geparkt", "bereit", "laeuft", "wartet"];
const WORTLAUT = "Führe die Hermes-Bahnen: Liest du hier eine hängende oder beendete Kette, lies ihren Halt-Grund (~/bin/paket-start zeigt den Stand, Log in ketten/paket-<Nr>). Behebbares behebst du selbst: Plan im Issue nachschärfen oder das Paket neu schneiden, dann ~/bin/paket-start <Nr> neu starten. Alte Halts aus der Workboard-Zeit (Aufgabenkarte nicht bestätigt) setzt du einfach neu auf. Ist ein Paket erledigt oder steckt sein Inhalt schon in einem anderen PR, legst du die Bahn mit ~/bin/paket-start --ablegen <Nr> <Grund> ab. Danach startest du das nächste freie Paket, bis die Plätze voll sind. Nur was Antonio entscheiden muss (Geld, Live, Zugang, Richtung), fragst du ihn kurz und in Alltagssprache.";

function wecke(db: Register, wer: string, text: string, jetzt: number): boolean {
  const a = auftraege(db, OFFEN).find((x) => x.verantwortlich === wer && x.arbeitsart === "bahnen");
  if (a && !["wartet", "bereit"].includes(String(a.zustand))) return false;
  const id = a ? String(a.id) : auftragAnlegen(db, {
    art: "eigener", quelle: "eigene_idee", wortlaut: WORTLAUT, wortlaut_quelle: "bahnen", titel: "Hermes-Bahnen führen", ziel: "Alle Hermes-Pakete laufen, halten mit Grund oder sind abgelegt; die Plätze sind voll, solange Pakete offen sind.",
    abnahme: "Stand der Bahnen mit Beleg", abnahme_durch: "beleg", pruefer_noetig: false, verantwortlich: wer, auftraggeber: wer, bereich: mandat(wer).bereich[0], arbeitsart: "bahnen", naechster_anlass: jetzt,
  }).id;
  befund(db, { art: "bahnen", auftrag_id: id, satz: text });
  if (a?.zustand === "wartet") uebergang(db, "auftrag", id, "bereit", "bahnen", { naechster_anlass: jetzt });
  else if (a) auftragSetzen(db, id, { naechster_anlass: jetzt }, "Bahnen: sofort dran.");
  return true;
}

export function bahnenJob(db: Register, ordner = regelText("bahnen_ordner")): void {
  if (!existsSync(ordner)) return;
  const jetzt = uhr.jetzt(), alle = bahnen(ordner, jetzt);
  const laeuft = alle.filter((b) => b.zustand === "laeuft"), offen = alle.filter((b) => b.zustand === "halt" || b.zustand === "vergessen");
  const frei = Math.max(0, regelZahl("bahnen_max") - laeuft.length);
  const frueher: string[] = JSON.parse(wert(db, "bahnen:laufend")?.wert ?? "[]"), gemeldet: string[] = JSON.parse(wert(db, "bahnen:gemeldet")?.wert ?? "[]");
  const jetztLaeuft = laeuft.map((b) => b.issue);
  const geendet = alle.filter((b) => frueher.includes(b.issue) && b.zustand !== "laeuft");
  const neu = offen.filter((b) => !gemeldet.includes(b.schluessel));
  const nachfassen = frei > 0 && offen.length > 0 && jetzt - Number(wert(db, "bahnen:geweckt")?.wert ?? 0) >= regelMs("bahnen_nachfassen_min");
  if (!geendet.length && !neu.length && !nachfassen) return void (JSON.stringify(jetztLaeuft) === JSON.stringify(frueher) || wertSetzen(db, "bahnen:laufend", JSON.stringify(jetztLaeuft), "arbeitsdienst"));
  const text = [`Hermes-Bahnen: ${laeuft.length} von ${regelZahl("bahnen_max")} Plätzen belegt${laeuft.length ? ` (${laeuft.map((b) => `#${b.issue} ${b.grund}`).join(", ")})` : ""}, ${frei} frei.`,
    ...geendet.map((b) => `Gerade zu Ende: #${b.issue}, ${b.zustand === "fertig" ? "fertig" : b.grund}.`),
    ...offen.map((b) => `Steht: #${b.issue}, ${b.grund}.`)].join("\n");
  if (!wecke(db, regelText("bahnen_von"), text, jetzt)) return;
  wertSetzen(db, "bahnen:laufend", JSON.stringify(jetztLaeuft), "arbeitsdienst");
  wertSetzen(db, "bahnen:gemeldet", JSON.stringify(offen.map((b) => b.schluessel)), "arbeitsdienst");
  wertSetzen(db, "bahnen:geweckt", String(jetzt), "arbeitsdienst");
}
