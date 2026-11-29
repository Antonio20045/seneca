# Architektur

Stand und Grenzen der Server-Seite. Ausführlich begründet im Umsetzungsplan (Abschnitte 1 bis 4).

## Grundsätze

- **Eine Wahrheit:** Alles, was Seneca weiß, steht im Register (`~/.openclaw/seneca/register.sqlite`, SQLite über `node:sqlite`, WAL).
- **Ein Schreiber:** Nur `register/schreiben.ts` schreibt. Zustände ändern sich nur über `uebergang()`, erlaubt ist nur, was in `register/uebergaenge.ts` als Daten steht.
- **Jede Änderung ist ein Ereignis.** Die Revision ist die höchste Ereignis-Nummer. Ereignisse werden nur angehängt (zwei Trigger verbieten Ändern und Löschen).
- **Ein Takt:** Hintergrundarbeit läuft nur im Takt (`arbeitsdienst/takt.ts`). Jeder Job nennt seine Ursache.
- **Ein Weg nach außen:** nur der Ausgang (`ausgang/ausgang.ts`) über den Hook `before_tool_call`.
- **Zahlen nur in `regeln`.** Gelesen nur von `regeln.ts`, frisch bei jedem Aufruf.

## Module und Grenzen

| Modul | Aufgabe | Darf kennen |
|---|---|---|
| `index.ts` | meldet Werkzeuge, Hooks, Methoden, Routen, den Dienst und die Takt-Jobs an; reicht nur `uhrStand` an den Uhr-Zugang weiter | alle |
| `regeln.ts`, `team.ts` | reine Leser von `regeln` und `team/<name>/` | nichts |
| `register/` | Schema, Schreiben, Lesen, Sichern | `regeln.ts` |
| `arbeitsdienst/` | Takt, Wecken, Kontext, Fortschreiben, Stufe, Abo, Kosten | `register`, `regeln.ts`, `team.ts` |
| `pforte/` | Stand, „braucht dich“, Zustellung je Gerät | `register`, `regeln.ts`, `team.ts` |
| `ausgang/` | Kontaktstufen, Freigabe, höchstens einmal nach außen | `register`, `regeln.ts`, `team.ts` |
| `lernen/` | Korrektur an genau einen Ort, Wiederholungen, Anlässe für Statistiken | `register`, `regeln.ts`, `team.ts` |
| `zugang/` | `seneca.handeln`, Uhr-Zugang | `register`, `regeln.ts`, `team.ts` |
| `mitarbeiter/` | Mitarbeiter anlegen, ändern, ruhen, löschen (`seneca_mitarbeiter`) | `register`, `regeln.ts`, `team.ts` |
| `quellen/` | GitHub, WhatsApp mitlesen, Eingänge | `register`, `regeln.ts`, `team.ts` |

Geschwister kennen sich nicht. Sie arbeiten über das Register zusammen: ein Modul schreibt, das andere liest im Takt.

## Apps

| Ordner | Inhalt | Darf kennen |
|---|---|---|
| `apps/SenecaKern/Sources/SenecaKern` | Code, den Mac und iPhone teilen: Chat, Verbindung, Fachlogik. Ein Exemplar, beide Xcode-Projekte übersetzen den Ordner mit. Wo Mac und iPhone verschieden sind, steht `#if os(iOS)` | nichts außerhalb |
| `apps/Mac/MacKern` | Fachlogik nur für den Mac (Meeting, Menüleiste, Tageslauf, Übersicht) | `apps/SenecaKern` |
| `apps/Mac/SenecaNativ`, `SenecaWidget`, `SenecaTeilen` | Oberfläche, Widget und Teilen-Erweiterung der Mac-App | `apps/SenecaKern`, `apps/Mac/MacKern` |
| `apps/iPhone/*` | Oberfläche, Widget, Teilen-Erweiterung der iPhone-App | `apps/SenecaKern` |
| `apps/SenecaKern/Sources/SenecaKern/Widget` | Ein Widget für iPhone (Home, Sperre) und Mac (Mitteilungszentrale): Lage, Zustände, Aussehen. Beide Widget-Erweiterungen übersetzen diese Dateien; die Apps schreiben `WidgetLage` in ihre App-Group | nichts außerhalb |
| `apps/SenecaKern/Sources/SenecaKern/Teilen` | „An Seneca teilen“ für iPhone und Mac: Blatt (Tafel G-iPhone-Teilen), Eintrag in der App-Group, Lesen. Ohne Frage wird es `eingang.datei`, mit Frage eine Nachricht an Seneca oder den gewählten Mitarbeiter. Ersetzt den Mac-Sortierer | nichts außerhalb |

Die Apps sprechen mit dem Plugin nur über das Gateway. Ihre Zeilen dürfen nicht wachsen (Budget in `pruefen.sh`, Prüfung P1).

## Zustandsmaschinen

Auftrag: vorgeschlagen · geparkt · bereit · laeuft · wartet · wartet_auf_abnahme · erledigt · verworfen.
Lauf: startet · laeuft · haengt · beendet · abgebrochen. Frage: offen · beantwortet · ersetzt · zurueckgezogen · abgelaufen.
To-do: offen · erledigt · geloescht. Die erlaubten Übergänge, Pflichtfelder und Nebenwirkungen stehen nur in `register/uebergaenge.ts`.

## Funktion → Ort

| Nr | Funktion | Ort |
|---|---|---|
| 1 | Auftrag anlegen (Wortlaut unverändert, Ziel, Abnahme) | `register/schreiben.ts` · `auftragAnlegen`, über Werkzeug `seneca_auftrag` |
| 2 | Unterauftrag mit Elternverweis | `register/schreiben.ts` · `auftragAnlegen`, Feld `eltern_id` |
| 3 | Zustand ändern (Auftrag, Lauf, Frage, To-do) | `register/schreiben.ts` · `uebergang()`, Daten in `register/uebergaenge.ts` |
| 4 | „wartet“ nur mit Folge und Nachfasszeit | `register/uebergaenge.ts` (Pflichtfelder) |
| 5 | Handlung idempotent | `register/schreiben.ts` · `handlung()` |
| 6 | Rückgängig in der Frist | `register/schreiben.ts` · `frageZuruecknehmen`; gewirkt wird erst nach `frage.wirkt` |
| 7 | Befund festhalten | `register/schreiben.ts` · `befund` |
| 7a | Entscheidung festhalten (Ereignis `entscheidung`: Wortlaut, Art Entscheidung, Vorliebe, Korrektur oder Regel, Bezug auf Fragen, Aufträge, Pakete, `ersetzt`); der Bezug zieht offene Fragen mit Grund zurück | `register/schreiben.ts` · `entscheidungFesthalten`, `register/lesen.ts` · `geltendeEintraege` |
| 7b | Nachlese: Nach jedem Gesprächszug von Antonio merkt `agent_end` den Zug vor (nie je Antwort des Mitarbeiters, nie wartend), der Job `nachlese` liest ihn mit einem kurzen Haiku-Lauf (Sitzung `agent:seneca:subagent:nachlese-… ohne Rolle und Kontext`, das Löschen darf der Hook nicht, sie läuft aus; ein direkter Modellaufruf scheitert im Hook, weil die Berechtigung des Gesprächs schon erloschen ist) null bis drei Einträge heraus, nur wenn sein Text eine Aussage enthält; derselbe Zug wird nur einmal gelesen, eine geltende Entscheidung nicht zweimal; `ersetzt` löst Altes ab; ein Bezug auf ein Paket hält es über den Halt der Kette an (`halt-bis.txt`, `abgelegt.txt` wie `paket-start --ablegen`). Jede Knopf-Antwort auf eine Mitarbeiter-Frage ist selbst ein Eintrag (Kern: Frage, gewählte Antwort, Folge). Eine neue Frage prüft derselbe Haiku gegen alle geltenden Einträge (`frage_pruef_gilt`) und gegen die offenen Fragen des Mitarbeiters samt Ausgang-Fragen zu seinen Aufträgen; dieselbe Sache, egal wie formuliert und an welchem Auftrag, geht mit der geltenden Antwort zurück, eine schon offene mit ihrem Wortlaut. „Deine offenen Fragen“ in jeder Sitzung zeigt auch die Ausgang-Fragen mit Inhalt; zusätzlich gegen den Eintrag „Fragen an Antonio“ (Schlüssel `grundsatz:…`, steht als Erster in „Was gilt“ jedes Mitarbeiters): Was nicht Antonios Sache ist, geht mit „Entscheide selbst und handle“ zurück, „Neu versuchen?“ und „Passt es so?“ ohne Modell | `lernen/nachlese.ts` · `nachlese`, `widerspricht`, `ueberUnteragent`, `paketHalten` |
| 8 | To-do anlegen, abhaken, verschieben („Erledigt gewinnt“) | `register/schreiben.ts` · `todoSetzen` |
| 9 | Statistik-Eintrag | `register/schreiben.ts` · `eintragSetzen` |
| 10 | Ziele, Serien, Bestwerte | `pforte/stand.ts` |
| 11 | Anzeige setzen (höchstens 4 je Projekt). Im Gespräch (`verweis` auf eine Statistik, Projekt `gespraech:<Sitzung>`) erscheint sie rechts im Chat der Mac-App (`seneca.stand` Sicht `gespraech`); die fünfte verdrängt die älteste, Schließen = `anzeige.weg`; der Rundgang greift sie nicht an | `register/schreiben.ts` · `anzeigeSetzen`, `pforte/gespraech.ts` |
| 11a | Tafel (Art `tafel` in `seneca_anzeige`, höchstens 6, ändern nur der Anleger, Prüfung und Probelauf vor dem Speichern, sonst ein Satz Abweisung und die alte Fassung bleibt; Ansicht `tafel` in `seneca.stand`, Vertrag unten) | `pforte/tafel.ts` · `tafelSetzen`, `tafelnSicht` |
| 12, 13 | Fakt, Profil, Kontaktstufe, „ruht“ (neuester Wert gilt) | `register/schreiben.ts` · `wertSetzen` |
| 14 | Register sichern | `register/sichern.ts`, nur vom Job `pflegen` |
| 14a | Tägliche Sicherung (Register, OpenClaw-Zustand mit Skill-Werkstatt, `openclaw.json`, Skills, die Ablage ohne `_sicherung`) mit restic in `~/Ablage/_sicherung` | `arbeitsdienst/jobs.ts` · `tagesSicherung`, nur vom Job `pflegen` |
| 15, 16 | Wecken; „ruht“ prüfen (einzige Prüfstelle). Ein Start, der scheitert, fragt nie Antonio: neuer Versuch mit wachsendem Abstand (höchstens stündlich), nach dem dritten gleichen Fehler genau ein Auftrag an Engineering mit der Fehlermeldung | `arbeitsdienst/lauf.ts` · `starteLauf()` |
| 17 | Hintergrundjobs mit wachsendem Abstand bei Fehlern | `arbeitsdienst/takt.ts` |
| 18 | Rundgang, Morgenbericht, Rückblick, Briefing | Daueraufträge, geweckt von `faellige_auftraege` |
| 18a | Rundgang: Feststeckendes, Team, Eingänge, Signale und Ziele im Kontext; Anzeigen grau; Regel-Vorschläge aus Mustern (dreimal Ja zum selben Kontakt, dreimal vertagt, Anzeige ungesehen); Folgezug (`seneca_auftrag` art `nachfassen`) nur im Rundgang; eigene Liste pflegt jeder Mitarbeiter in jeder Sitzung (Gespräch oder Lauf): eigener Auftrag anlegen (art `eigener`), Zustand und Grund eigener Aufträge ändern (art `aendern`), selbst vergebene Aufträge abschließen oder verwerfen (art `erledigt`, `verwerfen`); Aufträge von Antonio setzt nur er | `arbeitsdienst/rundgang.ts` |
| 19 | Kontext für den Lauf und für jedes Gespräch ohne Lauf: Block „Was gilt“ (geltende Entscheidungen, offene Fragen und Aufträge des Mitarbeiters) | `arbeitsdienst/lauf.ts` · Hook `before_prompt_build`, `register/lesen.ts` · `wasGilt` |
| 20 | Lauf-Ende: Fortschreibung erzwingen | `arbeitsdienst/lauf.ts` · Hooks `agent_end` (ohne Fortschreibung: Befund `ohne_stand`) und `run_stopped` (Stopp von außen: Lauf abgebrochen, Auftrag geparkt) · Job `laeufe_pruefen` bricht Läufe verworfener oder geparkter Aufträge über `chat.abort` ab |
| 21 | Mandat lesen, frisch bei jedem Lauf | `team.ts` |
| 22, 27 | Modellstufe wählen, Rückfall lokal → Haiku; lokale Textarbeit über das native Werkzeug `node_inference` im Lauf, wenn ein Knoten `ollama.chat` anbietet | `arbeitsdienst/modell.ts`, `arbeitsdienst/lauf.ts` |
| 23 | Abo-Reihenfolge | `arbeitsdienst/abo.ts` |
| 24, 25 | Kosten zählen, Kostenrahmen prüfen | `arbeitsdienst/kosten.ts` |
| 26 | Läufe prüfen, „hängt“, Anstupsen als Folgezug (`steerActiveRun`) | `arbeitsdienst/jobs.ts` · Job `laeufe_pruefen` |
| 76a | Hermes-Bahnen: Endet oder hält eine Kette, steht eine Bahn vergessen im Warteplatz oder ist ein Platz frei, weckt Seneca Produkt (Auftrag „Hermes-Bahnen führen“) mit dem Stand; Produkt liest den Halt, behebt, startet neu und füllt die Plätze, nachgefasst höchstens stündlich | `arbeitsdienst/bahnen.ts` · Job `bahnen` |
| 76 | Knoten erkennen, Rechenknoten bei Bedarf starten und nach Leerlauf stoppen (AWS) | `arbeitsdienst/rechenknoten.ts` · Job `knoten` |
| 28 | Frage stellen (höchstens eine offen je Auftrag) | `register/schreiben.ts` · `frageStellen`, über Werkzeug `seneca_frage` |
| 29 | Frage beantworten (erste Antwort gilt) | `register/schreiben.ts` · `frageBeantworten` |
| 30 | Frage ersetzt oder zurückgezogen | `register/uebergaenge.ts` (Nebenwirkungen) |
| 31, 35, 37, 52 | „Braucht dich“ (höchstens 3), Stand mit Revision, Regeln an die Geräte, Version | `pforte/stand.ts` |
| 32, 33 | Ruhe, Abstand der Mitteilungen, Zustellung je Gerät; die Uhr gilt bis `uhr_verbunden_min` nach ihrem letzten Abgleich als verbunden (`zugang/uhr.ts`) und bekommt Ja/Nein-Fragen und Vorschläge | `pforte/zustellen.ts` |
| 39a | Anruf an Antonio, wenn ein Auftrag feststeckt (nie nachts, Schlaf, Training) | entschieden nur in `pforte/zustellen.ts` (Auftrag `anruf_antonio`); beim Wählen prüft `ausgang/ausgang.ts` Nummer, Ruhe und „genau einmal“ |
| 34 | Push senden (APNs, Schlüssel nur aus der Plugin-Konfiguration, ohne Schlüssel still aus) | `pforte/push.ts`, aufgerufen nur aus `pforte/zustellen.ts` |
| 38, 39, 41, 42 | Nach außen nur nach Stufe, 5 s, höchstens einmal; die Frage sagt in Alltagssprache, was passiert, wo (Testanruf über Staging oder echter Anruf, PR in den Hauptstand = Live), wer betroffen ist und was bei Nein geschieht | `ausgang/ausgang.ts` · Hook `before_tool_call` |
| 40 | Stufe je Empfänger | `ausgang/kontakte.ts` |
| – | Unteragent (`sessions_spawn`) und Nachricht an Kollegen (`sessions_send`): nie von oder an einen Ruhenden, fremde Kollegen nur laut `unterauftrag_an` (Regel `unteragent_werkzeuge`); jeder Unteragent-Lauf steht als Ereignis `unteragent` und `unteragent.ende` im Register. Anruf-Auftrag (`anruf_antonio`): nur Antonios Nummer, nie in Nacht, Schlaf oder Training, genau einmal | `ausgang/ausgang.ts` · Hooks `before_tool_call`, `subagent_spawned`, `agent_end` |
| – | Nichts live ohne Antonios ausführliches Ja (Mandatsfeld `live_nur_mit_ja`, Regel `live_muster`); Außen-Werkzeuge auch als Shell-Aufruf, dazu gesperrt: Löschen, Force-Push, Schlüssel und `.env` (`<werkzeug>~<muster>` in `aussen_werkzeuge`, `aussen_gesperrt`); kein Gateway-Neustart außer im Bauablauf mit Ja (Regel `gateway_muster`) | `ausgang/ausgang.ts` · Hook `before_tool_call` |
| 43, 46, 47 | Korrektur, Vorliebe und Regel schreibt nur noch die Nachlese (7b, 7b); `seneca_lernen` ist zurückgebaut. Eine Korrektur oder Regel, die sich technisch erzwingen lässt (`sperrbar`), legt dazu genau einen Auftrag an Engineering an (`Sperre: …`, Wortlaut-Quelle `eintrag:<Nr>`, keine Dublette; ersetzt ein neuer Eintrag einen älteren, wird dessen noch nicht begonnener Sperre-Auftrag verworfen) Frühere Korrekturen bleiben sichtbar: Zählung `wiederholungenSeit` in `register/lesen.ts`, Zeile „Gelernt: …“ im Stand (`gelernt`) | `lernen/nachlese.ts` |
| 18b | Statistik von selbst: zweite Standfrage zum selben Thema in 14 Tagen, neues oder geändertes Ziel (Gespräch, neues Projekt, Mandat), erste Daten einer Art (`regeln` `statistik_datenarten`, beim ersten Lauf nur gemerkt) und Rundgang-Lücken werden ein eigener Auftrag mit Arbeitsart `tafel_bauen` an den Zuständigen, je Thema höchstens einer in 14 Tagen; Skill `tafel-bauen` je Mitarbeiter. Ungesehene Statistiken aller Mitarbeiter graut Senecas Rundgang nach 14 Tagen und fragt „Kann … weg?“; die Mac-App meldet das Ansehen (`anzeige.angesehen`, macht grau wieder aktiv) | `lernen/anlass.ts`, `arbeitsdienst/rundgang.ts` |
| 47a | Zurücknehmen (einmal; Skill und gebaute Sperre über einen Umkehr-Auftrag) | `register/schreiben.ts` · `korrekturZuruecknehmen`, Handlung `lernen.zuruecknehmen` |
| 44 | Skill ändern | Skill-Werkstatt von OpenClaw (`skill_workshop`), kein Plugin-Code |
| 48 | Uhr koppeln (Zahlenvergleich, Fenster 10 Min, Schlüssel genau einmal) | `zugang/uhr.ts`; Bestätigung als Handlung in `zugang/handeln.ts` |
| 49 | Uhr-Zugang (Abgleich, Token, Begrenzung) | `zugang/uhr.ts` |
| 49 | Körperwerte im Abgleich: Feld `k` = `bb` [Body Battery, Zeit s], `st` Stress, `sc` Schritte; Server legt `koerper` und `koerper:morgens` als Wert ab, Ausgabe in `seneca.stand.koerper`. Schlaf liest das iPhone aus HealthKit und schickt ihn per `seneca.handeln` (Art `koerper`: `schlaf_min`, `bis` in ms) → `koerper.schlaf` | `uhr/source/Abgleich.mc` → `zugang/uhr.ts` → `pforte/stand.ts` |
| – | Entscheiden-Seite: `seneca.stand.entscheiden` (Kopfsatz, Fenster, heute schon entschieden, Danach), `buendel.fortschritt` (3 von 14, ✓/↺, „Danach noch …“) und `buendel.abnahmen` mit Satz, Prüfer-Urteil, Art und Hörprobe; Optionen mit `titel`, `preis`, `einheit`, `knopf`, Frage mit `folge` (Wirkung nach außen) | `pforte/entscheiden.ts` |
| – | Heute-Seite: Kopfsatz `seneca.stand.heute.satz` zählt wartende Fragen, To-dos und Termine („Eine Frage, zwei To-dos. Der Rest des Tages gehört dir.“); `aufgaben.jeden_tag` mit `ab` und `dauer_min`, `team[].zuletzt.art`. Die Mac-Tagesschiene rechnet nur aus dem Stand, leere Blöcke fallen weg, Knöpfe über `seneca.handeln` | `pforte/heute.ts` · Mac `SnHeuteTafel.swift` |
| – | Projekte: Werkzeug `seneca_projekt` legt je Projekt den Wert `projekt:<name>` ab (Untertitel, Satz, Phasen, Start, nach, ruht); `seneca.stand.projekte` rechnet Zustand (braucht dich, läuft, wartet), Fragen, Läufe und nächsten Auftrag dazu | `pforte/projekte.ts` |
| – | Kalender: `seneca.stand.wochenplan` = Wochen (Kopf), Tage mit Body Battery, Ganztägigem, Blöcken (termin, bewegung, seneca, vorschlag, todos, fenster, zugleich) und Marken; `plant` = erste Überschneidung mit freier Zeit. Apps schreiben über `seneca.handeln`: `termin.anlegen`, `termin.verschieben` (mit Teilnehmern wird daraus ein Auftrag an Seneca), `termin.wegzeit` (Mac rechnet mit MapKit; `wegzeit:<uid>` Minuten, `wegstrecke:<uid>` Meter und Art), `kalender.lassen`. Schreibwünsche liegen als `kalender:schreiben:<kennung>`, der Kalender-Job trägt sie per CalDAV ein | `pforte/wochenplan.ts`, `quellen/kalender.ts`, `zugang/handeln.ts` |
| 45 | Ablage-Rechte je Bereich (lesen: `bereich`, `ablage_alle_lesen`; schreiben: `ablage_schreiben` und `_arbeit/<name>`) | `zugang/rechte.ts` · Hook `before_tool_call` |
| 78 | Arbeitsdateien in `_arbeit/` verfallen nach `arbeitsdateien_tage`, außer sie hängen an einem Auftrag | `arbeitsdienst/jobs.ts` · `arbeitVerfallen`, nur vom Job `pflegen` |
| 78a | Jeder Lauf erfährt seine Ablage-Rechte und `_arbeit/<name>` (ein Satz, für alle gleich) | `arbeitsdienst/lauf.ts` · `kontext` |
| 50 | Uhr-Abgleich (Kennung je Handlung) | `zugang/handeln.ts` |
| 53, 54 | Kalender lesen und schreiben (CalDAV, Konflikte, Teilnehmer nur über den Ausgang) | `quellen/kalender.ts` · Werkzeug `seneca_kalender`; Tagesstand je Tag als Wert `kalender:<tag>` (`register/lesen.ts` · `termineAm`) |
| – | Trainer (`team/trainer`, kein fester Rundgang): Garmin-Workouts Lauf, Rad und natives Kraft (Übungskatalog, Sätze, Wiederholungen, Gewicht, Pausen) anlegen, ändern, auf ein Datum legen, verlegen, auflisten, löschen; erledigte Aktivitäten, Schlaf, Body Battery, HRV und Trainingsbereitschaft lesen. Python-Skript mit der Bibliothek `garminconnect`, vom Trainer per `exec` aufgerufen; Venv `~/.garmin-venv`, Token nur am Server in `~/.garminconnect` (Rechte 700/600), Anmeldung einmal von Hand (`garmin.py anmelden`). Statistiken der Mitarbeiter: Anzeige der Art `statistik` mit Metrik, Zeitraum, Gruppe, Rechnung, Diagramm, Ziel und Grund; eine fehlerhafte Definition liefert nur `fehler` an ihrer Karte. Jede Einheit gehört zusätzlich als Termin `Training: <Kurzname>` in den Kalender `Privat` (zählt als Sport); der Trainer schlägt ihn vor (`seneca_auftrag` art vorschlag), eintragen darf nur Seneca. Schreiben im Kalender dürfen nur die Mitarbeiter der Regel `kalender_schreiber` (`seneca`); `anlegen` mit vorhandener Kennung wird abgewiesen, `verschieben` ändert nur Zeit, Titel, Ort und Teilnehmer, Notiz und Erinnerungen bleiben | `garmin/garmin.py`, `quellen/kalender.ts` |
| – | Mitarbeiter anlegen, ändern, ruhen, löschen: Dateien in `team/<name>/`, Agent über das Gateway, Eintrag im Mandat von Seneca, ohne Neustart; das Repo zieht im Hintergrund nach (`plugin/nachzug.sh`) | `mitarbeiter/verwalten.ts` · Werkzeug `seneca_mitarbeiter` (nur Seneca) |
| 55, 74 | Tagesplanung (To-dos in Lücken, Fenster frei), Los-Hinweis mit Ankunft, Fokus aus dem Kalender | `pforte/planen.ts`; Fokus wirkt in `pforte/stand.ts` · `ruhe`; Terminvorbereitung offen |
| 56 | Mail lesen | vorhandenes Zoho-Mail-Werkzeug, kein Plugin-Code |
| 57 | WhatsApp mitlesen (nie senden) | `quellen/whatsapp.ts` · Hook `message_received` |
| 58, 59, 63 | Eingang Meeting, Sensor, Datei: Ereignis `eingang`; Meeting und Datei werden ein Auftrag an Seneca, Sensor ein Vorschlag (nur sicher, höchstens 3 am Tag) oder ein Eintrag `tagesspur` | `zugang/handeln.ts` → `quellen/eingang.ts` · Job `eingang` |
| 79 | Datei aus der Ablage zeigen (Gespräch, Bericht): Vorschau nur innerhalb `ablage_pfad`, ohne `_sicherung` | `quellen/ablage.ts` · `dateiVorschau`, über `seneca.stand` mit `sicht: datei` |
| 80 | Gespräch neu beginnen (Handlung `gespraech.neu`; das Admin-Recht hat nur der Server) | `zugang/handeln.ts` → `arbeitsdienst/jobs.ts` · Job `gespraeche` |
| 81 | Team jetzt: der Server rechnet je Mitarbeiter einmal Jetzt, Hält, Wartet auf dich, Als Nächstes und Heute fertig; Wiedervorlage veralteter Haltegründe; Warten auf Antonio ohne Frage geht an den Mitarbeiter zurück (`seneca_fortschreiben` und `seneca_auftrag` `aendern` lehnen es ab); Abgleich gegen das Register meldet Abweichung als Auftrag an Engineering | `pforte/jetzt.ts` · `teamJetzt`, Job `team_abgleich` |
| 60 | Vorschlag → ein Tipp → Auftrag, To-do, Wert oder Parken (ein Weg für alle Quellen, Herkunft je Vorschlag) | `register/schreiben.ts` · `vorschlagAnlegen`; Wirkung nach Ja: `arbeitsdienst/jobs.ts` · Job `faellige_wirkungen` |
| 60a | Vorschläge einer Quelle mit wenig Ja kommen nur noch ins Fenster; Vorschlag mit Frist verfällt | `pforte/zustellen.ts` |
| 67 | Plugin ausliefern und Gateway neu starten (`ART=gateway`): `plugin/ausliefern.sh` setzt die Startsperre (Datei `startsperre` mit Ablaufzeit, höchstens Wartezeit plus Neuladen; der Arbeitsdienst startet dann nichts Neues), wartet, bis laufende Arbeit zu Ende ist, lädt neu und hebt die Sperre auch bei Abbruch wieder auf (`trap`) | `arbeitsdienst/jobs.ts` · `faelligeAuftraegeJob` |
| 71 | Mitarbeiter anlegen | PR legt `team/<name>/` an; Agent anlegen: offen |
| 72 | Doku | `README.md`, `ARCHITEKTUR.md` |

## Angemeldete Namen → Ort

| Art | Name → Ort |
|---|---|
| Werkzeuge | `seneca_lesen` → `pforte/stand.ts` · `seneca_auftrag`, `seneca_fortschreiben`, `seneca_verstanden` → `arbeitsdienst/lauf.ts` · `seneca_frage`, `seneca_einstellen`, `seneca_anzeige`, `seneca_todo`, `seneca_eintrag` → `register/schreiben.ts` · `seneca_statistik` → `lernen/anlass.ts` · `seneca_kalender` → `quellen/kalender.ts` |
| Gateway-Methoden | `seneca.stand` → `pforte/stand.ts` · `seneca.handeln` → `zugang/handeln.ts` · `seneca.verstehen` (Satz → To-do-Felder, Kalender des Tages) → `pforte/verstehen.ts` |
| HTTP-Routen | `/seneca/uhr/v1/abgleich`, `/seneca/uhr/v1/koppeln`, `/seneca/uhr/v1/abholen`, `/seneca/uhr/v1/zifferblatt` (nur Lesen, Schlüssel der Lauf-Ruhe), `/seneca/uhr/v1/sonde` (Ergebnisse der Sonden-App in Wert `uhr-sonde`, gleicher Schlüssel), `/seneca/uhr/v1/sprache` (Sprachaufnahme der Uhr → Text über OpenClaw-Transkription; roh oder in Stücken, Weg im Stand `sw` aus `uhr-sonde`) → `zugang/uhr.ts` · `/seneca/github` → `quellen/github.ts` (Lesen des Körpers mit Grenze: `index.ts`) |
| Hooks | `before_prompt_build`, `agent_end`, `run_stopped` → `arbeitsdienst/lauf.ts` · `before_tool_call` → `ausgang/ausgang.ts` und `zugang/rechte.ts` · `after_tool_call`, `subagent_spawned` → `ausgang/ausgang.ts` · `message_received` → `quellen/whatsapp.ts` |
| Dienst | `seneca.takt` → `arbeitsdienst/takt.ts` |
| Verlauf je Gespräch: Quittung (was Seneca getan hat, Ergebnis, „Termin zurücklegen“), Gerät je Nachricht (Schlüssel `<geraet>-<uuid>`), Antworten ohne eigene Frage | `pforte/verlauf.ts` → `seneca.stand.verlauf`; Apps: `SenecaKern/Pocket/VerlaufLogik.swift` |
| Takt-Jobs | `faellige_auftraege`, `faellige_wirkungen`, `kalender_wache` (Vorschläge verfallen still, „Zu spät“ fragt einmal), `laeufe_pruefen`, `pflegen`, `gespraeche` → `arbeitsdienst/jobs.ts` · `nachlese` → `lernen/nachlese.ts` · `bahnen` → `arbeitsdienst/bahnen.ts` · `knoten` → `arbeitsdienst/rechenknoten.ts` · `zustellen` → `pforte/zustellen.ts` · `kalender` → `quellen/kalender.ts` · `eingang` → `quellen/eingang.ts` · `planen` → `pforte/planen.ts` · `statistik_anlaesse` → `lernen/anlass.ts` · `melden` (Ereignis `stand` an die Apps bei neuer Revision) → `index.ts` · `garmin` (ohne Modell: neue Garmin-Aktivitäten, Sätze, Nacht- und Tageswerte als Einträge mit Kennung `garmin:…`, Health-Lauf zur selben Zeit wird gelöscht, Garmin führt; Kennzahlen und Statistiken der Mitarbeiter als Wert `statistik:kennzahlen`, in `seneca.stand` sicht `statistik`) → `index.ts`, gerechnet in `garmin/garmin.py` |

## Uhr-App: Aussehen

Vorlage ist der Entwurf „Seneca – ein Assistent, drei Geräte“, Seite Garmin (Maße in px auf 466 × 466).

| Teil | Ort |
|---|---|
| Farben, Schriften, Grundformen (Tastenmarke, Ring, Balken, Haken), Bewegung | `uhr/gemeinsam/Zeichnen.mc` (App, Zifferblatt, Trail), Klasse `Bewegung` in `uhr/source/Ansicht.mc` |
| Zifferblatt (Elegant, Sportlich, Always-On) | `uhr/zifferblatt/`, eigenes Watch-Face-Projekt |
| Trail-Datenfeld (Vollbild) | `uhr/trail/`, Connect-IQ-Datenfeld |
| Alle Positionen je Ansicht, in Entwurfs-px, skaliert auf 416, 454 und 466 px | `uhr/source/Bildschirm.mc` |
| Eigene Sätze je Übung, Bestwerte, letztes Training (bleiben auf der Uhr, auch nach dem Abgleich) | `uhr/source/Verlauf.mc` |
| Bitmap-Schriften (BMFont) und Lichtpunkt je Uhrgröße | `uhr/resources*/gestalt/`, erzeugt mit `python3 uhr/werkzeug/gestalt.py <Ordner mit den TTF von Google Fonts>` (Pillow, fontTools) |

App-Ansichten auf Schwarz (#000), wie im Entwurf. Die Ansichten liefern nur Inhalt und Tastenbelegung. Der Uhr-Stand (`uhrStand` in `pforte/stand.ts`) bringt je To-do Bereich und Dauer, `tm` (Team: Zustand, Satz, Projekt, Ende, heute Fertiges), `tg` (Termine heute: Sport, Fokus, Termin) und zur Frage Absender, Kontext, Projekt, gestellt und die Später-Zeit (`sb`). Zeiten an die Uhr in Sekunden. Die Uhr zeigt beim Start und im Takt, was dran ist (`Hinweise` in `AnsichtSeneca.mc`): Frage, Los-Hinweis 10 Min vor dem Termin, Akku knapp, Weitermachen, Speicher, Neu, Nacht, Morgen. Vibration: kurz = eingetragen, doppelt = Frage, Los-Hinweis, Pause vorbei, lang = Fehler und Akku; nachts keine. Schriften: IBM Plex Mono, Instrument Serif, Space Grotesk (OFL, `uhr/werkzeug/OFL.txt`).

Zifferblatt und App teilen keinen Speicher. Die App meldet die Seneca-Zeile als geschützte Komplikation (`Stand.melden`, nur Apps mit demselben Schlüssel sehen sie), das Zifferblatt abonniert sie. Ist die App nie gelaufen, zeigt das Zifferblatt die Fassung ohne Seneca-Zeile. Schlaf kommt nicht aus Connect IQ, sondern als `koerper.schlaf` (Minuten) im Uhr-Stand; fehlt er, steht „–“. Lauf-Ruhe: das Trail-Datenfeld meldet alle 5 Min `zs: trail` (eigene Einstellungen Adresse/Schlüssel), der Server hält Seneca dann still, bis 12 Min keine Meldung kam (`uhr_lauf_ruhe_min`).

## Tafel: Ausgabeformat (Vertrag für den Zeichner)

`seneca.stand` mit `sicht: "tafel"` liefert bei jeder Änderungsmeldung `{ jetzt, tafeln: [...] }`, nach Anlage sortiert. Eine Tafel trägt keine Gestaltung; Schrift, Größen und Farbe bestimmt allein die App, und einen unbekannten `baustein.art` lässt sie weg. Eine Tafel, die sich nicht mehr rechnen lässt, kommt als `{ id, titel, von, geaendert, fehler: "ein Satz" }` ohne Werte. Jeder Wert nennt `frisch` (ms, wann die Quelle zuletzt frisch war) und `alt_s`; die Quellen `stand`, `auftraege`, `projekt` werden beim Lesen gerechnet, also gilt `frisch = jetzt`. Die Quelle `projekt` liefert je Auftrag des Projekts eine Zeile (Zeichen aus dem Auftragszustand, Fortschritt = erledigte von allen); vom Mitarbeiter selbst geschriebene Phasen liest keine Quelle. Beim Anlegen weist die Probe einen Filter ab, der bei der Quelle nie trifft (unbekanntes Projekt, unbekannter Mitarbeiter, `fertig` bei `stand`); null Treffer bei gültigem Filter sind erlaubt.

```json
{ "jetzt": 1795000000000, "tafeln": [{
  "id": "0kx1...", "titel": "Server-Umbau", "von": "Produkt", "geaendert": 1794990000000,
  "satz": "1 läuft, 1 hält, 2 sind fertig.", "frisch": 1795000000000, "alt_s": 0,
  "zahlen": [{ "titel": "Läuft", "wert": 1, "einheit": null, "ziel": null, "quelle": "auftraege", "frisch": 1795000000000, "alt_s": 0 }],
  "baustein": { "art": "fortschritt", "quelle": "projekt", "frisch": 1795000000000, "alt_s": 0,
    "fertig": 2, "gesamt": 4, "schritte": [{ "name": "Register", "zeichen": "fertig", "bis": null }] } }] }
```

`baustein` je `art`: `liste` `{ zeilen: [{ id, titel, wer, projekt, zeichen, seit, grund }], mehr }` (`grund`: kurzer Satz, warum die Zeile hält; nur bei `haelt` aus der Quelle `stand`, sonst `null`; die App zeigt keine Uhrzeit je Zeile), `vergleich` `{ gruppe, balken: [{ name, wert }] }`, `verlauf` `{ form: "menge", punkte: [["2026-11-29", 3]] }` (Mengen je Tag als Balken, die App wählt die Form), `fortschritt` wie oben. `zeichen` ist `dich`, `haelt`, `laeuft`, `naechstes` oder `fertig` (die Zustandszeichen der Stand-Übersicht).

Zeichner: `apps/SenecaKern/.../Pocket/TafelLogik.swift` (Modelle, ein defekter Eintrag oder unbekannter Baustein fällt still weg, Alterssatz „Zahlen von 10:40, Abgleich hängt“ ab `tafel_alt_min`, ohne Verbindung „Keine Verbindung seit 14:20“) und `TafelZeichner.swift` (Kopf, bis zu 3 Zahlen, ein Baustein; die Schrift kommt von der App). Mac: Seite Statistik ist `SnTafelnSeite` (Titelzeile ab zwei Tafeln, Pfeiltasten); die alte Statistikseite gibt es nicht mehr, die Statistik ist die erste Tafel des Trainers; Aktualisierung über die Änderungsmeldung wie bei den übrigen Ansichten. iPhone: die Seite Statistik ist `TafelnLayer` (Titelzeile oben, Wischen zwischen den Tafeln, „Chat ›“ rechts oben, Aktualisierung über die Änderungsmeldung, Stand zuletzt gesehen im Gerät gemerkt); der Zeichner läuft mit `TafelMass.telefon`, die Stand-Übersicht kommt als letzte Tafel aus `TafelStand` (aus `uebersicht` im Stand, ohne eigene Zahlen). Die Kern-Ordner sind im Xcode-Projekt als Ordner eingebunden, neue Dateien brauchen keinen Eintrag.

Quelle `eintraege` (Garmin, Health, Lesen; Antonios Statistik): Die Zahl nennt `metrik` (`art.feld`, dazu die Arten `kraft` = Sätze und Krafttraining, die Felder `h`, `anzahl`, `tage`), `rechnung` (`summe`, `schnitt`, `max`, `min`, `anzahl`, `letzter`, `tage` = Tage mit Einträgen), `filter`, `ziel` (Zahl oder `laufen_km`, `kraft_mal`, `lesen_min` aus den gesetzten Zielen), `einheit`, `format: "stunden"`. Gerechnet wird nur in `garmin/garmin.py` (`tafelrechnen`, dieselbe `gruppiert`-Rechnung wie `auswerten` der Statistiken); der Garmin-Job legt das Ergebnis mit `stand` in `statistik:kennzahlen` (`tafeln[id][zahl]`), `pforte/tafel.ts` rechnet nichts nach, prüft beim Anlegen nur Messgröße, Rechnung und Ziel gegen die echten Einträge und liest beim Zeigen. `frisch` ist `stand` des Abgleichs, `alt_s` wächst, wenn der Abgleich hängt; vor dem ersten Abgleich nach dem Anlegen (höchstens 20 Minuten) ist `wert` null. Der Baustein `verlauf` mit Quelle `eintraege` liefert `{ wochen, reihen: [{ form: "menge" | "zustand", punkte: [["2026-11-23", 12]], ziel }] }`, eine Reihe je Zahl in derselben Reihenfolge; die App zeigt die Reihe der angeklickten Zahl (`TafelStatistik.swift`, Balken mit dünner Ziellinie, Zustände als Linie). `satz` bildet der Server aus den Zahlen („Zwei Läufe, eine Krafteinheit, Schlaf im Schnitt 7:10.“). Tafeln mit Quelle `eintraege` stehen in der Liste zuerst.

Eine Wahrheit je Zahl: Eine Zahl mit `tage` zählt nur Zeilen der letzten Tage; ein Verlauf mit `je: "woche"` zählt Wochen zu 7 Tagen bis jetzt, seine letzte Woche ist dieselbe Zahl wie `tage: 7`. Mit `einheit: "%"` ist die Zahl der Anteil der Treffer an allen Zeilen der Quelle. Die Quelle `projekt` zählt die Einheiten der Meilensteine (fertig = erledigt), hat ein Projekt keine, seine Aufträge; ohne Meilensteine zeigt das Projekt seine Aufträge als Meilensteine. Das Laufziel der Woche steht nur einmal: Antonios `ziel:laufen_km`, sonst die Woche des Aufbauplans aus garmin.py; eine andere Zahl in der Tafel gilt bei `lauf.km` nicht. Eine Tafel, deren Messgrößen eine andere Tafel schon zeigt, wird abgewiesen. `grund` wird an Satz- oder Wortgrenze gekürzt, mit „…“. `seneca_projekt` weist einen Namen ohne Text oder „undefined“, unbekannte Felder und gezählte Aufträge im Text („Vier Pakete sind eingespielt“) ab und streicht „25 min“ am Ende eines Einheiten-Titels (`dauer_min` gilt). Die Frage von „ausgang“ nennt, wer was von wem will (Anlass, Empfänger, Inhalt aus den Parametern), nicht den Stand des Auftrags; angezeigt wird der Mitarbeiter des Auftrags.

## Seiten: Schnittstelle (Vertrag zwischen App und Server, Paket 1 richtet sich danach)

Eine Seite ist ein HTML-Fragment (oder ein ganzes Dokument, höchstens 300 KB) ohne Zahlen. Die App setzt Stilblatt, Diagrammhilfen und Plot davor, die Seite darf nichts außer der Brücke nutzen. Ein Dokument mit `<head>` bekommt das Fundament dort eingefügt, ein Fragment wird in `<body>` gehüllt.

`seneca.stand` mit `sicht: "seiten"` und `bekannt: { <id>: <fassung> }` liefert `{ jetzt, seiten: [{ id, titel, besitzer (Agent-Id), von (Anzeigename), ort ("uebersichten" | "projekt:<name>" | "gespraech"), bereich ("wachstum" | "unternehmertum" | "soziales" | null), frage, geaendert (ms), fassung (Hash der geprüften Fassung), html, neu }] }`. `html` darf fehlen, wenn `bekannt[id] == fassung` (die App hält die Fassung). `neu` bleibt wahr, bis `anzeige.angesehen` mit der Seiten-Id eintrifft. Nur geprüfte, nicht archivierte Seiten stehen in der Liste; ein defekter Eintrag fällt in der App still weg.

`seneca.lesen` (Gateway, `operator.read`) mit `{ geraet, weg, filter }` liefert `{ daten, frisch (ms), alt_s }`; `frisch` ist der Stand der Quelle, bei Wegen, die beim Lesen gerechnet werden, gleich jetzt. Fehler als Gateway-Fehler mit einem Satz. Wege mit Alterssatz im Kopf: `eintraege`, `kennzahlen` (Garmin-Abgleich), `auftraege`, `stand`, `projekt`, `projekte`, `kosten`; ein älterer Wert als die Regel `tafel_alt_min` ergibt „Zahlen von 10:40, der Garmin-Abgleich hängt“. Die App begrenzt auf 20 Abfragen je Sekunde und 1 MB je Antwort und zeigt bei Verbindungsverlust die letzte Antwort mit wachsendem `alt_s`.

Brücke `window.seneca`: `lesen(weg, filter)`, `abo(weg, filter, fn)` (ruft bei jeder Änderungsmeldung nach 1 s neu, `fn(antwort)` oder `fn(null, fehler)`), `tun(art, ziel, wert)`, `sagen(text)`, `oeffne(ziel)`, `merken(objekt)` und `gemerkt` (höchstens 4 KB je Seite, nur im Gerät). `tun` geht nur für `frage.antwort` (`wert.wahl`), `frage.gesehen`, `abnahme.passt`, `abnahme.nachbessern`, `auftrag.anhalten`, `auftrag.fortsetzen`, `todo.erledigt`, `projekt.abhaken`, `eintrag.neu` als `seneca.handeln` mit `ziel` und `wert` (Text wird bei `frage.antwort` zu `{ wahl }`, sonst `{ text }`); die App zeigt „Beantwortet · Rückgängig“ und nimmt mit `rueckgaengig` auf `ziel` zurück. `sagen` ist eine sichtbare Nachricht an den Besitzer („aus Seite X“, eine je 10 s).

Von der App an den Server über `seneca.handeln`: `seite.fehler` und `seite.sperre` mit `ziel` = Seiten-Id und `wert` `{ fassung, meldung }`. `seite.fehler` entsteht, wenn eine neue Fassung im Gerät nicht fehlerfrei lädt (JS-Fehler, `console.error`, 8 s ohne Daten, leer); die App zeigt dann weiter die letzte gute Fassung und fragt dieselbe Fassung nicht erneut an. `seite.sperre` meldet jede abgewiesene Ladung (Netz, Datei, Speicher, Fenster, Navigation). Daraus macht der Server den Nachbesserungsauftrag an den Besitzer.

Host: `apps/SenecaKern/Sources/SenecaKern/Seite` (`SeiteHost` mit abgeschotteter Webansicht, Schema `seneca-seite://`, Inhaltsrichtlinie `default-src 'none'` plus `sandbox allow-scripts`, Sperrliste für alles außer dem eigenen Schema, kein Gerätespeicher, keine Fenster, keine Navigation). Fundament-Quellen in `apps/SenecaKern/Fundament` (`erzeugen.sh` baut `FundamentText.swift`, mit `plot` auch das gebündelte Observable Plot 0.6.17). Prüffall `PF14Seite` (Sperre, Fallback, Alter, Live). Mac: Seite „Übersichten“ (`SnUebersichtenSeite`, bisherige Tafeln als Eintrag „Tafeln“, bis Paket 6 sie zurückbaut) und Chip „Neu: …“ im Gespräch des Besitzers.

## Team jetzt: Schnittstelle (Vertrag, Paket 2 baut Mac und Kern, Paket 3 das iPhone)

`seneca.stand` trägt neben `team` und `uebersicht` (bleiben eine Fassung lang für die alte App) die Felder `mitarbeiter`, `zahlen` und `abweichung`, gerechnet nur in `pforte/jetzt.ts` · `teamJetzt`; Mac, iPhone, Heute, Fragen-Abzeichen und Projekte zeigen sie an und zählen nichts selbst. `mitarbeiter[]` hat eine Zeile je Mitarbeiter (auch ruhende), jede `{ id, name, punkt, jetzt, haelt, dich, naechstes, heute_fertig, pakete }`. `punkt` in fester Reihenfolge `dich` (offene Frage), `haelt`, `arbeitet`, `ruht`, `frei`. `jetzt` ist `null` oder `{ auftrag_id, titel, satz (letzter Schritt), schritt_um, seit, ort }`; `seit` ist der Beginn der zusammenhängenden Arbeit am Auftrag (Läufe mit Lücken unter `arbeit_luecke_min` zählen als eine), nicht der des Kurzlaufs; nach einem Lauf bleibt er `team_luecke_s` Sekunden arbeitend, `antwortet:*` und Prüfpakete in CI zählen als arbeitend. `haelt[]` je Auftrag oder hängendem Lauf `{ auftrag_id, titel, grund, seit, alter_min, wiedervorlage, ohne_frage, satz }`: `grund` ist `wartet_auf` im Klartext (nie der letzte Bericht, fehlt er, steht „Grund fehlt“ und der Abgleich meldet es), `satz` ist ab `halt_wiedervorlage_min` „hält seit 6 h, keiner schaut“ (der Mitarbeiter wird dann geweckt), `ohne_frage` heißt: wartet auf Antonio ohne offene Frage, steht nie unter `dich` und wird nach `halt_ohne_frage_min` an den Mitarbeiter zurückgegeben. `dich[]` sind genau die offenen Fragen des Mitarbeiters `{ frage_id, text, kurz, art, seit, spaeter_bis }`, jede Frage steht einmal, dieselbe wie die Karte. `naechstes` ist `{ auftrag_id, titel, ab }` oder `null`. `pakete` gibt es nur bei `bahnen_von` (Produkt): `{ satz ("5 bauen, 3 in Prüfung, 4 warten, 21 heute fertig"), bauen, pruefung, warten, halten, fertig_heute, plaetze { bau, max, mac_bau, mac_max }, liste }`; nur die Phase `bau` belegt einen Platz, CI und Merge sind Prüfung. `zahlen` = `{ mitarbeiter { arbeiten, halten, fragen, frei, ruhen } (Mitarbeiter), fragen (offene Fragen), halten (haltende Aufträge), fertig (gleich `heute_erledigt.length`), pakete { bauen, pruefung, warten, halten, fertig_heute, plaetze } (Pakete, getrennt) }`. `abweichung` ist `null` oder der Satz „Anzeige weicht ab: …“ aus dem Abgleich (Job `team_abgleich`, alle `team_abgleich_min`, vergleicht Anzeige mit Register und legt dazu einen Auftrag an Engineering an, nie eine Frage an Antonio). Alter und „live“ zeigt die App aus Revision und `jetzt`.

Zeichner: kein Rechnen in den Apps. Modell und Zeilen stehen einmal im Kern (`SenecaVerbindung/TeamJetzt.swift`: `TeamEintrag`, `TeamJetzt.zeilen`, `kopf` aus `zahlen`, `alter`: „live“ solange verbunden, sonst „Stand von 23:05“), Prüffall `PF11TeamJetzt`. Mac: Dock-Eintrag „Team“ (`SnTeamSeite`) und Standard der rechten Chat-Spalte (`SnGespraechRand`, die Zeile des Gegenübers steht oben), beide aus `SnTeamJetzt`; „wartet auf dich“ führt zur echten Frage (`Route(.entscheidungen, id)`). Paket 3 (iPhone) ersetzt `TafelStand` durch dieselbe Abbildung; danach kann der Server `uebersicht` (haelt, dich, naechstes, bahnen, plaetze) aus `seneca.stand` nehmen, denn nur `TafelStand` und die installierte Mac-App (ea7acd5) lesen es noch.
