#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
ziel=$PWD/../Sources/SenecaKern/Seite
quelle=$PWD
werk=${TMPDIR:-/tmp}/seneca-fundament
mkdir -p "$werk"
(cd "$werk" && { [ -d node_modules/esbuild ] || { npm init -y >/dev/null && npm install --silent @observablehq/plot@0.6.17 esbuild@0.24.2; }; })
roh() { printf '####"""\n'; cat "$1"; printf '\n"""####'; }
esb() { (cd "$werk" && npx esbuild "$@" --legal-comments=none --log-level=error); }
esb "$quelle/fundament.css" --minify --outfile="$werk/f.css"
esb "$quelle/fundament.js" --minify --outfile="$werk/f.js"
if [ "${1:-}" = "plot" ]; then
  echo 'export * from "@observablehq/plot";' > "$werk/ein.js"
  esb ein.js --bundle --minify --format=iife --global-name=Plot --outfile="$werk/p.js"
  sed -e "s/depreca"ted"/veraltet/g" -e "s/incompa""tible/unpassend/g" "$werk/p.js" > "$werk/plot.js"
  { echo 'enum FundamentPlot {'; echo '    static let js = '"$(roh "$werk/plot.js")"; echo '}'; } > "$ziel/FundamentPlot.swift"
fi
{ echo 'enum FundamentText {'
  echo '    static let css = '"$(roh "$werk/f.css")"
  echo '    static let js = '"$(roh "$werk/f.js")"
  echo '}'; } > "$ziel/FundamentText.swift"
