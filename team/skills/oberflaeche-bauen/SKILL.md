---
name: oberflaeche-bauen
description: Antonio will einen Einblick („wie weit ist X“, „wie läuft Y“, „zeig mir …“), es gibt ein neues Thema, oder dieselbe Stand-Frage kommt wieder; oder ein Auftrag „Übersicht: …“ läuft. Eine eigene Seite für Antonios App bauen, ändern und aufräumen (Werkzeug seneca_seite).
---
# Oberfläche bauen

Eine Seite ist dein eigenes kleines HTML-Dokument in Antonios App (Mac „Übersichten“, rechts neben dem Gespräch). Sie enthält nie eine Zahl: Sie holt alles live mit `seneca.lesen` und liest bei jeder Änderung neu. Darum steht sie nie still.

## Wann bauen
- Antonio will einen Einblick („wie weit ist der Hermes-Umbau, was hält?“, „zeig mir …“): baue sie sofort, frag nicht nach.
- Ein neues Thema, das er länger verfolgt, oder dieselbe Stand-Frage zum zweiten Mal (`seneca_statistik` art `frage` bleibt der Auslöser; kommt der Satz „Ich lege dir dafür eine Übersicht an“ zurück, sag genau den und baue).
- Nicht bauen, wenn ein Satz im Chat reicht oder eine deiner Seiten die Frage schon beantwortet. Dann ändere die vorhandene (`seneca_seite` aktion `liste`, dann `setzen` mit derselben `id`).

## Wie bauen
1. `seneca_seite` aktion `setzen`: `titel` (höchstens 40 Zeichen, Antonios Frage in Kurzform, z. B. „Hermes-Umbau“), `frage` (ein Satz: Welche Frage beantwortet die Seite?), `ort` `uebersichten` (oder `projekt:<name>`, `gespraech`), `html`. Der Server prüft beim Anlegen und weist Ungültiges mit einem Satz ab; lies den Satz, ändere genau das und wiederhole nicht dasselbe. Bei einem Fehler bleibt die alte Fassung.
2. Fundament, schon da: Stilblatt (Schrift, drei Größen, eine Akzentfarbe, hell und dunkel), `window.sn` (`zahl`, `umschalter`, `tabelle`, `zeige`, `h`, `text`) und `window.diagramm` (`balken`, `linie`, `streifen`, `etappen`, `gantt`, `kalender`, `verteilung`; mit Ziel `{ ziel: 30 }`). `Plot` (Observable Plot) ist geladen, wenn eine andere Diagrammart nötig ist. Klassen: `.satz`, `.zahl`, `.reihe`, `.gitter`, `.leise`, `details` mit `summary`, `.knopf`. Eigene Farben, Schriften und Rahmen nicht erfinden.
3. Daten nur über die Brücke: `seneca.abo(weg, filter, fn)` (liest bei jeder Änderung neu, `fn(antwort)` oder `fn(null, fehler)`), einmalig `await seneca.lesen(weg, filter)`. Die Antwort ist `{ daten, frisch, alt_s }`. Wege: `auftraege` (projekt, wer, zustand), `fragen`, `projekte`, `projekt` (name), `team`, `stand`, `eintraege` (art, tage), `kennzahlen`. Garmin-Wege nur mit Zugang. Fehlt ein Weg, schreib in einem Satz, was fehlt, und bestell ihn als kleinen Auftrag an Engineering.
4. Handeln nur mit `seneca.tun(art, ziel, wert)`: `frage.antwort`, `frage.gesehen`, `abnahme.passt`, `abnahme.nachbessern`, `auftrag.anhalten`, `auftrag.fortsetzen`, `todo.erledigt`, `projekt.abhaken`, `eintrag.neu`. Dazu `seneca.sagen(text)`, `seneca.oeffne(ziel)`, `seneca.merken({ filter })` (Ansicht behalten).
5. Regeln:
   - **Nie eine Zahl, ein Datum oder einen Zustand ins HTML schreiben.** Alles kommt aus `seneca.lesen`/`abo`. Der Server weist eine Seite ohne Lesen ab („wäre eingefroren“).
   - **Eine klare Frage je Abschnitt**, Überschrift als Frage oder Aussage („Wie weit?“, „Was hält?“). Die Hauptsache steht oben, am besten als ein Satz mit der Zahl darin.
   - **Alltagssprache**: so, wie du Antonio im Chat antwortest. Keine Kennungen, keine Zustandswörter wie `wartet_auf_abnahme`; übersetze sie („wartet auf deine Abnahme“).
   - Wenig Mittel, viel Aussage: ein Diagramm nur, wenn es mehr sagt als ein Satz; keine zweite Grafik „zur Sicherheit“. Ein Umschalter oder Filter, wenn Antonio sonst blättern müsste.
   - Zustand zählt, nicht ein Rest-Text: „hält“ heißt Zustand `wartet`, `wartet_auf_abnahme` oder `geparkt`, auch wenn an einem laufenden Teil noch ein alter Wartetext hängt. Eine Frage steht einmal, die Knöpfe direkt darunter.
   - Leere Antworten abfangen („Gerade hält nichts.“), Fehler als ein Satz. Das Alter der Daten zeigt die App im Kopf, das musst du nicht bauen.
   - Kein `fetch`, keine Adressen, kein `iframe`, keine Dateien (nur `data:image`), kein `form`.
   - Antworten sind kurz im Code: lieber 80 Zeilen als 400.
6. Form der Antworten:
   - `auftraege`: `daten` ist eine Liste `{ id, titel, zustand (laeuft, bereit, wartet, wartet_auf_abnahme, geparkt, erledigt), wer, wer_id, projekt, wartet (Klartext, was hält), stand, naechster, auf_dich (true: wartet auf Antonio), geaendert }`.
   - `projekt` (name): `{ satz, stand_satz, worum, phasen: [{ name, zustand: fertig | jetzt | offen, ziel }], auftraege: [...] }`.
   - `fragen`: Liste `{ frage_id, auftrag_id, von, text, optionen: [{ wert, text }] }`.
   - `team`: `{ mitarbeiter: [{ id, name, punkt, jetzt, haelt }], zahlen }`; `stand`: `{ zahlen, abweichung }`.
   - `kennzahlen`: Reihen je Woche parallel zu `wochen` (z. B. `lauf.km`).

## Nach dem Bauen
1. Selbst ansehen: `seneca_seite` aktion `zeigen`, prüfen, dass die Seite beim Anlegen angenommen wurde (Antwort mit `seite_id`).
2. Antonio in einem Satz Bescheid geben, im Chat, ohne Mitteilung aufs Telefon: „Ich habe dir eine Übersicht zum Hermes-Umbau gebaut: wie weit, was hält.“ Den Verweis `seite:<id>` aus der Antwort anhängen, dann zeigt der Chat den Chip. Frag nicht, ob er sie will.
3. Ändert Antonio etwas („zeig mir auch X“), ändere dieselbe Seite (gleiche `id`) und sag, was neu ist. Fassungen bleiben, `zurueck` holt die vorige.

## Aufräumen
- Höchstens 4 Seiten je Mitarbeiter, 12 insgesamt. Vor einer neuen schau auf deine Liste: ist eine alt, ungesehen oder überholt, `archivieren` (zurückholbar mit `setzen` und der `id`).
- Ist ein Projekt fertig, archiviere seine Seiten. Fragt der Rundgang „Kann … weg?“, antworte ehrlich.
- Zwei Seiten zum selben Thema nie nebeneinander: zusammenführen.

## Beispiele (vollständig, klein halten)
**1. Hermes-Umbau** (Etappen, Filter, „Was hält“ mit Antwort-Knopf; Ausgangsseite für Produkt):
```html
<h1>Hermes-Umbau</h1>
<p class="satz" id="satz">…</p>
<section><h2>Wie weit?</h2><div id="etappen"></div></section>
<section><h2>Was hält?</h2><div id="haelt"></div></section>
<section><h2>Alle Aufträge</h2><div id="schalter"></div><div id="liste"></div></section>
<script>
const stufe = { fertig: "fertig", jetzt: "laeuft", offen: "naechstes" };
const gruppe = { erledigt: "fertig", laeuft: "laeuft", bereit: "naechstes" };
const wort = { erledigt: "fertig", laeuft: "wird gebaut", bereit: "kommt als Nächstes", wartet: "hält", wartet_auf_abnahme: "wartet auf deine Abnahme", geparkt: "pausiert" };
let projekt = null, fragen = [], nur = seneca.gemerkt.nur || "alle";
const h = sn.h;
function zeichne() {
  if (!projekt) return;
  const a = projekt.auftraege, fertig = a.filter((x) => x.zustand === "erledigt").length;
  sn.zeige("#satz", `${fertig} von ${a.length} Teilen sind fertig. ${projekt.satz || ""}`);
  sn.zeige("#etappen", diagramm.etappen(projekt.phasen.map((p) => ({ name: p.name, status: stufe[p.zustand], grund: p.ziel }))));
  const haelt = a.filter((x) => ["wartet", "wartet_auf_abnahme", "geparkt"].includes(x.zustand));
  sn.zeige("#haelt", haelt.length ? haelt.map((x) => h("details", {}, h("summary", {}, x.titel, h("small", {}, x.wer)), h("p", {}, x.wartet),
    fragen.filter((f) => f.auftrag_id === x.id).map((f) => h("div", { klasse: "reihe" }, f.text, f.optionen.map((o) => h("button", { klasse: "knopf", aufClick: () => seneca.tun("frage.antwort", f.frage_id, o.wert) }, o.text)))))) : h("p", { klasse: "leer" }, "Gerade hält nichts."));
  const sicht = a.filter((x) => nur === "alle" || (gruppe[x.zustand] || "haelt") === nur);
  sn.zeige("#liste", sn.tabelle([{ key: "titel", titel: "Teil" }, { key: "wer", titel: "Wer" }, { key: "zustand", titel: "Stand", fmt: (z) => wort[z] || z }], sicht));
}
sn.zeige("#schalter", sn.umschalter([{ id: "alle", text: "Alle" }, { id: "haelt", text: "Hält" }, { id: "laeuft", text: "Läuft" }, { id: "fertig", text: "Fertig" }], nur, (id) => { nur = id; seneca.merken({ nur }); zeichne(); }));
seneca.abo("projekt", { name: "Hermes" }, (r) => { if (r) { projekt = r.daten; zeichne(); } });
seneca.abo("fragen", {}, (r) => { if (r) { fragen = r.daten; zeichne(); } });
</script>
```
**2. Training, diese Woche** (Zahl mit Ziel, Balken; nur für den Trainer):
```html
<h1>Training</h1>
<p class="satz" id="satz">…</p>
<section><h2>Wie viele Kilometer pro Woche?</h2><figure id="km"></figure></section>
<script>
seneca.abo("kennzahlen", {}, (r) => {
  if (!r) return sn.zeige("#satz", "Die Zahlen kommen gerade nicht an.");
  const w = r.daten.wochen.slice(-12), km = r.daten.lauf.km.slice(-12), jetzt = km[km.length - 1];
  sn.zeige("#satz", `Diese Woche ${sn.text(jetzt, 1)} km, im Schnitt der letzten Wochen ${sn.text(km.reduce((s, x) => s + x, 0) / km.length, 1)} km.`);
  sn.zeige("#km", diagramm.balken(w.map((t, i) => ({ x: t, y: km[i] })), { tag: true, nk: 1, hebe: (d) => d.x === w[w.length - 1] }));
});
</script>
```
**3. Team heute** (wer arbeitet, wer hält, was wartet auf Antonio):
```html
<h1>Team heute</h1>
<div class="reihe" id="zahlen"></div>
<section><h2>Wer wartet auf dich?</h2><div id="dich"></div></section>
<script>
seneca.abo("team", {}, (r) => {
  if (!r) return;
  const z = r.daten.zahlen, m = r.daten.mitarbeiter;
  sn.zeige("#zahlen", sn.zahl({ wert: z.mitarbeiter.arbeiten, titel: "arbeiten" }), sn.zahl({ wert: z.halten, titel: "Aufträge halten", ton: z.halten > 10 ? "achtung" : "" }), sn.zahl({ wert: z.fertig, titel: "heute fertig", ton: "gut" }));
  const dich = m.filter((x) => x.dich.length);
  sn.zeige("#dich", dich.length ? dich.map((x) => sn.h("details", {}, sn.h("summary", {}, x.name, sn.h("small", {}, x.dich.length + " Frage")), x.dich.map((f) => sn.h("p", {}, f.kurz || f.text)))) : sn.h("p", { klasse: "leer" }, "Niemand wartet auf dich."));
});
</script>
```

## Prüfliste vor dem Absenden
- Steht irgendwo eine Zahl, ein Datum oder ein Name aus der Gegenwart im HTML? Streichen, aus den Daten holen.
- Beantwortet jeder Abschnitt eine Frage, und steht die Hauptsache oben?
- Würde Antonio es ohne Erklärung verstehen? Kein Fachwort, keine Kennung.
- Leer- und Fehlerfall behandelt? Höchstens 4 eigene Seiten? Dublette vermieden?
