import Combine
import SwiftUI

@MainActor
final class StatistikModel: ObservableObject {
    @Published private(set) var daten: SenecaStatistik?
    @Published private(set) var laufDaten: LaufDaten?
    private var serverLaufDaten: LaufDaten?
    private var beobachter: Any?

    init() {
        beobachter = LaufAufnahme.shared.$speicherStand.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.lokaleDazu() } }
    }

    private func lokaleDazu() {
        guard var d = serverLaufDaten, d.kennzahlen != nil else { laufDaten = serverLaufDaten; return }
        let liste = d.kennzahlen?.lauf.liste ?? []
        d.kennzahlen?.lauf.liste = LokaleLaeufe.zeilen(server: liste)
        laufDaten = d
    }
    @Published private(set) var einzel: (lauf: SenecaStatistik.Lauf, spur: LaufDaten.Spur?)?

    func laden(store: SenecaStore) async {
        if store.demo {
            daten = Self.beispiel("Beispiel-Statistik")
            serverLaufDaten = Self.beispiel("Beispiel-Laufen")
            lokaleDazu()
            return
        }
        guard let roh = await Self.stand(store, [:]) else { return }
        daten = try? JSONDecoder().decode(SenecaStatistik.self, from: roh)
        serverLaufDaten = try? JSONDecoder().decode(LaufDaten.self, from: roh)
        lokaleDazu()
    }

    func lauf(id: String, store: SenecaStore) async {
        if let lokal = LokaleLaeufe.einzel(id: id), serverLaufDaten?.kennzahlen?.lauf.liste?.contains(where: { $0.id == id }) != true {
            einzel = lokal
            return
        }
        if store.demo {
            struct Beispiel: Decodable { var lauf: SenecaStatistik.Lauf }
            guard let b: Beispiel = Self.beispiel("Beispiel-Laufen"), let d: LaufDaten = Self.beispiel("Beispiel-Laufen") else { return }
            var l = b.lauf
            l.id = id
            einzel = (l, d.lauf?.spur)
            return
        }
        guard let roh = await Self.stand(store, ["lauf": id]), let s = try? JSONDecoder().decode(SenecaStatistik.self, from: roh), let l = s.lauf else { return }
        einzel = (l, (try? JSONDecoder().decode(LaufDaten.self, from: roh))?.lauf?.spur)
    }

    private static func stand(_ store: SenecaStore, _ mehr: [String: String]) async -> Data? {
        guard let j = try? await store.rufe("seneca.stand", params: ["geraet": "iphone", "sicht": "statistik"].merging(mehr) { a, _ in a }) else { return nil }
        return try? JSONSerialization.data(withJSONObject: j)
    }

    private static func beispiel<T: Decodable>(_ name: String) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"), let roh = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: roh)
    }
}
