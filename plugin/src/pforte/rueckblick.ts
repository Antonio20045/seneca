import { bewegteAuftraege, entscheidungenSeit, ereignisse, fragenSeit, laeufeVon, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { EINHEIT_MS, klartext, letzteUhrzeit, regelMs, regelText, regelZahl } from "../regeln.ts";
import { anzeigeName, mitarbeiter } from "../team.ts";

type Bahn = { issue: string; titel?: string; zustand: string; phase: string; grund: string; seit: number; gemergt?: { pr: string; um: number }[] };
const EINHEIT: Record<string, string> = { min: "min", m: "min", h: "h", std: "h", stunde: "h", stunden: "h", d: "tage", t: "tage", tag: "tage", tage: "tage" };

export function seitAus(text: string | undefined, jetzt: number): number {
  const t = String(text ?? regelText("verlauf_standard")).trim().toLowerCase(), tag = letzteUhrzeit(regelText("tag_grenze"), jetzt), d = /^(\d+(?:[.,]\d+)?)\s*([a-z]+)$/.exec(t), u = /^(\d{1,2}):(\d{2})$/.exec(t);
  if (t === "heute" || t === "gestern") return tag - (t === "gestern" ? regelMs("ein_tag_tage") : 0);
  if (d && EINHEIT[d[2]]) return jetzt - Number(d[1].replace(",", ".")) * EINHEIT_MS[EINHEIT[d[2]]];
  const ab = u ? new Date(jetzt).setHours(Number(u[1]), Number(u[2]), 0, 0) : /^\d{4}-\d{2}-\d{2}/.test(t) ? Date.parse(t.length === 10 ? `${t}T00:00` : t) : NaN;
  if (Number.isFinite(ab)) return ab > jetzt ? ab - regelMs("ein_tag_tage") : ab;
  throw new Error(`seit verstehe ich nicht: ${text}. Möglich: 12h, 30min, 3t, heute, gestern, 20:00, 2026-11-29T20:00.`);
}

const kurz = (x: unknown): string => klartext(String(x ?? "")).replace(/\s+/g, " ").trim().slice(0, regelZahl("kontext_eltern_zeichen"));
const satzAus = (x: unknown): string => { try { return String((JSON.parse(String(x)) as { satz?: string }).satz ?? x); } catch { return String(x ?? ""); } };

export function verlaufDaten(db: Register, f: { wer?: string; projekt?: string; seit: number }, jetzt: number) {
  const von = f.seit, team = !f.wer || f.wer === "team" || f.wer === "alle", wer = team ? mitarbeiter() : [String(f.wer)];
  if (!team && !mitarbeiter().includes(String(f.wer))) throw new Error(`Den Mitarbeiter ${f.wer} gibt es nicht; es gibt ${mitarbeiter().join(", ")} oder team.`);
  const passt = (a: Zeile) => wer.includes(String(a.verantwortlich)) && (!f.projekt || a.projekt === f.projekt), bewegt = bewegteAuftraege(db, von).filter(passt), ids = new Set(bewegt.map((a) => a.id));
  const laeufe = laeufeVon(db, wer, von).filter((l) => !f.projekt || ids.has(l.auftrag_id)), erledigt = [], offen = [];
  for (const liste of Map.groupBy(bewegt.filter((a) => a.quelle !== "dauerauftrag"), (a) => `${a.verantwortlich}|${a.titel}`).values()) {
    const a = liste.toSorted((x, y) => Number(y.geaendert) - Number(x.geaendert))[0], von_ = (art: string) => liste.flatMap((x) => ereignisse(db, { art, auftrag_id: String(x.id), seit: von })).sort((x, y) => Number(y.zeit) - Number(x.zeit));
    const fort = von_("fortschreibung")[0], fertig = von_("uebergang").find((e) => JSON.parse(String(e.daten)).nach === "erledigt" && e.auftrag_id === a.id);
    const basis = { auftrag_id: String(a.id), titel: klartext(String(a.titel)), wer: anzeigeName(String(a.verantwortlich)), projekt: (a.projekt as string | null) ?? null, beleg: kurz(fort?.beleg) };
    if (fertig && a.zustand === "erledigt") erledigt.push({ ...basis, um: Number(fertig.zeit), ergebnis: kurz(a.ergebnis ? satzAus(a.ergebnis) : fort?.satz ?? a.letzter_stand) });
    else offen.push({ ...basis, zustand: String(a.zustand), laeufe: laeufe.filter((l) => liste.some((x) => x.id === l.auftrag_id)).length, stand: kurz(fort?.satz ?? a.letzter_stand), wartet_auf: a.zustand === "wartet" ? kurz(a.wartet_auf) || null : null, neu: liste.some((x) => Number(x.erstellt) >= von) });
  }
  const bahnen = (team || wer.includes(regelText("bahnen_von"))) && (!f.projekt || f.projekt === regelText("bahnen_projekt")) ? (JSON.parse(wert(db, "bahnen:stand")?.wert ?? "{}").bahnen ?? []) as Bahn[] : null;
  const prs = (b: Bahn) => (b.gemergt ?? []).filter((g) => g.um >= von).map((g) => g.pr), titel = (b: Bahn) => ({ issue: b.issue, titel: b.titel ?? null });
  return { von, bis: jetzt, wer: team ? "team" : String(f.wer), projekt: f.projekt ?? null,
    laeufe: { anzahl: laeufe.length, abgebrochen: laeufe.filter((l) => l.zustand === "abgebrochen").length, kosten_cent: laeufe.reduce((s, l) => s + Number(l.kosten_cent), 0) },
    erledigt: erledigt.sort((x, y) => x.um - y.um), offen: offen.sort((x, y) => y.laeufe - x.laeufe),
    pakete: bahnen && { fertig: bahnen.filter((b) => b.zustand === "fertig" && (b.seit >= von || prs(b).length)).map((b) => ({ ...titel(b), um: b.seit, prs: prs(b) })).sort((x, y) => x.um - y.um),
      laufen: bahnen.filter((b) => b.zustand === "laeuft").map((b) => ({ ...titel(b), phase: b.phase, prs: prs(b) })), halten: bahnen.filter((b) => b.zustand === "halt" || b.zustand === "vergessen").map((b) => ({ ...titel(b), grund: kurz(b.grund) })) },
    entscheidungen: entscheidungenSeit(db, wer, von).map((e) => ((d) => ({ um: Number(e.zeit), art: d.art ?? "entscheidung", kern: kurz(d.kern ?? e.satz) }))(JSON.parse(String(e.daten)) as { art?: string; kern?: string })),
    fragen: fragenSeit(db, von).filter((q) => passt(q) || (!f.projekt && wer.includes(String(q.von)))).map((q) => ({ frage_id: String(q.id), um: Number(q.gestellt), text: kurz(q.text), zustand: String(q.zustand), antwort: q.antwort ? kurz(q.antwort) : null })) };
}

export function verlaufText(db: Register, f: { wer?: string; projekt?: string; seit: number }, jetzt: number): string {
  const v = verlaufDaten(db, f, jetzt), max = regelZahl("verlauf_zeilen"), t = (x: number) => new Date(x).toLocaleString("de-DE", { weekday: "short", day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" });
  const liste = <T>(l: T[], z: (x: T) => string) => [...l.slice(0, max).map(z), ...(l.length > max ? [`- und ${l.length - max} weitere`] : [])].join("\n") || "- nichts", wer = (a: { wer: string }) => (v.wer === "team" ? ` (${a.wer})` : "");
  return [`Verlauf ${v.wer === "team" ? "Team" : anzeigeName(v.wer)}${v.projekt ? `, Projekt ${v.projekt}` : ""} von ${t(v.von)} bis ${t(v.bis)}, aus dem Register. Nenne Ergebnisse mit Quelle (Auftrag, PR) und rate nichts dazu.`,
    `Läufe: ${v.laeufe.anzahl}, davon ${v.laeufe.abgebrochen} abgebrochen, Kosten ${(v.laeufe.kosten_cent / 100).toFixed(2)} €.`,
    `Fertig geworden (${v.erledigt.length}):\n${liste(v.erledigt, (a) => `- ${t(a.um)} „${a.titel}“${wer(a)} [Auftrag ${a.auftrag_id}]: ${a.ergebnis || "ohne Ergebnissatz"}${a.beleg ? ` Beleg: ${a.beleg}` : ""}`)}`,
    ...(v.pakete ? [`Pakete fertig (${v.pakete.fertig.length}):\n${liste(v.pakete.fertig, (b) => `- ${t(b.um)} #${b.issue} ${b.titel ?? ""}${b.prs.length ? ` · PR ${b.prs.join(", ")} gemergt` : ""}`)}`,
      `Pakete noch nicht fertig, laufen (Teil-PRs gemergt heißt nicht fertig): ${v.pakete.laufen.map((b) => `#${b.issue} ${b.titel ?? ""} (${b.phase}${b.prs.length ? `, Teil-PR ${b.prs.join(", ")} gemergt` : ""})`).join("; ") || "keine"}.`, `Pakete halten:\n${liste(v.pakete.halten, (b) => `- #${b.issue} ${b.titel ?? ""}: ${b.grund}`)}`] : []),
    `Daran gearbeitet, nicht fertig (${v.offen.length}):\n${liste(v.offen, (a) => `- „${a.titel}“${wer(a)} [Auftrag ${a.auftrag_id}, ${a.zustand}${a.neu ? ", neu" : ""}, ${a.laeufe} Läufe]: ${a.stand || "kein Stand"}${a.wartet_auf ? ` Wartet auf: ${a.wartet_auf}` : ""}`)}`,
    `Antonios Entscheidungen (${v.entscheidungen.length}):\n${liste(v.entscheidungen, (e) => `- ${t(e.um)} (${e.art}) ${e.kern}`)}`,
    `Fragen an Antonio (${v.fragen.length}):\n${liste(v.fragen, (q) => `- ${t(q.um)} „${q.text}“: ${q.zustand}${q.antwort ? `, Antwort ${q.antwort}` : ""}`)}`].join("\n\n");
}
