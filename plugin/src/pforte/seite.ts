import { fassungen, fassungHtml, seiten } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { seiteSetzen } from "../register/schreiben.ts";
import { lebensbereich, regelZahl } from "../regeln.ts";
import { anzeigeName } from "../team.ts";
import { leseRecht, WEGE_NAMEN } from "./lesen.ts";

const BRUECKE = ["lesen", "abo", "tun", "sagen", "oeffne", "merken", "gemerkt"];
const TUN = ["frage.antwort", "frage.gesehen", "abnahme.passt", "abnahme.nachbessern", "auftrag.anhalten", "auftrag.fortsetzen", "todo.erledigt", "projekt.abhaken", "eintrag.neu"];
const SPERREN: [RegExp, string][] = [
  [/(?:https?|wss?|ftp):\/\/|[\s"'=(,]\/\/[\w-]+\.\w|url\(\s*["']?\/\/|@import/i, "Die Seite nennt eine fremde Adresse. Sie hat kein Netz, alle Daten kommen über seneca.lesen."],
  [/<\s*(?:iframe|frame|base|object|embed|form|meta)\b/i, "Die Seite nutzt iframe, base, object, embed, form oder meta. Das gibt es in einer Seite nicht."],
  [/\b(?:fetch|XMLHttpRequest|WebSocket|EventSource|sendBeacon|importScripts)\b|\bimport\s*\(/, "Die Seite ruft das Netz auf (fetch, WebSocket oder ähnlich). Sie darf nur die Brücke seneca nutzen."],
  [/<[a-z][^>]*\s(?:src|href|action|poster|srcset)\s*=\s*["']?(?!#|data:image\/)/i, "Die Seite lädt eine Datei. Erlaubt sind nur Anker (#) und data:image."],
];

function seitePruefen(html: string, agent: string): void {
  if (!html.trim()) throw new Error("Die Seite ist leer.");
  if (Buffer.byteLength(html) > regelZahl("seite_kb") * 1024) throw new Error(`Die Seite ist größer als ${regelZahl("seite_kb")} KB.`);
  const sperre = SPERREN.find(([r]) => r.test(html));
  if (sperre) throw new Error(sperre[1]);
  const aufrufe = (name: string) => [...html.matchAll(new RegExp(`\\bseneca\\s*\\.\\s*${name}\\s*\\(\\s*(["'\`])([^"'\`]*)\\1`, "g"))].map((m) => m[2]);
  const fremd = [...html.matchAll(/\bseneca\s*\.\s*([A-Za-z_]\w*)/g)].map((m) => m[1]).find((n) => !BRUECKE.includes(n));
  if (fremd) throw new Error(`Die Brücke kennt seneca.${fremd} nicht; es gibt ${BRUECKE.join(", ")}.`);
  if (!/\bseneca\s*\.\s*(?:lesen|abo)\s*\(/.test(html)) throw new Error("Die Seite holt keine Daten, sie wäre eingefroren.");
  const wegUnbekannt = [...aufrufe("lesen"), ...aufrufe("abo")].find((w) => !WEGE_NAMEN.includes(w));
  if (wegUnbekannt) throw new Error(`Den Leseweg ${wegUnbekannt} gibt es nicht; es gibt ${WEGE_NAMEN.join(", ")}.`);
  const verwehrt = WEGE_NAMEN.filter((w) => !leseRecht(agent, w)).find((w) => new RegExp(`["'\`]${w}["'\`]`).test(html));
  if (verwehrt) throw new Error(`${anzeigeName(agent)} darf ${verwehrt} nicht lesen (Mandat).`);
  const tun = aufrufe("tun").find((a) => !TUN.includes(a));
  if (tun) throw new Error(`seneca.tun darf ${tun} nicht; erlaubt sind ${TUN.join(", ")}.`);
}

type Eingabe = { aktion?: string; id?: string; titel?: string; frage?: string; ort?: string; html?: string; bereich?: string; fassung?: string };

export function seiteWerkzeug(db: Register, k: { agent: string }, p: Eingabe): unknown {
  const eigene = seiten(db).filter((s) => s.besitzer === k.agent);
  const alt = p.id ? seiten(db).find((s) => s.id === p.id) : undefined;
  if (p.aktion === "liste") return { seiten: eigene.map((s) => ({ id: s.id, titel: s.titel, zustand: s.zustand, ...JSON.parse(String(s.werte)), fassungen: fassungen(db, String(s.id)).map((f) => f.hash) })) };
  if (p.id && !alt) throw new Error(`Die Seite ${p.id} gibt es nicht.`);
  if (alt && alt.besitzer !== k.agent) throw new Error(`Diese Seite gehört ${anzeigeName(String(alt.besitzer))}; ändern darf nur der Besitzer.`);
  const werte = alt ? JSON.parse(String(alt.werte)) : {}, setze = (s: { html: string; titel?: string; frage?: string; ort?: string; bereich?: string; was: string; zustand?: string }) => {
    const titel = s.titel ?? String(alt?.titel), frage = s.frage ?? werte.frage, ort = s.ort ?? werte.ort ?? "uebersichten";
    return { ...seiteSetzen(db, { id: p.id, titel, besitzer: k.agent, html: s.html, frage, ort, bereich: s.bereich ?? werte.bereich ?? lebensbereich(`${titel} ${frage}`, p.bereich), was: s.was, zustand: s.zustand }), titel };
  };
  if (p.aktion === "setzen") {
    if (!p.html || (!alt && (!p.titel || !p.frage))) throw new Error("setzen braucht html und bei einer neuen Seite titel und frage (ein Satz: Welche Frage beantwortet die Seite?).");
    if (String(p.titel ?? "").length > regelZahl("seite_titel_zeichen")) throw new Error(`Der Titel hat höchstens ${regelZahl("seite_titel_zeichen")} Zeichen.`);
    if (p.ort !== undefined && !/^(uebersichten|gespraech|projekt:.+)$/.test(p.ort)) throw new Error("ort ist uebersichten, gespraech oder projekt:<name>.");
    if (!alt && eigene.filter((s) => s.zustand !== "archiviert").length >= regelZahl("seiten_je_mitarbeiter_max")) throw new Error(`Du hast schon ${regelZahl("seiten_je_mitarbeiter_max")} Seiten; ändere eine vorhandene oder archiviere eine.`);
    if (!alt && seiten(db).filter((s) => s.zustand !== "archiviert").length >= regelZahl("seiten_max")) throw new Error(`Es gibt schon ${regelZahl("seiten_max")} Seiten, das ist die Grenze.`);
    try { seitePruefen(p.html, k.agent); } catch (e) { throw new Error(`${(e as Error).message}${alt ? " Die bisherige Fassung bleibt." : ""}`); }
    const r = setze({ html: p.html, titel: p.titel, frage: p.frage, ort: p.ort, bereich: p.bereich, was: "setzen" });
    return { seite_id: r.id, fassung: r.fassung, verweis: `seite:${r.id}`, titel: r.titel };
  }
  if (!alt) throw new Error("Diese Aktion braucht die id einer Seite (aktion: setzen, zeigen, zurueck, archivieren, liste).");
  if (p.aktion === "zeigen") return { seite_id: alt.id, fassung: werte.fassung, verweis: `seite:${alt.id}`, titel: alt.titel };
  if (p.aktion === "archivieren") return { seite_id: alt.id, ...setze({ html: fassungHtml(db, String(alt.id), werte.fassung) ?? "", was: "archivieren", zustand: "archiviert" }), zurueckholen: "setzen mit der id" };
  if (p.aktion === "zurueck") {
    const frueher = p.fassung ?? fassungen(db, String(alt.id)).map((f) => String(f.hash)).find((h) => h !== werte.fassung);
    const html = frueher ? fassungHtml(db, String(alt.id), frueher) : undefined;
    if (!html) throw new Error("Es gibt keine frühere Fassung.");
    return { seite_id: alt.id, ...setze({ html, was: "zurueck" }) };
  }
  throw new Error("aktion ist setzen, zeigen, zurueck, archivieren oder liste.");
}

export function seitenSicht(db: Register, bekannt: Record<string, unknown>, jetzt: number) {
  return { jetzt, seiten: seiten(db).filter((s) => s.zustand !== "archiviert").map((s) => {
    const w = JSON.parse(String(s.werte)), html = bekannt[String(s.id)] === w.fassung ? undefined : fassungHtml(db, String(s.id), w.fassung);
    return { id: s.id, titel: s.titel, besitzer: s.besitzer, von: anzeigeName(String(s.besitzer)), ort: w.ort, bereich: w.bereich ?? null, frage: w.frage, geaendert: s.stand, fassung: w.fassung, ...(html === undefined ? {} : { html }), neu: s.zuletzt_angesehen === null };
  }) };
}
