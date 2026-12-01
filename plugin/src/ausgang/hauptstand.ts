import { execFileSync } from "node:child_process";
import { regelMs, regelText } from "../regeln.ts";
import { ausgefuehrt } from "./befehle.ts";

const STRATEGIE = new Set(["--rebase", "--squash", "--merge", "--auto"]);

function mergeZiel(befehl: string): { nr: string; repo: string } | undefined {
  const w = befehl.split(" ");
  if (w.slice(0, 3).join(" ") !== "gh pr merge") return undefined;
  let nr: string | undefined, repo: string | undefined;
  for (let i = 3; i < w.length; i++) {
    if (w[i] === "-R" || w[i] === "--repo") repo = w[++i];
    else if (/^\d+$/.test(w[i]) && !nr) nr = w[i];
    else if (!STRATEGIE.has(w[i])) return undefined;
  }
  return nr && repo ? { nr, repo } : undefined;
}

function bereit(nr: string, repo: string): boolean {
  try {
    const pr = JSON.parse(execFileSync(process.env.SENECA_GH ?? "gh", ["pr", "view", nr, "-R", repo, "--json", "state,baseRefName,mergeStateStatus,headRefOid,reviews"], { encoding: "utf8", timeout: regelMs("merge_pruefung_s"), stdio: ["ignore", "pipe", "ignore"] }));
    const urteil = (pr.reviews as { author: { login: string }; state: string; commit: { oid: string } }[]).filter((r) => r.author.login === regelText("merge_app") && r.state !== "COMMENTED").at(-1);
    return pr.state === "OPEN" && pr.baseRefName === regelText("merge_basis") && pr.mergeStateStatus === "CLEAN" && urteil?.state === "APPROVED" && urteil.commit.oid === pr.headRefOid;
  } catch {
    return false;
  }
}

export function mergeOhneFrage(befehl: string): string[] | undefined {
  const live = ausgefuehrt(befehl).filter((c) => new RegExp(regelText("live_muster")).test(c)).map(mergeZiel);
  if (!live.length || live.some((z) => !z || z.repo !== regelText("merge_repo") || !bereit(z.nr, z.repo))) return undefined;
  return live.map((z) => `${z!.repo}#${z!.nr}`);
}
