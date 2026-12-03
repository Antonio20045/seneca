import { aktiveLaeufe, antwortSatz, freiStandard, auftraege, ereignisse, fragtAntonio, hole, kinder, kostenSeit, laeufe, laufZurSitzung, offeneFrage, ruht, uebergaben, uhr, unbestaetigt, wartetAufAntonio, wasGilt, wert, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, auftragSetzen, echt, befund, modellaufrufSchreiben, ereignis, fortschreibung, frageBeantworten, frageStellen, kurzFrage, ohneNummern, laufAnlegen, laufEnde, laufSchritt, schritt, uebergang, vorschlagAnlegen, wertSetzen, type NeueFrage } from "../register/schreiben.ts";
import { naechsteUhrzeit, regelListe, regelMs, regelText, regelUhrzeitNach, regelZahl, EINHEIT_MS } from "../regeln.ts";
import { bauregeln, mandat, mitarbeiter, rolle } from "../team.ts";
import { aboFehler, aboFrei, aboReihenfolge } from "./abo.ts";
import { bahnenOffen } from "./bahnen.ts";
import { euro, kostenCent } from "./kosten.ts";
import { FREI, freiGrund, freiKette, freiMoeglich, freiSperren, freiWieder, freiWiederVerbraucht, waehle, weichFest } from "./modell.ts";
import { knoten } from "./rechenknoten.ts";
import { nachfassen, rundgangSicht, rundgangVorbereiten, tempoSatz } from "./rundgang.ts";

export type Starter = (p: { sessionKey: string; message: string; model: string; idempotencyKey: string; werkzeuge: string[]; abos: string[] }) => Promise<{ runId: string }>;
type SkillLeser = (mitarbeiter: string, arbeitsart: string) => string | undefined;
type Nachricht = { kennung: string; text: string; vonAntonio: boolean };

const AKTIV = ["startet", "laeuft", "haengt"];
const nachrichten = new Map<string, Nachricht>();
type Verlaufszeile = { role?: string; content?: string | { text?: string }[]; idempotencyKey?: string; provenance?: { kind?: string }; __openclaw?: { transport?: { clients?: { mode?: string }[] } } };

export function merkeNachricht(sitzung: string, verlauf: unknown[]): void {
  const m = verlauf.at(-1) as Verlaufszeile | undefined;
  const text = typeof m?.content === "string" ? m.content : (m?.content ?? []).map((b) => b.text ?? "").join("");
  if (m?.role !== "user" || !m.idempotencyKey) nachrichten.delete(sitzung);
  else nachrichten.set(sitzung, { kennung: m.idempotencyKey, text, vonAntonio: m.provenance?.kind === "external_user" && !!m.__openclaw?.transport?.clients?.some((c) => c.mode === "ui") });
}

export const nachrichtVon = (sitzung: string): Nachricht | undefined => nachrichten.get(sitzung);
const antonios = (sitzung: string, kennung?: string) => [nachrichten.get(sitzung)].find((n) => n?.vonAntonio && (!kennung || n.kennung === kennung));

export function naechsterTermin(a: Zeile, jetzt: number): number {
  const zeiten: Record<string, () => string[]> = { rundgang: () => mandat(String(a.verantwortlich)).rundgang, morgenbericht: () => [regelText("morgenbericht_um")], rueckblick: () => [regelText("rueckblick_um")], briefing: () => [regelText("briefing_um")] };
  return Math.min(...zeiten[String(a.arbeitsart)]().map((z) => naechsteUhrzeit(z, jetzt)));
}

export function zurueckMitWartezeit(db: Register, a: Zeile, anlass: string, sofort = false, pause = 0): void {
  const n = Number(a.fehlversuche) + (sofort ? 0 : 1), warten = sofort ? pause : Math.min(regelMs("lauf_wiederholen_start_min") * 2 ** (n - 1), regelMs("lauf_wiederholen_max_h"));
  const felder = { naechster_anlass: uhr.jetzt() + warten, fehlversuche: n };
  if (a.zustand === "bereit") auftragSetzen(db, String(a.id), felder, `Neuer Versuch nach ${anlass}.`);
  else uebergang(db, "auftrag", String(a.id), "bereit", anlass, felder);
}

const OFFEN = ["bereit", "laeuft", "wartet", "wartet_auf_abnahme", "geparkt"];
const OHNE_FRAGE = "Du wartest auf Antonio, hast ihn aber nichts gefragt. Stelle ihm die Frage mit seneca_frage (der Auftrag wartet dann von selbst) oder arbeite ohne ihn weiter.";

function startFehlerAnEngineering(db: Register, a: Zeile, grund: string): void {
  const an = regelText("bausystem"), schluessel = `startfehler:${grund.replace(/\W+/g, " ").trim().slice(0, regelZahl("start_fehler_schluessel_zeichen"))}`;
  if (Number(a.fehlversuche) < regelZahl("start_fehler_auftrag_ab") || auftraege(db, OFFEN).some((x) => x.wortlaut_quelle === schluessel)) return;
  befund(db, { art: "fehler", auftrag_id: String(a.id), satz: `${a.verantwortlich} startet nicht, mehrfach gleich abgelehnt. ${grund}` });
  auftragAnlegen(db, { art: "eigener", quelle: "eigene_idee", wortlaut: `${a.verantwortlich} kann „${a.titel}“ nicht starten, ${a.fehlversuche} Versuche gleich abgelehnt. Fehlermeldung: ${grund}`, wortlaut_quelle: schluessel,
    titel: `Start scheitert: ${grund.replace(/^Start abgelehnt: (Error: )?/, "").slice(0, regelZahl("titel_zeichen"))}`, ziel: "Mitarbeiter starten wieder; Ursache im Plugin behoben, sonst genau beschrieben, wer sie beheben muss.",
    abnahme: "Ein Start gelingt wieder, mit Beleg", abnahme_durch: "beleg", verantwortlich: an, auftraggeber: regelText("dauerauftraege_von"), bereich: mandat(an).bereich[0], arbeitsart: "bauen" });
}


export async function starteLauf(db: Register, a: Zeile, starte: Starter): Promise<string> {
  const jetzt = uhr.jetzt(), wer = String(a.verantwortlich), ruht = wert(db, `ruht:${wer}`);
  if (ruht?.wert === "ja" && (ruht.gueltig_bis ?? Infinity) > jetzt) {
    auftragSetzen(db, String(a.id), { naechster_anlass: Math.min(ruht.gueltig_bis ?? Infinity, jetzt + regelMs("ruht_pruefen_h")) }, `${wer} ruht.`);
    return "ruht";
  }
  const m = mandat(wer);
  if (aktiveLaeufe(db).length >= regelZahl("parallel_max") + Number(a.arbeitsart === "bahnen")) return "voll";
  let { stufe, modell, ort, lokal } = waehle(a, m, freiStandard(db));
  if (stufe === "gemini") {
    const kette = freiKette(db, a), belegt = new Set(aktiveLaeufe(db).map((l) => String(l.modell))), offen = kette.find((k) => !belegt.has(k));
    if (kette.length && !offen) return "belegt";
    if (offen) { modell = offen, freiWiederVerbraucht(db, a); if (weichFest(a, freiStandard(db)) && !laeufe(db, String(a.id)).length) befund(db, { art: "modellwahl", auftrag_id: String(a.id), satz: `Ersteller wollte ${a.stufe_fest}; frei zuerst.` }); }
    else { const pin = weichFest(a, freiStandard(db)) ?? "haiku"; ({ stufe, modell, ort } = waehle({ ...a, stufe_fest: pin }, m, [], true)), befund(db, { art: "eskalation", auftrag_id: String(a.id), satz: `Alle freien Modelle gesperrt oder gescheitert, dieser Lauf auf ${pin}.` }); }
  }
  const frei = FREI.includes(stufe);
  const abos = aboReihenfolge(db, jetzt, true, wer);
  if (!abos.length && !frei) return "abos";
  const verbunden = knoten(db), name = regelText("rechenknoten_name");
  if (ort === "mac" || (ort === "rechenknoten" && !verbunden.some((k) => k.name === name))) return "ort";
  const ollama = lokal && verbunden.some((k) => k.ollama);
  const zusatz = [ollama ? " Textarbeit über node_inference (discover, dann run) auf dem lokalen Modell." : "", ort === "rechenknoten" ? ` Schwere Befehle mit exec host=${name}.` : ""].join("");
  const laufId = laufAnlegen(db, { auftrag_id: String(a.id), mitarbeiter: wer, anlass: String(a.anlass ?? "neu"), art: "werkzeug", ort, stufe, modell, abo: frei ? undefined : abos[0] });
  const lauf = hole(db, "lauf", laufId);
  if (a.arbeitsart === "rundgang") rundgangVorbereiten(db, a, jetzt);
  try {
    const { runId } = await starte({
      sessionKey: String(lauf.sitzung), message: `Arbeite am Auftrag „${a.titel}“. Der Auftrag steht oben im Kontext.${zusatz}`, model: frei ? modell : `${modell}@${abos[0]}`, idempotencyKey: laufId, werkzeuge: ollama ? ["node_inference"] : [], abos,
    });
    laufSchritt(db, laufId, `arbeitet an ${a.titel}`, { run_id: runId });
  } catch (fehler) {
    if (frei) freiSperren(db, modell, String(fehler), true);
    const abo = frei ? undefined : aboFehler(db, abos[0], String(fehler), uhr.jetzt(), wer), grund = abo ?? `Start abgelehnt: ${String(fehler)}`, wieder = !abo && laeufe(db, String(a.id)).at(-2)?.grund === grund;
    laufEnde(db, laufId, "abgebrochen", { grund });
    zurueckMitWartezeit(db, hole(db, "auftrag", String(a.id)), "start_abgelehnt", !!abo);
    if (wieder) startFehlerAnEngineering(db, hole(db, "auftrag", String(a.id)), grund);
  }
  return "gestartet";
}

function anlassSatz(db: Register, a: Zeile): string {
  const wirkt = ereignisse(db, { art: "frage.wirkt", auftrag_id: String(a.id), grenze: 1 })[0];
  const kind = { kind_haengt: "Ein Unterauftrag hängt (siehe Unteraufträge). Arbeite an dem weiter, was nicht davon abhängt.", kind_fertig: "Ein Unterauftrag ist fertig (siehe Unteraufträge). Nimm ihn ab; fehlt nur Antonios Freigabe, frag ihn danach. Dann prüf, welches offene Paket jetzt ohne Antwort geht.", kind_antwort: "Antonio hat eine Frage an einem Unterauftrag beantwortet (siehe Unteraufträge). Mach dort weiter.", herausforderung: "Seneca fordert dich heraus (siehe Befund): Was würde die Restzeit halbieren? Prüf den kritischen Pfad neu und zieh den größten Hebel jetzt.", uebergabe: "Deine Übergabe an einen Kollegen hat sich bewegt (siehe Befund und Unteraufträge). Aufgenommen: weiter warten oder weiterarbeiten. Angehalten oder verworfen: kläre es mit ihm (nachfassen) oder gib es Seneca; ist es Antonios Sache, sag es ihm." }[String(a.anlass)];
  if (kind) return `Anlass: ${kind}`;
  if (!wirkt || !["antwort", "freigabe"].includes(String(a.anlass))) return `Anlass: ${a.anlass}.`;
  return `Anlass: ${antwortSatz(db, String(wirkt.frage_id))}`;
}

export function kontext(db: Register, sitzung: string, skill: SkillLeser): string | undefined {
  const l = laufZurSitzung(db, sitzung), wer0 = sitzung.split(":")[1];
  if (!l || !AKTIV.includes(String(l.zustand))) return mitarbeiter().includes(wer0) ? `${rolle(wer0)}\n\n${wasGilt(db, wer0)}` : undefined;
  const wer = String(l.mitarbeiter), a = hole(db, "auftrag", String(l.auftrag_id)), m = mandat(wer), eltern = a.eltern_id ? hole(db, "auftrag", String(a.eltern_id)) : undefined;
  const verbraucht = kostenSeit(db, 0, { auftrag_id: String(a.id) }), klein = FREI.includes(String(l.stufe) as never);
  const teile: [string, boolean][] = [
    [`Seneca-Lauf ${l.id}. Am Ende rufst du seneca_fortschreiben auf: letzter Stand, Beleg, nächster Schritt, Ergebnis weiter, wartet oder fertig. Hängt ein Teil an einem Unterauftrag, einer Frage oder einem Zugang, arbeite am nächsten Teil weiter, der nicht davon abhängt, und schreib weiter fort; wartet nur, wenn kein Teil mehr ohne das geht. Fertig meldest du selbst mit deinem eigenen Beleg; einen Prüfer gibt es nicht. Ob etwas Antonios Sache ist, sagt sein Grundsatz oben unter „Was gilt“; alles andere entscheidest und tust du selbst. Ist es seine Sache, frag ihn mit seneca_frage samt Empfehlung (kurze Überschrift, Antwort-Etiketten höchstens drei Wörter, langer Text in folge), statt es nur in den nächsten Schritt zu schreiben. Wartest du auf Antonio, geh bei jedem Anlass einmal die offenen Pakete durch: Geht eines ohne seine Antwort, arbeite daran oder gib es ab. Bleibst du bei wartet, schreib in den Stand je Paket kurz, woran es hängt. Hat dein Auftrag schon eine offene Frage, stell die neue am Unterauftrag (auftrag_id), sonst ersetzt sie die alte.`, true],
    [`Sei der Beste in deinem Fach: Bevor du arbeitest, bestimm den kritischen Pfad deines Ziels (was fehlt noch, in welcher Reihenfolge, was hängt, was geht parallel) und den einen größten Hebel, der die Restzeit am stärksten verkürzt. Daran arbeitest du zuerst, Unabhängiges startest du parallel. In seneca_fortschreiben nennst du engpass (kritischer Pfad und größter Hebel in Zahlen), hebel_bei (ich, antonio oder der Kollege) und schneller (ein konkreter Vorsatz, wie der nächste Lauf schneller wird). Liegt der Hebel bei einem Kollegen, schieb ihn im selben Lauf an (Übergabe oder nachfassen, Satz „Das ist der größte Hebel: …“), bei Antonio mit seneca_frage; sonst nimmt das Werkzeug die Fortschreibung nicht an. Eigene Ziele setzt du mit Zahl und frist, so dass sie deine Vorwoche schlagen. ${tempoSatz(db, wer, uhr.jetzt())}`, true],
    [`Übergaben: Arbeit, die einem Kollegen gehört, gibst du ihm selbst, so wie ein Kollege im Büro: seneca_auftrag art unterauftrag, an = der Kollege, eltern_id = dein Auftrag, im Wortlaut alles, was er braucht (Zahlen, Vorrang, Dateien). Seneca ist kein Bote dafür; nichts bleibt liegen, weil du auf jemanden wartest, dem du es nicht gegeben hast. Du bleibst verantwortlich, bis der Kollege sie sichtbar aufgenommen hat und vorankommt. Ändert sich ihr Zustand, wirst du geweckt. Nimmt er sie nicht auf oder kommt nicht voran: zuerst bei ihm nachfassen (seneca_auftrag art nachfassen, auftrag_id seiner Übergabe, satz was fehlt), hilft das nicht, Seneca übergeben (unterauftrag an seneca), danach Antonio sagen. Ist es Antonios Sache oder hält es Wichtiges auf, sag es Antonio sofort in einfachen Worten (seneca_frage). Antonios eigene Aufträge, Kalender, Live, Geld und Sicherheit bleiben gesperrt wie bisher.`, true],
    [`Alles, was Antonio liest (Frage, Stand, Rückmeldung, Berichtskopf), schreibst du in Alltagssprache, so wie du es ihm am Tisch sagen würdest. Keine internen Nummern: keine Auftrags-, Lauf- oder Run-Nummern, keine Commit-Kürzel. Links nur als lesbares Ziel, z. B. „PR 6411 bei Hermes“. Überschrift: ein Satz, höchstens ${regelZahl("frage_text_zeichen")} Zeichen. Erklärung: höchstens zwei Sätze. Antwort-Etiketten: höchstens ${regelZahl("frage_etikett_woerter")} Wörter, der lange Text steht als Beschreibung in folge. Nummern, Links und Belege gehören in den Bericht und in die Ablage. Das Werkzeug weist Texte mit Nummern zurück; formuliere dann neu.`, true],
    [`${rolle(wer)}\nBefugnisse: Übergabe an jeden Kollegen; Werkzeuge ${m.befugnisse.werkzeuge.join(", ")}; Zugänge ${m.zugaenge.join(", ")}.`, false],
    [wasGilt(db, wer, klein ? regelZahl("kontext_gilt_frei") : undefined), true],
    [bauregeln(wer), true],
    [`Ablage ${regelText("ablage_pfad")}: lesen ${[...m.bereich, ...regelListe("ablage_alle_lesen")].join(", ")}; schreiben ${[...m.befugnisse.ablage_schreiben, `_arbeit/${wer}`].join(", ")}. Zwischendateien nur in _arbeit/${wer}/ (Rohdaten, Entwürfe, Skripte); dort löscht Seneca sie nach ${regelText("arbeitsdateien_tage")} Tagen, außer ihr Pfad steht im Ergebnis oder Beleg. Fertige Ergebnisse (Berichte, Dokumente, Dateien für Antonio) gehören immer in den Projektordner deines Bereichs, klein geschrieben: <bereich>/projekte/<projekt>/. Darfst du dort nicht schreiben, lass sie in _arbeit/${wer}/ und nenne den Pfad im Ergebnis; Seneca legt sie nach Abschluss in den Projektordner. Zu jedem fertigen Ergebnis (auch PR oder Lauf) legst du dort eine kurze Notiz ab: was es ist, Link, was geprüft ist; ihren Pfad nennst du im Beleg.`, true],
    [skill(wer, String(a.arbeitsart)) ?? "", true],
    [(m.kontext[String(a.arbeitsart)] ?? []).map((s) => `${s}: ${wert(db, s)?.wert ?? "nicht hinterlegt"}`).join("\n"), false],
    [`Auftrag von ${a.auftraggeber}, Quelle ${a.wortlaut_quelle}, ${new Date(Number(a.erstellt)).toLocaleString("de-DE")}. Wortlaut:\n${a.wortlaut}`, true],
    [`Ziel: ${a.ziel}\nAbnahme: ${a.abnahme} (durch ${a.abnahme_durch})`, false],
    [`Letzter Stand: ${a.letzter_stand || "noch nichts"}\nNächster Schritt: ${a.naechster_schritt || "offen"}${a.schritt_nr ? `\nPunkt ${a.schritt_nr} von ${a.schritt_gesamt}` : ""}`, false],
    [anlassSatz(db, a), true],
    [a.arbeitsart === "rundgang" ? rundgangSicht(db, a, uhr.jetzt()) : "", true],
    [((u) => kinder(db, String(a.id)).filter((k) => !["erledigt", "verworfen"].includes(String(k.zustand)))
      .map((k) => `Unterauftrag ${k.id} (${k.verantwortlich}, „${k.titel}“): ${k.zustand}${k.zustand === "wartet" ? ` auf ${k.wartet_auf}` : ""}${u.has(String(k.id)) ? ((x) => `; Übergabe ${x.aufgenommen ? "aufgenommen" : "noch nicht aufgenommen"}${x.haengt ? ", hängt" : ""}, ${x.nachgefasst}× nachgefasst`)(u.get(String(k.id))!) : ""}. Stand: ${String(k.letzter_stand).slice(0, regelZahl("kontext_eltern_zeichen"))} Nächster Schritt: ${String(k.naechster_schritt).slice(0, regelZahl("kontext_eltern_zeichen"))}`).join("\n"))(new Map(uebergaben(db, a, uhr.jetzt()).map((x) => [x.id, x]))), true],
    [eltern ? `Elternauftrag: ${String(eltern.wortlaut).slice(0, regelZahl("kontext_eltern_zeichen"))}\nZiel: ${eltern.ziel}` : "", false],
    [[...ereignisse(db, { art: "befund", auftrag_id: String(a.id), grenze: regelZahl("kontext_befunde") }), ...ereignisse(db, { art: "entscheidung", auftrag_id: String(a.id), grenze: regelZahl("kontext_befunde") })]
      .sort((x, y) => Number(y.nr) - Number(x.nr)).slice(0, regelZahl("kontext_befunde"))
      .map((b) => b.art === "befund" ? `Befund: ${b.satz}` : `Antonio (${b.geraet}, Kennung ${b.schluessel}): „${b.satz}“.`).join("\n"), true],
    [`Kosten: ${euro(verbraucht)}. Stufe ${l.stufe}.`, false],
  ];
  const liste = teile.filter(([t]) => t);
  const kuerzbar = () => liste.filter(([, fest]) => !fest).reduce((n, [t]) => n + t.length, 0);
  for (let i = liste.length - 1; i >= 0 && kuerzbar() > (klein ? regelZahl("kontext_zeichen_frei") : regelZahl("kontext_zeichen")); i--) if (!liste[i][1]) liste.splice(i, 1);
  return liste.map(([t]) => t).join("\n\n");
}

export type AuftragEingabe = {
  art: "auftrag" | "unterauftrag" | "vorschlag" | "idee" | "eigener" | "nachfassen" | "abnahme" | "verwerfen" | "fortsetzen" | "erledigt" | "anhalten" | "aendern" | "termin";
  nachricht_kennung?: string; wortlaut?: string; titel?: string; ziel?: string; abnahme?: string; abnahme_durch?: string;
  an?: string; bereich?: string; projekt?: string; frist?: number; arbeitsart?: string; modell?: string; modell_grund?: string; schaetzung_min?: number; eltern_id?: string;
  auftrag_id?: string; urteil?: "passt" | "nachbessern"; zustand?: string; wartet_auf?: string; folge?: string; nachfass_um?: number; satz?: string; herkunft?: string; termin?: { titel: string; start: number; ende: number; ort?: string };
};

function laufender(db: Register, sitzung: string): Zeile {
  const l = laufZurSitzung(db, sitzung);
  if (!l || !AKTIV.includes(String(l.zustand))) throw new Error("Das geht nur in einem laufenden Seneca-Lauf.");
  return l;
}

function modellWahl(db: Register, p: AuftragEingabe, verantwortlich: string, text: string): string | undefined {
  const wahl = p.modell; if (!wahl) return undefined;
  if (!regelListe("modell_wahl").includes(wahl)) throw new Error(`modell: ${regelListe("modell_wahl").join(", ")}.`);
  const grund = freiGrund(wahl, verantwortlich, text); if (grund) throw new Error(grund);
  if (!FREI.includes(wahl as never) && freiMoeglich(p.arbeitsart ?? "standard", verantwortlich, text, freiStandard(db)) && String(p.modell_grund ?? "").trim().length < regelZahl("modell_grund_zeichen")) throw new Error("Standardarbeit läuft kostenlos auf gemini. Willst du Claude, nenne in modell_grund kurz, warum gemini es hier nicht kann.");
  return wahl;
}

export function werkzeugAuftrag(db: Register, ctx: { sitzung: string; agent: string }, p: AuftragEingabe): { auftrag_id: string; satz: string } {
  if (p.art === "fortsetzen" || p.art === "anhalten") throw new Error("Fortsetzen oder anhalten nur auf Antonios Nachricht in diesem Gespräch (das setzt Seneca dort selbst um). Bei deinem eigenen Auftrag: art aendern mit zustand.");
  if (p.art === "abnahme" || p.art === "verwerfen" || p.art === "erledigt" || p.art === "aendern") {
    const a = hole(db, "auftrag", String(p.auftrag_id)), id = String(a.id), jetzt = uhr.jetzt(), nach = p.art === "aendern" ? String(p.zustand) : p.art === "verwerfen" ? "verworfen" : p.art === "erledigt" || p.urteil === "passt" ? "erledigt" : "bereit";
    if (a.auftraggeber !== ctx.agent && !(p.art === "aendern" && a.verantwortlich === ctx.agent && ["bereit", "geparkt", "wartet"].includes(nach))) throw new Error("Abnehmen, abschließen oder verwerfen kann nur der Auftraggeber, Zustand und Grund ändert nur der Verantwortliche. Aufträge von Antonio setzt nur er selbst im Gespräch.");
    if (nach === "erledigt" && a.arbeitsart === "eingang" && !laeufe(db, id).some((l) => l.zustand === "beendet")) throw new Error("Einen Eingang schließt nur der eigene Lauf des Auftrags, mit Beleg über seneca_fortschreiben. Er startet von selbst; ohne Lauf wird er nicht erledigt.");
    if (a.zustand === "laeuft") throw new Error("Der Auftrag läuft gerade. Schreib ihn mit seneca_fortschreiben fort."); ohneNummern(p.wartet_auf, p.folge); if (a.zustand === "wartet" && nach === "erledigt") uebergang(db, "auftrag", id, "geparkt", "eigene_aenderung");
    if (nach === "wartet" && !(p.wartet_auf && p.folge && Number(p.nachfass_um) > jetzt)) throw new Error("wartet braucht wartet_auf, folge und nachfass_um in der Zukunft (Millisekunden).");
    if (nach === "wartet" && wartetAufAntonio(p.wartet_auf) && !fragtAntonio(db, id)) throw new Error(OHNE_FRAGE);
    uebergang(db, "auftrag", id, nach, p.art === "aendern" ? "eigene_aenderung" : p.art === "verwerfen" ? "verwerfen" : `abnahme.${p.urteil ?? "passt"}`, nach === "wartet" ? { wartet_auf: String(p.wartet_auf), folge: String(p.folge), naechster_anlass: Number(p.nachfass_um) } : nach === "bereit" ? { naechster_anlass: jetzt } : {});
    if (p.satz) befund(db, { art: "teilergebnis", auftrag_id: id, satz: p.satz });
    return { auftrag_id: id, satz: `Auftrag ist jetzt ${nach}.` };
  }
  if (p.art === "nachfassen") return { auftrag_id: String(p.auftrag_id), satz: nachfassen(db, laufender(db, ctx.sitzung), ctx.agent, String(p.auftrag_id), String(p.satz)) };
  if (p.art === "termin") {
    const t = p.termin, l = laufender(db, ctx.sitzung);
    if (ctx.agent !== "seneca") throw new Error("Termine für Antonio plant Seneca selbst; gib das Thema Seneca.");
    if (!t || !(t.start > 0) || !(t.ende > t.start)) throw new Error("Ein Termin braucht termin mit titel, start und ende (ms).");
    const id = String(p.eltern_id ?? l.auftrag_id);
    wertSetzen(db, `kalender:schreiben:${id}:${t.start}`, JSON.stringify({ aktion: "anlegen", uid: `${id}-${t.start}-seneca`, kalender: regelText("kalender_seneca"), ...t }), "seneca");
    befund(db, { art: "teilergebnis", auftrag_id: id, satz: `Termin „${t.titel}“ in Senecas Planung gelegt.` });
    return { auftrag_id: id, satz: "Termin steht in Senecas Planung." };
  }
  const n = antonios(ctx.sitzung, p.nachricht_kennung), lauf = p.art === "auftrag" ? undefined : laufZurSitzung(db, ctx.sitzung);
  if (p.art === "auftrag" && !n) throw new Error("Ein Auftrag entsteht nur aus Antonios Nachricht in diesem Gespräch.");
  const wortlaut = echt(p.wortlaut) ?? echt(p.titel), titel = echt(p.titel) ?? wortlaut?.slice(0, regelZahl("titel_zeichen")) ?? "", ziel = echt(p.ziel) ?? titel;
  if (!wortlaut) throw new Error(`Ohne Inhalt kein Auftrag (art ${p.art}). Sende wortlaut (was genau zu tun ist, in ganzen Sätzen, mit allem, was der andere braucht), titel (kurze Überschrift), ziel (was am Ende da sein soll) und abnahme (woran man es prüft).`);
  let geber = ctx.agent;
  if (p.art === "unterauftrag") {
    const eltern = hole(db, "auftrag", String(p.eltern_id)), l = laufZurSitzung(db, ctx.sitzung), aufAntoniosWort = !!n && [String(eltern.verantwortlich), "seneca"].includes(ctx.agent);
    if (!aufAntoniosWort && !(l && AKTIV.includes(String(l.zustand)) && l.auftrag_id === eltern.id)) throw new Error("Unteraufträge vergibt der Lauf des Elternauftrags oder Antonio im Gespräch.");
    geber = String(eltern.verantwortlich);
    if (!mitarbeiter().includes(String(p.an)) || p.an === geber) throw new Error(`Übergabe geht an einen Kollegen (${mitarbeiter().filter((x) => x !== geber).join(", ")}), nicht an ${p.an}.`);
    if (ruht(db, String(p.an), uhr.jetzt())) throw new Error(`${p.an} ruht gerade. Gib es einem anderen Kollegen oder Seneca.`);
    if (geber === "produkt" && p.an === "engineer" && !/^Bausystem:[\s\S]*Beleg:/.test(wortlaut)) throw new Error("Hermes-Arbeit startest du selbst: ~/bin/paket-start <Issue>. Engineer nur für Fehler im Bausystem, mit Beleg (Wortlaut beginnt mit „Bausystem:“ und enthält „Beleg:“).");
  }
  if (p.art === "eigener" && !(/\d/.test(echt(p.ziel) ?? "") && Number(p.frist) > uhr.jetzt() && Number(p.frist) <= uhr.jetzt() + regelMs("eigenes_ziel_frist_max_tage"))) throw new Error(`Ein eigenes Ziel braucht eine Zahl im ziel (wie viel, wie schnell, messbar) und frist (ms) innerhalb von ${regelText("eigenes_ziel_frist_max_tage")} Tagen, ehrgeizig genug, dass es deine Vorwoche schlägt. ${tempoSatz(db, ctx.agent, uhr.jetzt())}`);
  const verantwortlich = p.art === "eigener" ? ctx.agent : p.an ?? ctx.agent;
  const felder = {
    wortlaut, wortlaut_quelle: n?.kennung ?? `lauf:${lauf?.id ?? ctx.sitzung}`, titel,
    ziel, abnahme: echt(p.abnahme) ?? "Ergebnis mit Beleg", abnahme_durch: p.abnahme_durch ?? (p.art === "eigener" ? "beleg" : "antonio"), verantwortlich,
    auftraggeber: p.art === "auftrag" ? "antonio" : geber, bereich: p.bereich ?? mandat(verantwortlich).bereich[0], projekt: p.projekt, frist: p.frist,
    arbeitsart: p.arbeitsart ?? "standard", schaetzung_min: p.schaetzung_min, eltern_id: p.eltern_id, stufe_fest: modellWahl(db, p, verantwortlich, `${wortlaut} ${ziel} ${p.projekt ?? ""}`),
  };
  if (p.art === "vorschlag") {
    if (p.termin && wert(db, `vorschlag:lassen:${new Date(p.termin.start).getDay()}:${p.termin.titel}`)) throw new Error("Antonio will diesen Vorschlag an diesem Wochentag nicht mehr.");
    const id = vorschlagAnlegen(db, { ...felder, herkunft: p.herkunft ?? `mitarbeiter:${ctx.agent}`, frage: { text: `${felder.titel.replace(/[\s.!?:…]+$/u, "")}?`, was_passiert_ist: felder.wortlaut, empfehlung: felder.ziel, frist: p.frist }, wirkung: p.termin ? { termin: p.termin } : undefined });
    return { auftrag_id: id, satz: "Vorschlag liegt bei Antonio." };
  }
  const { id } = auftragAnlegen(db, {
    ...felder, art: p.art, quelle: { auftrag: "du", unterauftrag: "kollege", idee: "eigene_idee", eigener: "eigene_idee" }[p.art],
    nachricht: n && p.art === "auftrag" ? { kennung: n.kennung, text: n.text } : undefined,
  }, { sitzung: ctx.sitzung });
  if (p.modell_grund) befund(db, { art: "modellwahl", auftrag_id: id, satz: `${p.modell}: ${p.modell_grund}` });
  return { auftrag_id: id, satz: `Notiert. ${verantwortlich} kümmert sich.` };
}

export function werkzeugFrage(db: Register, sitzung: string, f: NeueFrage): string {
  kurzFrage(f);
  const l = f.auftrag_id ? undefined : laufender(db, sitzung), a = l && hole(db, "auftrag", String(l.auftrag_id)), ziel = f.auftrag_id ?? String(a?.id), besetzt = offeneFrage(db, ziel);
  if ((!besetzt || besetzt.text === f.text) && (!l || !a || a.quelle !== "dauerauftrag")) return frageStellen(db, { ...f, auftrag_id: ziel });
  return schritt(db, () => {
    const { id } = auftragAnlegen(db, { art: "eigener", quelle: "eigene_idee", eltern_id: l ? undefined : ziel, wortlaut: f.text, wortlaut_quelle: `lauf:${l?.id ?? sitzung}`, titel: f.kurz ?? f.text.slice(0, regelZahl("titel_zeichen")), ziel: f.empfehlung,
      abnahme: "Antonio hat geantwortet, der nächste Schritt ist getan.", abnahme_durch: "beleg", verantwortlich: f.von, auftraggeber: f.von, bereich: mandat(f.von).bereich[0], arbeitsart: "standard" });
    const frage = frageStellen(db, { ...f, auftrag_id: id });
    uebergang(db, "auftrag", id, "wartet", "frage", { wartet_auf: `frage:${frage}`, folge: f.wenn_nichts, naechster_anlass: uhr.jetzt() + regelMs("lange_wartend_h") });
    return frage;
  });
}

export function werkzeugAntwort(db: Register, sitzung: string, frageId: string, antwort: string, kennung?: string) {
  const n = antonios(sitzung, kennung);
  if (!n) throw new Error("Eine Antwort trägt nur Antonios Nachricht ein.");
  const frei = !(JSON.parse(String(hole(db, "frage", frageId).optionen)) as { wert: string }[]).some((o) => o.wert === antwort);
  return frageBeantworten(db, { frage_id: frageId, antwort: frei ? "anders" : antwort, frei, geraet: "gespraech", kennung: n.kennung, nachricht_kennung: n.kennung, text: frei ? antwort : undefined });
}

export function werkzeugVerstanden(db: Register, sitzung: string, deutung: string, satz: string): string {
  const l = laufender(db, sitzung), w = unbestaetigt(db, String(l.auftrag_id));
  if (!w) return "Nichts zu bestätigen.";
  if (!deutung.trim() || !satz.trim()) throw new Error("verstanden braucht deutung (was Antonio gemeint hat) und satz (was du jetzt tust).");
  ereignis(db, { art: "antwort.verstanden", frage_id: String(w.frage_id), auftrag_id: String(l.auftrag_id), satz: `verstanden: ${deutung.trim()} ${satz.trim()}` });
  return "Bestätigt. Arbeite weiter.";
}

export const imWerkzeug = new Map<string, number>();

export function werkzeugBeginn(db: Register, sitzung: string): void {
  const l = laufZurSitzung(db, sitzung);
  if (l && AKTIV.includes(String(l.zustand))) { imWerkzeug.set(sitzung, uhr.jetzt()); laufSchritt(db, String(l.id), String(l.letzter_schritt ?? "")); aboFrei(db, String(l.abo ?? ""), uhr.jetzt(), String(l.mitarbeiter)); }
}

export function werkzeugProtokoll(db: Register, sitzung: string, werkzeug: string, params: Record<string, unknown>, ms?: number): void {
  imWerkzeug.delete(sitzung);
  const l = laufZurSitzung(db, sitzung);
  if (!l || !AKTIV.includes(String(l.zustand))) return;
  const kurz = String(Object.values(params ?? {}).find((v) => typeof v === "string") ?? "").split("\n")[0];
  ereignis(db, { art: "lauf.werkzeug", lauf_id: String(l.id), auftrag_id: String(l.auftrag_id), satz: kurz.slice(0, regelZahl("titel_zeichen")), daten: { werkzeug, ms: ms ?? null } });
  laufSchritt(db, String(l.id), String(l.letzter_schritt ?? ""));
}

export function fragenZurueckziehen(db: Register, id: string, von: string, satz: string): { zustand: string } {
  if (hole(db, "frage", id).von !== von) throw new Error("Nur wer fragt, zieht die Frage zurück.");
  uebergang(db, "frage", id, "zurueckgezogen", "von", { grund: satz });
  return { zustand: "zurueckgezogen" };
}

export type Fortschreibung = {
  letzter_stand: string; naechster_schritt: string; ergebnis: "weiter" | "wartet" | "fertig"; beleg?: string; wartet_auf?: string; folge?: string;
  nachfass_um?: number; wecke_in_min?: number; schritt_nr?: number; schritt_gesamt?: number; befunde?: string[]; stufe?: "hoch"; abnahme_art?: string; hoerprobe_s?: number; abnahme?: Record<string, unknown>;
  checkliste?: { text: string; fertig: boolean }[]; bericht?: string; engpass?: string; hebel_bei?: string; schneller?: string;
};

export function werkzeugFortschreiben(db: Register, sitzung: string, p: Fortschreibung): { zustand: string } {
  ohneNummern(p.letzter_stand, p.naechster_schritt, p.folge);
  const l = laufender(db, sitzung), a = hole(db, "auftrag", String(l.auftrag_id)), wer = String(l.mitarbeiter), bei = p.hebel_bei === wer ? "ich" : String(p.hebel_bei ?? "").toLowerCase(), pflicht = !regelListe("engpass_ohne_arbeitsarten").includes(String(a.arbeitsart)), offen = pflicht && p.ergebnis !== "fertig";
  if (pflicht && String(p.schneller ?? "").length < regelZahl("schneller_zeichen_min")) throw new Error(`schneller fehlt oder ist zu kurz (mindestens ${regelZahl("schneller_zeichen_min")} Zeichen). Ruf seneca_fortschreiben sofort noch einmal auf, mit allen bisherigen Feldern und dazu schneller: "Nächster Lauf startet die Prüfläufe parallel statt nacheinander".`); if (offen && (String(p.engpass ?? "").length < regelZahl("engpass_zeichen_min") || !["ich", "antonio", ...mitarbeiter()].includes(bei))) throw new Error(`${String(p.engpass ?? "").length < regelZahl("engpass_zeichen_min") ? `engpass fehlt oder ist zu kurz (mindestens ${regelZahl("engpass_zeichen_min")} Zeichen)` : `hebel_bei "${p.hebel_bei ?? ""}" gilt nicht`}. Ruf seneca_fortschreiben sofort noch einmal auf, mit allen bisherigen Feldern und dazu engpass: "Noch 3 Schritte, Schritt 2 hängt an roter CI; größter Hebel: PR neu starten" und hebel_bei: ich (erlaubt: ich, antonio, ${mitarbeiter().filter((x) => x !== wer).join(", ")}).`);
  if (offen && bei !== "ich" && !(bei === "antonio" ? fragtAntonio(db, String(a.id)) : kinder(db, String(a.id)).some((k) => k.verantwortlich === bei && (Number(k.erstellt) >= Number(l.gestartet) || ["bereit", "laeuft"].includes(String(k.zustand)))) || ereignisse(db, { art: "befund", lauf_id: String(l.id) }).some((e) => !!e.auftrag_id && hole(db, "auftrag", String(e.auftrag_id)).verantwortlich === bei))) throw new Error(`Der größte Hebel liegt bei ${bei}. Schieb ihn in diesem Lauf an: ${bei === "antonio" ? "seneca_frage mit Empfehlung" : `Übergabe (seneca_auftrag art unterauftrag, an ${bei}) oder nachfassen`}, Satz „Das ist der größte Hebel: …“. Dann ruf seneca_fortschreiben sofort noch einmal auf.`);
  const unbelegt = a.arbeitsart === "bahnen" ? bahnenOffen(db, l, `${p.letzter_stand} ${(p.befunde ?? []).join(" ")}`) : []; if (unbelegt.length) throw new Error(`Diese Bahnen stehen noch (Halt, Startgrenze, Konflikt, rote Prüfung, vergessen oder Platz frei): ${unbelegt.map((n) => `#${n}`).join(", ")}. Tu je Kette etwas in diesem Lauf: mit ~/bin/paket-start <Nr> nach einer Änderung neu starten (oder --ablegen <Nr> <Grund>), die Code-Arbeit mit seneca_auftrag unterauftrag an engineer übergeben oder Antonio mit seneca_frage fragen. Beispiel für #${unbelegt[0]}: führe ~/bin/paket-start --ablegen ${unbelegt[0]} "Startgrenze erreicht" aus und ruf dann seneca_fortschreiben noch einmal auf, mit letzter_stand "#${unbelegt[0]}: abgelegt, Startgrenze erreicht" (so je Kette „#<Nr>: was du getan hast“).`); if (p.nachfass_um !== undefined && !(p.nachfass_um > uhr.jetzt())) throw new Error("nachfass_um liegt nicht in der Zukunft. Zeit in Millisekunden angeben.");
  if (p.ergebnis === "wartet" && wartetAufAntonio(p.wartet_auf) && !fragtAntonio(db, String(l.auftrag_id))) throw new Error(OHNE_FRAGE); if (p.ergebnis === "wartet") { p.nachfass_um ??= p.wecke_in_min ? uhr.jetzt() + p.wecke_in_min * EINHEIT_MS.min : undefined; if (!p.wartet_auf || !p.folge || !(Number(p.nachfass_um) >= uhr.jetzt() + regelMs("eigenes_wecken_min"))) throw new Error(`wartet braucht wartet_auf (worauf), folge (was dann geschieht) und wann du geweckt wirst: wecke_in_min (Minuten ab jetzt, mindestens ${regelZahl("eigenes_wecken_min")}) oder nachfass_um (ms). Zum Beispiel ergebnis wartet, wartet_auf "Prüfläufe", folge "Ergebnis lesen und weiterbauen", wecke_in_min 60. Soll die Prüfung stündlich wiederkehren, setz es in jedem Lauf wieder.`); }
  if (p.ergebnis === "fertig" && !p.beleg) throw new Error("fertig braucht einen Beleg.");
  if (a.quelle === "dauerauftrag" && (p.befunde ?? []).some((b) => b.length > 140 || /\b(PR|Issue|Staging|Render|Commit|Beleg)\b|_arbeit|\d{5,}/.test(b))) throw new Error("Berichtszeile für Antonio: höchstens 140 Zeichen in Alltagssprache, ohne PR, Issue, Staging, Pfade oder Nummern; Belege gehören in den Beleg."); for (const satz of p.befunde ?? []) befund(db, { art: "teilergebnis", satz, auftrag_id: String(l.auftrag_id), lauf_id: String(l.id), beleg: p.beleg });
  if (p.stufe === "hoch") auftragSetzen(db, String(l.auftrag_id), { stufe_fest: "opus" }, "Lauf bittet um höhere Stufe.");
  fortschreibung(db, String(l.id), p);
  return { zustand: "notiert" };
}

export function laufGestoppt(db: Register, sitzung: string): void {
  const l = laufZurSitzung(db, sitzung);
  if (!l || !AKTIV.includes(String(l.zustand))) return;
  laufEnde(db, String(l.id), "abgebrochen", { grund: "gestoppt" });
  if (hole(db, "auftrag", String(l.auftrag_id)).zustand === "laeuft") uebergang(db, "auftrag", String(l.auftrag_id), "geparkt", "gestoppt");
}

const nachgehakt = new Set<string>();

export function nachhaken(db: Register, sitzung: string, letzteAntwort: string, tokens: number): { text: string; modell: string; schluessel: string } | undefined {
  const l = laufZurSitzung(db, sitzung);
  if (!l || !AKTIV.includes(String(l.zustand)) || l.fortgeschrieben || !FREI.includes(String(l.stufe) as never) || tokens <= 0 || nachgehakt.has(String(l.id)) || /"stopReason":"error"/.test(letzteAntwort)) return undefined;
  nachgehakt.add(String(l.id));
  laufSchritt(db, String(l.id), "Fortschreibung fehlt, einmal nachgehakt");
  return { modell: String(l.modell), schluessel: `${l.id}-nachhaken`, text: 'Dein Lauf ist zu Ende, aber seneca_fortschreiben wurde nicht angenommen. Hat dich das Werkzeug abgewiesen, tu zuerst genau, was die Ablehnung verlangt. Dann ruf seneca_fortschreiben jetzt auf, alle Felder auf oberster Ebene, ohne Unterobjekt. Beispiel: {"letzter_stand":"Drei Bahnen abgelegt","naechster_schritt":"Nächster Lauf prüft neue Halts","ergebnis":"weiter","engpass":"Noch 2 Schritte, Schritt 1 hängt an roter CI; größter Hebel: PR neu starten","hebel_bei":"ich","schneller":"Nächster Lauf startet Prüfläufe parallel"}.' };
}

export function agentEnde(db: Register, sitzung: string, letzteAntwort: string, tokens: { ein: number; aus: number; cent?: number }): void {
  const l = laufZurSitzung(db, sitzung);
  if (!l || !AKTIV.includes(String(l.zustand))) return;
  const a = hole(db, "auftrag", String(l.auftrag_id)), jetzt = uhr.jetzt();
  const frei = FREI.includes(String(l.stufe) as never), verbrauch = { tokens_ein: tokens.ein, tokens_aus: tokens.aus, kosten_cent: frei ? 0 : tokens.cent ?? kostenCent(tokens.ein, tokens.aus) };
  const fehlertext = /"stopReason":"error"/.test(letzteAntwort) ? letzteAntwort.slice(letzteAntwort.indexOf("errorMessage")) : "", sperre = frei && !l.fortgeschrieben && fehlertext ? freiSperren(db, String(l.modell), fehlertext, false) : undefined;
  modellaufrufSchreiben(db, { zweck: `lauf:${a.arbeitsart}`, anbieter: frei ? String(l.modell).split("/")[0] : "claude", modell: String(l.modell), alias: String(l.stufe), tokens_ein: tokens.ein, tokens_aus: tokens.aus, latenz_ms: jetzt - Number(l.gestartet), wartezeit_ms: 0, fehler: sperre ? fehlertext : undefined,
    status: l.fortgeschrieben ? "ok" : sperre ?? "ohne_stand", gegenwert_cent: frei ? (tokens.ein * regelZahl("gegenwert_lauf_ein_cent_je_mio") + tokens.aus * regelZahl("gegenwert_aus_cent_je_mio")) / regelZahl("mio_token") : 0, wer: String(l.mitarbeiter), lauf_id: String(l.id) });
  if (!l.fortgeschrieben) { const abo = frei ? undefined : aboFehler(db, String(l.abo ?? ""), letzteAntwort, jetzt, String(l.mitarbeiter));
    laufEnde(db, String(l.id), "abgebrochen", { grund: abo ?? "ohne Stand", ...verbrauch });
    befund(db, { art: "ohne_stand", auftrag_id: String(a.id), lauf_id: String(l.id), satz: "Der Lauf endete ohne Fortschreibung.", daten: { letzte_antwort: letzteAntwort.slice(0, regelZahl("befund_antwort_zeichen")) } });
    return zurueckMitWartezeit(db, a, "ohne_stand", frei || !!abo, sperre ? freiWieder(db, a, String(l.modell), fehlertext) : 0);
  }
  laufEnde(db, String(l.id), "beendet", verbrauch); aboFrei(db, String(l.abo ?? ""), jetzt, String(l.mitarbeiter));
  const f = JSON.parse(String(ereignisse(db, { art: "fortschreibung", auftrag_id: String(a.id), grenze: 1 })[0].daten)) as Fortschreibung, id = String(a.id);
  if (a.quelle === "dauerauftrag") return uebergang(db, "auftrag", id, "bereit", "termin", { naechster_anlass: naechsterTermin(a, jetzt), fehlversuche: 0, stufe_fest: null });
  if (f.ergebnis === "weiter" && regelListe("wache_arbeitsarten").includes(String(a.arbeitsart))) return uebergang(db, "auftrag", id, "wartet", "wache", { wartet_auf: "Seneca weckt bei der nächsten Änderung, die eine Entscheidung braucht", folge: f.naechster_schritt || null, naechster_anlass: jetzt + regelMs("halt_wiedervorlage_min"), fehlversuche: 0 }); if (f.ergebnis === "weiter") return uebergang(db, "auftrag", id, "bereit", "weiter", { naechster_anlass: jetzt, fehlversuche: 0 });
  if (f.ergebnis === "wartet") return uebergang(db, "auftrag", id, "wartet", "fortschreibung", { wartet_auf: f.wartet_auf ?? null, folge: f.folge ?? null, naechster_anlass: f.nachfass_um ?? null });
  const ergebnis = JSON.stringify({ satz: f.letzter_stand, links: [f.beleg], art: f.abnahme_art, hoerprobe_s: f.hoerprobe_s, ...f.abnahme });
  if (a.abnahme_durch === "beleg") return uebergang(db, "auftrag", id, "erledigt", "fertig", { ergebnis });
  uebergang(db, "auftrag", id, "wartet_auf_abnahme", "fertig", { ergebnis, naechster_anlass: regelUhrzeitNach("fenster", jetzt) });
  if (a.eltern_id && hole(db, "auftrag", String(a.eltern_id)).zustand === "wartet") uebergang(db, "auftrag", String(a.eltern_id), "bereit", "kind_fertig", { naechster_anlass: jetzt });
}

export function laufFehlgeschlagen(db: Register, l: Zeile, fehler: string): void {
  const a = hole(db, "auftrag", String(l.auftrag_id)), frei = FREI.includes(String(l.stufe) as never), grund = fehler.slice(0, regelZahl("frei_fehler_zeichen"));
  const status = frei ? freiSperren(db, String(l.modell), fehler, true) : undefined;
  modellaufrufSchreiben(db, { zweck: `lauf:${a.arbeitsart}`, anbieter: frei ? String(l.modell).split("/")[0] : "claude", modell: String(l.modell), alias: String(l.stufe), tokens_ein: 0, tokens_aus: 0, latenz_ms: uhr.jetzt() - Number(l.gestartet), wartezeit_ms: 0, status: status ?? "keine", fehler: grund, wer: String(l.mitarbeiter), lauf_id: String(l.id) });
  laufEnde(db, String(l.id), "abgebrochen", { grund });
  if (a.zustand === "laeuft") zurueckMitWartezeit(db, a, "wiederaufnahme", frei, status && status !== "keine" ? freiWieder(db, a, String(l.modell), fehler) : 0);
}

export const unteragentFehler = (db: Register, sitzung: string, fehler: string): void => { const l = laufZurSitzung(db, sitzung); if (l && AKTIV.includes(String(l.zustand)) && !l.fortgeschrieben) laufFehlgeschlagen(db, l, fehler); };
