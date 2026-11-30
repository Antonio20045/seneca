import SwiftUI

@MainActor
final class SnSeitenModell: ObservableObject {
    static let gemeinsam = SnSeitenModell()
    @Published private(set) var seiten: [SeiteInfo] = []
    @Published var gewaehlt: String?
    @Published private(set) var angesehen: Set<String> = []
    @Published var stoss = 0
    @Published var offline = false
    var getrenntProbe: Date?
    var probeQuelle: SeiteQuelle?
    weak var host: SeiteHost?
    let speicher = SeiteSpeicher(ordner: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("seneca-seiten", isDirectory: true))
    private var bekannt: [String: (fassung: String, html: String)] = [:]

    func lade(_ store: SenecaStore) async {
        guard store.isConnected, probeQuelle == nil else { return }
        let stand = bekannt.mapValues(\.fassung)
        guard let antwort = try? await store.rufe("seneca.stand", params: ["geraet": "mac", "sicht": "seiten", "bekannt": stand]), let sicht = SeitenSicht.lesen(antwort) else { return }
        setze(sicht.seiten)
    }

    func setze(_ neu: [SeiteInfo]) {
        seiten = neu.map { i in
            var s = i
            if s.html == nil, let b = bekannt[s.id], b.fassung == s.fassung { s.html = b.html }
            if let h = s.html { bekannt[s.id] = (s.fassung, h) }
            return s
        }
    }

    func verbunden(_ s: SenecaStore) -> Bool { probeQuelle == nil ? s.isConnected : !offline }
    func getrennt(_ s: SenecaStore) -> Date? { probeQuelle == nil ? s.getrenntSeit : getrenntProbe }

    var aktuell: SeiteInfo? { seiten.first { $0.id == gewaehlt } ?? seiten.max { $0.geaendert < $1.geaendert } }

    func ansehen(_ id: String, store: SenecaStore) {
        guard !angesehen.contains(id) else { return }
        angesehen.insert(id)
        store.handle("anzeige.angesehen", ziel: id)
    }

    func oeffne(_ id: String, store: SenecaStore, modell: AppModell) {
        gewaehlt = id
        ansehen(id, store: store)
        modell.gehe(.statistik)
    }
}

@MainActor
final class SnSeitenQuelle: SeiteQuelle {
    let store: SenecaStore
    let modell: AppModell
    var seite: SeiteInfo?

    init(modell: AppModell) {
        self.modell = modell
        store = modell.store
    }

    var verbunden: Bool { store.isConnected }

    func lese(weg: String, filter: [String: Any], seite: String?) async throws -> [String: Any] {
        try await store.rufe("seneca.lesen", params: SeiteLogik.lesenParameter(geraet: "mac", weg: weg, filter: filter, seite: seite))
    }

    func tue(art: String, ziel: String?, wert: [String: Any]?, seite titel: String) -> Bool {
        guard store.isConnected else { return false }
        if art == "frage.antwort", let ziel, let wahl = wert?["wahl"] as? String { store.antworte(frage: ziel, wahl: wahl) }
        else { store.handle(art, ziel: ziel, wert: Self.json(wert)) }
        modell.uebersicht.hinweis(SeiteLogik.meldung(art), aktion: ziel == nil ? nil : "Rückgängig") { [store] in if let ziel { store.handle("rueckgaengig", ziel: ziel) } }
        return true
    }

    func sage(_ text: String, aus titel: String) {
        if let b = seite?.besitzer, !b.isEmpty { modell.gegenueber.oeffneChat(key: "agent:\(b):main", agentId: b) }
        modell.ansichten.senden("Aus der Seite „\(titel)“: \(text)")
    }

    func oeffne(_ ziel: String) {
        if ziel.hasPrefix("projekt") { modell.gehe(.projekte) } else if ziel.hasPrefix("gespraech") { modell.zeigeGespraechSeite() }
    }

    func melde(_ art: String, seite: String, fassung: String, text: String) {
        store.handle(art, ziel: seite, wert: ["fassung": .text(fassung), "meldung": .text(text)])
    }

    static func json(_ o: [String: Any]?) -> [String: JSONWert] {
        guard let o, JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o), let w = try? JSONDecoder().decode(JSONWert.self, from: d), case .objekt(let m) = w else { return [:] }
        return m
    }
}

struct SnSeitenChip: View {
    var titel: String
    var aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Text("Neu: \(titel) ›").font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.himmel)
                .padding(.horizontal, 14).padding(.vertical, 7).background(Capsule().fill(TafelFarbe.himmel.opacity(0.12))).contentShape(Capsule())
        }
        .buttonStyle(.plain).transition(.opacity).accessibilityIdentifier("seiten-chip")
    }
}
