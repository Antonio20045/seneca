import { regelZahl } from "../regeln.ts";

export function kostenCent(tokensEin: number, tokensAus: number): number {
  return Math.round((tokensEin * regelZahl("preis_ein_cent_je_mio_tokens") + tokensAus * regelZahl("preis_aus_cent_je_mio_tokens")) / 1e6);
}

export function euro(cent: number): string {
  return `${(cent / 100).toFixed(2).replace(".", ",")} €`;
}
