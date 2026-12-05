import SwiftUI

func seitenPause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

@MainActor
final class SeitenBestand: ObservableObject {
    static let gemeinsam = SeitenBestand()
    static let vorsatz = "s:"
    private static let merk = "seneca.seiten.letzte"
    @Published private(set) var seiten: [SeiteInfo] = []
    @Published private(set) var angesehen: Set<String> = []
    @Published var wunsch: String?
    @Published var stoss = 0
    let speicher = SeiteSpeicher(ordner: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("seneca-seiten", isDirectory: true))
    private var bekannt: [String: (fassung: String, html: String)] = [:]
    #if DEBUG
    var probe: SeitenProbeQuelle?
    #endif

    init() {
        #if DEBUG
        if let p = SeitenProbeQuelle.ausUmgebung() { probe = p; setze([p.info]); return }
        #endif
        if let d = UserDefaults.standard.data(forKey: Self.merk), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let s = SeitenSicht.lesen(o) { setze(s.seiten) }
    }

    var geordnet: [SeiteInfo] { SeiteLogik.gruppen(seiten).flatMap(\.seiten) }

    func lade(_ store: SenecaStore) async {
        #if DEBUG
        if probe != nil { return }
        #endif
        guard !store.demo, store.isConnected else { return }
        let stand = bekannt.mapValues(\.fassung)
        guard let antwort = try? await store.rufe("seneca.stand", params: ["geraet": "iphone", "sicht": "seiten", "bekannt": stand]), let sicht = SeitenSicht.lesen(antwort) else { return }
        setze(sicht.seiten)
        var ohneHtml = antwort
        ohneHtml["seiten"] = (antwort["seiten"] as? [[String: Any]])?.map { $0.filter { $0.key != "html" } }
        if let d = try? JSONSerialization.data(withJSONObject: ohneHtml) { UserDefaults.standard.set(d, forKey: Self.merk) }
    }

    func setze(_ neu: [SeiteInfo]) {
        seiten = neu.map { i in
            var s = i
            if s.html == nil, let b = bekannt[s.id], b.fassung == s.fassung { s.html = b.html }
            if let h = s.html { bekannt[s.id] = (s.fassung, h) }
            return s
        }
    }

    func ansehen(_ id: String, store: SenecaStore) {
        guard !angesehen.contains(id) else { return }
        angesehen.insert(id)
        store.handle("anzeige.angesehen", ziel: id)
    }
}

@MainActor
final class SeitenQuelle: SeiteQuelle {
    let store: SenecaStore
    var sagen: (String) -> Void = { _ in }
    var oeffnen: (String) -> Void = { _ in }
    var gemacht: (String, String?) -> Void = { _, _ in }

    init(store: SenecaStore) { self.store = store }

    var verbunden: Bool { store.isConnected }

    func lese(weg: String, filter: [String: Any], seite: String?) async throws -> [String: Any] {
        try await store.rufe("seneca.lesen", params: SeiteLogik.lesenParameter(geraet: "iphone", weg: weg, filter: filter, seite: seite))
    }

    func tue(art: String, ziel: String?, wert: [String: Any]?, seite titel: String) -> Bool {
        guard store.isConnected else { return false }
        if art == "frage.antwort", let ziel, let wahl = wert?["wahl"] as? String { store.antworte(frage: ziel, wahl: wahl) }
        else { store.handle(art, ziel: ziel, wert: Self.json(wert)) }
        gemacht(SeiteLogik.meldung(art), ziel)
        return true
    }

    func sage(_ text: String, aus titel: String) { sagen("Aus der Seite „\(titel)“: \(text)") }
    func oeffne(_ ziel: String) { oeffnen(ziel) }

    func melde(_ art: String, seite: String, fassung: String, text: String) {
        store.handle(art, ziel: seite, wert: ["fassung": .text(fassung), "meldung": .text(text)])
    }

    static func json(_ o: [String: Any]?) -> [String: JSONWert] {
        guard let o, JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o), let w = try? JSONDecoder().decode(JSONWert.self, from: d), case .objekt(let m) = w else { return [:] }
        return m
    }
}

struct SeitenFenster: View {
    var m: Metrics
    var info: SeiteInfo
    var aktiv: Bool

    @EnvironmentObject private var store: SenecaStore
    @EnvironmentObject private var chat: ChatService
    @Environment(\.wege) private var wege
    @ObservedObject private var bestand = SeitenBestand.gemeinsam
    @StateObject private var host = SeiteHost(speicher: SeitenBestand.gemeinsam.speicher)
    @State private var quelle: SeiteQuelle?
    @State private var rueck: (satz: String, ziel: String?, id: UUID)?

    private var verbunden: Bool {
        #if DEBUG
        if let p = bestand.probe { return !p.offline }
        #endif
        return store.isConnected
    }

    private var getrennt: Date? {
        #if DEBUG
        if let p = bestand.probe { return p.getrenntSeit }
        #endif
        return store.getrenntSeit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
            ZStack {
                SeiteAnsicht(host: host)
                if case .fehler(let t) = host.zustand { Text(t).font(Sundartha.grotesk(15)).foregroundStyle(TafelFarbe.leise).padding(.horizontal, 32) }
                else if host.zustand == .laedt { Text("Lädt …").font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.aus) }
            }
        }
        .overlay(alignment: .bottom) {
            if let r = rueck {
                TafelRueck(satz: r.satz, dauer: 5) { if let z = r.ziel { store.handle("rueckgaengig", ziel: z) }; rueck = nil }
                    .id(r.id).padding(.bottom, m.safeBottom + 8).transition(.opacity)
            }
        }
        .allowsHitTesting(aktiv)
        .onAppear {
            let q: SeiteQuelle
            #if DEBUG
            q = bestand.probe ?? SeitenQuelle(store: store)
            #else
            q = SeitenQuelle(store: store)
            #endif
            if let s = q as? SeitenQuelle {
                s.sagen = { text in
                    wege.oeffne(.chat(mitarbeiter: info.von))
                    Task { _ = try? await chat.send(text, an: ChatTafelLogik.partner(info.von)) }
                }
                s.oeffnen = { ziel in
                    if ziel.hasPrefix("projekt") { wege.oeffne(.arbeit(.projekte)) } else if ziel.hasPrefix("gespraech") { wege.oeffne(.chat(mitarbeiter: info.von)) }
                }
                s.gemacht = { satz, ziel in
                    let id = UUID()
                    withAnimation(.easeOut(duration: 0.2)) { rueck = (satz, ziel, id) }
                    Task {
                        await seitenPause(5)
                        if rueck?.id == id { withAnimation(.easeOut(duration: 0.2)) { rueck = nil } }
                    }
                }
            }
            quelle = q
            host.quelle = q
            host.zeige(info)
        }
        .onChange(of: info) { _, neu in host.zeige(neu) }
        .onChange(of: store.stand?.revision) { _, _ in if aktiv { host.aenderung() } }
        .onChange(of: store.isConnected) { _, _ in if aktiv { host.aenderung() } }
        .onChange(of: bestand.stoss) { _, _ in if aktiv { host.aenderung() } }
        .onChange(of: aktiv) { _, da in if da { host.aenderung() } }
        .onDisappear { host.schliesse() }
        .accessibilityIdentifier("seite-fenster")
        #if DEBUG
        .task(id: aktiv) { if aktiv { await bestand.probe?.ablauf(host: host, bestand: bestand) } }
        #endif
    }

    private var kopf: some View {
        TimelineView(.periodic(from: .now, by: 20)) { t in
            let satz = SeiteLogik.hinweis(host.alter, jetzt: t.date.timeIntervalSince1970 * 1000, verbunden: verbunden, getrenntSeit: getrennt, grenzeS: AppRegel.wert("tafel_alt_min", 60) * 60)
            VStack(alignment: .leading, spacing: 4) {
                Text([info.von, satz].compactMap { $0 }.joined(separator: " · ")).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).lineLimit(1)
                    .accessibilityIdentifier("seite-alter")
                if let h = host.hinweis { Text(h).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.bernstein).lineLimit(2).accessibilityIdentifier("seite-hinweis") }
            }
        }
    }
}

struct SeitenChip: View {
    var titel: String
    var aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Text("Neu: \(titel) ›").font(Sundartha.grotesk(14, .medium)).foregroundStyle(TafelFarbe.himmel).lineLimit(1)
                .padding(.horizontal, 16).frame(minHeight: 44).background(Capsule().fill(TafelFarbe.himmel.opacity(0.14))).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityIdentifier("seiten-chip")
    }
}

#if DEBUG
@MainActor
final class SeitenProbeQuelle: SeiteQuelle {
    let ordner: String
    let info: SeiteInfo
    var offline = false
    var getrenntSeit: Date?
    var verbunden: Bool { !offline }
    var gelesen: [String] = []
    var getan: [String] = []

    init(ordner: String, id: String) {
        self.ordner = ordner
        let jetzt = Date().timeIntervalSince1970 * 1000
        let wer = ProcessInfo.processInfo.environment["SENECA_SEITEN_BESITZER"] ?? "produkt"
        info = SeiteInfo(id: id, titel: "Hermes-Umbau", besitzer: wer, von: wer.capitalized, frage: "Wie weit ist der Hermes-Umbau und was hält gerade?", geaendert: jetzt - 1_800_000, fassung: "e1",
                         html: try? String(contentsOfFile: ordner + "/seite.html", encoding: .utf8), neu: true)
    }

    static func ausUmgebung() -> SeitenProbeQuelle? {
        let env = ProcessInfo.processInfo.environment
        return env["SENECA_SEITEN_ECHT"].map { SeitenProbeQuelle(ordner: $0, id: env["SENECA_SEITE_ID"] ?? "echt") }
    }

    func lese(weg: String, filter: [String: Any], seite: String?) async throws -> [String: Any] {
        if offline { throw SenecaError.offline }
        gelesen.append("\(weg):\(seite ?? "ohne")")
        let datei = "\(ordner)/\(weg)" + ((filter["name"] as? String).map { "-" + $0 } ?? "") + ".json"
        guard let d = FileManager.default.contents(atPath: datei), var o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { throw SenecaError.message("Keine Probe-Daten für \(weg)") }
        if let v = ProcessInfo.processInfo.environment["SENECA_SEITEN_VERSATZ"].flatMap(Double.init) {
            o["frisch"] = ((o["frisch"] as? Double) ?? Date().timeIntervalSince1970 * 1000) - v * 1000
            o["alt_s"] = ((o["alt_s"] as? Double) ?? 0) + v
        }
        return o
    }

    func tue(art: String, ziel: String?, wert: [String: Any]?, seite: String) -> Bool { getan.append(art + ":" + (ziel ?? "")); return true }
    func sage(_ text: String, aus seite: String) {}
    func oeffne(_ ziel: String) {}
    func melde(_ art: String, seite: String, fassung: String, text: String) { getan.append("melde \(art): \(text)") }

    func ablauf(host: SeiteHost, bestand: SeitenBestand) async {
        let env = ProcessInfo.processInfo.environment
        func notiere(_ t: String) {
            guard let pfad = env["SENECA_SEITEN_LOG"] else { return }
            let alt = (try? String(contentsOfFile: pfad, encoding: .utf8)) ?? ""
            try? (alt + t + "\n").write(toFile: pfad, atomically: true, encoding: .utf8)
        }
        for _ in 0..<100 where host.zustand != .bereit { await seitenPause(0.1) }
        notiere("bereit: \(host.zustand == .bereit), Alter-Wege: \(host.alter.map(\.weg)), gelesen mit Seiten-Id: \(Set(gelesen).sorted())")
        await seitenPause(1)
        notiere("Etappen: \(await host.auswerten("document.querySelectorAll('#etappen li').length") ?? "-"), Breite: \(await host.auswerten("document.documentElement.clientWidth") ?? "-"), waagrecht scrollbar: \(await host.auswerten("document.documentElement.scrollWidth > document.documentElement.clientWidth") ?? "-")")
        if let js = env["SENECA_SEITEN_JS"] {
            await seitenPause(Double(env["SENECA_SEITEN_JS_NACH"] ?? "1") ?? 1)
            _ = await host.auswerten(js)
            notiere("JS ausgeführt, gemerkt: \(await host.auswerten("JSON.stringify(seneca.gemerkt)") ?? "-")")
        }
        if let n = env["SENECA_SEITEN_OFFLINE_NACH"].flatMap(Double.init) {
            await seitenPause(n)
            offline = true
            getrenntSeit = Date().addingTimeInterval(-780)
            bestand.stoss += 1
            await seitenPause(2)
            notiere("ohne Verbindung: Seite zeigt weiter \(host.zustand == .bereit), Satz: \(await host.auswerten("document.getElementById('satz').innerText") ?? "-")")
        }
    }
}
#endif
