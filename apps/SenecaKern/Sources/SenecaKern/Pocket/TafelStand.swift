import Foundation

/// Die Stand-Übersicht in der Form einer Tafel (Baustein „liste“, Quelle „stand“), damit das iPhone sie mit demselben Zeichner zeigt.
/// Gerechnet hat sie der Server (`uebersicht` im Stand); hier wird nur sortiert und benannt.
enum TafelStand {
    static let kennung = "stand"
    static let grenze = 12

    static func tafel(_ s: SenecaStand) -> TafelDaten? {
        let team = s.team ?? [], u = s.uebersicht
        let name: (String) -> String = { i in team.first { $0.id == i }?.name ?? i }
        var z: [[String: Any]] = []
        func zeile(_ id: String, _ zeichen: String, _ wer: String, _ titel: String, _ grund: String?, _ seit: Double?) {
            var e: [String: Any] = ["id": id, "titel": titel, "wer": wer, "zeichen": zeichen]
            if let grund, !grund.isEmpty { e["grund"] = grund }
            if let seit { e["seit"] = seit }
            z.append(e)
        }
        var dich = s.offeneFragen.map { ("f\($0.id)", $0.von ?? "Seneca", $0.text, $0.kontext?.worum ?? $0.grund, $0.seit) }
        dich += (u?.dich ?? []).map { ("d\($0.id)", name($0.wer), $0.titel, $0.grund, $0.seit) }
        for e in dich { zeile(e.0, "dich", e.1, e.2, e.3, e.4) }
        for e in u?.haelt ?? [] { zeile("h\(e.id)", "haelt", name(e.wer), e.titel, e.grund, e.seit) }
        let bahnen = u?.bahnen ?? []
        for b in bahnen where b.zustand == "halt" || b.zustand == "vergessen" { zeile("b\(b.issue)", "haelt", "Hermes", b.titel ?? "Paket \(b.issue)", b.grund, b.seit) }
        let arbeitet = team.filter { $0.zustand == "arbeitet" }
        for m in arbeitet { zeile("l\(m.auftrag_id ?? m.name)", "laeuft", m.name, m.titel ?? m.satz ?? "arbeitet", nil, m.seit) }
        for b in bahnen where b.zustand == "laeuft" && b.phase != "wartet-pr" { zeile("bl\(b.issue)", "laeuft", "Hermes", b.titel ?? "Paket \(b.issue)", nil, b.seit) }
        for e in u?.naechstes ?? [] { zeile("n\(e.id)", "naechstes", name(e.wer), e.titel, e.nach.map { "nach „\($0)“" }, nil) }
        for b in bahnen where b.zustand == "wartet" || (b.zustand == "laeuft" && b.phase == "wartet-pr") { zeile("bn\(b.issue)", "naechstes", "Hermes", b.titel ?? "Paket \(b.issue)", nil, nil) }
        for e in s.heute_erledigt ?? [] { zeile("e\(e.id)", "fertig", e.wer ?? "", e.titel, nil, e.um) }
        for b in bahnen where b.zustand == "fertig" && b.seit >= (s.tag_beginn ?? 0) { zeile("bf\(b.issue)", "fertig", "Hermes", b.titel ?? "Paket \(b.issue)", nil, b.seit) }

        func anzahl(_ zeichen: String) -> Int { z.filter { ($0["zeichen"] as? String) == zeichen }.count }
        let nDich = anzahl("dich"), nHaelt = anzahl("haelt"), nLaeuft = anzahl("laeuft"), nFertig = anzahl("fertig")
        let satz = [nLaeuft > 0 ? "\(nLaeuft) arbeiten" : nil, nHaelt > 0 ? (nHaelt == 1 ? "1 hält" : "\(nHaelt) halten") : nil,
                    nDich > 0 ? (nDich == 1 ? "1 wartet auf dich" : "\(nDich) warten auf dich") : nil].compactMap { $0 }.joined(separator: ", ")
        let alter: [String: Any] = ["quelle": "stand", "frisch": s.jetzt, "alt_s": 0]
        func zahl(_ titel: String, _ wert: Int) -> [String: Any] { alter.merging(["titel": titel, "wert": wert]) { a, _ in a } }
        let roh: [String: Any] = [
            "id": kennung, "titel": "Stand", "von": "Seneca", "frisch": s.jetzt, "alt_s": 0,
            "satz": satz.isEmpty ? "Gerade ist nichts offen." : TafelLogik.ruhig(satz.prefix(1).uppercased() + satz.dropFirst()),
            "zahlen": [zahl("Wartet auf dich", nDich), zahl("Hält", nHaelt), zahl("Fertig heute", nFertig)],
            "baustein": alter.merging(["art": "liste", "zeilen": Array(z.prefix(grenze)), "mehr": max(0, z.count - grenze)]) { a, _ in a },
        ]
        guard JSONSerialization.isValidJSONObject(roh), let d = try? JSONSerialization.data(withJSONObject: roh) else { return nil }
        return try? JSONDecoder().decode(TafelDaten.self, from: d)
    }
}
