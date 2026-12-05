import Foundation

public enum Anzeige {
    public static func weitereFragen(_ anzahl: Int) -> String? {
        anzahl <= 0 ? nil : anzahl == 1 ? "Noch 1 Frage" : "Noch \(anzahl) Fragen"
    }

    private static let kurzWoerter: Set<String> = ["SO", "MO", "DI", "MI", "DO", "FR", "SA", "JAN", "FEB", "MÄR", "APR", "MAI", "JUN", "JUL", "AUG", "SEP", "OKT", "NOV", "DEZ"]
    private static let kleinWoerter: Set<String> = ["BIS", "UND", "VON", "UM", "AN", "BEI", "AB", "IM", "IN", "ZU", "MIT"]

    public static func schreibung(_ text: String) -> String {
        guard text.contains(where: \.isLetter), !text.contains(where: \.isLowercase) else { return text }
        return text.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            let wort = String(w), kern = wort.filter(\.isLetter)
            if kleinWoerter.contains(kern) { return wort.lowercased() }
            guard kern.count >= 4 || kurzWoerter.contains(kern) else { return wort }
            return wort.prefix(1) + wort.dropFirst().lowercased()
        }.joined(separator: " ")
    }
}
