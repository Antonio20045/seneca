import { auftraege, ereignisse, meetingZeilen, uhr, wert, zustaendig, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, eintragSetzen, vorschlagAnlegen, wertSetzen } from "../register/schreiben.ts";
import { letzteUhrzeit, msAusMinuten, regelText, regelZahl } from "../regeln.ts";
import { mandat, mitarbeiter } from "../team.ts";

type Sensor = { art?: string; text?: string; app?: string; titel?: string; sicherheit?: number; von?: number; bis?: number };

function sensor(db: Register, e: Zeile, s: Sensor): void {
  const titel = String(s.titel ?? "").slice(0, regelZahl("sensor_titel_zeichen"));
  if (s.art === "spur") {
    const dauer = Number(s.bis) - Number(s.von);
    if (dauer >= msAusMinuten(regelZahl("sensor_spur_ab_min"))) eintragSetzen(db, { art: "tagesspur", werte: { app: s.app, titel, dauer_min: Math.round(dauer / msAusMinuten(1)) }, zeit: Number(s.von), quelle: "mac", handlung_kennung: String(e.schluessel) });
    return;
  }
  const text = String(s.text ?? "").trim();
  const heute = auftraege(db, ["vorgeschlagen", "bereit", "laeuft", "wartet", "erledigt", "verworfen"])
    .filter((a) => String(a.wortlaut_quelle).startsWith("sensor:") && Number(a.erstellt) >= letzteUhrzeit(regelText("tag_grenze"), uhr.jetzt()));
  if (s.art !== "vorschlag" || !text || Number(s.sicherheit) * 100 < regelZahl("sensor_sicherheit_prozent")) return;
  if (heute.length >= regelZahl("sensor_vorschlaege_je_tag") || heute.some((a) => a.wortlaut === text)) return;
  const wer = regelText("dauerauftraege_von");
  try { vorschlagAnlegen(db, {
    wortlaut: text, wortlaut_quelle: `sensor:${e.schluessel}`, titel: text.slice(0, regelZahl("titel_zeichen")), ziel: text, abnahme: "Ergebnis mit Beleg", abnahme_durch: "antonio",
    pruefer_noetig: false, verantwortlich: wer, auftraggeber: wer, bereich: mandat(wer).bereich[0], arbeitsart: "standard", herkunft: "sensor",
    frage: { text: `${text.replace(/[\s.!?:…]+$/u, "")}?`, was_passiert_ist: `Du warst in ${s.app}${titel ? `: „${titel}“` : ""}.`, empfehlung: "Ja, wenn dir das Arbeit abnimmt." },
  }); } catch { /* kein verständlicher Fragesatz: kein Vorschlag */ }
}

const besitzer = (db: Register, m: { meeting: string; titel: string }): string => {
  const w = meetingZeilen(db).find((z) => z.id === m.meeting), j = w ? JSON.parse(String(w.werte)) as { aufgaben?: { text: string }[]; entscheidungen?: string[] } : {}, wen = mitarbeiter().filter((x) => x !== "seneca");
  const zeilen = [...(j.aufgaben ?? []).map((a) => a.text), ...(j.entscheidungen ?? [])].flatMap((t) => ((z) => z ? [`- ${t.slice(0, regelZahl("meeting_punkt_zeichen"))} → ${z.wer} (${z.beleg})`] : [])(zustaendig(db, `${m.titel} ${t}`, wen)[0]));
  return zeilen.length ? ` Besitzer laut Register:\n${zeilen.join("\n")}` : "";
};

function auswerten(db: Register, e: Zeile, quelle: string, verweis: unknown): void {
  if (auftraege(db, ["bereit", "laeuft", "wartet", "erledigt"]).some((a) => a.wortlaut_quelle === `eingang:${e.nr}`)) return;
  const wer = regelText("dauerauftraege_von"), meeting = quelle === "meeting" && (verweis as { meeting?: string })?.meeting ? verweis as { meeting: string; titel: string } : null;
  auftragAnlegen(db, {
    art: "system", wortlaut: meeting ? `Neues Meeting „${meeting.titel}“ (meeting ${meeting.meeting}). Werte es jetzt vollständig aus und löse jede Arbeit daraus sofort aus; warte nicht auf Antonio. Lies es mit seneca_lesen was meeting id ${meeting.meeting} (Zusammenfassung, Aufgaben, ganze Mitschrift) und bei Bedarf was team und was projekte. Jede Aufgabe und jede Anweisung in der Mitschrift, auch nur gesprochene wie „ändere die Agenda auf …“, geht genau einen dieser Wege: (1) Arbeit für einen Mitarbeiter: seneca_auftrag unterauftrag mit eltern_id = die Kennung dieses Auftrags, an = der BESITZER des Dings, um das es geht: wer das Projekt oder den Auftrag führt, in dem es liegt, und wer zuletzt daran gearbeitet hat, nie wer nur zum Thema passt. Die Liste unten zeigt es aus dem Register; ihr folgst du, außer du belegst das Gegenteil. Liegt schon ein Ergebnis eines Kollegen vor, steht sein Pfad im wortlaut als Eingabe, nichts wird neu gemacht. Setze projekt (Projektname, hier meist „${meeting.titel.split(":")[0].trim()}“) und bereich des Projekts; Ergebnisdateien legt der Mitarbeiter unter _arbeit/<er>/<projekt>/ ab, Seneca stellt sie in den Projektordner. wortlaut in Antonios Worten mit allem Nötigen aus dem Meeting, ziel, abnahme; er fängt sofort an und zeigt Antonio das Ergebnis. (2) Antonios eigene Vorhaben: seneca_todo anlegen mit felder.herkunft meeting:${meeting.meeting}. (3) Termine für Antonio selbst (Zeit blocken, Arbeitsblock, Erinnerung): seneca_auftrag termin mit termin und eltern_id, du planst selbst und fragst nicht; nur wenn die Priorität unklar ist, fragst du. (4) Was Antonios Entscheidung braucht (Geld, live gehen, unklare Richtung) und alles, was an andere Menschen geht (Einladung, Nachricht, Kontakt nach außen, etwa Oleg, Robert, Wolfgang): seneca_auftrag vorschlag mit eltern_id, sofort. Nichts auslassen; gibt es nichts zu tun, sag in einem Satz warum. Fertig meldest du erst, wenn jeder Punkt einen Auftrag, ein To-do, einen Termin, einen Vorschlag oder diese Begründung hat; der Beleg zählt sie mit Kennung auf. Ergebnis: ein Satz, was gestartet wurde und bei wem.${besitzer(db, meeting)}`
      : `Neuer Eingang (${quelle}): ${JSON.stringify(verweis)}. Ordne ihn in Bereich und Projekt ein. Beschlüsse und Zusagen werden Vorschläge an Antonio.`,
    wortlaut_quelle: `eingang:${e.nr}`, titel: quelle === "meeting" ? "Meeting auswerten" : "Eingang einordnen", ziel: "Eingang eingeordnet, Zusagen als Vorschlag", abnahme: "Fortschreibung mit Beleg",
    abnahme_durch: "beleg", pruefer_noetig: false, verantwortlich: wer, auftraggeber: wer, quelle: "eigene_idee", bereich: mandat(wer).bereich[0], arbeitsart: "eingang", naechster_anlass: uhr.jetzt(),
  });
}

export function eingangJob(db: Register): void {
  const neu = ereignisse(db, { art: "eingang", nach: Number(wert(db, "eingang:bis")?.wert ?? 0) }).reverse();
  for (const e of neu) {
    const { quelle, verweis } = JSON.parse(String(e.daten));
    if (quelle === "sensor") sensor(db, e, (verweis ?? {}) as Sensor);
    if (quelle === "meeting" || quelle === "teilen") auswerten(db, e, quelle, verweis);
  }
  if (neu.length) wertSetzen(db, "eingang:bis", String(neu.at(-1)?.nr), "quellen");
}
