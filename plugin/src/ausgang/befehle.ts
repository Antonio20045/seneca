type Teil = { w: string[]; koerper: string[] };

const SHELLS = new Set(["bash", "sh", "zsh", "dash", "ksh"]);
const HUELLEN = new Set(["sudo", "env", "nohup", "nice", "timeout", "command", "exec", "builtin", "time", "xargs", "stdbuf", "setsid", "npx", "bunx", "pnpx", "!", "{", "}", "then", "do", "else", "elif", "if", "while", "until"]);
const MIT_WERT: Record<string, string> = { sudo: "ugCDhpRrTt", ssh: "BbcDEeFIiJLlmOoPpQRSWw", timeout: "sk", nice: "n", xargs: "IndPLsaE", env: "uSC", stdbuf: "ioe" };
const name = (w = "") => w.split("/").pop() ?? "";

export function ausgefuehrt(text: string, tiefe = 0): string[] {
  const aus: string[] = [], teile: Teil[] = [], offen: { ende: string; tab: boolean; t: Teil }[] = [];
  let t: Teil = { w: [], koerper: [] }, wort: string | undefined, ziel: "w" | "weg" | "koerper" = "w", i = 0;
  const innen = (s: string) => { if (tiefe < 8) aus.push(...ausgefuehrt(s, tiefe + 1)); };
  const wortEnde = () => { if (wort !== undefined) { if (ziel === "w") t.w.push(wort); else if (ziel === "koerper") t.koerper.push(wort); ziel = "w"; } wort = undefined; };
  const befehlEnde = () => { wortEnde(); if (t.w.length || t.koerper.length) teile.push(t); t = { w: [], koerper: [] }; };
  const anhaengen = (s: string) => { wort = (wort ?? "") + s; };
  const bisZeichen = (z: string) => { const j = text.indexOf(z, i), s = text.slice(i, j < 0 ? text.length : j); i = j < 0 ? text.length : j + 1; return s; };
  const klammer = (von = i) => {
    for (let n = 1, c = ""; i < text.length && n;) c = text[i++], c === "\\" ? i++ : c === "'" ? bisZeichen("'") : c === '"' ? doppelt() : (n += c === "(" ? 1 : c === ")" ? -1 : 0);
    return text.slice(von, i - 1);
  };
  const doppelt = (s = "") => {
    for (let c = ""; i < text.length && text[i] !== '"';) {
      c = text[i++];
      if (c === "\\" && '"\\$`\n'.includes(text[i] ?? "")) s += text[i++] === "\n" ? "" : text[i - 1];
      else if (c === "$" && text[i] === "(") innen((i++, klammer()));
      else if (c === "`") innen(bisZeichen("`"));
      else s += c;
    }
    return (i++, s);
  };
  const umleiten = () => { while (">&|".includes(text[i] ?? "x")) i++; ziel = "weg"; };
  while (i < text.length) {
    const c = text[i++];
    if (c === "\\") { if (text[i] !== "\n") anhaengen(text[i] ?? ""); i++; }
    else if (c === "'") anhaengen(bisZeichen("'"));
    else if (c === '"') anhaengen(doppelt());
    else if (c === "$" && text[i] === "(") { i++; innen(klammer()); anhaengen("$()"); }
    else if (c === "`") { innen(bisZeichen("`")); anhaengen("$()"); }
    else if ((c === "<" || c === ">") && text[i] === "(") { i++; innen(klammer()); }
    else if (c === "<" && text.startsWith("<<<", i - 1)) { wortEnde(); i += 2; ziel = "koerper"; }
    else if (c === "<" && text[i] === "<") {
      const tab = (wortEnde(), text[++i] === "-"), m = text.slice(tab ? ++i : i).match(/^[ \t]*((?:[^\s;&|<>()]|\\.)+)/);
      i += m?.[0].length ?? 0;
      offen.push({ ende: (m?.[1] ?? "").replace(/['"\\]/g, ""), tab, t });
    }
    else if (c === "<" || c === ">") { if (wort !== undefined && /^\d+$/.test(wort)) wort = undefined; else wortEnde(); umleiten(); }
    else if (c === "&" && text[i] === ">") { wortEnde(); umleiten(); }
    else if (c === "#" && wort === undefined) { const j = text.indexOf("\n", i); i = j < 0 ? text.length : j; }
    else if (c === "\n") {
      befehlEnde();
      for (const h of offen.splice(0)) {
        const zeilen: string[] = [];
        for (let z = ""; i < text.length && (z = bisZeichen("\n"), (h.tab ? z.replace(/^\t+/, "") : z) !== h.ende);) zeilen.push(z);
        h.t.koerper.push(zeilen.join("\n"));
      }
    }
    else if (";&|()".includes(c)) befehlEnde();
    else if (c === " " || c === "\t") wortEnde();
    else anhaengen(c);
  }
  befehlEnde();
  for (const teil of teile) {
    const w = [...teil.w];
    for (;;) {
      while (/^[A-Za-z_]\w*=/.test(w[0] ?? "")) w.shift();
      const k = name(w[0]);
      if (!HUELLEN.has(k)) break;
      w.shift();
      while (w[0]?.startsWith("-")) { const o = w.shift()!; if (o === "--") break; if (o.length === 2 && (MIT_WERT[k] ?? "").includes(o[1])) w.shift(); }
      if (k === "timeout") w.shift();
    }
    const k = name(w[0]), rest = w.slice(1), c = rest.findIndex((o) => /^-[a-z]*c[a-z]*$/.test(o));
    let j = 0;
    while (k === "ssh" && rest[j]?.startsWith("-")) j += rest[j].length === 2 && MIT_WERT.ssh.includes(rest[j][1]) ? 2 : 1;
    const fern = k === "ssh" ? rest.slice(j + 1).join(" ") : k === "eval" ? rest.join(" ") : SHELLS.has(k) && c >= 0 ? rest[c + 1] ?? "" : "";
    innen(fern);
    if (SHELLS.has(k) || (k === "ssh" && (!fern || SHELLS.has(name(fern.trim().split(/\s+/)[0]))))) teil.koerper.forEach(innen);
    if (w.length) aus.push([k, ...rest].join(" "));
  }
  return aus;
}
