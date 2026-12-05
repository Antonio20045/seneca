import { regelZahl } from "../regeln.ts";

export const kostenCent = (tokensEin: number, tokensAus: number): number => Math.round((tokensEin * regelZahl("preis_ein_cent_je_mio_tokens") + tokensAus * regelZahl("preis_aus_cent_je_mio_tokens")) / 1e6);

export const euro = (cent: number): string => `${(cent / 100).toFixed(2).replace(".", ",")} €`;
