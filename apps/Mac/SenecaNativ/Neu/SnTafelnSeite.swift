import SwiftUI

struct SnTafelnSeite: View {
    @ObservedObject var store: SenecaStore
    @State private var sicht: TafelSicht?

    private struct Anlass: Equatable { var revision: Int?; var verbunden: Bool }

    var body: some View {
        SnTafelnInhalt(sicht: sicht, verbunden: store.isConnected, getrenntSeit: store.getrenntSeit, angesehen: { store.handle("anzeige.angesehen", ziel: $0) }, store: store)
            .task(id: Anlass(revision: store.stand?.revision, verbunden: store.isConnected)) { await lade() }
    }

    private func lade() async {
        guard let antwort = try? await store.rufe("seneca.stand", params: ["geraet": "mac", "sicht": "tafel"]), let neu = TafelSicht.lesen(antwort) else { return }
        sicht = neu
    }
}

struct SnTafelnInhalt: View {
    var sicht: TafelSicht?
    var verbunden: Bool
    var getrenntSeit: Date?
    var angesehen: (String) -> Void
    var store: SenecaStore?
    @State private var eintraege = ProcessInfo.processInfo.environment["SENECA_TAFEL_EINTRAEGE"] == "1"
    @State private var gewaehlt: String?
    @State private var gemeldet: Set<String> = []
    @FocusState private var fokus: Bool

    private var tafeln: [TafelDaten] { sicht?.tafeln ?? [] }
    private var aktuell: TafelDaten? { tafeln.first { $0.id == gewaehlt } ?? tafeln.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if tafeln.count > 1 { titelzeile.padding(.top, 92).padding(.horizontal, 96) }
            ZStack {
                if let t = aktuell { tafel(t).id(t.id) } else { leer }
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
            ForEach(tafeln) { t in
                Button { wechsle(t.id) } label: {
                    Text(t.titel).font(Schrift.grotesk(TafelGroesse.klein)).foregroundStyle(t.id == aktuell?.id ? TafelFarbe.himmel : TafelFarbe.leise).lineLimit(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("tafel-titel-\(t.id)")
            }
            Spacer()
        }
    }

    private var leer: some View {
        Text("Noch keine Tafeln. Dein Trainer baut die Statistik, wenn du ihn darum bittest.").font(Schrift.grotesk(TafelGroesse.mittel)).foregroundStyle(TafelFarbe.leise)
            .frame(maxWidth: 560, alignment: .leading).padding(.horizontal, 96).padding(.top, 140).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tafel(_ t: TafelDaten) -> some View {
        let j = sicht?.jetzt ?? 0
        return ScrollViewReader { leser in ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                TafelZeichner(tafel: t, jetzt: j, hinweis: TafelLogik.hinweis(t, jetzt: j, verbunden: verbunden, getrenntSeit: getrenntSeit, grenzeS: TafelLogik.grenzeS()))
                if let store, case .reihen? = t.baustein {
                    Button { eintraege.toggle() } label: { Text(eintraege ? "Einträge schließen" : "Einträge ändern ›").font(Schrift.grotesk(TafelGroesse.klein)).foregroundStyle(TafelFarbe.leise).contentShape(Rectangle()) }
                        .buttonStyle(.plain).padding(.vertical, 28)
                    if eintraege { EintraegeListe(store: store, geraet: "mac").id("eintraege") }
                }
            }
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, 96).padding(.top, tafeln.count > 1 ? 56 : 120).padding(.bottom, 140)
                .frame(maxWidth: .infinity)
        }
        .onChange(of: eintraege) { _, an in if an { withAnimation(Kurve.sn(0.4)) { leser.scrollTo("eintraege", anchor: UnitPoint(x: 0.5, y: 0.3)) } } }
        .snRandAus(oben: 44, obenFrei: 28)
        }
        .transition(.opacity)
    }

    private func springe(_ schritt: Int) -> KeyPress.Result {
        guard tafeln.count > 1 else { return .ignored }
        let i = tafeln.firstIndex { $0.id == aktuell?.id } ?? 0
        wechsle(tafeln[min(max(i + schritt, 0), tafeln.count - 1)].id)
        return .handled
    }

    private func wechsle(_ id: String) {
        withAnimation(.easeOut(duration: 0.2)) { gewaehlt = id }
        if !gemeldet.contains(id) { gemeldet.insert(id); angesehen(id) }
    }
}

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

    static func ablauf(_ host: NSView, _ ordner: String, anzahl: Int) async {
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
        if let zahl = ProcessInfo.processInfo.environment["SENECA_TAFEL_KLICK"]?.split(separator: ",").compactMap({ Double($0) }), zahl.count == 2 {
            await SnBedienProbe.klick(host, CGPoint(x: zahl[0], y: zahl[1]))
            bild("0-statistik-zweite-zahl")
            return
        }
        for n in 1..<max(1, anzahl) { await taste(124, "\u{F703}"); bild("\(n)-tafel") }
        await taste(123, "\u{F702}"); bild("pfeil-links")
        for _ in 0..<anzahl { await taste(123, "\u{F702}") }
        bild("zurueck-bei-erster")
        ok("Pfeiltasten wechseln durch \(anzahl) Tafeln und zurück zur ersten", true)
        try? (p.joined(separator: "\n") + "\n").write(toFile: "\(ordner)/ablauf.txt", atomically: true, encoding: .utf8)
    }
}
