import Foundation
import Combine

struct MeetingZiel: Decodable, Equatable { var art: String; var pfad: String?; var id: String? }
struct MeetingPunkt: Decodable, Equatable { var art: String; var text: String; var wer: String; var status: String; var satz: String?; var ziel: MeetingZiel? }
struct MeetingSeneca: Decodable, Equatable { var auftrag_id: String; var zustand: String; var satz: String?; var punkte: [MeetingPunkt]? }
struct MeetingBeitrag: Decodable, Equatable, Hashable { var wer: String; var t: Double; var text: String }
struct MeetingAufgabeZeile: Decodable, Equatable, Hashable { var text: String; var antonio: Bool }

struct MeetingKopf: Decodable, Equatable, Identifiable {
    var id: String
    var aufnahme: String
    var titel: String
    var beginn: Double
    var dauer_s: Double
    var sprecher: [String]
    var stand: String
    var worum: String
    var entscheidungen: Int
    var aufgaben: Int
    var treffer: String?
    var seneca: MeetingSeneca?
}

struct MeetingVoll: Decodable, Equatable, Identifiable {
    var id: String
    var aufnahme: String
    var titel: String
    var beginn: Double
    var dauer_s: Double
    var sprecher: [String]
    var stand: String
    var worum: String
    var entscheidungen: [String]
    var aufgaben: [MeetingAufgabeZeile]
    var offen: [String]
    var mitschrift: [MeetingBeitrag]
    var seneca: MeetingSeneca?
}

enum MeetingLogik {
    static func datum(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    static func dauer(_ s: Double) -> String {
        let min = Int((s / 60).rounded())
        if s < 60 { return "\(Int(s.rounded())) Sek." }
        return min < 60 ? "\(min) Min." : "\(min / 60) Std. \(min % 60) Min."
    }

    static func uhr(_ t: Double) -> String { String(format: "%02d:%02d", Int(t) / 60, Int(t) % 60) }

    static func tagTitel(_ d: Date, jetzt: Date, kalender: Calendar = .current) -> String {
        if kalender.isDate(d, inSameDayAs: jetzt) { return "Heute" }
        if let g = kalender.date(byAdding: .day, value: -1, to: jetzt), kalender.isDate(d, inSameDayAs: g) { return "Gestern" }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.timeZone = kalender.timeZone; f.dateFormat = "EEEE, d. MMMM"
        return f.string(from: d)
    }

    static func tage(_ l: [MeetingKopf], jetzt: Date, kalender: Calendar = .current) -> [(titel: String, meetings: [MeetingKopf])] {
        var aus: [(titel: String, meetings: [MeetingKopf])] = []
        for m in l.sorted(by: { $0.beginn > $1.beginn }) {
            let t = tagTitel(datum(m.beginn), jetzt: jetzt, kalender: kalender)
            if aus.last?.titel == t { aus[aus.count - 1].meetings.append(m) } else { aus.append((t, [m])) }
        }
        return aus
    }

    static func zeile(_ m: MeetingKopf, kalender: Calendar = .current) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.timeZone = kalender.timeZone; f.dateFormat = "HH:mm"
        let wer = m.sprecher.filter { $0 != "Du" && !$0.hasPrefix("Du ") }
        return ([f.string(from: datum(m.beginn)), dauer(m.dauer_s)] + (wer.isEmpty ? [] : ["mit " + wer.joined(separator: ", ")])).joined(separator: " · ")
    }

    static func punktZeile(_ p: MeetingPunkt) -> String { "\(p.text) · \(p.wer) · \(p.status)" + (p.satz.map { $0.isEmpty ? "" : " · \($0)" } ?? "") }

    static func senecaSatz(_ s: MeetingSeneca?, stand: String) -> String {
        if stand != "vollstaendig" { return "Zusammenfassung fehlt noch" }
        guard let s else { return "Gesichert" }
        switch s.zustand {
        case "erledigt": return "Seneca: " + (s.satz?.isEmpty == false ? s.satz! : "ausgewertet")
        case "verworfen": return "Seneca hat es nicht weiter verarbeitet"
        default: return "Seneca wertet aus …"
        }
    }

    static func absaetze(_ text: String, saetze: Int = 4) -> [String] {
        var aus: [String] = [], jetzt = "", n = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            guard let s else { return }
            jetzt += s; n += 1
            if n >= saetze { aus.append(jetzt.trimmingCharacters(in: .whitespaces)); jetzt = ""; n = 0 }
        }
        if !jetzt.trimmingCharacters(in: .whitespaces).isEmpty { aus.append(jetzt.trimmingCharacters(in: .whitespaces)) }
        return aus.isEmpty ? [text] : aus
    }

    static func daten<T: Decodable>(_ t: T.Type, aus antwort: [String: Any]) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: antwort["daten"] ?? NSNull(), options: .fragmentsAllowed))
    }
}

@MainActor
final class MeetingListeModell: ObservableObject {
    @Published private(set) var liste: [MeetingKopf] = []
    @Published private(set) var geladen = false
    @Published private(set) var fehler: String?
    @Published var suche = "" { didSet { if suche != oldValue { sucheGeaendert() } } }
    @Published private(set) var offen: MeetingVoll?
    @Published private(set) var laedtOffen = false
    var lesen: (([String: Any]) async throws -> [String: Any])?
    let geraet: String
    private var suchTask: Task<Void, Never>?

    init(geraet: String) { self.geraet = geraet }

    private func rufe(_ weg: String, _ filter: [String: Any]) async throws -> [String: Any] {
        guard let lesen else { throw URLError(.notConnectedToInternet) }
        return try await lesen(["geraet": geraet, "weg": weg, "filter": filter])
    }

    func lade() async {
        let q = suche.trimmingCharacters(in: .whitespaces)
        do {
            let l = try MeetingLogik.daten([MeetingKopf].self, aus: try await rufe("meetings", q.isEmpty ? [:] : ["suche": q]))
            if q == suche.trimmingCharacters(in: .whitespaces) { liste = l; fehler = nil }
        } catch { fehler = "Meetings lassen sich gerade nicht laden. Die Verbindung zu Seneca fehlt." }
        geladen = true
        if let o = offen, let k = liste.first(where: { $0.id == o.id }), k.seneca != o.seneca || k.titel != o.titel { await oeffne(o.id) }
    }

    func oeffne(_ id: String) async {
        laedtOffen = offen?.id != id
        do { offen = try MeetingLogik.daten(MeetingVoll.self, aus: try await rufe("meeting", ["id": id])); fehler = nil }
        catch { fehler = "Dieses Meeting lässt sich gerade nicht laden." }
        laedtOffen = false
    }

    func zeige(_ v: MeetingVoll) { offen = v }

    private func sucheGeaendert() {
        suchTask?.cancel()
        suchTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            await self?.lade()
        }
    }
}
