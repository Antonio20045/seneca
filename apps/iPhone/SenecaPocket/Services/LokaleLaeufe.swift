import Foundation

struct LokalerLauf: Codable, Equatable {
    var id: String
    var start: Double
    var km: Double
    var s: Double
    var splits: [Double]
    var spur: [[Double]]
}

enum LokaleLaeufe {
    private static let schluessel = "lauf.lokal"
    private static let toleranz = 180.0
    private static let behalten = 3 * 86400.0

    static func lesen(jetzt: Date = Date()) -> [LokalerLauf] {
        guard let d = UserDefaults.standard.data(forKey: schluessel), let l = try? JSONDecoder().decode([LokalerLauf].self, from: d) else { return [] }
        return l.filter { jetzt.timeIntervalSince1970 - $0.start / 1000 < behalten }
    }

    static func merken(_ a: LaufAufzeichnung) {
        guard let ende = a.ende else { return }
        let id = a.gespeichert ?? "lokal-\(Int(a.start.timeIntervalSince1970))"
        let schritt = max(1, a.punkte.count / 120)
        let spur = a.punkte.enumerated().filter { $0.offset % schritt == 0 }.map { [$0.element.la, $0.element.lo] }
        let neu = LokalerLauf(id: id, start: a.start.timeIntervalSince1970 * 1000, km: a.meter / 1000, s: a.aktiv(ende), splits: a.splits, spur: spur)
        let alle = ([neu] + lesen().filter { $0.id != id && abs($0.start - neu.start) > 1000 }).prefix(5)
        if let d = try? JSONEncoder().encode(Array(alle)) { UserDefaults.standard.set(d, forKey: schluessel) }
    }

    static func zeilen(server: [LaufDaten.Zeile], lokal: [LokalerLauf] = lesen()) -> [LaufDaten.Zeile] {
        let neu = lokal.filter { l in !server.contains { abs($0.zeit - l.start) < toleranz * 1000 } }.map {
            LaufDaten.Zeile(id: $0.id, zeit: $0.start, km: $0.km, s: $0.s, puls: nil, hm: nil, titel: nil, form: nil)
        }
        return (neu + server).sorted { $0.zeit > $1.zeit }
    }

    static func einzel(id: String) -> (lauf: SenecaStatistik.Lauf, spur: LaufDaten.Spur?)? {
        guard let l = lesen().first(where: { $0.id == id }) else { return nil }
        let datum = Date(timeIntervalSince1970: l.start / 1000)
        let schnell = l.splits.filter { $0 > 0 }.min() ?? 1, langsam = l.splits.max() ?? 1
        let km: [[String: Any]] = l.splits.enumerated().map { i, s in
            ["nr": i + 1, "zeit": LaufRechnen.pace(s), "anteil": max(0.15, min(1, schnell / max(s, 1))), "schnellste": s == schnell && langsam > schnell]
        }
        let roh: [String: Any] = ["id": id, "kopf": "LAUFEN · " + LaufRechnen.datum(datum, "EEEE, HH:mm").uppercased(), "satz": ["Lauf."],
                                  "werte": [["\(LaufRechnen.zahl(l.km, 2)) km", "Strecke"], [LaufRechnen.dauer(l.s), "Zeit"], [LaufRechnen.pace(l.km > 0 ? l.s / l.km : nil), "pro km"]], "km": km]
        guard let d = try? JSONSerialization.data(withJSONObject: roh), let lauf = try? JSONDecoder().decode(SenecaStatistik.Lauf.self, from: d) else { return nil }
        return (lauf, LaufDaten.Spur(p: l.spur.isEmpty ? nil : l.spur, r: nil, trainer: nil, quelle: "Dieses iPhone"))
    }
}
