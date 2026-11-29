import { existsSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { OpenClawPluginApi } from "openclaw/plugin-sdk/plugin-entry";
import { auftraege, ereignisse, fragen, geltendeEintraege, offeneNachlesen, uhr, wert } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { befund, entscheidungFesthalten, ereignis } from "../register/schreiben.ts";
import { regelMs, regelText, regelZahl } from "../regeln.ts";
import { mitarbeiter } from "../team.ts";

export type Modell = (system: string, text: string) => Promise<string>;
export const ueberUnteragent = (sub: OpenClawPluginApi["runtime"]["subagent"]): Modell => async (system, prompt) => {
  const sessionKey = `agent:claude:subagent:nachlese-${uhr.jetzt().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
  try {
    const start = (model?: string) => sub.run({ sessionKey, idempotencyKey: sessionKey, message: `${system}\n\n${prompt}`, model, promptMode: "minimal", deliver: false });
    const { runId } = await start(regelText("modell_haiku")).catch((f: Error) => (/not authorized/.test(f.message) ? start() : Promise.reject(f)));
    const ende = await sub.waitForRun({ runId, timeoutMs: regelMs("nachlese_zeit_s") });
    if (ende.status !== "ok") throw new Error(`Nachlese-Lauf ${ende.status}`);
    return text((await sub.getSessionMessages({ sessionKey, limit: 4 })).messages.findLast((m) => (m as { role?: string }).role === "assistant"));
  } finally {
    await sub.deleteSession({ sessionKey }).catch(() => undefined);
  }
};
const AUFTRAG = "Du liest ein Gespräch zwischen Antonio und seinem Mitarbeiter nach und hältst fest, was gilt. Heraus kommen null bis drei Einträge, nur wenn Antonio etwas entscheidet (entscheidung), eine Vorliebe nennt (vorliebe), etwas korrigiert (korrektur; auch Ärger wie „das habe ich schon gesagt“: dann als regel, was künftig anders läuft) oder eine dauerhafte Regel setzt (regel). Fragen, Smalltalk, Dank und bloße Zustimmung sind keine Einträge. Jeder Eintrag: art, wortlaut (Antonios Worte, unverändert aus seinem Satz), kern (ein Satz in Alltagssprache, was gilt), fuer (Mitarbeiter oder alle, sonst weglassen), bezug (Liste: nur Kennungen aus den offenen Dingen, die diese Entscheidung erledigt oder stoppt, dazu thema:<Wort>), ersetzt (Nummer eines geltenden Eintrags zum selben Thema, den der neue überholt). Steht dieselbe Entscheidung schon unter den geltenden Einträgen, gib sie nicht noch einmal aus. Antworte nur mit JSON {\"eintraege\":[...]}.";
const SPERRE = "Prüfe, ob die neue Frage einem geltenden Eintrag Antonios widerspricht oder wiederholt, was er schon entschieden hat. Antworte nur mit der Nummer des Eintrags, sonst mit 0.";
type Roh = { art?: string; wortlaut?: string; kern?: string; fuer?: string; bezug?: string[]; ersetzt?: number };

const text = (m: unknown): string => { const c = (m as { content?: string | { text?: string }[] } | undefined)?.content; return typeof c === "string" ? c : (c ?? []).map((b) => b.text ?? "").join(""); };
const gilt = (db: Register, wer: string) => geltendeEintraege(db, wer, regelZahl("kontext_gilt"));

function offen(db: Register, wer: string): { zeilen: string[]; erlaubt: Set<string> } {
  const pakete = (JSON.parse(wert(db, "bahnen:stand")?.wert ?? "{}").bahnen ?? []) as { issue: string; titel?: string; zustand: string }[];
  const zeilen = [...fragen(db, "offen").filter((f) => f.von === wer).map((f) => `frage:${f.id} „${f.text}“`), ...auftraege(db, ["bereit", "laeuft", "wartet", "wartet_auf_abnahme", "geparkt"]).filter((a) => a.verantwortlich === wer).map((a) => `auftrag:${a.id} „${a.titel}“`),
    ...pakete.filter((b) => b.zustand !== "fertig").map((b) => `paket:${b.issue} ${b.titel ?? ""}`)];
  return { zeilen, erlaubt: new Set(zeilen.map((z) => z.split(" ")[0])) };
}

function paketHalten(nr: string, grund: string): void {
  const d = join(regelText("bahnen_ordner"), `paket-${nr}`), satz = `Antonio hat entschieden: ${grund}\n`;
  if (!existsSync(d)) return;
  if (!existsSync(join(d, "halt-bis.txt"))) writeFileSync(join(d, "halt-bis.txt"), satz);
  writeFileSync(join(d, "abgelegt.txt"), `${new Date(uhr.jetzt()).toISOString()} ${satz}`);
}

export function nachlese(db: Register, sitzung: string, n: { kennung: string; text: string; vonAntonio: boolean } | undefined, verlauf: unknown[]): void {
  const wer = sitzung.split(":")[1], gesagt = n?.text.trim().slice(0, regelZahl("nachlese_zeichen")) ?? "";
  if (!n?.vonAntonio || !mitarbeiter().includes(wer) || !gesagt.split(/(?<=[.!?])\s+/).some((s) => !s.endsWith("?") && s.length >= regelZahl("nachlese_min_zeichen")) || ereignisse(db, { art: "nachlese", schluessel: n.kennung, grenze: 1 }).length) return;
  ereignis(db, { art: "nachlese", wer, schluessel: n.kennung, daten: { gesagt, antwort: text(verlauf.findLast((m) => (m as { role?: string }).role === "assistant")).slice(0, regelZahl("nachlese_zeichen")) } });
}

export async function nachleseJob(db: Register, modell: Modell): Promise<void> {
  for (const e of offeneNachlesen(db)) {
    ereignis(db, { art: "nachlese.fertig", schluessel: String(e.schluessel) });
    await lesen(db, String(e.wer), String(e.schluessel), JSON.parse(String(e.daten)), modell).catch((f: Error) => befund(db, { art: "fehler", satz: `Nachlese ausgefallen: ${f.message}` }));
  }
}

async function lesen(db: Register, wer: string, kennung: string, { gesagt, antwort }: { gesagt: string; antwort: string }, modell: Modell): Promise<void> {
  const { zeilen, erlaubt } = offen(db, wer), bekannt = gilt(db, wer), team = [...mitarbeiter(), "alle"];
  const roh = await modell(AUFTRAG, `Mitarbeiter: ${wer}\nAntonio sagt: ${gesagt}\nAntwort: ${antwort}\nOffene Dinge:\n${zeilen.join("\n") || "keine"}\nGeltende Einträge:\n${bekannt.map((e) => `${e.nr}: ${e.satz}`).join("\n") || "keine"}`);
  const liste = (JSON.parse(roh.slice(roh.indexOf("{"), roh.lastIndexOf("}") + 1)) as { eintraege?: Roh[] }).eintraege ?? [];
  for (const r of liste.slice(0, regelZahl("nachlese_max"))) {
    const wortlaut = r.wortlaut && gesagt.includes(r.wortlaut) ? r.wortlaut : gesagt, art = (["entscheidung", "vorliebe", "korrektur", "regel"] as const).find((a) => a === r.art), bezug = (r.bezug ?? []).filter((b) => /^thema:/.test(b) || erlaubt.has(b));
    if (!art || bekannt.some((e) => e.satz === wortlaut || (r.kern && JSON.parse(String(e.daten)).kern === r.kern))) continue;
    entscheidungFesthalten(db, { wer: team.includes(String(r.fuer)) ? String(r.fuer) : wer, geraet: "gespraech", kennung, wortlaut, art, kern: r.kern, bezug, ersetzt: bekannt.some((e) => Number(e.nr) === r.ersetzt) ? r.ersetzt : undefined });
    for (const b of bezug.filter((x) => x.startsWith("paket:"))) paketHalten(b.slice(6), wortlaut);
  }
}

export async function widerspricht(db: Register, wer: string, frage: string, modell: Modell): Promise<void> {
  const bekannt = gilt(db, wer); if (!bekannt.length) return;
  const antwort = await modell(SPERRE, `Neue Frage: ${frage}\nGeltende Einträge:\n${bekannt.map((e) => `${e.nr}: ${e.satz}`).join("\n")}`).catch((f: Error) => (befund(db, { art: "fehler", satz: `Prüfung der Frage ausgefallen: ${f.message}` }), "0")), g = bekannt.find((e) => Number(e.nr) === Number(antwort.match(/\d+/)?.[0]));
  if (g) throw new Error(`Das hat Antonio schon entschieden („${String(g.satz).slice(0, regelZahl("titel_zeichen"))}“, ${new Date(Number(g.zeit)).toLocaleString("de-DE", { day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" })}) und die Frage dazu zurückgenommen. Stell sie nicht noch einmal, auch nicht an einem anderen Auftrag.`);
}
