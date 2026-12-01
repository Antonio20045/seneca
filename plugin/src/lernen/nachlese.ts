import { existsSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { OpenClawPluginApi } from "openclaw/plugin-sdk/plugin-entry";
import { auftraege, eigeneOffeneFragen, ereignisse, geltendeEintraege, offeneNachlesen, uhr, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, befund, entscheidungFesthalten, ereignis, uebergang } from "../register/schreiben.ts";
import { regelMs, regelText, regelZahl } from "../regeln.ts";
import { mandat, mitarbeiter } from "../team.ts";

export type Modell = (system: string, text: string, zweck?: string) => Promise<string>;
export const ueberUnteragent = (sub: OpenClawPluginApi["runtime"]["subagent"]): Modell => async (system, prompt) => {
  const sessionKey = `agent:seneca:subagent:nachlese-${uhr.jetzt().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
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
const AUFTRAG = "Du liest ein Gespräch zwischen Antonio und seinem Mitarbeiter nach und hältst fest, was gilt. Heraus kommen null bis drei Einträge, nur wenn Antonio etwas entscheidet (entscheidung), eine Vorliebe nennt (vorliebe), etwas korrigiert (korrektur; auch Ärger wie „das habe ich schon gesagt“: dann als regel, was künftig anders läuft) oder eine dauerhafte Regel setzt (regel). Fragen, Smalltalk, Dank und bloße Zustimmung sind keine Einträge. Jeder Eintrag: art, wortlaut (Antonios Worte, unverändert aus seinem Satz), kern (ein Satz in Alltagssprache, was gilt), fuer (Mitarbeiter oder alle, sonst weglassen), bezug (Liste: nur Kennungen aus den offenen Dingen, die diese Entscheidung erledigt oder stoppt, dazu thema:<Wort>), ersetzt (Nummer eines geltenden Eintrags zum selben Thema, den der neue überholt oder dem er widerspricht), sperrbar (true nur bei korrektur oder regel, die sich technisch erzwingen lässt, etwa als Sperre im Ausgang oder bei den Werkzeugen; nicht bei Ton, Stil oder Geschmack, und nicht, wenn Antonio sagt, die Sperre sei schon eingebaut), weg (nur bei einer vorliebe, wie Antonio irgendwohin kommt: {ziel: Wörter, die im Kalender bei Titel oder Ort stehen, kommagetrennt (Name, Straße, Postleitzahl), wohin: \"zum Campus\" oder \"in die Innenstadt\", art: rad, bahn, fuss oder auto, min: Minuten, wenn er sie nennt}; fuer dann alle; korrigiert er einen Weg, ersetzt der neue den alten). Steht dieselbe Entscheidung schon unter den geltenden Einträgen, gib sie nicht noch einmal aus. Antworte nur mit JSON {\"eintraege\":[...]}.";
const SPERRE = "Prüfe, ob die neue Frage dieselbe Sache betrifft wie ein geltender Eintrag Antonios (auch seine Antwort auf eine frühere Frage, egal wie anders formuliert und an welchem Auftrag) oder wie eine noch offene Frage, oder ob sie einem Eintrag widerspricht. Antworte nur mit der Nummer des Eintrags oder der Kennung der offenen Frage, sonst mit 0.";
const SACHE = "Prüfe eine Frage an Antonio gegen seinen Grundsatz. Antworte ja, wenn es wirklich seine Sache ist (Geld, Sicherheit, Wirkung auf Live oder Kunden, neue Konten oder Zugänge, Richtung und Ziele, eine Priorität, bei der der Mitarbeiter echt unsicher ist, oder etwas, das nur Antonio weiß). Antworte nein, wenn der Mitarbeiter es selbst prüfen, nachsehen, neu versuchen oder entscheiden kann oder die Sache überholt ist. Antworte nur mit ja oder nein.";
const ZURUECK = "Entscheide selbst und handle: Das ist nicht Antonios Sache (sein Grundsatz steht oben unter „Was gilt“); frag ihn nur bei Geld, Sicherheit, Wirkung auf Live oder Kunden, neuen Konten oder Zugängen, Richtung und Zielen, oder wenn du bei einer Priorität echt unsicher bist.";
type Roh = { art?: string; wortlaut?: string; kern?: string; fuer?: string; bezug?: string[]; ersetzt?: number; sperrbar?: boolean; weg?: { ziel?: string; art?: string } };

const text = (m: unknown): string => { const c = (m as { content?: string | { text?: string }[] } | undefined)?.content; return typeof c === "string" ? c : (c ?? []).map((b) => b.text ?? "").join(""); };
const gilt = (db: Register, wer: string) => geltendeEintraege(db, wer, regelZahl("kontext_gilt"));

function offen(db: Register, wer: string): { zeilen: string[]; erlaubt: Set<string> } {
  const pakete = (JSON.parse(wert(db, "bahnen:stand")?.wert ?? "{}").bahnen ?? []) as { issue: string; titel?: string; zustand: string }[];
  const zeilen = [...eigeneOffeneFragen(db, wer).map((f) => `frage:${f.id} „${f.text}“`), ...auftraege(db, ["bereit", "laeuft", "wartet", "wartet_auf_abnahme", "geparkt"]).filter((a) => a.verantwortlich === wer).map((a) => `auftrag:${a.id} „${a.titel}“`),
    ...pakete.filter((b) => b.zustand !== "fertig").map((b) => `paket:${b.issue} ${b.titel ?? ""}`)];
  return { zeilen, erlaubt: new Set(zeilen.map((z) => z.split(" ")[0])) };
}

function sperreAnEngineering(db: Register, nr: number, kern: string, wortlaut: string, ersetzt: number | undefined, anlegen: boolean): void {
  const offen = auftraege(db, ["bereit", "laeuft", "wartet", "wartet_auf_abnahme", "geparkt"]), an = regelText("bausystem"), titel = `Sperre: ${kern}`.slice(0, regelZahl("titel_zeichen"));
  const alt = offen.find((a) => a.wortlaut_quelle === `eintrag:${ersetzt}` && a.zustand === "bereit");
  if (alt) uebergang(db, "auftrag", String(alt.id), "verworfen", `Eintrag ${nr} ersetzt Eintrag ${ersetzt}`);
  if (!anlegen || offen.some((a) => a !== alt && a.titel === titel && a.verantwortlich === an)) return;
  auftragAnlegen(db, { art: "eigener", quelle: "du", wortlaut, wortlaut_quelle: `eintrag:${nr}`, titel, ziel: `Die Regel „${kern}“ (Eintrag ${nr}) ist technisch gesperrt, mit Prüffall`, abnahme: "Prüffall zeigt die Sperre", abnahme_durch: "antonio",
    pruefer_noetig: true, verantwortlich: an, auftraggeber: "antonio", bereich: mandat(an).bereich[0], arbeitsart: "bauen" }, { eintrag: nr });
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
  const roh = await modell(AUFTRAG, `Mitarbeiter: ${wer}\nAntonio sagt: ${gesagt}\nAntwort: ${antwort}\nOffene Dinge:\n${zeilen.join("\n") || "keine"}\nGeltende Einträge:\n${bekannt.map((e) => `${e.nr}: ${e.satz}`).join("\n") || "keine"}`, "nachlese");
  const liste = (JSON.parse(roh.slice(roh.indexOf("{"), roh.lastIndexOf("}") + 1)) as { eintraege?: Roh[] }).eintraege ?? [];
  for (const r of liste.slice(0, regelZahl("nachlese_max"))) {
    const wortlaut = r.wortlaut && gesagt.includes(r.wortlaut) ? r.wortlaut : gesagt, art = (["entscheidung", "vorliebe", "korrektur", "regel"] as const).find((a) => a === r.art), bezug = (r.bezug ?? []).filter((b) => /^thema:/.test(b) || erlaubt.has(b));
    if (!art || bekannt.some((e) => e.satz === wortlaut || (r.kern && JSON.parse(String(e.daten)).kern === r.kern))) continue;
    const ersetzt = bekannt.some((e) => Number(e.nr) === r.ersetzt) ? r.ersetzt : undefined;
    const nr = entscheidungFesthalten(db, { wer: team.includes(String(r.fuer)) ? String(r.fuer) : wer, geraet: "gespraech", kennung, wortlaut, art, kern: r.kern, bezug, ersetzt, weg: r.weg?.ziel && r.weg.art ? r.weg : undefined });
    sperreAnEngineering(db, nr, r.kern ?? wortlaut, wortlaut, ersetzt, r.sperrbar === true && (art === "korrektur" || art === "regel"));
    for (const b of bezug.filter((x) => x.startsWith("paket:"))) paketHalten(b.slice(6), wortlaut);
  }
}

export async function widerspricht(db: Register, wer: string, frage: string, modell: Modell, hintergrund = ""): Promise<void> {
  if (/\bneu versuchen\b|\bpasst (es|das) so\b/i.test(frage)) throw new Error(ZURUECK);
  const bekannt = geltendeEintraege(db, wer, regelZahl("frage_pruef_gilt")), grundsatz = bekannt.find((e) => String(e.schluessel).startsWith("grundsatz:")), alt = bekannt.filter((e) => e !== grundsatz), offen = eigeneOffeneFragen(db, wer);
  const frag = (system: string, text: string, zweck: string) => modell(system, text, zweck).catch((f: Error) => (befund(db, { art: "fehler", satz: `Prüfung der Frage ausgefallen: ${f.message}` }), "0")), kern = (e: Zeile) => JSON.parse(String(e.daten)).kern as string | undefined;
  const antwort = alt.length || offen.length ? await frag(SPERRE, `Neue Frage: ${frage}\nGeltende Einträge:\n${alt.map((e) => `${e.nr}: ${e.satz}${kern(e) ? ` – ${kern(e)}` : ""}`).join("\n") || "keine"}\nOffene Fragen:\n${offen.map((f) => `${f.id}: ${f.text}`).join("\n") || "keine"}`, "sperre") : "0";
  const k = antwort.match(/0m[a-z0-9]{10,}|\d+/)?.[0], g = alt.find((e) => String(e.nr) === k), o = offen.find((f) => f.id === k);
  if (g) throw new Error(`Das hat Antonio schon entschieden (${new Date(Number(g.zeit)).toLocaleString("de-DE", { day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" })}): ${(kern(g) ?? `„${String(g.satz).slice(0, regelZahl("titel_zeichen"))}“`).replace(/[.!\s]+$/, "")}. Das gilt. Handle danach und stell die Frage nicht noch einmal, auch nicht anders formuliert oder an einem anderen Auftrag.`);
  if (o) throw new Error(`Diese Frage liegt schon offen bei Antonio („${o.text}“, Auftrag „${o.titel}“). Warte auf seine Antwort oder zieh sie zurück, statt sie neu zu stellen.`);
  if (grundsatz && /^\s*nein/i.test(await frag(SACHE, `Grundsatz: ${JSON.parse(String(grundsatz.daten)).kern}\nFrage: ${frage}\nHintergrund: ${hintergrund}`, "sache"))) throw new Error(ZURUECK);
}
