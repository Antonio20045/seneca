import Foundation

public struct TeamEintrag: Codable, Equatable, Sendable, Identifiable {
    public struct Jetzt: Codable, Equatable, Sendable { public var auftrag_id, titel, satz, ort: String?; public var schritt_um, seit: Double? }
    public struct Haelt: Codable, Equatable, Sendable { public var auftrag_id, titel, grund, satz: String?; public var seit: Double?; public var ohne_frage: Bool? }
    public struct Dich: Codable, Equatable, Sendable { public var frage_id: String; public var text: String; public var kurz: String?; public var seit: Double? }
    public struct Naechstes: Codable, Equatable, Sendable { public var auftrag_id, titel: String?; public var ab: Double? }
    public struct Paket: Codable, Equatable, Sendable { public var issue: String?; public var titel, phase, ort, zustand: String? }
    public struct Pakete: Codable, Equatable, Sendable { public var satz: String?; public var liste: [Paket]? }
    public var id, name, punkt: String
    public var jetzt: Jetzt?; public var haelt: [Haelt]?; public var dich: [Dich]?; public var naechstes: Naechstes?; public var heute_fertig: Int?; public var pakete: Pakete?
}

public struct TeamZahlen: Codable, Equatable, Sendable {
    public struct Leute: Codable, Equatable, Sendable { public var arbeiten, halten, fragen, frei, ruhen: Int? }
    public var mitarbeiter: Leute?; public var fragen, halten, fertig: Int?
}

public enum TeamJetzt {
    public enum Punkt: Int, Sendable { case dich, haelt, arbeitet, frei, ruht }
    public struct Satz: Identifiable, Equatable, Sendable {
        public var id: String, text: String; public var unter: String?; public var auftrag: String?; public var frage: String?
    }
    public struct Zeile: Identifiable, Equatable, Sendable {
        public var id: String, name: String; public var punkt: Punkt
        public var jetzt: Satz?; public var haelt: [Satz]; public var dich: [Satz]; public var pakete: [Satz]; public var paketSatz: String?; public var leise: String?
    }
    public struct Frei: Identifiable, Equatable, Sendable { public var id: String, name: String; public var fertig: Int; public var naechstes: String? }

    public static func punkt(_ m: TeamEintrag) -> Punkt { ["dich": .dich, "haelt": .haelt, "arbeitet": .arbeitet, "ruht": .ruht][m.punkt] ?? .frei }

    static func wiederholt(_ satz: String, titel: String) -> Bool {
        func rein(_ t: String) -> String { t.lowercased().replacingOccurrences(of: "arbeitet an", with: "").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
        let a = rein(satz), b = rein(titel)
        return a.isEmpty || a == b || a.contains(b) || b.contains(a)
    }

    public static func zeilen(_ s: SenecaStand, zone: TimeZone = .current, auch: String? = nil) -> (aktiv: [Zeile], frei: [Frei], ruhend: [String]) {
        let j = s.jetzt
        let alle = (s.mitarbeiter ?? []).map { m in
            let n = m.jetzt.map { x -> Satz in
                let was = x.titel ?? x.satz ?? "arbeitet"
                let letzter = x.satz.flatMap { st in st.isEmpty || x.titel == nil || wiederholt(st, titel: x.titel ?? "") ? nil : "letzter Schritt \(x.schritt_um.map { vor($0, j) } ?? ""): \(st)" }
                return Satz(id: x.auftrag_id ?? "jetzt", text: was, unter: [x.seit.map { "seit \(kurz($0, j, zone))" }, x.ort == "Mac" ? "am Mac" : nil].compactMap { $0 }.joined(separator: " · ") + (letzter.map { " · " + $0 } ?? ""), auftrag: x.auftrag_id)
            }
            let h = (m.haelt ?? []).enumerated().map { i, x in
                Satz(id: x.auftrag_id ?? "h\(i)", text: x.titel ?? "Auftrag", unter: [x.grund.flatMap { $0.isEmpty ? nil : $0 } ?? "Grund fehlt", x.satz ?? x.seit.map { "seit \(kurz($0, j, zone))" }].compactMap { $0 }.joined(separator: " · "), auftrag: x.auftrag_id)
            }
            let d = (m.dich ?? []).map { Satz(id: $0.frage_id, text: $0.kurz ?? $0.text, unter: $0.seit.map { "fragt seit \(kurz($0, j, zone))" }, frage: $0.frage_id) }
            let p = (m.pakete?.liste ?? []).map { Satz(id: "p" + ($0.issue ?? ""), text: $0.titel ?? "Paket \($0.issue ?? "")", unter: [$0.phase, $0.ort].compactMap { $0 }.joined(separator: " · ")) }
            let leise = [m.naechstes.map { "als Nächstes: \($0.titel ?? "")" + ($0.ab.map { " (ab \(kurz($0, j, zone)))" } ?? "") }, (m.heute_fertig ?? 0) > 0 ? "heute \(m.heute_fertig ?? 0) fertig" : nil].compactMap { $0 }.joined(separator: " · ")
            return Zeile(id: m.id, name: m.name, punkt: punkt(m), jetzt: n, haelt: h, dich: d, pakete: p, paketSatz: m.pakete?.satz, leise: leise.isEmpty ? nil : leise)
        }
        let ordnung = alle
        let aktiv = ordnung.enumerated().filter { $0.element.punkt.rawValue < Punkt.frei.rawValue || $0.element.id == auch && $0.element.punkt != .ruht }.sorted { ($0.element.punkt.rawValue, $0.offset) < ($1.element.punkt.rawValue, $1.offset) }.map(\.element)
        let roh = s.mitarbeiter ?? []
        let frei = ordnung.enumerated().filter { $0.element.punkt == .frei && $0.element.id != auch }.map { i, r in Frei(id: r.id, name: r.name, fertig: roh[i].heute_fertig ?? 0, naechstes: roh[i].naechstes?.titel) }
        return (aktiv, frei, ordnung.filter { $0.punkt == .ruht }.map(\.name))
    }

    public static func freiZeile(_ f: [Frei]) -> String {
        guard !f.isEmpty else { return "" }
        var erste = true
        let teile = f.map { x -> String in
            let z = [x.fertig > 0 ? (erste ? "heute \(x.fertig) fertig" : "\(x.fertig)") : nil, x.naechstes.map { "als Nächstes: \($0)" }].compactMap { $0 }
            if x.fertig > 0 { erste = false }
            return z.isEmpty ? x.name : "\(x.name) (\(z.joined(separator: " · ")))"
        }
        return "frei: " + teile.joined(separator: ", ")
    }

    public static func kopf(_ z: TeamZahlen?) -> String {
        guard let z else { return "" }
        let l = z.mitarbeiter
        return [(l?.arbeiten ?? 0) > 0 ? "\(l?.arbeiten ?? 0) arbeiten" : nil, (l?.halten ?? 0) > 0 ? "\(l?.halten ?? 0) halten" : nil,
                (z.fragen ?? 0) > 0 ? ((z.fragen ?? 0) == 1 ? "1 Frage wartet auf dich" : "\(z.fragen ?? 0) Fragen warten auf dich") : nil].compactMap { $0 }.joined(separator: " · ")
    }

    public static func alter(_ s: SenecaStand, verbunden: Bool, zone: TimeZone = .current) -> (live: Bool, text: String) {
        verbunden ? (true, "live") : (false, "Stand von \(kurz(s.jetzt, s.jetzt + 1e12, zone, uhrNur: true))")
    }

    public static func kurz(_ ms: Double, _ jetzt: Double, _ zone: TimeZone = .current, uhrNur: Bool = false) -> String {
        var k = Calendar(identifier: .gregorian); k.timeZone = zone
        let d = Date(timeIntervalSince1970: ms / 1000)
        if uhrNur || k.isDate(d, inSameDayAs: Date(timeIntervalSince1970: jetzt / 1000)) {
            let c = k.dateComponents([.hour, .minute], from: d); return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        let c = k.dateComponents([.day, .month], from: d); let u = k.dateComponents([.hour, .minute], from: d); return "\(c.day ?? 0).\(c.month ?? 0). " + String(format: "%02d:%02d", u.hour ?? 0, u.minute ?? 0)
    }

    public static func vor(_ ms: Double, _ jetzt: Double) -> String {
        let m = max(0, Int((jetzt - ms) / 60_000))
        return m < 1 ? "gerade eben" : m < 60 ? "vor \(m) Min" : "vor \(m / 60) h"
    }
}
