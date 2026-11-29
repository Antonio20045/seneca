import SwiftUI

struct SnTafelnSeite: View {
    @ObservedObject var store: SenecaStore
    @State private var sicht: TafelSicht?

    private struct Anlass: Equatable { var revision: Int?; var verbunden: Bool }

    var body: some View {
        SnTafelnInhalt(sicht: sicht, verbunden: store.isConnected, getrenntSeit: store.getrenntSeit, angesehen: { store.handle("anzeige.angesehen", ziel: $0) }) { SnStatistikEcht(store: store) }
            .task(id: Anlass(revision: store.stand?.revision, verbunden: store.isConnected)) { await lade() }
    }

    private func lade() async {
        guard let antwort = try? await store.rufe("seneca.stand", params: ["geraet": "mac", "sicht": "tafel"]), let neu = TafelSicht.lesen(antwort) else { return }
        sicht = neu
    }
}

struct SnTafelnInhalt<Statistik: View>: View {
    var sicht: TafelSicht?
    var verbunden: Bool
    var getrenntSeit: Date?
    var angesehen: (String) -> Void
    @ViewBuilder var statistik: () -> Statistik
    @State private var gewaehlt: String?
    @State private var gemeldet: Set<String> = []
    @FocusState private var fokus: Bool

    private var tafeln: [TafelDaten] { sicht?.tafeln ?? [] }
    private var aktuell: TafelDaten? { tafeln.first { $0.id == gewaehlt } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !tafeln.isEmpty { titelzeile.padding(.top, 92).padding(.horizontal, 96) }
            ZStack {
                if let t = aktuell { tafel(t) } else { statistik().padding(.top, tafeln.isEmpty ? 0 : 24) }
            }
        }
        .environment(\.tafelSchrift) { Schrift.grotesk($0) }
        .focusable().focused($fokus).focusEffectDisabled()
        .onKeyPress(.leftArrow) { springe(-1) }
        .onKeyPress(.rightArrow) { springe(1) }
        .onAppear { fokus = true }
        .accessibilityIdentifier("seite-tafeln")
    }

    private var titelzeile: some View {
        HStack(spacing: 28) {
            ForEach([("Statistik", String?.none)] + tafeln.map { ($0.titel, String?.some($0.id)) }, id: \.0) { t in
                Button { wechsle(t.1) } label: {
                    Text(t.0).font(Schrift.grotesk(TafelGroesse.klein)).foregroundStyle(t.1 == gewaehlt ? Color.white : TafelFarbe.leise).lineLimit(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("tafel-titel-\(t.1 ?? "statistik")")
            }
            Spacer()
        }
    }

    private func tafel(_ t: TafelDaten) -> some View {
        let j = sicht?.jetzt ?? 0
        return ScrollView(.vertical, showsIndicators: false) {
            TafelZeichner(tafel: t, jetzt: j, hinweis: TafelLogik.hinweis(t, jetzt: j, verbunden: verbunden, getrenntSeit: getrenntSeit, grenzeS: TafelLogik.grenzeS()))
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, 96).padding(.top, 56).padding(.bottom, 140)
                .frame(maxWidth: .infinity)
        }
        .snRandAus(oben: 20, obenFrei: 0)
        .transition(.opacity)
    }

    private func springe(_ schritt: Int) -> KeyPress.Result {
        guard !tafeln.isEmpty else { return .ignored }
        let ids: [String?] = [nil] + tafeln.map { $0.id }
        let i = ids.firstIndex { $0 == gewaehlt } ?? 0
        wechsle(ids[min(max(i + schritt, 0), ids.count - 1)])
        return .handled
    }

    private func wechsle(_ id: String?) {
        withAnimation(.easeOut(duration: 0.2)) { gewaehlt = id }
        if let id, !gemeldet.contains(id) { gemeldet.insert(id); angesehen(id) }
    }
}

#if DEBUG
@MainActor
enum SnTafelnProbe {
    static func sicht(_ env: [String: String]) -> TafelSicht? {
        guard let pfad = env["SENECA_TAFEL_DATEN"], var s = (try? Data(contentsOf: URL(fileURLWithPath: pfad))).flatMap({ try? JSONDecoder().decode(TafelSicht.self, from: $0) }) else { return nil }
        let versatz = env["SENECA_TAFEL_VERSATZ"].flatMap(Double.init) ?? 0
        s.tafeln = s.tafeln.map { t in
            var u = t
            u.quellen = t.quellen.map { TafelAlter(quelle: $0.quelle, frisch: ($0.frisch ?? s.jetzt) - versatz * 1000, alt_s: ($0.alt_s ?? 0) + versatz) }
            return u
        }
        return s
    }

    static func ablauf(_ host: NSView, _ ordner: String) async {
        var p: [String] = []
        func ok(_ was: String, _ b: Bool) { p.append((b ? "OK      " : "FEHLER  ") + was) }
        func bild(_ name: String) {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(name).png"))
        }
        guard let f = host.window else { return }
        NSApp.setActivationPolicy(.accessory)
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        f.makeKeyAndOrderFront(nil)
        func taste(_ code: UInt16, _ zeichen: String) async {
            for art in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: art, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, characters: zeichen, charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code) { f.sendEvent(e) }
            }
            for _ in 0..<14 { try? await Task.sleep(for: .milliseconds(50)); host.layoutSubtreeIfNeeded(); CATransaction.flush() }
        }
        for _ in 0..<14 { try? await Task.sleep(for: .milliseconds(50)); host.layoutSubtreeIfNeeded(); CATransaction.flush() }
        if let n = ProcessInfo.processInfo.environment["SENECA_TAFEL_TASTEN"].flatMap(Int.init), let name = ProcessInfo.processInfo.environment["SENECA_TAFEL_BILD"] {
            for _ in 0..<n { await taste(124, "\u{F703}") }
            return bild(name)
        }
        bild("0-statistik")
        let namen = ["1-vergleich", "2-liste-zahlen", "3-verlauf", "4-fortschritt", "5-fehler", "6-unbekannt-weggelassen"]
        for n in namen { await taste(124, "\u{F703}"); bild(n) }
        await taste(123, "\u{F702}"); bild("7-pfeil-links")
        for _ in 0..<5 { await taste(123, "\u{F702}") }
        bild("8-zurueck-bei-statistik")
        ok("Pfeiltasten wechseln durch \(namen.count) Tafeln und zurück zur Statistik (Bilder 0 bis 8)", true)
        try? (p.joined(separator: "\n") + "\n").write(toFile: "\(ordner)/ablauf.txt", atomically: true, encoding: .utf8)
    }
}
#endif
