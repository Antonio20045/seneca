import Foundation

struct SeiteInfo: Decodable, Equatable, Identifiable {
    var id: String
    var titel: String
    var besitzer: String
    var von: String
    var ort: String
    var bereich: String?
    var frage: String?
    var geaendert: Double
    var fassung: String
    var html: String?
    var neu: Bool

    private enum Schluessel: String, CodingKey { case id, titel, besitzer, von, ort, bereich, frage, geaendert, fassung, html, neu }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Schluessel.self)
        id = try c.decode(String.self, forKey: .id)
        titel = try c.decode(String.self, forKey: .titel)
        fassung = try c.decode(String.self, forKey: .fassung)
        besitzer = (try? c.decode(String.self, forKey: .besitzer)) ?? ""
        von = (try? c.decode(String.self, forKey: .von)) ?? besitzer
        ort = (try? c.decode(String.self, forKey: .ort)) ?? "uebersichten"
        bereich = try? c.decode(String.self, forKey: .bereich)
        frage = try? c.decode(String.self, forKey: .frage)
        geaendert = (try? c.decode(Double.self, forKey: .geaendert)) ?? 0
        html = try? c.decode(String.self, forKey: .html)
        neu = (try? c.decode(Bool.self, forKey: .neu)) ?? false
    }

    init(id: String, titel: String, besitzer: String, von: String, ort: String = "uebersichten", bereich: String? = nil, frage: String? = nil, geaendert: Double = 0, fassung: String, html: String? = nil, neu: Bool = false) {
        self.id = id; self.titel = titel; self.besitzer = besitzer; self.von = von; self.ort = ort; self.bereich = bereich
        self.frage = frage; self.geaendert = geaendert; self.fassung = fassung; self.html = html; self.neu = neu
    }
}

struct SeitenSicht: Decodable {
    var jetzt: Double
    var seiten: [SeiteInfo]

    private struct Weich: Decodable {
        var wert: SeiteInfo?
        init(from decoder: Decoder) throws { wert = try? SeiteInfo(from: decoder) }
    }

    private enum Schluessel: String, CodingKey { case jetzt, seiten }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Schluessel.self)
        jetzt = (try? c.decode(Double.self, forKey: .jetzt)) ?? 0
        seiten = (try c.decode([Weich].self, forKey: .seiten)).compactMap(\.wert)
    }

    static func lesen(_ antwort: [String: Any]) -> SeitenSicht? {
        guard JSONSerialization.isValidJSONObject(antwort), let roh = try? JSONSerialization.data(withJSONObject: antwort) else { return nil }
        return try? JSONDecoder().decode(SeitenSicht.self, from: roh)
    }
}

struct SeiteAlter: Equatable {
    var weg: String
    var frisch: Double
    var altS: Double
    var gelesen: Double

    func altJetzt(_ jetzt: Double) -> Double { altS + max(0, jetzt - gelesen) / 1000 }
}

enum SeiteLogik {
    static func lesenParameter(geraet: String, weg: String, filter: [String: Any], seite: String?) -> [String: Any] {
        var p: [String: Any] = ["geraet": geraet, "weg": weg, "filter": filter]
        if let seite, !seite.isEmpty { p["seite"] = seite }
        return p
    }
    static let erlaubteArten: Set<String> = ["frage.antwort", "frage.gesehen", "abnahme.passt", "abnahme.nachbessern", "auftrag.anhalten",
                                             "auftrag.fortsetzen", "todo.erledigt", "projekt.abhaken", "eintrag.neu"]
    static let bereiche: [(id: String, titel: String)] = [("wachstum", "Wachstum"), ("unternehmertum", "Unternehmertum"), ("soziales", "Soziales")]
    static let haengtWort = ["eintraege": "der Garmin-Abgleich hängt", "kennzahlen": "der Garmin-Abgleich hängt", "auftraege": "die Aufträge hängen",
                            "stand": "der Stand hängt", "projekt": "das Projekt hängt", "projekte": "die Projekte hängen", "kosten": "die Kosten hängen"]

    static func uhr(_ ms: Double, _ kalender: Calendar = .current) -> String {
        let k = kalender.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ms / 1000))
        return String(format: "%02d:%02d", k.hour ?? 0, k.minute ?? 0)
    }

    static func hinweis(_ alter: [SeiteAlter], jetzt: Double, verbunden: Bool, getrenntSeit: Date?, grenzeS: Double) -> String? {
        if !verbunden { return "Keine Verbindung seit " + uhr((getrenntSeit?.timeIntervalSince1970).map { $0 * 1000 } ?? jetzt) }
        guard let aelteste = alter.map(\.frisch).min() else { return nil }
        let alt = alter.filter { $0.altJetzt(jetzt) > grenzeS }
        guard let haengt = alt.min(by: { $0.frisch < $1.frisch }) else { return "Stand " + uhr(aelteste) }
        return "Zahlen von \(uhr(haengt.frisch)), \(haengtWort[haengt.weg] ?? "\(haengt.weg) hängt")"
    }

    static func gruppen(_ seiten: [SeiteInfo]) -> [(titel: String, seiten: [SeiteInfo])] {
        let neuste = seiten.sorted { $0.geaendert > $1.geaendert }
        var aus: [(String, [SeiteInfo])] = bereiche.map { b in (b.titel, neuste.filter { $0.bereich == b.id }) }
        aus.append(("Weitere", neuste.filter { s in !bereiche.contains { $0.id == s.bereich } }))
        return aus.filter { !$0.1.isEmpty }.map { (titel: $0.0, seiten: $0.1) }
    }

    static func chip(_ seiten: [SeiteInfo], besitzer: String, angesehen: Set<String>) -> SeiteInfo? {
        seiten.filter { $0.neu && !angesehen.contains($0.id) && $0.besitzer == besitzer }.max { $0.geaendert < $1.geaendert }
    }

    static func tunWert(_ art: String, _ wert: Any?) -> [String: Any]? {
        guard let wert, !(wert is NSNull) else { return nil }
        if let o = wert as? [String: Any] { return o }
        return [art == "frage.antwort" ? "wahl" : "text": wert]
    }

    static func meldung(_ art: String) -> String {
        switch art {
        case "frage.antwort": "Beantwortet"
        case "abnahme.passt": "Abgenommen"
        case "abnahme.nachbessern": "Zur Nachbesserung zurück"
        case "auftrag.anhalten": "Angehalten"
        case "auftrag.fortsetzen": "Läuft weiter"
        case "todo.erledigt", "projekt.abhaken": "Erledigt"
        case "eintrag.neu": "Eingetragen"
        default: "Gesehen"
        }
    }

    static func sauber(_ s: String) -> String { String(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }).prefix(80).description }
}

final class SeiteSpeicher {
    private let ordner: URL?

    init(ordner: URL?) {
        self.ordner = ordner
        if let ordner { try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true) }
    }

    private func datei(_ id: String, _ endung: String) -> URL? { ordner?.appendingPathComponent(SeiteLogik.sauber(id) + "." + endung) }

    func html(_ id: String, fassung: String) -> String? {
        guard let g = gut(id), g.fassung == fassung else { return nil }
        return g.html
    }

    func gut(_ id: String) -> (fassung: String, html: String)? {
        guard let f = datei(id, "gut"), let h = datei(id, "html"), let fassung = try? String(contentsOf: f, encoding: .utf8),
              let html = try? String(contentsOf: h, encoding: .utf8) else { return nil }
        return (fassung, html)
    }

    func merke(_ id: String, fassung: String, html: String) {
        guard let f = datei(id, "gut"), let h = datei(id, "html") else { return }
        try? html.write(to: h, atomically: true, encoding: .utf8)
        try? fassung.write(to: f, atomically: true, encoding: .utf8)
    }

    func gemerkt(_ id: String) -> [String: Any] {
        guard let d = datei(id, "ansicht"), let roh = try? Data(contentsOf: d) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: roh)) as? [String: Any] ?? [:]
    }

    func merkeAnsicht(_ id: String, _ wert: [String: Any]) {
        guard let d = datei(id, "ansicht"), JSONSerialization.isValidJSONObject(wert), let roh = try? JSONSerialization.data(withJSONObject: wert), roh.count <= 4096 else { return }
        try? roh.write(to: d, options: .atomic)
    }
}
