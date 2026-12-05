import Foundation

enum TafelZeichenArt: String { case dich, haelt, laeuft, naechstes, fertig }

struct TafelAlter: Decodable, Equatable {
    var quelle: String?
    var frisch: Double?
    var alt_s: Double?
}

struct TafelZahl: Decodable, Equatable, Identifiable {
    var titel: String
    var wert: Double
    var anzeige: String?
    var einheit: String?
    var ziel: Double?
    var quelle: String?
    var frisch: Double?
    var alt_s: Double?
    var id: String { titel }

    private enum Schluessel: String, CodingKey { case titel, wert, anzeige, einheit, ziel, quelle, frisch, alt_s }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Schluessel.self)
        titel = try c.decode(String.self, forKey: .titel)
        wert = (try? c.decode(Double.self, forKey: .wert)) ?? .nan
        anzeige = try? c.decode(String.self, forKey: .anzeige)
        einheit = try? c.decode(String.self, forKey: .einheit)
        ziel = try? c.decode(Double.self, forKey: .ziel)
        quelle = try? c.decode(String.self, forKey: .quelle)
        frisch = try? c.decode(Double.self, forKey: .frisch)
        alt_s = try? c.decode(Double.self, forKey: .alt_s)
    }
}

struct TafelReihe: Equatable {
    var menge: Bool
    var punkte: [TafelPunkt]
    var ziel: Double?
}

struct TafelZeile: Decodable, Equatable, Identifiable {
    var id: String
    var titel: String
    var wer: String?
    var projekt: String?
    var zeichen: String
    var seit: Double?
    var grund: String?
}

struct TafelSchritt: Decodable, Equatable, Identifiable {
    var name: String
    var zeichen: String
    var bis: Double?
    var id: String { name }
}

struct TafelBalken: Decodable, Equatable, Identifiable {
    var name: String
    var wert: Double
    var id: String { name }
}

struct TafelPunkt: Equatable, Identifiable {
    var tag: String
    var wert: Double
    var id: String { tag }
}

enum TafelBaustein: Equatable {
    case liste(zeilen: [TafelZeile], mehr: Int)
    case vergleich(balken: [TafelBalken])
    case verlauf(menge: Bool, punkte: [TafelPunkt])
    case fortschritt(fertig: Int, gesamt: Int, schritte: [TafelSchritt])
    case reihen([TafelReihe])
}

struct TafelDaten: Decodable, Equatable, Identifiable {
    var id: String
    var titel: String
    var von: String?
    var satz: String?
    var fehler: String?
    var frisch: Double?
    var alt_s: Double?
    var zahlen: [TafelZahl]
    var baustein: TafelBaustein?
    var quellen: [TafelAlter]

    private enum Schluessel: String, CodingKey { case id, titel, von, satz, fehler, frisch, alt_s, zahlen, baustein }
    private enum BausteinSchluessel: String, CodingKey { case art, quelle, frisch, alt_s, zeilen, mehr, balken, form, punkte, fertig, gesamt, schritte, reihen }
    private struct Roh: Decodable {
        var form: String?
        var punkte: [[Weich<Wert>]]?
        var ziel: Double?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Schluessel.self)
        id = try c.decode(String.self, forKey: .id)
        titel = try c.decode(String.self, forKey: .titel)
        von = try c.decodeIfPresent(String.self, forKey: .von)
        satz = try c.decodeIfPresent(String.self, forKey: .satz)
        fehler = try c.decodeIfPresent(String.self, forKey: .fehler)
        frisch = try c.decodeIfPresent(Double.self, forKey: .frisch)
        alt_s = try c.decodeIfPresent(Double.self, forKey: .alt_s)
        zahlen = (try c.decodeIfPresent([Weich<TafelZahl>].self, forKey: .zahlen) ?? []).compactMap(\.wert)
        quellen = zahlen.map { TafelAlter(quelle: $0.quelle, frisch: $0.frisch, alt_s: $0.alt_s) }
        baustein = nil
        guard let b = try? c.nestedContainer(keyedBy: BausteinSchluessel.self, forKey: .baustein) else { return }
        quellen.append(TafelAlter(quelle: try? b.decode(String.self, forKey: .quelle), frisch: try? b.decode(Double.self, forKey: .frisch), alt_s: try? b.decode(Double.self, forKey: .alt_s)))
        switch try? b.decode(String.self, forKey: .art) {
        case "liste":
            baustein = .liste(zeilen: (try? b.decode([Weich<TafelZeile>].self, forKey: .zeilen))?.compactMap(\.wert) ?? [], mehr: (try? b.decode(Int.self, forKey: .mehr)) ?? 0)
        case "vergleich":
            baustein = .vergleich(balken: (try? b.decode([Weich<TafelBalken>].self, forKey: .balken))?.compactMap(\.wert) ?? [])
        case "verlauf" where b.contains(.reihen):
            baustein = .reihen(((try? b.decode([Weich<Roh>].self, forKey: .reihen)) ?? []).compactMap(\.wert).map { r in
                TafelReihe(menge: r.form != "zustand", punkte: (r.punkte ?? []).compactMap { p in p.count == 2 ? p[0].wert?.text.flatMap { t in p[1].wert?.zahl.map { TafelPunkt(tag: t, wert: $0) } } : nil }, ziel: r.ziel)
            })
        case "verlauf":
            let roh = (try? b.decode([[Weich<Wert>]].self, forKey: .punkte)) ?? []
            baustein = .verlauf(menge: ((try? b.decode(String.self, forKey: .form)) ?? "menge") == "menge",
                                punkte: roh.compactMap { p in p.count == 2 ? p[0].wert?.text.flatMap { t in p[1].wert?.zahl.map { TafelPunkt(tag: t, wert: $0) } } : nil })
        case "fortschritt":
            let s = (try? b.decode([Weich<TafelSchritt>].self, forKey: .schritte))?.compactMap(\.wert) ?? []
            baustein = .fortschritt(fertig: (try? b.decode(Int.self, forKey: .fertig)) ?? 0, gesamt: (try? b.decode(Int.self, forKey: .gesamt)) ?? s.count, schritte: s)
        default: break
        }
    }
}

struct Weich<T: Decodable>: Decodable {
    var wert: T?
    init(from decoder: Decoder) throws { wert = try? T(from: decoder) }
}

struct Wert: Decodable {
    var text: String?
    var zahl: Double?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        text = try? c.decode(String.self)
        zahl = try? c.decode(Double.self)
    }
}

struct TafelSicht: Decodable {
    var jetzt: Double
    var tafeln: [TafelDaten]

    private enum Schluessel: String, CodingKey { case jetzt, tafeln }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Schluessel.self)
        jetzt = try c.decode(Double.self, forKey: .jetzt)
        tafeln = (try c.decode([Weich<TafelDaten>].self, forKey: .tafeln)).compactMap(\.wert)
    }

    static func lesen(_ antwort: [String: Any]) -> TafelSicht? {
        JSONSerialization.isValidJSONObject(antwort) ? (try? JSONSerialization.data(withJSONObject: antwort)).flatMap { try? JSONDecoder().decode(TafelSicht.self, from: $0) } : nil
    }
}

enum TafelLogik {
    static let quellWort = ["eintraege": "Abgleich hängt", "auftraege": "Aufträge hängen", "stand": "Stand hängt", "projekt": "Projekt hängt", "kosten": "Kosten hängen"]

    static func grenzeS() -> Double { AppRegel.wert("tafel_alt_min", 60) * 60 }

    static func stand(_ t: TafelDaten, _ jetzt: Double) -> String {
        "Stand \(HeuteTafelLogik.uhr(t.frisch ?? jetzt))"
    }

    static func keineVerbindung(getrenntSeit: Date?, jetzt: Double) -> String {
        "Keine Verbindung seit \(HeuteTafelLogik.uhr((getrenntSeit?.timeIntervalSince1970).map { $0 * 1000 } ?? jetzt))"
    }

    static func hinweis(_ t: TafelDaten, jetzt: Double, verbunden: Bool, getrenntSeit: Date?, grenzeS: Double) -> String? {
        if !verbunden { return keineVerbindung(getrenntSeit: getrenntSeit, jetzt: jetzt) }
        let alt = t.quellen.filter { ($0.alt_s ?? 0) > grenzeS }
        guard let aelteste = alt.compactMap(\.frisch).min() else { return alt.isEmpty ? nil : "Zahlen sind nicht frisch" }
        var worte: [String] = []
        for q in alt { if let w = q.quelle.map({ quellWort[$0] ?? "\($0.capitalized) hängt" }), !worte.contains(w) { worte.append(w) } }
        return "Zahlen von \(HeuteTafelLogik.uhr(aelteste)), \(worte.first ?? "eine Quelle hängt")"
    }

    static func zielText(_ ziel: Double, _ einheit: String?) -> String {
        let e = ziel == 1 ? einheit : einheit?.split(separator: " ").map { w in w.count > 3 && (w.hasSuffix("e") || w.hasSuffix("er") || w.hasSuffix("el")) ? "\(w)n" : String(w) }.joined(separator: " ")
        return "von \(zahlText(ziel))" + (e.map { " \($0)" } ?? "")
    }

    static func zahlText(_ w: Double) -> String {
        w.isNaN ? "–" : w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w).replacingOccurrences(of: ".", with: ",")
    }

    static func kurzTag(_ iso: String) -> String {
        let t = iso.split(separator: "-")
        return t.count == 3 ? "\(Int(t[2]) ?? 0).\(Int(t[1]) ?? 0)." : iso
    }

    static func tagKurz(_ ms: Double) -> String {
        let k = Calendar.current.dateComponents([.day, .month], from: HeuteTafelLogik.datum(ms))
        return "\(k.day ?? 0).\(k.month ?? 0)."
    }

    static func ruhig(_ f: String) -> String { f.hasSuffix(".") ? f : f + "." }
}
