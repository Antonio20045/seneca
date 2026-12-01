import { modellSicht, aktiveLaeufe, auftraege, beendeteLaeufe, ereignisse, fragen, fragesteller, fragtAntonio, hole, laeufe, revision, ruht, spaeterBis, uebergaben, uhr, wartetAufAntonio, wert, werte, type Uebergabe, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragAnlegen, befund, uebergang, wertSetzen } from "../register/schreiben.ts";
import { klartext, letzteUhrzeit, regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";
import { anzeigeName, mandat, mitarbeiter } from "../team.ts";

type Bahn = { issue: string; ort: string; zustand: string; phase: string; grund: string; seit: number; titel?: string };
type Zaehl = { bau: number; mac_bau: number; ci: number; wartet: number; max: number; mac_max: number };

const probe = (a: Zeile): boolean => /^probe/.test(String(a.verantwortlich));
const eigen = (a: Zeile): boolean => !probe(a) && a.quelle !== "dauerauftrag";
const minuten = (ms: number): number => Math.max(0, Math.round(ms / 60000));
const dauer = (m: number): string => (m < 90 ? `${m} Min` : m < 2880 ? `${Math.round(m / 60)} h` : `${Math.round(m / 1440)} Tagen`);

function uebergabeSatz(u: Uebergabe, jetzt: number): string {
  const wie = !u.aufgenommen ? `seit ${dauer(minuten(jetzt - u.seit))} nicht aufgenommen` : u.zustand === "geparkt" ? "angehalten" : u.haengt ? `seit ${dauer(minuten(jetzt - u.bewegt))} ohne Fortschritt` : u.zustand === "laeuft" ? "in Arbeit" : "aufgenommen";
  return klartext(`Wartet auf ${anzeigeName(u.an)}: ${u.titel}, ${wie}`);
}

function wartetOhneUebergabe(db: Register, a: Zeile, jetzt: number): string | undefined {
  const w = String(a.wartet_auf ?? "");
  if (!w || w.startsWith("frage:") || w.startsWith("auftrag:") || regelListe("wache_arbeitsarten").includes(String(a.arbeitsart)) || uebergaben(db, a, jetzt).length) return undefined;
  return mitarbeiter().find((m) => m !== a.verantwortlich && new RegExp(`(^|[^\\p{L}])(${m}|${anzeigeName(m)})($|[^\\p{L}])`, "iu").test(w));
}

export function fertigHeute(db: Register, tagBeginn: number): Zeile[] {
  return auftraege(db, ["erledigt"]).filter((a, _, l) => Number(a.geaendert) >= tagBeginn && !probe(a) && !l.some((b) => b.titel === a.titel && b.verantwortlich === a.verantwortlich && Number(b.geaendert) > Number(a.geaendert)));
}

function seitArbeit(db: Register, auftragId: string, jetzt: number): number {
  const l = laeufe(db, auftragId);
  let seit = Number(l.at(-1)?.gestartet ?? jetzt);
  for (let i = l.length - 2; i >= 0 && seit - Number(l[i].beendet_um ?? seit) <= regelMs("arbeit_luecke_min"); i--) seit = Number(l[i].gestartet);
  return seit;
}

function pakete(db: Register, tagBeginn: number) {
  const s = JSON.parse(wert(db, "bahnen:stand")?.wert ?? "{}") as { bahnen?: Bahn[]; zaehl?: Zaehl }, liste = s.bahnen ?? [];
  const z = s.zaehl ?? { bau: 0, mac_bau: 0, ci: 0, wartet: 0, max: regelZahl("bahnen_max"), mac_max: 0 };
  const n = { bauen: z.bau + z.mac_bau, pruefung: z.ci, warten: z.wartet + liste.filter((b) => b.zustand === "wartet").length, halten: liste.filter((b) => b.zustand === "halt" || b.zustand === "vergessen").length,
    fertig_heute: liste.filter((b) => b.zustand === "fertig" && b.seit >= tagBeginn).length };
  const satz = [[n.bauen, "bauen"], [n.pruefung, "in Prüfung"], [n.warten, "warten"], [n.halten, "halten"], [n.fertig_heute, "heute fertig"]].filter(([k]) => Number(k) > 0).map(([k, w]) => `${k} ${w}`).join(", ") || "keine Pakete";
  return { satz, ...n, plaetze: { bau: z.bau, max: z.max, mac_bau: z.mac_bau, mac_max: z.mac_max },
    liste: liste.filter((b) => b.zustand !== "fertig").map((b) => ({ issue: b.issue, titel: b.titel ?? null, phase: b.phase, ort: b.ort, zustand: b.zustand, grund: b.grund || null, seit: b.seit })) };
}

function haelt(db: Register, a: Zeile, fragenOffen: Set<string>, jetzt: number) {
  const w = String(a.wartet_auf ?? "").trim(), alter = minuten(jetzt - Number(a.geaendert));
  if (w.startsWith("frage:") && fragenOffen.has(w.slice(6))) return null;
  const grund = !w ? "Grund fehlt" : w.startsWith("auftrag:") ? `Wartet auf: ${klartext(String(hole(db, "auftrag", w.slice(8)).titel))}` : w.startsWith("frage:") ? "Wartet auf eine Frage, die nicht mehr offen ist" : klartext(w);
  const u = uebergaben(db, a, jetzt), ohne = wartetOhneUebergabe(db, a, jetzt);
  if (u.length) return { auftrag_id: a.id, titel: klartext(String(a.titel)), grund: uebergabeSatz(u[0], jetzt), seit: a.geaendert, alter_min: alter, wiedervorlage: u[0].haengt, ohne_frage: false, ohne_uebergabe: null,
    satz: u[0].haengt ? `Übergabe an ${anzeigeName(u[0].an)} hängt` : null };
  const veraltet = !regelListe("wache_arbeitsarten").includes(String(a.arbeitsart)) && jetzt - Number(a.geaendert) >= regelMs("halt_wiedervorlage_min");
  return { auftrag_id: a.id, titel: klartext(String(a.titel)), grund, seit: a.geaendert, alter_min: alter, wiedervorlage: veraltet, ohne_frage: wartetAufAntonio(w) && !fragtAntonio(db, String(a.id)), ohne_uebergabe: ohne ?? null, satz: veraltet ? `hält seit ${dauer(alter)}, keiner schaut` : null };
}

export function teamJetzt(db: Register, jetzt: number) {
  const tagBeginn = letzteUhrzeit(regelText("tag_grenze"), jetzt), aktiv = aktiveLaeufe(db), offen = fragen(db, "offen"), offenIds = new Set(offen.map((f) => String(f.id)));
  const wartend = auftraege(db, ["wartet"]).filter(eigen), bereit = auftraege(db, ["bereit"]).filter(eigen), fertig = fertigHeute(db, tagBeginn), bei = [...werte(db, "antwortet:agent:")];
  const paket = pakete(db, tagBeginn), bauer = regelText("bahnen_von"), pruefer = regelText("pruefer"), ci = paket.liste.filter((b) => b.phase === "ci" && b.zustand === "laeuft");
  const alle = mitarbeiter().map((name) => {
    const l = aktiv.filter((x) => x.mitarbeiter === name), lauf = l.find((x) => x.zustand !== "haengt");
    const antwort = bei.filter(([k, v]) => k.startsWith(`antwortet:agent:${name}:`) && Number(v) > jetzt - regelMs("antwortet_max_min")).map(([, v]) => Number(v)).sort((x, y) => x - y)[0];
    const luecke = lauf || antwort ? undefined : beendeteLaeufe(db, name, jetzt - regelMs("team_luecke_s")).find((x) => ["bereit", "laeuft"].includes(String(hole(db, "auftrag", String(x.auftrag_id)).zustand)));
    const arbeit = lauf ?? luecke, a = arbeit ? hole(db, "auftrag", String(arbeit.auftrag_id)) : undefined;
    const jetztSatz = a && arbeit ? { auftrag_id: a.id, titel: klartext(String(a.titel)), satz: arbeit.letzter_schritt ?? null, schritt_um: arbeit.letzter_schritt_um, seit: seitArbeit(db, String(a.id), jetzt), ort: arbeit.ort }
      : antwort ? { auftrag_id: null, titel: null, satz: "antwortet dir", schritt_um: null, seit: antwort, ort: null }
        : name === pruefer && ci.length ? { auftrag_id: null, titel: null, satz: `prüft ${ci.length} ${ci.length === 1 ? "Paket" : "Pakete"} in CI und Abnahme`, schritt_um: null, seit: Math.min(...ci.map((b) => b.seit)), ort: "Server" } : null;
    const haelt_ = [...l.filter((x) => x.zustand === "haengt").map((x) => ({ auftrag_id: x.auftrag_id, titel: klartext(String(hole(db, "auftrag", String(x.auftrag_id)).titel)), grund: klartext(`Kein neuer Schritt${x.letzter_schritt ? `, zuletzt: ${x.letzter_schritt}` : ""}`), seit: x.letzter_schritt_um,
      alter_min: minuten(jetzt - Number(x.letzter_schritt_um)), wiedervorlage: false, ohne_frage: false, ohne_uebergabe: null, satz: null })),
      ...wartend.filter((x) => x.verantwortlich === name).map((x) => haelt(db, x, offenIds, jetzt)).filter((x) => x !== null)];
    const dich = offen.filter((f) => fragesteller(db, f) === name).map((f) => ({ frage_id: f.id, text: f.text, kurz: JSON.parse(String(ereignisse(db, { art: "frage.gestellt", frage_id: String(f.id), grenze: 1 })[0]?.daten ?? "{}")).kurz ?? null, art: f.art, seit: f.gestellt, spaeter_bis: spaeterBis(db, String(f.id), jetzt) || null }));
    const danach = bereit.find((x) => x.verantwortlich === name && x.id !== a?.id), halt = [wert(db, "start:halt"), wert(db, `start:halt:${name}`)].find((w) => w?.wert); if (halt?.wert && !jetztSatz && !haelt_.length && danach && Number(danach.naechster_anlass) <= jetzt) haelt_.push({ auftrag_id: danach.id, titel: klartext(String(danach.titel)), grund: halt.wert, seit: Number(danach.naechster_anlass), alter_min: minuten(jetzt - Number(danach.naechster_anlass)), wiedervorlage: false, ohne_frage: false, ohne_uebergabe: null, satz: `hält: ${halt.wert}` });
    return { id: name, name: anzeigeName(name), punkt: dich.length ? "dich" : haelt_.length ? "haelt" : jetztSatz ? "arbeitet" : ruht(db, name, jetzt) ? "ruht" : "frei", jetzt: jetztSatz, haelt: haelt_, dich,
      naechstes: danach ? { auftrag_id: danach.id, titel: klartext(String(danach.titel)), ab: Number(danach.naechster_anlass) > jetzt ? danach.naechster_anlass : null } : null,
      heute_fertig: fertig.filter((x) => x.verantwortlich === name).length, pakete: name === bauer ? paket : null };
  });
  const n = (f: (m: (typeof alle)[number]) => boolean) => alle.filter(f).length;
  const abw = wert(db, "team:abweichung")?.wert;
  return { jetzt, revision: revision(db), mitarbeiter: alle, modelle: modellSicht(db, jetzt), abweichung: abw || null,
    zahlen: { mitarbeiter: { arbeiten: n((m) => !!m.jetzt), halten: n((m) => m.haelt.length > 0), fragen: n((m) => m.dich.length > 0), frei: n((m) => m.punkt === "frei"), ruhen: n((m) => m.punkt === "ruht") },
      fragen: offen.length, halten: alle.reduce((s, m) => s + m.haelt.length, 0), fertig: fertig.length, pakete: { bauen: paket.bauen, pruefung: paket.pruefung, warten: paket.warten, halten: paket.halten, fertig_heute: paket.fertig_heute, plaetze: paket.plaetze } } };
}

export function abgleichJob(db: Register): void {
  const jetzt = uhr.jetzt(), t = teamJetzt(db, jetzt), probleme: string[] = [], offen = fragen(db, "offen"), sichtbar = new Set(t.mitarbeiter.flatMap((m) => m.haelt.map((h) => String(h.auftrag_id))));
  const inKarten = t.mitarbeiter.reduce((s, m) => s + m.dich.length, 0);
  if (offen.length !== inKarten || offen.length !== t.zahlen.fragen) probleme.push(`Fragen: Register ${offen.length}, Anzeige ${inKarten}`);
  for (const l of aktiveLaeufe(db)) if (!t.mitarbeiter.find((m) => m.id === l.mitarbeiter)?.jetzt && !sichtbar.has(String(l.auftrag_id))) probleme.push(`${anzeigeName(String(l.mitarbeiter))} hat einen Lauf, die Anzeige zeigt ihn nicht`);
  for (const a of auftraege(db, ["wartet"]).filter(eigen)) if (!sichtbar.has(String(a.id)) && !offen.some((f) => `frage:${f.id}` === a.wartet_auf)) probleme.push(`„${klartext(String(a.titel))}“ wartet, steht aber nirgends`);
  for (const m of t.mitarbeiter) for (const h of m.haelt) if (h.grund === "Grund fehlt") probleme.push(`${m.name}: „${h.titel}“ hält ohne Grund`);
  const p = t.zahlen.pakete.plaetze;
  if (p.bau > p.max || t.zahlen.mitarbeiter.arbeiten > t.mitarbeiter.length) probleme.push(`Zähler: ${p.bau} von ${p.max} Plätzen belegt, ${t.zahlen.mitarbeiter.arbeiten} Mitarbeiter arbeiten`);
  const satz = probleme.length ? klartext(`Anzeige weicht ab: ${probleme.join("; ")}`).slice(0, regelZahl("titel_zeichen") * 4) : "";
  if (satz !== (wert(db, "team:abweichung")?.wert ?? "")) wertSetzen(db, "team:abweichung", satz, "abgleich");
  const an = regelText("bausystem"), titel = `Anzeige weicht ab: ${probleme[0] ?? ""}`.slice(0, regelZahl("titel_zeichen"));
  if (probleme.length && !auftraege(db, ["bereit", "laeuft", "wartet", "geparkt"]).some((a) => a.verantwortlich === an && a.titel === titel)) {
    const id = auftragAnlegen(db, { art: "eigener", quelle: "eigene_idee", wortlaut: `${satz} Finde die Ursache in pforte/jetzt.ts oder im Register und behebe sie. Das ist ein Auftrag für Engineering, keine Frage an Antonio.`, wortlaut_quelle: "abgleich", titel, ziel: "Anzeige und Register zeigen dasselbe",
      abnahme: "Der Abgleich meldet nichts mehr", abnahme_durch: "beleg", pruefer_noetig: false, verantwortlich: an, auftraggeber: "seneca", bereich: mandat(an).bereich[0], arbeitsart: "bauen" }).id;
    befund(db, { art: "abgleich", auftrag_id: id, satz });
  }
  for (const m of t.mitarbeiter) for (const h of m.haelt) {
    const a = hole(db, "auftrag", String(h.auftrag_id)), schluessel = `wiedervorlage:${a.id}`;
    const sofort = h.ohne_frage || !!h.ohne_uebergabe, u = uebergaben(db, a, jetzt).find((x) => x.haengt);
    const faellig = a.zustand === "wartet" && ((h.wiedervorlage && !(Number(wert(db, schluessel)?.wert) >= Number(a.geaendert))) || (sofort && jetzt - Number(a.geaendert) >= regelMs("halt_ohne_frage_min") && !(Number(wert(db, schluessel)?.wert) >= Number(a.geaendert))));
    if (!faellig) continue;
    befund(db, { art: "wiedervorlage", auftrag_id: String(a.id), satz: u ? nachfassSatz(a, u, jetzt) : h.ohne_frage ? "Du wartest auf Antonio, hast ihn aber nichts gefragt. Stelle ihm jetzt genau eine Frage (seneca_frage) oder arbeite ohne ihn weiter."
      : h.ohne_uebergabe ? `Du wartest auf ${anzeigeName(h.ohne_uebergabe)}, hast ${h.ohne_uebergabe === "seneca" ? "Seneca" : "dem Kollegen"} aber nichts übergeben. Gib es jetzt selbst: seneca_auftrag art unterauftrag, an ${h.ohne_uebergabe}, eltern_id dieses Auftrags, mit allem, was er braucht. Oder arbeite ohne ihn weiter.`
        : `Dein Haltegrund ist ${dauer(h.alter_min)} alt („${h.grund}“). Prüfe ihn jetzt: Ist er weg, mach weiter. Gilt er noch, schreib ihn mit neuem Stand und neuer Nachfasszeit fort.` });
    uebergang(db, "auftrag", String(a.id), "bereit", "wiedervorlage", { naechster_anlass: jetzt });
    wertSetzen(db, schluessel, String(jetzt), "abgleich");
  }
}

function nachfassSatz(a: Zeile, u: Uebergabe, jetzt: number): string {
  const wer = anzeigeName(u.an), stufe = u.an === "seneca" ? Math.max(u.nachgefasst, 1) : u.nachgefasst;
  const tun = stufe === 0 ? `Fass jetzt bei ${wer} nach: seneca_auftrag art nachfassen, auftrag_id ${u.id}, satz = was fehlt und warum es eilt.`
    : stufe === 1 && u.an !== "seneca" ? `Du hast schon nachgefasst. Gib es jetzt Seneca: seneca_auftrag art unterauftrag, an seneca, eltern_id ${a.id}, mit dem, was hängt.`
      : "Nachfassen hat nicht geholfen. Sag es Antonio jetzt in einfachen Worten (seneca_frage, mit deiner Empfehlung).";
  const antonio = a.auftraggeber === "antonio" && stufe < 2 ? " Es ist Antonios Auftrag: sag ihm außerdem jetzt in einfachen Worten, dass es hängt und was du tust (seneca_frage)." : "";
  return `${uebergabeSatz(u, jetzt)}. Du bleibst dafür verantwortlich, bis ${wer} sie aufgenommen hat und vorankommt. ${tun}${antonio}`;
}
