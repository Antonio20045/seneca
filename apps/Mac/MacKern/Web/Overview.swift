import Foundation

typealias OvRufe = (_ fn: String, _ params: [String: Any], _ timeout: Double) async throws -> [String: Any]

struct OvToast: Identifiable, Equatable {
    let id: UUID
    var text: String
    var aktion: String?
    var dauer: Double
    static func == (a: OvToast, b: OvToast) -> Bool { a.id == b.id && a.text == b.text && a.aktion == b.aktion }
}

@MainActor
final class OverviewStore: ObservableObject {
    nonisolated static let takt: Double = 60

    @Published private(set) var daten = OvDaten()
    @Published private(set) var jetzt: Double
    @Published private(set) var toasts: [OvToast] = []


    private var rufe: OvRufe
    private var verbunden: () -> Bool
    private let uhr: () -> Double
    private var aktionen: [UUID: () async -> Void] = [:]
    private var tickTask: Task<Void, Never>?
    private var ticks = 0
    private var verpasstSeit: Date?
    private var letzteSitzungen = Date.distantPast
    private var ereignisWartet = false
    var fensterSichtbar: @MainActor () -> Bool = { true }
    var toastDauer: Double = 5

    init(rufe: @escaping OvRufe = { _, _, _ in throw SenecaError.offline }, verbunden: @escaping () -> Bool = { true },
         uhr: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 }) {
        self.rufe = rufe
        self.verbunden = verbunden
        self.uhr = uhr
        self.jetzt = uhr()
    }

    func verdrahte(rufe: @escaping OvRufe, verbunden: @escaping () -> Bool) {
        self.rufe = rufe
        self.verbunden = verbunden
    }


    func uhrAnstossen() { jetzt = uhr() }

    private func stelleUhr() {
        let n = uhr()
        if abs(n - jetzt) >= 60_000 { jetzt = n }
    }

    private func setze(_ d: OvDaten) {
        if d != daten { daten = d }
    }

    private func lies(_ fn: String, _ p: [String: Any] = [:]) async -> [String: Any]? {
        return try? await rufe(fn, p, 20)
    }

    func aktualisiere() async {
        guard verbunden() else { return }
        async let cron = lies("cron.list")
        async let ag = lies("agents.list")
        let c = await cron, a = await ag
        stelleUhr()
        var d = daten
        if let c { d.jobs = (c["jobs"] as? [[String: Any]] ?? []).compactMap(OvAuftrag.init(json:)) }
        if let a {
            d.agents = (a["agents"] as? [[String: Any]] ?? []).compactMap(OvAgent.init(json:))
            d.defaultAgent = a["defaultId"] as? String ?? Hauptagent.id
        }
        d.geladen = true
        setze(d)
    }

    func starteAuftrag(_ id: String) async throws {
        _ = try await rufe("cron.run", ["id": id, "mode": "force"], 30)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            await self?.aktualisiere()
        }
    }

    func passeSitzungAn(_ key: String, _ aendere: (inout OvSitzung) -> Void) {
        guard let i = daten.rows.firstIndex(where: { $0.key == key }) else { return }
        var z = daten.rows[i]
        aendere(&z)
        daten.rows[i] = z
    }

    /// Komplette Liste: nur beim Start, nach eigenen Handlungen und nach langer Pause.
    func aktualisiereSitzungen() async {
        guard verbunden(), let r = await lies("sessions.list", ["limit": 200, "configuredAgentsOnly": true, "includeDerivedTitles": true]) else { return }
        var d = daten
        d.rows = (r["sessions"] as? [[String: Any]] ?? []).compactMap(OvSitzung.init(json:))
        if let v = r["defaults"] as? [String: Any] { d.sitzungsStandard = OvSitzungsStandard(json: v) }
        setze(d)
        letzteSitzungen = Date()
        stelleUhr()
    }

    /// Nur Sitzungen, die in den letzten Minuten etwas getan haben (ca. 2 bis 25 KB statt 455 KB), werden eingemischt.
    func aktualisiereAenderungen(minuten: Int) async {
        guard verbunden() else { return }
        guard daten.geladen, !daten.rows.isEmpty else { await aktualisiereSitzungen(); return }
        guard let r = await lies("sessions.list", ["limit": 200, "configuredAgentsOnly": true, "includeDerivedTitles": true, "activeMinutes": max(1, minuten)]) else { return }
        let neu = (r["sessions"] as? [[String: Any]] ?? []).compactMap(OvSitzung.init(json:))
        letzteSitzungen = Date()
        guard !neu.isEmpty else { return }
        let keys = Set(neu.map(\.key))
        var d = daten
        d.rows = neu + d.rows.filter { !keys.contains($0.key) }
        setze(d)
    }

    /// Meldung des Servers „Sitzungen geändert“: höchstens alle 20 s eine kleine Abfrage, nur bei sichtbarem Fenster.
    func sitzungenGeaendert() {
        guard fensterSichtbar() else { return }
        if ereignisWartet { return }
        ereignisWartet = true
        let warte = max(0.5, 20 - Date().timeIntervalSince(letzteSitzungen))
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(warte * 1_000_000_000))
            guard let self else { return }
            self.ereignisWartet = false
            if self.fensterSichtbar() { await self.aktualisiereAenderungen(minuten: 2) }
        }
    }

    func starte() async {
        guard verbunden() else { return }
        _ = await lies("sessions.subscribe")
        await aktualisiere()
        await aktualisiereSitzungen()
    }

    /// Ein einziger Takt pro Minute, nur bei sichtbarem Fenster. Nach einer Pause wird nur das Verpasste nachgeholt.
    func takteEinmal() async {
        ticks += 1
        stelleUhr()
        guard verbunden() else { return }
        guard fensterSichtbar() else { if verpasstSeit == nil { verpasstSeit = Date() }; return }
        if let seit = verpasstSeit {
            verpasstSeit = nil
            let min = Int(Date().timeIntervalSince(seit) / 60) + 2
            await aktualisiere()
            if min > 25 { await aktualisiereSitzungen() } else { await aktualisiereAenderungen(minuten: min) }
            return
        }
        if ticks % 2 == 0 { await aktualisiere() }
        await aktualisiereAenderungen(minuten: 3)
    }

    func startTakt(sekunden: Double = OverviewStore.takt) {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(sekunden * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                await self.takteEinmal()
            }
        }
    }

    func stopTakt() { tickTask?.cancel(); tickTask = nil }

    static func fehlertext(_ e: Error) -> String { (e as? LocalizedError)?.errorDescription ?? e.localizedDescription }

    @discardableResult
    func hinweis(_ text: String, aktion: String? = nil, dauer: Double? = nil, tu: (() async -> Void)? = nil) -> UUID {
        let t = OvToast(id: UUID(), text: text, aktion: aktion, dauer: dauer ?? toastDauer)
        toasts.append(t)
        if let tu { aktionen[t.id] = tu }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(t.dauer * 1_000_000_000))
            self?.schliesse(t.id)
        }
        return t.id
    }

    func schliesse(_ id: UUID) {
        toasts.removeAll { $0.id == id }
        aktionen[id] = nil
    }

    func fuehreAus(_ id: UUID) async {
        guard let tu = aktionen[id] else { return }
        schliesse(id)
        await tu()
    }
}
