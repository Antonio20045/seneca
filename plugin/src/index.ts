import { existsSync, readFileSync } from "node:fs";
import type { IncomingHttpHeaders } from "node:http";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import type { OpenClawPluginApi, OpenClawPluginToolContext } from "openclaw/plugin-sdk/plugin-entry";
import { Type, type TSchema } from "typebox";
import { bahnenJob } from "./arbeitsdienst/bahnen.ts";
import { herausfordernJob } from "./arbeitsdienst/rundgang.ts";
import { knotenJob } from "./arbeitsdienst/rechenknoten.ts";
import type { Starter } from "./arbeitsdienst/lauf.ts";
import { abgleichJob } from "./pforte/jetzt.ts";
import { faelligeAuftraegeJob, faelligeWirkungenJob, gespraecheJob, kalenderWacheJob, laeufePruefenJob, nachNeustart, pflegenJob, type Befehl } from "./arbeitsdienst/jobs.ts";
import { freiAnteilJob } from "./arbeitsdienst/jobs.ts";
import { aboGesetzt, kontenJob } from "./arbeitsdienst/abo.ts";
import { agentEnde, nachhaken, fragenZurueckziehen, laufGestoppt, unteragentFehler, werkzeugBeginn, werkzeugProtokoll, kontext, merkeNachricht, nachrichtVon, werkzeugAntwort, werkzeugAuftrag, werkzeugFortschreiben, werkzeugFrage, werkzeugVerstanden, type AuftragEingabe, type Fortschreibung } from "./arbeitsdienst/lauf.ts";
import { takt } from "./arbeitsdienst/takt.ts";
import { lesenWerkzeug, ruhe, stand, uhrStand } from "./pforte/stand.ts";
import { planenJob } from "./pforte/planen.ts";
import { projektPruefen } from "./pforte/projekte.ts";
import { weg } from "./pforte/wochenplan.ts";
import { verstehen } from "./pforte/verstehen.ts";
import { pushSender } from "./pforte/push.ts";
import { zustellenJob, type Poster } from "./pforte/zustellen.ts";
import { nachWerkzeug, pruefeAufruf, unklarePruefen, unteragentEnde, unteragentMerken } from "./ausgang/ausgang.ts";
import { anlaesseJob, statistikAnlass, type Anlass } from "./lernen/anlass.ts";
import { modellMethode, ueberVerteiler } from "./modelle/verteiler.ts";
import { nachlese, nachleseJob, ueberUnteragent, widerspricht, type Modell } from "./lernen/nachlese.ts";
import { dateiVorschau } from "./quellen/ablage.ts";
import { eingangJob } from "./quellen/eingang.ts";
import { githubEingang } from "./quellen/github.ts";
import { kalenderJob, kalenderWerkzeug } from "./quellen/kalender.ts";
import { mitlesen } from "./quellen/whatsapp.ts";
import { dateiRecht } from "./zugang/rechte.ts";
import { LAUF, schluesselHash, uhrAbgleich, uhrAbholen, uhrKoppeln, uhrSprache, type Antwort } from "./zugang/uhr.ts";
import { aufAntoniosWort, handeln, nurAntonioTodo } from "./zugang/handeln.ts";
import { mitarbeiterVerwalten, type Eingabe } from "./mitarbeiter/verwalten.ts";
import { eintraegeSeit, ereignisse, revision, termineAm, todos, uhr, wert } from "./register/lesen.ts";
import { oeffne, type Register } from "./register/schema.ts";
import { antwortet, gespraechAnzeigeSetzen, gespraechAnzeigen, imGespraech } from "./pforte/gespraech.ts";
import { lesen } from "./pforte/lesen.ts";
import { seiteWerkzeug, seitenSicht } from "./pforte/seite.ts";
import { tafelSetzen, tafelnSicht } from "./pforte/tafel.ts";
import { buch, jahr, lauf, monat, tag, uebung, woche } from "./quellen/statistik.ts";
import { anzeigeSetzen, eintragAendern, eintragSetzen, ereignis, todoSetzen, wertSetzen, type NeueFrage, type TodoAktion } from "./register/schreiben.ts";
import { lebensbereich, letzteUhrzeit, naechsteUhrzeit, regelMs, regelText, regelZahl, sekundenAusMs } from "./regeln.ts";

type Kontext = { sitzung: string; agent: string; modell: Modell };
type Ausfuehren = (db: Register, k: Kontext, p: Record<string, unknown>) => unknown;

const S = Type.String();
const Z = Type.Number();
const O = Type.Optional;
const Frei = Type.Record(Type.String(), Type.Unknown());

function nurSeneca(k: Kontext): void {
  if (k.agent !== "seneca") throw new Error("Das darf nur Seneca.");
}

const WERKZEUGE: [string, string, TSchema, Ausfuehren][] = [
  ["seneca_lesen", "Kurze Sicht aus dem Register: tag (Antonios Tag für Briefing, Morgenbericht, Rückblick: Satz, To-dos, Routinen, Termine, Körper, Fragen, Aufträge seit gestern), status (ehrliche Lage auf „Status“: alle offenen Fragen an Antonio, geparkte Aufträge mit Kennung und Nummer wie in seiner Karte, was läuft, nächste Läufe, Team), auftrag mit id, auftraege (deine offenen Aufträge mit Wortlaut und Stand, mit id = Projekt nur dieses), projekt (ohne id alle Projekte mit Worum und Stand, mit id = Projektname: Worum, Stand, Meilensteine mit Zustand, Ziel, bis und alle Einheiten mit erledigt), team, fragen (alle offenen), profil, fakten, kontakt, meetings (alle Meetings Antonios mit Kennung, Datum, Worum), meeting mit id (Zusammenfassung, Entscheidungen, Aufgaben, offene Fragen und ganze Mitschrift), verlauf (was du, ein anderer Mitarbeiter oder das Team seit seit getan hat, aus dem Register: fertige Aufträge mit Ergebnis und Beleg, fertige Pakete mit gemergten PRs, Bewegtes mit Stand, was hält und warum, Antonios Entscheidungen, Fragen an ihn; id = Mitarbeiter, team oder Projektname, ohne id du selbst; seit = 12h, 30min, 3t, heute, gestern, 20:00 oder 2026-11-29T20:00, ohne seit 24h). Fragt Antonio, was du oder das Team gemacht habt, liest du immer zuerst verlauf.", Type.Object({ was: S, id: O(S), seit: O(S) }),
    (db, k, p) => lesenWerkzeug(db, String(p.was), p.id as string | undefined, k.agent, p.seit as string | undefined)],
  ["seneca_auftrag", "Pflichtfelder beim Anlegen (eigener, Unterauftrag, Idee, Vorschlag): wortlaut (was genau zu tun ist, in ganzen Sätzen, mit allem, was der Empfänger braucht), titel (kurze Überschrift), ziel (was am Ende da sein soll) und abnahme (woran man es prüft). Fehlen wortlaut und titel, wird abgelehnt; fehlen nur ziel oder abnahme, werden sie aus dem Titel abgeleitet, sende sie trotzdem. Auftrag anlegen (nur aus Antonios Nachricht im Gespräch; nachricht_kennung nur, wenn du sie kennst, sonst gilt seine letzte; wortlaut = sein Text), eigener (dein eigener Auftrag, in jeder Sitzung, Gespräch oder Lauf: wortlaut, titel, ziel mit Zahl, frist in ms höchstens zwei Wochen voraus, ehrgeizig genug, um deine Vorwoche zu schlagen, abnahme), Unterauftrag, Vorschlag (titel ist die Frage an Antonio, ein ganzer Satz wie „Soll ich die Rechnung ablegen?“; mit termin: Block im Kalender nach Ja), Idee, Abnahme. abnahme_durch: beleg (Standard bei deiner eigenen Arbeit: du schließt selbst mit deinem Beleg ab) oder antonio (nur wenn die Entscheidung seine Sache ist, dann kommt es als Abnahme zu ihm); einen Prüfer gibt es nicht. Auf Antonios Nachricht im Gespräch mit auftrag_id: verwerfen, erledigt (er sagt, es ist schon fertig), anhalten, fortsetzen (geparkten Auftrag wieder an den Mitarbeiter geben); das wirkt sofort wie sein Knopf in der App, je Auftrag ein Aufruf, auch für Aufträge anderer Mitarbeiter (Kennungen in seneca_lesen status); dafür nie einen neuen Auftrag anlegen. Deine eigene Liste pflegst du selbst, in jeder Sitzung: aendern (auftrag_id, zustand bereit, geparkt oder wartet; wartet mit wartet_auf, folge, nachfass_um in ms) für Aufträge, die dir gehören; erledigt und verwerfen für Aufträge, die du selbst vergeben hast; nie für Aufträge von Antonio. So beauftragst du Mitarbeiter, nie per Nachricht an sie. Unterauftrag = Übergabe an einen Kollegen (an, eltern_id = dein Auftrag), ohne Umweg über Seneca; hängt sie, nachfassen mit auftrag_id der Übergabe. Modell (modell, nur beim Anlegen): opus, sonnet, haiku, gemini, mistral oder groq. Wähle das billigste, das die Arbeit gut kann; ohne Angabe gilt der Standard, und Standardarbeit läuft dann kostenlos auf gemini. Wählst du dafür Claude (haiku, sonnet, opus), nenne in modell_grund kurz, warum gemini es nicht kann. gemini, mistral und groq sind kostenlos, für Zusammenfassen, Entwürfe, Sortieren, Stand und einfache Recherche; Claude (sonnet, haiku) nur, wo Qualität zählt: wichtige Recherche, Code, Entscheidungen mit Wirkung; opus selten; Hermes-Livedaten nie frei. Scheitert ein Lauf auf einem freien Modell, geht ein Versuch auf haiku. Termin für Antonio selbst (nur Seneca): art termin mit termin und eltern_id, steht ohne Frage in Senecas Planung; Einladungen an andere bleiben Vorschlag.",
    Type.Object({ art: S, nachricht_kennung: O(S), wortlaut: O(S), titel: O(S), ziel: O(S), abnahme: O(S), abnahme_durch: O(S),
      an: O(S), bereich: O(S), projekt: O(S), frist: O(Z), arbeitsart: O(S), modell: O(S), modell_grund: O(S), schaetzung_min: O(Z), eltern_id: O(S), auftrag_id: O(S), urteil: O(S), satz: O(S), herkunft: O(S), zustand: O(S), wartet_auf: O(S), folge: O(S), nachfass_um: O(Z),
      termin: O(Type.Object({ titel: S, start: Z, ende: Z, ort: O(S) })) }),
    (db, k, p) => aufAntoniosWort(db, nachrichtVon(k.sitzung), p as AuftragEingabe) ?? werkzeugAuftrag(db, k, p as AuftragEingabe)],
  ["seneca_fortschreiben", "Pflicht am Ende jedes Laufs: letzter Stand, Beleg, nächster Schritt, Ergebnis weiter, wartet oder fertig. Bei fertig: abnahme_art text, test, hoerprobe oder bau; bei Hörprobe hoerprobe_s; abnahme: kursiv (Halbsatz zum Titel), transkript, geaendert, vorher (Datei), vorher_s, unterschied (Text mit [-weg-] {+neu+}, Code als Zeilen mit „+ “/„- “), dateien, folge („Passt: …“), ergebnis (Test in einem Satz). befunde: Teilergebnisse, die schon bereitliegen (mit beleg). checkliste: was fertig ist und was offen bleibt; bericht: kurz, z. B. „4 Dateien · Tests grün“. Pflicht außer bei Routine (Morgenbericht, Statistik, Eingang): schneller (konkreter Vorsatz, wie der nächste Lauf schneller wird); solange es weitergeht auch engpass (kritischer Pfad deines Ziels und der eine größte Hebel, z. B. „Noch 6 Schritte, Schritt 1 hängt an roten Mutationstests; größter Hebel: Freigabe von PR 6616, dann rebasen die Ketten selbst“) und hebel_bei (ich, antonio oder der Kollege). Liegt der Hebel nicht bei dir, schieb ihn vorher im selben Lauf an (Übergabe, nachfassen, bei Antonio seneca_frage). Dich selbst wecken („prüf das in einer Stunde noch einmal“, „stündlich nachsehen“): ergebnis wartet mit wartet_auf (Zweck), folge (was du dann tust) und wecke_in_min (Minuten ab jetzt, mindestens 15; oder nachfass_um in ms). Seneca startet dich dann zu dieser Zeit neu; eine wiederkehrende Prüfung setzt du in jedem Lauf wieder.",
    Type.Object({ letzter_stand: S, naechster_schritt: S, ergebnis: S, beleg: O(S), wartet_auf: O(S), folge: O(S), nachfass_um: O(Z), wecke_in_min: O(Z), schritt_nr: O(Z),
      schritt_gesamt: O(Z), befunde: O(Type.Array(S)), stufe: O(S), abnahme_art: O(S), hoerprobe_s: O(Z),
      abnahme: O(Type.Object({ kursiv: O(S), transkript: O(S), geaendert: O(S), vorher: O(S), vorher_s: O(Z), unterschied: O(Type.Array(S)), dateien: O(Z), folge: O(S), ergebnis: O(S) })),
      checkliste: O(Type.Array(Type.Object({ text: S, fertig: Type.Boolean() }))), bericht: O(S), engpass: O(S), hebel_bei: O(S), schneller: O(S) }),
    (db, k, p) => werkzeugFortschreiben(db, k.sitzung, p as Fortschreibung)],
  ["seneca_verstanden", "Pflicht, nachdem Antonio deine Frage beantwortet hat und bevor du weiterarbeitest: deutung = was du verstanden hast (seine Antwort oder Rückfrage in deinen Worten), satz = was du jetzt tust.",
    Type.Object({ deutung: S, satz: S }), (db, k, p) => werkzeugVerstanden(db, k.sitzung, String(p.deutung), String(p.satz))],
  ["seneca_frage", "Frage zurückziehen (art zurueckziehen, frage_id, text: ein Satz, was jetzt passiert), Frage an Antonio stellen (text: kurze Überschrift, höchstens eine Zeile bis zwei Sätze; je Option text: Knopfwort, höchstens 3 Wörter wie „Du führst sie“, den langen Satz in folge; mit Kontext, Folge, Empfehlung, grund: warum du das empfiehlst, kurz: „Testanruf freigeben?“, zeit_fuer: „den Anruf“, wenn er danach Zeit braucht, lage: ein Satz, worauf du wartest, haengt: was daran hängt mit Zeitpunkt, rueckfragen: drei kurze Fragen, die Antonio dir stellen könnte, zusatz: was es ihn kostet in wenigen Worten, „zwei Minuten, nur Staging“) oder seine Antwort eintragen (art antwort, frage_id, antwort: Wert des Knopfs; passt keiner, seine Worte, dann ist die Frage mit seiner Antwort geschlossen). Fassungen zur Wahl: je Option titel („Fassung A · klar“), preis, einheit, text.",
    Type.Object({ art: S, auftrag_id: O(S), text: O(S), was_passiert_ist: O(S), wenn_nichts: O(S), empfehlung: O(S), fragenart: O(S),
      optionen: O(Type.Array(Type.Object({ wert: S, text: S, folge: S, titel: O(S), preis: O(S), einheit: O(S) }))), frist: O(Z), frage_id: O(S), antwort: O(S), nachricht_kennung: O(S), kurz: O(S), zeit_fuer: O(S),
      grund: O(S), lage: O(S), zusatz: O(S), rueckfragen: O(Type.Array(S)), haengt: O(Type.Array(Type.Object({ um: Z, text: S }))) }),
    (db, k, { grund, lage, zusatz, rueckfragen, haengt, ...p }) => p.art === "antwort" ? werkzeugAntwort(db, k.sitzung, String(p.frage_id), String(p.antwort), p.nachricht_kennung as string | undefined)
      : p.art === "zurueckziehen" ? fragenZurueckziehen(db, String(p.frage_id), k.agent, String(p.text))
      : widerspricht(db, k.agent, String(p.text), k.modell, String(p.was_passiert_ist ?? "")).then(() => ({ frage_id: werkzeugFrage(db, k.sitzung, { ...(p as unknown as NeueFrage), art: String(p.fragenart ?? "auswahl"), von: k.agent, mehr: { grund, lage, zusatz, rueckfragen, haengt } }) }))],
  ["seneca_projekt", "Projekt fortschreiben (nur die Felder, die du schickst, ändern sich): Untertitel, worum es geht (ein Satz für Antonio), Stand in einem Satz, Start (ms), nach (wartet auf Projekt), ruht (Grund). Phasen sind die Meilensteine (zustand fertig, jetzt, offen; ziel: ein Satz; bis: Datum in ms) mit den konkreten Einheiten als eintraege: titel, wann (Beginn in ms), dauer_min, art (lauf, kraft, mobilitaet, frei), details (kurz, z. B. Sätze und Wiederholungen), termin_id (uid des Kalendertermins). Schick die ganze Liste der Phasen mit allen Einträgen, sie ersetzt die alte. Erledigt setzt Seneca selbst, nie du: ein Lauf oder eine Aktivität am selben Tag oder Antonios Haken.",
    Type.Object({ name: S, untertitel: O(S), worum: O(S), satz: O(S), phasen: O(Type.Array(Type.Object({ name: S, zustand: S, ziel: O(S), bis: O(Z), eintraege: O(Type.Array(Type.Object({ titel: S, wann: Z, dauer_min: O(Z), art: O(S), details: O(S), termin_id: O(S) }))) }))), start: O(Z), nach: O(S), ruht: O(S) }),
    (db, k, p0) => { const { name, ...rest } = projektPruefen(p0); return ((alt) => (!alt && rest.worum && statistikAnlass(db, k.agent, { art: "ziel", thema: `projekt ${name}`, satz: String(rest.worum) }),
      { ok: wertSetzen(db, `projekt:${name}`, JSON.stringify({ ...JSON.parse(alt?.wert ?? "{}"), ...rest }), k.agent) > 0 }))(wert(db, `projekt:${name}`)); }],
  ["seneca_einstellen", "Wert setzen: ruht:<name>, kontakt:<nummer oder mail>, name:<nummer oder mail> (Vorname), profil:<feld>, fakt:<thema>, ankunft:<termin-uid> (ms), termin_notiz:<termin-uid> (ein Satz, was Seneca dazu getan hat).", Type.Object({ schluessel: S, wert: S, gueltig_bis: O(Z) }),
    (db, k, p) => (nurSeneca(k), { ok: wertSetzen(db, String(p.schluessel), String(p.wert), k.agent, p.gueltig_bis as number | undefined) > 0 })],
  ["seneca_anzeige", "Anzeige setzen oder entfernen (höchstens 4 je Projekt). Im Gespräch mit Antonio, ohne projekt, erscheint rechts neben dem Gespräch: anzeigenart verweis (werte { statistik: Id einer vorhandenen Statistik }), nur wenn eine Zahl oder ein Verlauf die Antwort klarer macht. Tafel (höchstens 6 insgesamt, ändern nur der Anleger, mit id): anzeigenart tafel, titel höchstens 40 Zeichen, werte { zahlen: [bis zu 3 { titel, quelle, filter, ziel, einheit }], baustein: { art: verlauf|vergleich|liste|fortschritt, quelle, filter, gruppe: wer|zeichen|projekt (vergleich), tage (verlauf) } } mit genau einem baustein. Quellen: stand (filter projekt, wer, zeichen), auftraege (projekt, wer, zustand, zeichen), projekt (name, zeichen). zeichen: dich, haelt, laeuft, naechstes, fertig. Verlauf nimmt auftraege oder eintraege, fortschritt projekt, vergleich stand oder auftraege. Quelle eintraege (Garmin, Health, Lesen): Zahl { titel, quelle, metrik: art.feld wie lauf.km, kraft.tage, nacht.gesamt_h, lesen.m, gewicht.kg, rechnung: summe|schnitt|max|min|anzahl|letzter|tage, filter, ziel: Zahl oder Name eines gesetzten Ziels wie laufen_km, einheit, format: stunden }; der Verlauf zeigt die gewählte Zahl über wochen (12), Zahlen und Verlauf rechnet der Abgleich (alle 20 Minuten) aus denselben Einträgen wie die Statistik. Du nennst nie Werte, nur Quelle und Filter; der Server rechnet sie frisch und weist Ungültiges mit einem Satz ab, die alte Fassung bleibt. Statistik ohne Code: anzeigenart statistik, werte { metrik: art.feld aus den Einträgen (lauf.km, lauf.pace_s, lauf.h, satz.1rm, satz.volumen, nacht.hrv, tag.ruhepuls, aktivitaet.anzahl …), filter: { u: \"Kniebeuge\" }, zeitraum_tage, gruppe: tag|woche|monat|einzeln, rechnung: summe|schnitt|max|min|anzahl|letzter, diagramm: balken|linie|ring|zahl, einheit, ziel, grund: ein Satz, warum }.", Type.Object({ id: O(S), projekt: O(S), anzeigenart: S, titel: S, werte: Frei, zustand: O(S), beantwortet: O(S) }),
    (db, k, p) => ({ anzeige_id: p.anzeigenart === "tafel" ? tafelSetzen(db, k, p as Parameters<typeof tafelSetzen>[2]) : imGespraech(p.anzeigenart) ? gespraechAnzeigeSetzen(db, k, p as Parameters<typeof gespraechAnzeigeSetzen>[2]) : anzeigeSetzen(db, { ...(p as { projekt: string; titel: string; werte: object }), art: String(p.anzeigenart), besitzer: k.agent }) })],
  ["seneca_seite", "Eigene Seite für Antonios App anlegen und ändern (frei gestaltetes HTML und JS, ohne eingeschriebene Zahlen). aktion setzen { id (nur beim Ändern), titel höchstens 40 Zeichen, frage (ein Satz: welche Frage beantwortet die Seite), ort uebersichten | projekt:<name> | gespraech, html, bereich }, zeigen { id }, zurueck { id, fassung (sonst die vorige) }, archivieren { id }, liste. Die Seite hat kein Netz und keine Dateien. Alle Daten holt sie mit seneca.lesen(weg, filter), das { daten, frisch, alt_s } liefert, und liest mit seneca.abo(weg, filter, fn) bei jeder Änderung neu. Wege: auftraege (projekt, wer, zustand), fragen, projekte, projekt (name), team (Team jetzt), stand (Zahlen und Abweichung), eintraege (art, tage; Garmin, Health, Lesen), kennzahlen (Garmin-Abgleich). Weitere Brücke: seneca.tun(art, ziel, wert) nur für frage.antwort, frage.gesehen, abnahme.passt, abnahme.nachbessern, auftrag.anhalten, auftrag.fortsetzen, todo.erledigt, projekt.abhaken, eintrag.neu; seneca.sagen(text), seneca.oeffne(ziel), seneca.merken(objekt). Beim Anlegen prüft der Server Größe (300 KB), fremde Adressen, fetch und iframe, die Brücke, die Lesewege nach deinem Mandat und mindestens ein seneca.lesen; fällt eine Prüfung durch, bleibt die alte Fassung. Höchstens 4 Seiten je Mitarbeiter, 12 insgesamt, ändern darf nur der Besitzer.",
    Type.Object({ aktion: S, id: O(S), titel: O(S), frage: O(S), ort: O(S), html: O(S), bereich: O(S), fassung: O(S) }), (db, k, p) => seiteWerkzeug(db, k, p)],
  ["seneca_statistik", "Anlass für eine Statistik. art frage: Antonio fragt nach einem Stand („wie läuft X“, „wie weit ist Y“); thema: das Ding in ein, zwei kleinen Wörtern (kniebeuge, wochen-km), satz: seine Frage, an: wer zuständig ist. Beim zweiten Mal in 14 Tagen entsteht ein Auftrag an den Zuständigen. art ziel: Ziel neu oder geändert („100 km bis Juni“), satz: das Ziel. art luecke: Auftrag aus dem Rundgang, satz: was fehlt. art sicht: Ziele, Statistiken mit Besitzer, Grund und zuletzt angesehen, Standfragen.",
    Type.Object({ art: S, thema: O(S), satz: O(S), an: O(S) }), (db, k, p) => statistikAnlass(db, k.agent, p as Anlass)],
  ["seneca_todo", "To-do anlegen, ändern, erledigt (mit satz: was du getan hast), verschieben, löschen, wiederherstellen; felder.bereich ist soziales, wachstum oder unternehmertum (fehlt er, ordnet Seneca nach dem Titel zu); vorschlagen (felder.titel): Antonio erwähnt im Gespräch etwas zu tun, dann leise fragen statt still anlegen.", Type.Object({ aktion: S, id: O(S), felder: O(Frei), gesehen_revision: O(Z), satz: O(S) }),
    (db, k, p) => {
      nurSeneca(k); nurAntonioTodo(db, nachrichtVon(k.sitzung), k.sitzung);
      if (p.aktion === "vorschlagen") return { ok: wertSetzen(db, "todo_vorschlag", JSON.stringify({ ...(p.felder as object), um: uhr.jetzt() }), "seneca", uhr.jetzt() + regelMs("todo_vorschlag_min")) > 0 };
      const r = todoSetzen(db, { ...(p as unknown as TodoAktion), geraet: "seneca" });
      if (r.ergebnis === "ueberholt") ereignis(db, { art: "todo.ueberholt", geraet: "seneca", schluessel: r.id, daten: { aktion: p.aktion, tag: (p.felder as { tag?: string } | undefined)?.tag ?? null } });
      return r;
    }],
  ["seneca_eintrag", "Statistik-Eintrag: Satz, Lesen, Laufen, Gewicht.", Type.Object({ art: S, werte: Frei, zeit: O(Z) }),
    (db, k, p) => (nurSeneca(k), { eintrag_id: eintragSetzen(db, { art: String(p.art), werte: p.werte as object, zeit: (p.zeit as number | undefined) ?? uhr.jetzt(), quelle: "seneca" }) })],
];

function geheim(api: OpenClawPluginApi, bereich: string): Record<string, string | undefined> {
  return ((api.pluginConfig ?? {})[bereich] ?? {}) as Record<string, string | undefined>;
}

function werkzeug(db: Register, modell: Modell, [name, description, parameters, ausfuehren]: (typeof WERKZEUGE)[number]) {
  return (ctx: OpenClawPluginToolContext) => ({
    name, label: name, description, parameters,
    async execute(_id: string, p: unknown) {
      try {
        const ergebnis = await ausfuehren(db, { sitzung: ctx.sessionKey ?? "", agent: ctx.agentId ?? "", modell }, p as Record<string, unknown>);
        return { content: [{ type: "text" as const, text: typeof ergebnis === "string" ? ergebnis : JSON.stringify(ergebnis) }], details: ergebnis };
      } catch (fehler) {
        return { content: [{ type: "text" as const, text: `Abgelehnt: ${(fehler as Error).message}` }], details: { fehler: (fehler as Error).message } };
      }
    },
  });
}

function skillLeser(wer: string, arbeitsart: string): string | undefined {
  const pfad = join(process.env.OPENCLAW_STATE_DIR ?? join(homedir(), ".openclaw"), "agents", wer, "agent", "workshop-skills", arbeitsart.replaceAll("_", "-"), "SKILL.md");
  return existsSync(pfad) ? readFileSync(pfad, "utf8") : undefined;
}

const uebungen = (db: Register) => [...new Set(eintraegeSeit(db, 0).filter((e) => e.art === "satz").map((e) => String(JSON.parse(String(e.werte)).u)).reverse())];
const uhrSicht = (db: Register, t: number) => ({ ...uhrStand(db, t), tr: uebungen(db).slice(0, regelZahl("uhr_uebungen")).map((u) => uebung(db, t, u)?.uhr).filter(Boolean), l: buch(db, t)?.uhr ?? null });
const zifferblattSicht = (db: Register, t: number) => {
  type Termin = ReturnType<typeof termineAm>[number];
  const alle = termineAm(db, t), heute = alle.filter((x) => !x.ganztag), erledigt = heute.find((x) => /^Training: .* ✓$/.test(x.titel));
  const los = (x: Termin) => weg(db, x).los_ms, art = (x: Termin) => (/^Training: /.test(x.titel) ? (x.titel.endsWith(" ✓") ? "te" : "tr") : "t");
  const name = (x: Termin) => x.titel.replace(/^Training: /, "").replace(/ ✓$/, "");
  const bereich = (x: Termin) => (art(x) !== "t" ? "t" : ({ wachstum: "t", soziales: "s" } as Record<string, string>)[lebensbereich(`${x.titel} ${x.kalender ?? ""}`)] ?? "a");
  const kurz = (s: string) => (s.match(/\bmit\s+(\S+)/i)?.[1] ?? s.split(/\s+/)[0]).replace(/[^\p{L}\p{N}-]/gu, "").slice(0, regelZahl("uhr_kurz_zeichen"));
  const eintrag = (x: Termin) => [sekundenAusMs(x.start), sekundenAusMs(x.ende), name(x), art(x), los(x) === null ? null : sekundenAusMs(Number(los(x))), bereich(x), kurz(name(x))];
  const fertig = new Set(todos(db, "erledigt").map((x) => x.id)), seit = letzteUhrzeit(regelText("tag_grenze"), t);
  const getan = new Set(ereignisse(db, { art: "todo.erledigt", seit }).map((e) => e.schluessel).filter((s) => fertig.has(s))).size;
  return { n: uhrStand(db, t).n, tf: erledigt ? [sekundenAusMs(erledigt.start), sekundenAusMs(erledigt.ende)] : null, gz: alle.find((x) => x.ganztag && x.ende > t)?.titel ?? null,
    td: [getan, Math.min(todos(db, "offen").length, regelZahl("uhr_todos"))],
    tg: [...heute.filter((x) => x.ende > t), ...termineAm(db, naechsteUhrzeit(regelText("tag_grenze"), t)).filter((x) => !x.ganztag)].slice(0, regelZahl("uhr_termine") + 2).map(eintrag) };
};

export default {
  id: "seneca",
  name: "Seneca",
  description: "Register, Arbeitsdienst, Pforte und Ausgang für Seneca und sein Team.",
  register(api: OpenClawPluginApi) {
    const ordner = (api.pluginConfig?.ordner as string | undefined) ?? join(homedir(), ".openclaw", "seneca");
    const repo = dirname(api.rootDir ?? dirname(dirname(api.source)));
    process.env.SENECA_REGELN ??= join(repo, "regeln");
    process.env.SENECA_TEAM ??= join(repo, "team");
    const db = oeffne(join(ordner, "register.sqlite"));
    const kalender = geheim(api, "kalender");
    const senden = pushSender(geheim(api, "push"));
    const befehl: Befehl = (argv, ms) => api.runtime.system.runCommandWithTimeout(argv, ms).then((r) => ({ code: r.code, stderr: r.stderr }));
    const haiku = ueberUnteragent(api.runtime.subagent), modell = ueberVerteiler(db, haiku);
    const alle: typeof WERKZEUGE = [...WERKZEUGE, ["seneca_kalender", "Kalender lesen (aktion lesen: alle Termine von start bis ende, beides in Millisekunden; ohne ende nur der Tag von start); Seneca: anlegen, verschieben, loeschen. start und ende in Millisekunden. Mit Teilnehmern fragt der Ausgang.",
      Type.Object({ aktion: S, uid: O(S), titel: O(S), start: O(Z), ende: O(Z), ort: O(S), teilnehmer: O(Type.Array(S)), trotzdem: O(Type.Boolean()) }),
      (db, k, p) => kalenderWerkzeug(db, kalender, k.agent, p as Parameters<typeof kalenderWerkzeug>[3], k.sitzung)],
    ["seneca_mitarbeiter", "Mitarbeiter anlegen, aendern, ruhen (ruht false weckt wieder, bis in ms), loeschen, erst nach Antonios „passt“. anlegen und aendern: name, rolle (Text von rolle.md: erste Zeile „# Anzeigename“, höchstens 60 Zeilen), mandat (YAML wie team/trainer/mandat). Danach steht der Mitarbeiter im Team und ist im Chat ansprechbar, ohne Neustart; das Repo zieht von selbst nach.",
      Type.Object({ aktion: S, name: S, rolle: O(S), mandat: O(S), ruht: O(Type.Boolean()), bis: O(Z) }),
      (db, k, p) => (nurSeneca(k), mitarbeiterVerwalten(db, befehl, p as Eingabe))]];
    for (const w of alle) api.registerTool(werkzeug(db, modell, w), { name: w[0] });
    let reihe = "";
    const starte: Starter = async ({ werkzeuge, abos, ...p }) => {
      const r = JSON.stringify(abos) === reihe ? undefined : await befehl([regelText("openclaw_befehl"), "config", "set", "auth.order.anthropic", JSON.stringify(abos), "--strict-json"], regelMs("takt_job_haengt_s"));
      aboGesetzt(r);
      reihe = JSON.stringify(abos);
      return api.runtime.subagent.run({ ...p, toolsAlsoAllow: [...alle.map((w) => w[0]), ...werkzeuge], deliver: false });
    };
    const poste: Poster = async (sitzung, text, data, idempotencyKey) => {
      const generation = await api.runtime.system.captureSessionGeneration({ agentId: sitzung.split(":")[1], sessionKey: sitzung });
      return generation ? (await api.runtime.system.postSessionNotice({ generation, notice: { type: "auftrag", text, data }, idempotencyKey, systemEvent: text })).status : "ohne Gespräch";
    };
    const stupse = async (sessionKey: string, text: string, idempotencyKey: string) => (await api.session.workflow.steerActiveRun({ sessionKey, text, idempotencyKey })).steered;
    const knotenListe = async () => (await api.runtime.nodes.list({ connected: true })).nodes
      .map((k) => ({ name: k.displayName ?? k.nodeId, ollama: (k.invocableCommands ?? []).includes("ollama.chat") }));

    api.on("before_prompt_build", (event, ctx) => {
      const sitzung = ctx.sessionKey ?? "";
      merkeNachricht(sitzung, event.messages); antwortet(db, sitzung, true);
      const text = sitzung.includes(":subagent:nachlese-") ? undefined : kontext(db, sitzung, skillLeser);
      return text ? { prependContext: text } : undefined;
    });
    api.on("agent_end", (event, ctx) => {
      type Nutzung = { input?: number; output?: number; cacheRead?: number; cacheWrite?: number; cost?: { total?: number } };
      const nutzung = event.messages.map((m) => (m as { usage?: Nutzung }).usage ?? {});
      const summe = (f: (u: Nutzung) => number | undefined) => nutzung.reduce((n, u) => n + (f(u) ?? 0), 0);
      const dollar = nutzung.some((u) => u.cost?.total !== undefined) ? summe((u) => u.cost?.total) : undefined;
      const tokens = { ein: summe((u) => (u.input ?? 0) + (u.cacheRead ?? 0) + (u.cacheWrite ?? 0)), aus: summe((u) => u.output), cent: dollar === undefined ? undefined : Math.round(dollar * 100) };
      const letzte = `${event.error ?? ""}${JSON.stringify(event.messages.at(-1) ?? "")}`, weiter = event.error ? undefined : nachhaken(db, ctx.sessionKey ?? "", letzte, tokens.ein + tokens.aus);
      if (weiter) { api.runtime.subagent.run({ sessionKey: ctx.sessionKey ?? "", message: weiter.text, model: weiter.modell, idempotencyKey: weiter.schluessel, toolsAlsoAllow: alle.map((w) => w[0]), deliver: false }).catch((f) => agentEnde(db, ctx.sessionKey ?? "", String(f), tokens)); return; }
      agentEnde(db, ctx.sessionKey ?? "", letzte, tokens);
      unteragentEnde(db, ctx.sessionKey ?? "", tokens); antwortet(db, ctx.sessionKey ?? "", false);
      nachlese(db, ctx.sessionKey ?? "", nachrichtVon(ctx.sessionKey ?? ""), event.messages);
    });
    api.on("run_stopped", (event) => event.sessions.forEach((s) => { laufGestoppt(db, s.sessionKey); antwortet(db, s.sessionKey, false); }));
    api.on("subagent_ended", (event) => { if (event.outcome === "error" || event.outcome === "timeout") unteragentFehler(db, event.targetSessionKey, String(event.error ?? event.outcome)); });
    api.on("subagent_spawned", (event, ctx) => unteragentMerken(db, event.childSessionKey, { an: event.agentId, modus: event.mode, lauf: event.runId, modell: event.resolvedModel ?? null }, ctx.requesterSessionKey ?? ""));

    api.on("before_tool_call", (event, ctx) => pruefeAufruf(db, { werkzeug: event.toolName, params: event.params, sitzung: ctx.sessionKey ?? "", agent: ctx.agentId ?? "", aufrufId: event.toolCallId, ruhe: () => ruhe(db, uhr.jetzt()) }, nachrichtVon(ctx.sessionKey ?? "")));
    api.on("before_tool_call", (_event, ctx) => werkzeugBeginn(db, ctx.sessionKey ?? ""));
    api.on("before_tool_call", (event, ctx) => dateiRecht({ werkzeug: event.toolName, params: event.params, agent: ctx.agentId ?? "" }));
    api.on("after_tool_call", (event, ctx) => {
      nachWerkzeug(db, event.toolCallId, event.error);
      werkzeugProtokoll(db, ctx.sessionKey ?? "", event.toolName, event.params, event.durationMs);
    });
    api.on("message_received", (event, ctx) => mitlesen(db, ctx.channelId, event));
    const route = (path: string, verarbeite: (roh: Buffer, kopf: IncomingHttpHeaders) => Promise<Antwort> | { status: number; inhalt?: object; kopf?: Record<string, string> }) =>
      api.registerHttpRoute({ path, auth: "plugin", match: "exact", handler: async (req, res) => {
        const teile: Buffer[] = [];
        let groesse = 0;
        for await (const t of req) {
          groesse += (t as Buffer).length;
          if (groesse > regelZahl("http_anfrage_max_kb") * 1024) break;
          teile.push(t as Buffer);
        }
        const a = groesse > regelZahl("http_anfrage_max_kb") * 1024 ? { status: 413 } : await verarbeite(Buffer.concat(teile), req.headers);
        res.writeHead(a.status, { "content-type": "application/json", ...a.kopf });
        res.end(a.inhalt ? JSON.stringify(a.inhalt) : undefined);
        return true;
      } });
    route("/seneca/uhr/v1/abgleich", (roh, kopf) => uhrAbgleich(db, roh, kopf, (t) => uhrSicht(db, t)));
    const laufGeprueft = (kopf: IncomingHttpHeaders) => schluesselHash(String(kopf.authorization ?? "").replace(/^Bearer /, "")) === wert(db, `uhr:${LAUF}`)?.wert;
    route("/seneca/uhr/v1/zifferblatt", (_roh, kopf) => laufGeprueft(kopf) ? { status: 200, inhalt: zifferblattSicht(db, uhr.jetzt()) } : { status: 401, inhalt: { f: "unbekannt" } });
    route("/seneca/uhr/v1/sonde", (roh, kopf) => !laufGeprueft(kopf) ? { status: 401, inhalt: { f: "unbekannt" } } : !String(kopf["content-type"] ?? "").includes("json") ? { status: 200, inhalt: { n: roh.length } } : { status: 200, inhalt: { ok: wertSetzen(db, "uhr-sonde", JSON.stringify({ ...JSON.parse(wert(db, "uhr-sonde")?.wert ?? "{}"), [String(JSON.parse(roh.toString("utf8")).k)]: JSON.parse(roh.toString("utf8")) }), "uhr") } });
    route("/seneca/uhr/v1/sprache", (roh, kopf) => uhrSprache(db, roh, kopf, async (filePath) => (await (await import("openclaw/plugin-sdk/media-understanding-runtime")).transcribeAudioFile({ filePath, cfg: api.config, language: "de" })).text));
    route("/seneca/uhr/v1/koppeln", (roh) => uhrKoppeln(db, roh));
    route("/seneca/uhr/v1/abholen", (roh) => uhrAbholen(db, roh));
    route("/seneca/github", (roh, kopf) => ({ status: githubEingang(db, roh, kopf, geheim(api, "github").geheimnis) }));
    api.registerGatewayMethod("seneca.handeln", ({ params }) => handeln(db, params as Parameters<typeof handeln>[1]), { scope: "operator.write" });
    api.registerGatewayMethod("seneca.modell", ({ params }) => modellMethode(db, params, haiku), { scope: "operator.write" });
    api.registerGatewayMethod("seneca.verstehen", ({ params }) => verstehen(db, String(params.satz ?? ""), uhr.jetzt()), { scope: "operator.read" });
    api.registerGatewayMethod("seneca.lesen", ({ params }) => lesen(db, params, uhr.jetzt()), { scope: "operator.read" });
    api.registerGatewayMethod("seneca.stand", ({ params }) => params.sicht === "datei" ? dateiVorschau(String(params.pfad ?? "")) : params.sicht === "gespraech" ? gespraechAnzeigen(db, String(params.sitzung)) : params.sicht === "tafel" ? tafelnSicht(db, uhr.jetzt()) : params.sicht === "seiten" ? seitenSicht(db, (params.bekannt ?? {}) as Record<string, unknown>, uhr.jetzt()) : params.sicht === "eintraege" ? tag(db, uhr.jetzt()) : params.sicht === "statistik" ? { woche: woche(db, uhr.jetzt()), lauf: lauf(db, params.lauf as string | undefined), tag: tag(db, uhr.jetzt()), monat: monat(db, uhr.jetzt()), jahr: jahr(db, uhr.jetzt()), uebung: uebung(db, uhr.jetzt(), params.uebung as string | undefined), buch: buch(db, uhr.jetzt(), params.buch as string | undefined), kennzahlen: ((k: { statistiken?: { titel: string; grund?: string; bereich?: string }[] } | null) => k && { ...k, statistiken: (k.statistiken ?? []).map((s) => ({ ...s, bereich: lebensbereich(`${s.titel} ${s.grund ?? ""}`, s.bereich) })) })(JSON.parse(wert(db, "statistik:kennzahlen")?.wert ?? "null")) }
      : stand(db, { geraet: String(params.geraet), revision: params.revision as number | undefined }, uhr.jetzt()), { scope: "operator.read" });

    let gesendet = 0, melde: ((r: number) => void) | undefined;
    const dienst = takt(db, [
      { job: "faellige_auftraege", ursache: "Aufträge mit fälligem Anlass wecken, nur hier", lauf: () => faelligeAuftraegeJob(db, starte, join(ordner, "startsperre")) },
      { job: "nachlese", ursache: "Gespräche mit Antonio nachlesen, nachdem der Mitarbeiter geantwortet hat, ohne den Chat zu halten", lauf: () => nachleseJob(db, modell), abstand: () => regelMs("nachlese_pruefen_s") },
      { job: "frei_anteil", ursache: "Anteil der Läufe auf freien Modellen prüfen und die Standardwahl bei zu wenig nachziehen", lauf: () => freiAnteilJob(db), abstand: () => regelMs("frei_anteil_pruefen_h") },
      { job: "konten", ursache: "Kontostand aus echten Fehlern der Läufe und Ketten, Konto-Wahl für die Ketten, Antonio einmal Bescheid, wenn alle voll sind", lauf: () => kontenJob(db), abstand: () => regelMs("konten_pruefen_min") },
      { job: "hebel", ursache: "Wartet der größte Hebel zu lange, liegt ein Auftrag hinter seinem Tempo oder hat ein eigenes Ziel keine Zahl und kein Datum, fragt Seneca den Verantwortlichen, was die Restzeit halbiert", lauf: () => herausfordernJob(db), abstand: () => regelMs("hebel_pruefen_min") },
      { job: "bahnen", ursache: "Hermes-Bahnen: Ende oder Halt einer Kette weckt Produkt, freie Plätze werden gefüllt", lauf: () => bahnenJob(db), abstand: () => regelMs("bahnen_pruefen_min") },
      { job: "team_abgleich", ursache: "Anzeige gegen Register prüfen, veraltete Haltegründe und Warten ohne Frage zurück an den Mitarbeiter", lauf: () => abgleichJob(db), abstand: () => regelMs("team_abgleich_min") },
      { job: "kalender_wache", ursache: "Vorschläge verfallen still, zu spät fragt einmal", lauf: () => kalenderWacheJob(db), abstand: () => regelMs("weg_neu_min") },
      { job: "faellige_wirkungen", ursache: "Antworten wirken erst nach der Rückgängig-Frist", lauf: () => faelligeWirkungenJob(db) },
      { job: "laeufe_pruefen", ursache: "hängende Läufe erkennen statt still warten", lauf: () => laeufePruefenJob(db, stupse, befehl) },
      { job: "knoten", ursache: "Rechenknoten nur bei Bedarf an", lauf: () => knotenJob(db, geheim(api, "aws"), knotenListe), abstand: () => regelMs("knoten_pruefen_min") },
      { job: "zustellen", ursache: "Fragen nach Ruhe, Eile und Gerät zustellen", lauf: () => zustellenJob(db, senden, poste) },
      { job: "pflegen", ursache: "Sicherung, volle Platte, neue Mitarbeiter, Arbeitsdateien verfallen", lauf: () => pflegenJob(db, join(ordner, "sicherung"), befehl), abstand: () => regelMs("pflegen_h") },
      { job: "gespraeche", ursache: "Neu beginnen braucht das Admin-Recht des Servers, die Apps haben es nicht", lauf: () => gespraecheJob(db, befehl) },
      { job: "eingang", ursache: "Meeting, Datei und Sensor werden Anlass oder Vorschlag", lauf: () => eingangJob(db) },
      { job: "kalender", ursache: "Termine am Server statt am Mac", lauf: () => kalenderJob(db, kalender) },
      { job: "planen", ursache: "Los-Hinweis vor Terminen", lauf: () => planenJob(db), abstand: () => regelMs("planen_min") },
      { job: "garmin", ursache: "Garmin, Kennzahlen und Statistiken der Mitarbeiter ohne Modell", abstand: () => regelMs("garmin_abgleich_min"), lauf: async () => {
        const r = await api.runtime.system.runCommandWithTimeout([regelText("garmin_python"), regelText("garmin_skript"), "abgleich", join(ordner, "register.sqlite"), String(regelZahl("garmin_tage"))], regelMs("garmin_haengt_s"));
        if (r.code !== 0) throw new Error(`garmin.py: ${(r.stdout || r.stderr).slice(0, 300)}`);
        const a = JSON.parse(r.stdout) as { eintraege: { kennung: string; art: string; zeit: number; werte: object }[]; loeschen: string[]; kennzahlen: object }, k = JSON.stringify(a.kennzahlen);
        for (const e of a.eintraege) eintragSetzen(db, { ...e, quelle: "garmin", handlung_kennung: e.kennung });
        for (const id of a.loeschen) eintragAendern(db, id, { zustand: "geloescht" }, "garmin");
        if (wert(db, "statistik:kennzahlen")?.wert !== k) wertSetzen(db, "statistik:kennzahlen", k, "garmin");
      } },
      { job: "statistik_anlaesse", ursache: "Neue Datenart oder neues Ziel im Mandat wird Auftrag für eine Statistik", abstand: () => regelMs("garmin_abgleich_min"), lauf: () => anlaesseJob(db) },
      { job: "melden", ursache: "Apps holen den Stand nur bei neuer Revision", lauf: () => {
        const r = revision(db);
        if (r !== gesendet) melde?.(r);
        gesendet = r;
      } },
    ]);
    api.registerService({
      id: "seneca.takt",
      start(ctx) {
        melde = (r) => ctx.gatewayEvents?.emit("stand", { revision: r }, { scope: "operator.read" });
        nachNeustart(db);
        unklarePruefen(db);
        dienst.start();
      },
      async stop() {
        await dienst.stopp();
        db.close();
      },
    });
  },
};
