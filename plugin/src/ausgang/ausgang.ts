import { createHash } from "node:crypto";
import { antwortSatz, auftraege, ereignisse, fragen, hole, laufZurSitzung, ruht, uhr, unbestaetigt, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, befund, ereignis, frageBeantworten, frageStellen, uebergang } from "../register/schreiben.ts";
import { regelListe, regelText, regelZahl } from "../regeln.ts";
import { anzeigeName, mandat } from "../team.ts";
import { ausgefuehrt } from "./befehle.ts";
import { normalisiere, stufe } from "./kontakte.ts";

type Aufruf = { werkzeug: string; params: Record<string, unknown>; sitzung: string; agent: string; aufrufId?: string; ruhe: () => { grund: string; durchbruch: boolean } | undefined };
type Daten = { kanal: string; empfaenger: string[]; stufe: string; werkzeug: string };
type Nachricht = { kennung: string; text: string; vonAntonio: boolean };
type Urteil = { block: true; blockReason: string } | undefined;

const STRENGE = ["frei", "kurz_fragen", "ausfuehrlich"];
const gestartet = new Map<string, { schluessel: string; sitzung: string; daten: Daten }>();

function trifft(eintrag: string, a: Aufruf): boolean {
  const trenner = eintrag.indexOf("~");
  const werkzeug = trenner < 0 ? eintrag : eintrag.slice(0, trenner);
  if (!werkzeug.split("|").includes(a.werkzeug)) return false;
  const muster = eintrag.slice(trenner + 1);
  const gross = muster.startsWith("(?i)");
  const ziel = String(a.params.command ?? a.params.path ?? a.params.file_path ?? "");
  return trenner < 0 || new RegExp(gross ? muster.slice(4) : muster, gross ? "i" : "").test(ziel);
}

const gesperrt = (a: Aufruf): string | undefined => regelListe("aussen_gesperrt").find((e) => trifft(e, a));
const SPERRGRUND: [RegExp, string][] = [[/osascript|curl|stripe|sendmail|api\./, "Außenkontakt geht nur über die Seneca-Freigabe."], [/push/, "Force-Push und Löschen von Zweigen sind gesperrt. Normal pushen oder einen neuen Zweig nehmen."], [/ssh|\.env|pem|Keychains|credentials|security/, "Schlüssel und Zugangsdaten liest kein Mitarbeiter. Fehlt ein Zugang, frag Antonio einmal und arbeite ohne ihn weiter."], [/sqlite3/, "Das Register ändert nur Seneca über die seneca-Werkzeuge."], [/openclaw/, "OpenClaw-Verwaltung ist gesperrt."], [/./, "Löschen ist gesperrt. Verschieb ins Archiv."]], sperrgrund = (regel: string) => ["Dieses Werkzeug ist gesperrt.", regel.includes("~") && SPERRGRUND.find(([r]) => r.test(regel))?.[1], "Nicht anders wiederholen."].filter(Boolean).join(" ");

function aussenWerkzeug(a: Aufruf): { kanal: string; freiwillig: boolean; roh: unknown } | undefined {
  const z = regelListe("aussen_werkzeuge").map((e) => e.split("/")).find(([w]) => trifft(w, a));
  if (!z) return undefined;
  const feld = z[2].replace("?", "");
  const roh = z[0].includes("~") ? String(a.params.command).match(new RegExp(`"${feld}"\\s*:\\s*"([^"]+)"`))?.[1] : a.params[feld];
  return { kanal: z[1], freiwillig: z[2].endsWith("?"), roh };
}

function zielAgent(a: Aufruf): string | undefined {
  if (!regelListe("unteragent_werkzeuge").includes(a.werkzeug)) return undefined;
  const sitzung = String(a.params.sessionKey ?? "");
  return String(a.params.agentId ?? (sitzung.startsWith("agent:") ? sitzung.split(":")[1] : a.agent));
}

function unteragent(db: Register, a: Aufruf, ziel: string): Urteil {
  const ruhend = [a.agent, ziel].find((w) => ruht(db, w, uhr.jetzt()));
  if (ruhend) return sperre(db, a, `${ruhend} ruht. Kein Unteragent und keine Nachricht an ihn.`);
  if (ziel !== a.agent && !mandat(a.agent).befugnisse.unterauftrag_an.includes(ziel)) return sperre(db, a, `${ziel} steht nicht in deinem Mandat. Vergib die Arbeit mit seneca_auftrag.`);
  return undefined;
}

function anrufAntonio(db: Register, a: Aufruf, auftragId: string, kanal: string, empfaenger: string[]): Urteil {
  const eigene = wert(db, "profil:telefon")?.wert;
  if (kanal !== "anruf" || !eigene || empfaenger.some((e) => e !== normalisiere(eigene))) return sperre(db, a, "In diesem Auftrag darfst du nur Antonio auf seiner Nummer anrufen.", auftragId);
  const r = a.ruhe();
  if (r && !r.durchbruch) return sperre(db, a, `Antonio hat jetzt Ruhe (${r.grund}). Es geht kein Anruf hinaus.`, auftragId);
  return starten(db, a, `anruf_antonio:${auftragId}`, { kanal, empfaenger, stufe: "eigene_nummer", werkzeug: a.werkzeug });
}

function liveArt(a: Pick<Aufruf, "werkzeug" | "params">): { art: string; befehl: string } | undefined {
  const texte = [[a.werkzeug, a.params.action].filter((x) => typeof x === "string").join(" "), ...(typeof a.params.command === "string" ? ausgefuehrt(a.params.command) : [])];
  for (const [art, regel] of [["gateway", regelText("gateway_muster")], ["live", regelText("live_muster")]]) {
    const befehl = texte.find((t) => new RegExp(regel).test(t));
    if (befehl) return { art, befehl };
  }
  return undefined;
}

const LIVE_PLAN: [RegExp, (m: RegExpMatchArray) => string][] = [
  [/gh\s+pr\s+merge\s+(\d+)(?:.*?-R\s+(\S+))?/, (m) => `PR ${m[1]}${m[2] ? ` bei ${m[2]}` : ""} in den Hauptstand übernehmen`], [/git\s+push\b.*\b(main|master)\b/, () => "Code direkt in den Hauptstand schieben"],
  [/gateway|openclaw|systemctl/, () => "das Gateway neu starten"], [/npm\s+publish/, () => "ein Paket öffentlich veröffentlichen"], [/./, () => "eine neue Fassung live ausliefern"],
];
const livePlan = (befehl: string) => LIVE_PLAN.map(([r, f]) => (m => m && f(m))(befehl.match(r))).find(Boolean)!;

function sperre(db: Register, a: Aufruf, satz: string, auftragId?: string): Urteil {
  befund(db, { art: "gesperrt", auftrag_id: auftragId, satz: `${a.werkzeug}: ${satz}` });
  return { block: true, blockReason: satz };
}

function bezug(db: Register, a: Aufruf): string {
  const l = laufZurSitzung(db, a.sitzung);
  if (l && ["startet", "laeuft", "haengt"].includes(String(l.zustand))) return String(l.auftrag_id);
  const da = auftraege(db, ["geparkt"]).find((x) => x.arbeitsart === "aussenkontakt" && x.wortlaut_quelle === a.sitzung);
  if (da) return String(da.id);
  return auftragAnlegen(db, {
    art: "idee", wortlaut: `Außenkontakt aus dem Gespräch ${a.sitzung}`, wortlaut_quelle: a.sitzung, titel: `${a.werkzeug} aus dem Gespräch`, ziel: "Außenkontakt nach Freigabe",
    abnahme: "Ergebnis des Werkzeugs", abnahme_durch: "beleg", pruefer_noetig: false, verantwortlich: regelText("dauerauftraege_von"), auftraggeber: "antonio",
    quelle: "du", bereich: "Privat", arbeitsart: "aussenkontakt",
  }).id;
}

function freigabeGilt(db: Register, schluessel: string, gleich: (f: Zeile) => boolean): "ja" | "wartet" | "nein" | "abgelehnt" {
  const f = [...fragen(db, "beantwortet"), ...fragen(db, "offen")].filter((x) => x.ausgang_schluessel === schluessel || gleich(x)).sort((x, y) => Number(x.gestellt) - Number(y.gestellt)).at(-1);
  if (!f) return "nein";
  if (f.zustand === "offen") return "wartet";
  if (f.antwort === "nein") return "abgelehnt";
  const wirkt = ereignisse(db, { art: "frage.wirkt", frage_id: String(f.id), grenze: 1 }).length > 0;
  return f.antwort === "ja" && wirkt ? "ja" : f.antwort === "ja" ? "wartet" : "nein";
}

function starten(db: Register, a: Aufruf, schluessel: string, daten: Daten): Urteil {
  if (!ereignis(db, { art: "ausgang.gestartet", schluessel, daten }, true)) return { block: true, blockReason: "Schon ausgeführt. Nichts geht doppelt hinaus." };
  if (a.aufrufId) gestartet.set(a.aufrufId, { schluessel, sitzung: a.sitzung, daten });
  return undefined;
}

const paketNummern = (a: Aufruf): string[] => [...String(a.params.command ?? "").matchAll(new RegExp(regelText("paket_start_muster"), "g"))].flatMap((m) => m[1].split(/\s+/));

function paketStart(db: Register, a: Aufruf): Urteil {
  const nr = paketNummern(a).find((n) => freigabeGilt(db, `paket:${n}`) !== "ja");
  if (!nr) return undefined;
  const auftragId = bezug(db, a);
  if (freigabeGilt(db, `paket:${nr}`) === "nein" && !fragen(db, "offen").some((f) => String(f.ausgang_schluessel).startsWith("paket:"))) {
    frageStellen(db, {
      auftrag_id: auftragId, von: "ausgang", art: "freigabe", wirkung_aussen: "live", ausgang_schluessel: `paket:${nr}`, text: `Paket ${nr} bauen und in den Hauptstand bringen lassen? Freigeben?`,
      was_passiert_ist: `${anzeigeName(a.agent)} will Paket ${nr} bauen lassen. Ohne dein Ja wird es weder gebaut noch in den Hauptstand gebracht.`, wenn_nichts: "Das Paket wird nicht gebaut.", empfehlung: "Freigeben, wenn das Paket gebaut werden soll.",
      optionen: [{ wert: "ja", text: "Freigeben", folge: "Das Paket wird gebaut und geprüft." }, { wert: "nein", text: "Nicht freigeben", folge: "Das Paket bleibt liegen." }],
    });
  }
  return sperre(db, a, `Paket ${nr} hat Antonio nicht freigegeben: Es wird weder gebaut noch in den Hauptstand gebracht. Schreibe fort; nach seinem Ja startet dich der Arbeitsdienst neu.`, auftragId);
}

function vorWerkzeug(db: Register, a: Aufruf, n?: Nachricht): Urteil {
  const lauf = laufZurSitzung(db, a.sitzung), offen = lauf && ["startet", "laeuft", "haengt"].includes(String(lauf.zustand)) && a.werkzeug !== "seneca_verstanden" ? unbestaetigt(db, String(lauf.auftrag_id)) : undefined;
  if (offen) return sperre(db, a, antwortSatz(db, String(offen.frage_id)), String(lauf?.auftrag_id));
  const regel = gesperrt(a);
  if (regel) return sperre(db, a, sperrgrund(regel), lauf && ["startet", "laeuft", "haengt"].includes(String(lauf.zustand)) ? String(lauf.auftrag_id) : undefined);
  const ziel = zielAgent(a);
  if (ziel !== undefined) return unteragent(db, a, ziel);
  const paket = paketStart(db, a);
  if (paket) return paket;
  const live = liveArt(a);
  if (live?.art === "gateway" && a.agent !== regelText("bausystem")) return sperre(db, a, "Kein Agent startet das Gateway neu. Nur der Bauablauf mit Antonios Ja.");
  if (live && (live.art === "gateway" || mandat(a.agent).befugnisse.live_nur_mit_ja)) return freigeben(db, a, bezug(db, a), { kanal: live.art, empfaenger: [], stufe: "ausfuehrlich", werkzeug: a.werkzeug }, n, live.befehl);
  const w = aussenWerkzeug(a);
  if (!w) return undefined;
  const empfaenger = (Array.isArray(w.roh) ? w.roh : [w.roh]).filter((e): e is string => typeof e === "string" && e.length > 0).map(normalisiere);
  if (!empfaenger.length) return w.freiwillig ? undefined : sperre(db, a, "Empfänger nicht erkennbar.");
  const auftragId = bezug(db, a);
  if (hole(db, "auftrag", auftragId).arbeitsart === "anruf_antonio") return anrufAntonio(db, a, auftragId, w.kanal, empfaenger);
  const stufen = empfaenger.map((e) => stufe(db, e));
  const unbekannt = empfaenger[stufen.indexOf(undefined)];
  if (unbekannt) {
    if (!fragen(db, "offen").some((f) => f.art === "stufe_festlegen" && f.ausgang_schluessel === unbekannt)) {
      frageStellen(db, {
        auftrag_id: auftragId, von: "ausgang", art: "stufe_festlegen", text: `Wer ist ${unbekannt}?`, ausgang_schluessel: unbekannt, wirkung_aussen: w.kanal,
        was_passiert_ist: `${a.werkzeug} soll ${unbekannt} erreichen. Der Kontakt hat noch keine Stufe.`, wenn_nichts: "Es geht nichts hinaus.", empfehlung: "kurz fragen",
        optionen: STRENGE.map((s) => ({ wert: s, text: s.replace("_", " "), folge: s === "frei" ? "Geht künftig ohne Frage hinaus." : "Vor jedem Kontakt kommt eine Frage." })),
      });
    }
    return sperre(db, a, `Unbekannter Empfänger ${unbekannt}: erst die Stufe festlegen. Nichts wurde gesendet.`, auftragId);
  }
  const strengste = STRENGE[Math.max(...stufen.map((s) => STRENGE.indexOf(String(s))))];
  return freigeben(db, a, auftragId, { kanal: w.kanal, empfaenger, stufe: strengste, werkzeug: a.werkzeug }, n);
}

function freigeben(db: Register, a: Aufruf, auftragId: string, daten: Daten, n?: Nachricht, liveBefehl?: string): Urteil {
  const inhalt = JSON.stringify(Object.fromEntries(Object.entries(a.params).sort())), tat = liveBefehl && livePlan(liveBefehl), hash = (s: string) => createHash("sha256").update(s).digest("hex");
  const schluessel = hash([auftragId, daten.kanal, daten.empfaenger.join(","), tat || inhalt].join("|")), start = tat ? `${schluessel}:${hash(inhalt)}` : schluessel;
  if (daten.stufe === "frei") return starten(db, a, start, daten);
  const freigabe = freigabeGilt(db, schluessel, (f) => !!tat && f.von === "ausgang" && f.auftrag_id === auftragId && f.wirkung_aussen === daten.kanal && String(f.text).includes(` will ${tat}. `));
  if (freigabe === "ja") return starten(db, a, start, daten);
  if (freigabe === "abgelehnt") return { block: true, blockReason: "Antonio hat das für diesen Auftrag abgelehnt. Nichts ging hinaus; nicht erneut versuchen." };
  if (freigabe === "wartet") return { block: true, blockReason: "Freigabe ist angefragt. Schreibe fort; nach der Freigabe startet dich der Arbeitsdienst neu." };
  const ausfuehrlich = daten.stufe === "ausfuehrlich";
  const auftrag = hole(db, "auftrag", auftragId);
  const eigene = wert(db, "profil:telefon")?.wert;
  const anAntonio = daten.empfaenger.length > 0 && !!eigene && daten.empfaenger.every((e) => e === normalisiere(String(eigene)));
  const wen = anAntonio ? "dich" : String(a.params.recipient_name ?? "") || daten.empfaenger.join(", "), titel = String(auftrag.titel);
  const was = [a.params.briefing, a.params.objective, a.params.subject].find((x) => typeof x === "string" && x.trim()), inhalt_satz = was ? ` Inhalt: ${String(was).trim()}` : "";
  const test = /staging/i.test(`${a.werkzeug} ${a.params.command ?? ""}`), befehl = String(a.params.command ?? a.params.action ?? a.werkzeug);
  const satz = daten.kanal === "anruf" ? {
    text: `${test ? "Testanruf über Staging" : "Echter Anruf"} an ${wen || "eine unbekannte Nummer"} freigeben?`, wenn: `Niemand wird angerufen. „${titel}“ wartet weiter.`,
    was: `${anzeigeName(a.agent)} möchte ${wen} anrufen, ${test ? "über Hermes-Staging, die Testumgebung" : "über Hermes live, ein echter Anruf"}${anAntonio ? "; angerufen wirst nur du, kein Kunde" : ""}. Anlass: ${titel}.${inhalt_satz}`,
  } : daten.kanal === "live" || daten.kanal === "gateway" ? {
    text: `${anzeigeName(a.agent)} will ${tat}. Freigeben?`, wenn: `Es geschieht nichts. „${titel}“ wartet weiter.`,
    was: `${anzeigeName(a.agent)} will ${tat}. Das wirkt auf Live: ${daten.kanal === "gateway" ? "alle Mitarbeiter sind kurz weg" : "aus dem Hauptstand wird an die Kunden ausgeliefert"}. Anlass: ${titel}. Befehl: ${befehl.slice(0, regelZahl("kontext_eltern_zeichen"))}`,
  } : {
    text: `Nachricht an ${wen || a.werkzeug} freigeben?`, wenn: `Es geht nichts hinaus. „${titel}“ wartet weiter.`, was: `${anzeigeName(a.agent)} möchte ${wen} etwas schicken. Anlass: ${titel}.${inhalt_satz}`,
  };
  const frage = frageStellen(db, {
    auftrag_id: auftragId, von: "ausgang", art: ausfuehrlich ? "ausfuehrliches_ja" : "freigabe", wirkung_aussen: daten.kanal, ausgang_schluessel: schluessel,
    inhalt_hash: ausfuehrlich ? createHash("sha256").update(inhalt).digest("hex") : undefined, roh: inhalt, text: satz.text, was_passiert_ist: satz.was, wenn_nichts: satz.wenn,
    empfehlung: anAntonio ? "Freigeben, wenn du gerade angerufen werden kannst." : "Freigeben, wenn der Inhalt stimmt.",
    optionen: [{ wert: "ja", text: "Freigeben", folge: anAntonio ? "Dein Telefon klingelt nach 5 Sekunden." : "Geht nach 5 Sekunden los." }, { wert: "nein", text: "Nicht freigeben", folge: satz.wenn }],
  });
  ereignis(db, { art: "ausgang.vorgemerkt", auftrag_id: auftragId, frage_id: frage, schluessel, daten });
  const eigenerBefehl = n?.vonAntonio && !ausfuehrlich && daten.empfaenger.some((e) => n.text.toLowerCase().includes(e)) && Object.values(a.params).some((v) => typeof v === "string" && v.length > 3 && n.text.includes(v));
  if (eigenerBefehl && n) frageBeantworten(db, { frage_id: frage, antwort: "ja", geraet: "gespraech", kennung: n.kennung });
  return { block: true, blockReason: eigenerBefehl ? "Dein Befehl gilt als Freigabe. In 5 Sekunden noch einmal aufrufen, dann geht es hinaus." : "Freigabe ist angefragt. Schreibe fort; nach der Freigabe startet dich der Arbeitsdienst neu." };
}

export function pruefeAufruf(db: Register, a: Aufruf, n?: Nachricht): Urteil {
  try {
    return vorWerkzeug(db, a, n);
  } catch (fehler) {
    const betroffen = aussenWerkzeug(a) || gesperrt(a) || liveArt(a) || paketNummern(a).length > 0 || zielAgent(a) !== undefined;
    return betroffen ? { block: true, blockReason: `Ausgang gesperrt wegen Fehler: ${(fehler as Error).message}` } : undefined;
  }
}

export function nachWerkzeug(db: Register, aufrufId: string | undefined, fehler?: string): void {
  const g = aufrufId ? gestartet.get(aufrufId) : undefined;
  if (!g || !aufrufId) return;
  gestartet.delete(aufrufId);
  ereignis(db, { art: "ausgang.ergebnis", schluessel: g.schluessel, daten: { ergebnis: fehler ? "fehlgeschlagen" : "ok", rueckmeldung: fehler ?? null } });
  for (const e of fehler || g.daten.kanal !== "nachricht" ? [] : g.daten.empfaenger) {
    const name = wert(db, `name:${e}`)?.wert ?? e;
    ereignis(db, { art: "quittung", schluessel: g.sitzung, daten: { teil: `Nachricht an ${name}`, name, raus: true } });
  }
}

export function unteragentMerken(db: Register, sitzung: string, daten: Record<string, unknown>, von: string): void {
  const l = laufZurSitzung(db, von);
  ereignis(db, { art: "unteragent", wer: von.split(":")[1], schluessel: sitzung, auftrag_id: l ? String(l.auftrag_id) : undefined, lauf_id: l ? String(l.id) : undefined, daten });
}

export function unteragentEnde(db: Register, sitzung: string, verbrauch: object): void {
  if (ereignisse(db, { art: "unteragent", schluessel: sitzung, grenze: 1 }).length) ereignis(db, { art: "unteragent.ende", schluessel: sitzung, daten: verbrauch });
}

export function unklarePruefen(db: Register): void {
  for (const f of fragen(db, "offen").filter((x) => x.von === "ausgang" && ["live", "gateway"].includes(String(x.wirkung_aussen)))) {
    const params = JSON.parse(String(f.roh ?? "{}"));
    if (typeof params.command !== "string" || liveArt({ werkzeug: "exec", params })) continue;
    uebergang(db, "frage", String(f.id), "zurueckgezogen", "ausgang", { grund: "Fehlalarm: Befehl liefert nichts aus." });
    if (hole(db, "auftrag", String(f.auftrag_id)).zustand === "wartet") uebergang(db, "auftrag", String(f.auftrag_id), "bereit", "fehlalarm", { naechster_anlass: uhr.jetzt() });
  }
  const fertig = new Set(ereignisse(db, { art: "ausgang.ergebnis" }).map((e) => e.schluessel));
  for (const e of ereignisse(db, { art: "ausgang.gestartet" }).filter((x) => !fertig.has(x.schluessel))) {
    const d = JSON.parse(String(e.daten));
    ereignis(db, { art: "ausgang.ergebnis", schluessel: String(e.schluessel), daten: { ergebnis: "unklar" } });
    const v = ereignisse(db, { art: "ausgang.vorgemerkt", schluessel: String(e.schluessel).split(":")[0], grenze: 1 })[0];
    const auftragId = v?.auftrag_id ? String(v.auftrag_id) : undefined;
    if (!auftragId) {
      befund(db, { art: "risiko", satz: `${d.werkzeug} an ${d.empfaenger.join(", ")} wurde vielleicht ausgeführt. Bitte prüfen.` });
      continue;
    }
    frageStellen(db, {
      auftrag_id: auftragId, von: "ausgang", art: "ja_nein", wirkung_aussen: "keine", text: `${d.werkzeug} an ${d.empfaenger.join(", ")} wurde vielleicht ausgeführt. Bitte prüfen.`,
      was_passiert_ist: "Der Server ist zwischen Start und Ergebnis ausgefallen.", wenn_nichts: "Es wird nichts wiederholt.", empfehlung: "Beim Empfänger nachsehen.",
      optionen: [{ wert: "ja", text: "Ist angekommen", folge: "Erledigt." }, { wert: "nein", text: "Ist nicht angekommen", folge: "Der Auftrag fragt neu." }],
    });
  }
}
