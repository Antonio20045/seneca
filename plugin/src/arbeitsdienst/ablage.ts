import { existsSync, mkdirSync, readdirSync, readFileSync, renameSync, statSync } from "node:fs";
import { dirname, extname, join, relative } from "node:path";
import { auftraege, ereignisse, hole, uhr, type Zeile } from "../register/lesen.ts";
import type { Register } from "../register/schema.ts";
import { auftragSetzen, ereignis, wertSetzen } from "../register/schreiben.ts";
import { regelListe, regelMs, regelText, regelZahl } from "../regeln.ts";

const ordner = (pfad: string): string[] => (existsSync(pfad) ? readdirSync(pfad, { withFileTypes: true }).filter((d) => d.isDirectory() && !/^[._]/.test(d.name)).map((d) => d.name) : []);
const wort = (t: string): string => t.normalize("NFKD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
const rang = (liste: (readonly [string, number])[]) => liste.filter((t) => t[1]).sort((x, y) => y[1] - x[1]);

function ablegen(db: Register, von: string, zielDir: string, auftrag?: string): string | undefined {
  const ablage = regelText("ablage_pfad"), ziel = join(ablage, zielDir, von.slice(von.lastIndexOf("/") + 1)), nach = relative(ablage, ziel);
  if (existsSync(ziel)) return undefined;
  mkdirSync(dirname(ziel), { recursive: true });
  renameSync(join(ablage, von), ziel);
  ereignis(db, { art: "ablage.abgelegt", auftrag_id: auftrag, beleg: nach, satz: `${nach.split("/").pop()} liegt jetzt in ${zielDir}.`, daten: { von, nach } });
  return nach;
}

const meetingProjekt = (db: Register, a: Zeile): string => /^Neues Meeting „([^“:]+)/.exec(String(a.eltern_id ? hole(db, "auftrag", String(a.eltern_id)).wortlaut : ""))?.[1].trim() ?? "";

export function ergebnisAblegen(db: Register): void {
  const ablage = regelText("ablage_pfad");
  for (const a of auftraege(db, ["erledigt", "wartet_auf_abnahme"])) {
    const name = String(a.projekt || meetingProjekt(db, a) || a.titel), projekt = wort(name).slice(0, regelZahl("ablage_projekt_zeichen"));
    const bereich = (a.projekt || a.eltern_id ? ordner(ablage).find((d) => existsSync(join(ablage, d, "projekte", projekt))) : undefined) ?? ordner(ablage).find((d) => d === String(a.bereich).toLowerCase());
    const genannt = [...new Set([a.ergebnis, ...ereignisse(db, { auftrag_id: String(a.id) }).map((e) => e.beleg)].join("\n").match(/_arbeit\/[^\s"'`)\]]+/g)?.map((p) => p.replace(/[.,;:]+$/, "")))].filter((x) => existsSync(join(ablage, x)));
    const ziel = bereich && projekt ? join(bereich, "projekte", projekt) : "";
    let ergebnis = String(a.ergebnis ?? "");
    for (const p of ziel ? genannt : []) {
      if (statSync(join(ablage, p)).isFile()) ergebnis = ergebnis.replaceAll(p, ablegen(db, p, ziel, String(a.id)) ?? p);
      else if (p.split("/").length > 3) { for (const d of readdirSync(join(ablage, p), { withFileTypes: true }).filter((x) => x.isFile() && !x.name.startsWith("."))) ablegen(db, join(p, d.name), ziel, String(a.id)); ergebnis = ergebnis.replaceAll(p, ziel); }
    }
    if (ergebnis !== (a.ergebnis ?? "")) auftragSetzen(db, String(a.id), { ergebnis }, "Ergebnis liegt jetzt im Projektordner.");
  }
}

export function eingangEinsortieren(db: Register): void {
  const ablage = regelText("ablage_pfad"), eingang = join(ablage, "_eingang"), jetzt = uhr.jetzt(), bereiche = ordner(ablage);
  for (const d of existsSync(eingang) ? readdirSync(eingang, { withFileTypes: true }) : []) {
    const pfad = join(eingang, d.name), lesbar = regelListe("datei_text_endungen").includes(extname(d.name).slice(1).toLowerCase()) && statSync(pfad).size < regelZahl("datei_vorschau_max_kb") * 1024;
    if (!d.isFile() || d.name.startsWith(".") || statSync(pfad).mtimeMs > jetzt - regelMs("eingang_alt_h")) continue;
    const text = `${d.name} ${lesbar ? readFileSync(pfad, "utf8").slice(0, regelZahl("eingang_text_zeichen")) : ""}`.toLowerCase();
    const treffer = rang(regelText("eingang_stichworte").split(";").map((x) => x.split(":")).filter(([bereich]) => bereiche.includes(bereich)).map(([bereich, w]) => [bereich, w.split(",").filter((k) => text.includes(k)).length] as const));
    if (!treffer.length || treffer[1]?.[1] === treffer[0][1]) continue;
    const b = treffer[0][0], unter = [...ordner(join(ablage, b)).filter((u) => u !== "projekte"), ...ordner(join(ablage, b, "projekte")).map((p) => `projekte/${p}`)];
    const ziel = join(b, rang(unter.map((u) => [u, u.split(/[-_/ ]/).filter((w) => w.length >= regelZahl("eingang_wort_min") && text.includes(w)).length] as const))[0]?.[0] ?? "allgemein");
    const nach = ablegen(db, relative(ablage, pfad), ziel);
    if (nach) wertSetzen(db, `hinweis:ablage:${nach}`, `${d.name} habe ich nach ${ziel} gelegt.`, "arbeitsdienst", jetzt + regelMs("eingang_hinweis_h"));
  }
}
