import SwiftUI

enum SnEntscheidenLogik {
    static func sortiert(_ f: [SenecaStand.Frage]) -> [SenecaStand.Frage] {
        f.enumerated().sorted { a, b in
            let x = !(a.element.haengt ?? []).isEmpty, y = !(b.element.haengt ?? []).isEmpty
            if x != y { return x }
            let fa = a.element.frist ?? .infinity, fb = b.element.frist ?? .infinity
            if fa != fb { return fa < fb }
            return a.offset < b.offset
        }.map(\.element)
    }

    struct Antwort: Identifiable { var wert: String; var titel: String; var folge: String?; var id: String { wert } }

    static func antworten(_ f: SenecaStand.Frage) -> [Antwort] {
        (f.optionen ?? []).compactMap { o in
            guard let w = o.wert ?? o.text, w != "spaeter" else { return nil }
            return Antwort(wert: w, titel: GL.ohneNummern(o.knopf ?? o.titel ?? o.text ?? w), folge: o.folge.map(GL.ohneNummern))
        }.prefix(4).map { $0 }
    }

    static func grund(_ f: SenecaStand.Frage) -> String? {
        (f.grund ?? f.kontext?.worum ?? f.lage).map { GL.ersterSatz($0) }
    }
}

struct SnEntscheiden: View {
    var stand: SenecaStand
    var start: String?
    var zurueckName = "Heute"
    var zurueck: () -> Void
    var antworte: (String, String, String?) -> Void
    var nimmZurueck: (String) -> Void

    private struct Quittung { var frage: SenecaStand.Frage; var text: String; var um: Date; var spaeter: Bool }
    private enum Fokus { case seite, feld }

    @State private var aktuell: String?
    @State private var wahl: [String: String] = [:]
    @State private var mehr = false
    @State private var eigen = ""
    @State private var quittung: Quittung?
    @State private var gesendet: Set<String> = []
    @FocusState private var fokus: Fokus?

    private var offen: [SenecaStand.Frage] { SnEntscheidenLogik.sortiert(stand.offeneFragen).filter { !gesendet.contains($0.id) } }
    private var jetzt: SenecaStand.Frage? { offen.first { $0.id == aktuell } ?? offen.first }
    private let frist = 5.0

    init(stand: SenecaStand, start: String? = nil, zurueckName: String = "Heute", zurueck: @escaping () -> Void,
         antworte: @escaping (String, String, String?) -> Void, nimmZurueck: @escaping (String) -> Void) {
        self.stand = stand; self.start = start; self.zurueckName = zurueckName
        self.zurueck = zurueck; self.antworte = antworte; self.nimmZurueck = nimmZurueck
        _aktuell = State(initialValue: start)
    }

    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Button { zurueck() } label: { Text("← \(zurueckName)").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise) }
                        .buttonStyle(.plain).snProbeOrt("entscheiden-zurueck").accessibilityIdentifier("entscheiden-zurueck")
                    if let q = quittung { quittungsZeile(q).padding(.top, 28) }
                    if let f = jetzt {
                        frage(f).padding(.top, quittung == nil ? 44 : 32)
                        if let rest = Anzeige.weitereFragen(offen.count - 1) { weitere(f, rest).padding(.top, 64) }
                    } else {
                        Text("Nichts wartet auf dich.").font(Schrift.serif(40)).foregroundStyle(.white).padding(.top, 44).accessibilityIdentifier("entscheiden-leer")
                    }
                }
                .frame(width: min(780, g.size.width - 64), alignment: .leading)
                .padding(.top, 104).padding(.bottom, 140)
                .frame(width: g.size.width)
            }
            .snRandAus()
            .id(jetzt?.id)
        }
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.22, 0), (0.09, 0.14), (0, 0.30)]))
        .foregroundStyle(TafelFarbe.text)
        .focusable().focusEffectDisabled().focused($fokus, equals: .seite)
        .onKeyPress(phases: .down) { taste($0) }
        .onAppear { fokus = .seite }
        .onChange(of: jetzt?.id) { _, _ in mehr = false; eigen = ""; fokus = .seite }
        .onChange(of: start) { _, neu in if neu != nil { aktuell = neu } }
        #if DEBUG
        .onChange(of: jetzt?.id, initial: true) { _, _ in SnEntscheidenSpur.aktuell = jetzt.map { "\($0.id)|\($0.text)" } ?? "" }
        .onChange(of: mehr, initial: true) { _, m in SnEntscheidenSpur.mehr = m }
        .onChange(of: quittung?.um, initial: true) { _, q in SnEntscheidenSpur.quittung = q != nil }
        #endif
        .accessibilityIdentifier("seite-entscheiden")
    }

    private func frage(_ f: SenecaStand.Frage) -> some View {
        let a = SnEntscheidenLogik.antworten(f)
        let an = wahl[f.id] ?? f.empfehlung ?? a.first?.wert
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(TafelFarbe.bernstein).frame(width: 8, height: 8)
                Text(f.von.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Seneca").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit)
                if let fr = f.frist { Text("· " + HeuteTafelLogik.frist(fr, jetzt: stand.jetzt)).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise) }
            }
            Text(klar: f.text).font(Schrift.serif(40)).lineHeight(.exact(points: 46)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 14).accessibilityIdentifier("entscheiden-frage")
            if let g = SnEntscheidenLogik.grund(f) {
                Text(klar: g).font(Schrift.grotesk(15)).lineHeight(.exact(points: 23)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }
            HStack(spacing: 18) {
                Button(mehr ? "Weniger" : "Mehr verstehen") { withAnimation(Kurve.sn(0.25)) { mehr.toggle() }; fokus = .seite }
                    .buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel).snProbeOrt("entscheiden-mehr").accessibilityIdentifier("entscheiden-mehr")
                Button("Später") { sende(f, "spaeter", titel: "Später", text: nil) }.buttonStyle(.plain).foregroundStyle(TafelFarbe.leise).snProbeOrt("entscheiden-spaeter")
            }
            .font(Schrift.grotesk(14)).padding(.top, 10)
            if mehr { verlauf(f).padding(.top, 18).transition(.opacity) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(a.enumerated()), id: \.element.id) { i, o in
                    let gewaehlt = o.wert == an
                    Button { wahl[f.id] = o.wert; fokus = .seite } label: {
                        HStack(alignment: .top, spacing: 14) {
                            Circle().strokeBorder(gewaehlt ? TafelFarbe.himmel : Color.white.opacity(0.3), lineWidth: 1.5).frame(width: 16, height: 16)
                                .overlay { if gewaehlt { Circle().fill(TafelFarbe.himmel).padding(4) } }.padding(.top, 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(o.titel).font(Schrift.grotesk(20, .medium)).foregroundStyle(gewaehlt ? Color.white : TafelFarbe.zweit)
                                if let fo = o.folge { Text(klar: fo).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 9).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .snProbeOrt("entscheiden-antwort-\(i)").accessibilityIdentifier("entscheiden-antwort-\(i)")
                }
            }
            .padding(.top, 30)
            eigenes(f).padding(.top, 34)
        }
    }

    private func verlauf(_ f: SenecaStand.Frage) -> some View {
        var z: [(String, String)] = (f.davor ?? []).suffix(3).map { (GL.wann($0.um ?? 0, stand), GL.ersterSatz($0.satz ?? "")) }
        if z.count < 3, let h = f.haengt?.first { z.append((GL.wann(h.um, stand), GL.ersterSatz(h.text))) }
        if z.count < 3, let w = f.kontext?.wenn_nicht { z.append(("Sonst", GL.ersterSatz(w))) }
        return Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
            ForEach(Array(z.prefix(3).enumerated()), id: \.offset) { _, e in
                GridRow {
                    Text(e.0).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise).frame(width: 64, alignment: .leading).padding(.top, 2)
                    Text(klar: e.1).font(Schrift.grotesk(14)).lineHeight(.exact(points: 21)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier("entscheiden-verlauf")
    }

    private func eigenes(_ f: SenecaStand.Frage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                TextField("Oder in eigenen Worten …", text: $eigen, axis: .vertical)
                    .textFieldStyle(.plain).font(Schrift.grotesk(17)).lineLimit(1...4)
                    .focused($fokus, equals: .feld)
                    .onSubmit { sendeEigen(f) }
                    .onKeyPress(.escape) { eigen = ""; fokus = .seite; return .handled }
                    .snProbeOrt("entscheiden-eigen").accessibilityIdentifier("entscheiden-eigen")
                if !eigen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Senden ↩") { sendeEigen(f) }.buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel).fixedSize()
                }
            }
            Rectangle().fill(fokus == .feld ? TafelFarbe.himmel.opacity(0.6) : Color.white.opacity(0.22)).frame(height: 1)
        }
    }

    private func weitere(_ f: SenecaStand.Frage, _ kopf: String) -> some View {
        let rest = offen.filter { $0.id != f.id }
        return VStack(alignment: .leading, spacing: 0) {
            Text(kopf).font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.zweit)
                .padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Color.white.opacity(0.07).frame(height: 1) }
                .accessibilityIdentifier("entscheiden-weitere-kopf")
            ForEach(Array(rest.enumerated()), id: \.element.id) { i, r in
                Button { aktuell = r.id } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 22) {
                        Text(r.von.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Seneca").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit).frame(width: 90, alignment: .leading)
                        Text(klar: GL.ohneNummern(r.text)).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.text).lineLimit(2)
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        Text("›").font(Schrift.grotesk(17)).foregroundStyle(TafelFarbe.leise)
                    }
                    .padding(.vertical, 12).contentShape(Rectangle())
                    .overlay(alignment: .bottom) { Color.white.opacity(0.07).frame(height: 1) }
                }
                .buttonStyle(.plain).snProbeOrt("entscheiden-weitere-\(i)").accessibilityIdentifier("entscheiden-weitere-\(i)")
            }
        }
    }

    private func quittungsZeile(_ q: Quittung) -> some View {
        TimelineView(.periodic(from: q.um, by: 0.1)) { t in
            let rest = max(0, frist - t.date.timeIntervalSince(q.um))
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(TafelFarbe.gruen)
                    Text(q.spaeter ? "Kommt später wieder" : "Gesendet: \(q.text)").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit).lineLimit(1)
                    Button("Zurücknehmen") { zuruecknehmen(q) }.buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel)
                        .snProbeOrt("entscheiden-zuruecknehmen").accessibilityIdentifier("entscheiden-zuruecknehmen")
                }
                GeometryReader { g in
                    Capsule().fill(Color.white.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(TafelFarbe.zweit).frame(width: g.size.width * rest / frist) }
                }
                .frame(width: 220, height: 2)
            }
        }
        .accessibilityIdentifier("entscheiden-quittung")
    }

    private func taste(_ p: KeyPress) -> KeyPress.Result {
        if fokus == .feld { return .ignored }
        switch p.key {
        case .escape:
            if mehr { withAnimation(Kurve.sn(0.25)) { mehr = false }; return .handled }
            zurueck(); return .handled
        case .return:
            guard let f = jetzt else { return .ignored }
            let a = SnEntscheidenLogik.antworten(f)
            if let w = wahl[f.id] ?? f.empfehlung ?? a.first?.wert, let o = a.first(where: { $0.wert == w }) { sende(f, o.wert, titel: o.titel, text: nil) }
            return .handled
        case .rightArrow, .tab:
            let r = offen; if let f = jetzt, let i = r.firstIndex(where: { $0.id == f.id }), r.count > 1 { aktuell = r[(i + 1) % r.count].id }
            return .handled
        case .leftArrow:
            let r = offen; if let f = jetzt, let i = r.firstIndex(where: { $0.id == f.id }), r.count > 1 { aktuell = r[(i + r.count - 1) % r.count].id }
            return .handled
        case .downArrow, .upArrow:
            guard let f = jetzt else { return .ignored }
            let a = SnEntscheidenLogik.antworten(f); let an = wahl[f.id] ?? f.empfehlung ?? a.first?.wert
            if let i = a.firstIndex(where: { $0.wert == an }), !a.isEmpty { wahl[f.id] = a[(i + (p.key == .downArrow ? 1 : a.count - 1)) % a.count].wert }
            return .handled
        default:
            if let f = jetzt, let n = Int(p.characters), n >= 1 {
                let a = SnEntscheidenLogik.antworten(f)
                if n <= a.count { sende(f, a[n - 1].wert, titel: a[n - 1].titel, text: nil); return .handled }
            }
            if p.characters == "z", let q = quittung { zuruecknehmen(q); return .handled }
            return .ignored
        }
    }

    private func sendeEigen(_ f: SenecaStand.Frage) {
        let t = eigen.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        eigen = ""
        sende(f, "anders", titel: t, text: t)
    }

    private func sende(_ f: SenecaStand.Frage, _ w: String, titel: String, text: String?) {
        antworte(f.id, w, text)
        gesendet.insert(f.id)
        let q = Quittung(frage: f, text: titel, um: Date(), spaeter: w == "spaeter")
        withAnimation(Kurve.sn(0.25)) { quittung = q; aktuell = nil; mehr = false }
        fokus = .seite
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(frist))
            if quittung?.frage.id == f.id, quittung?.um == q.um { withAnimation(Kurve.sn(0.25)) { quittung = nil } }
            try? await Task.sleep(for: .seconds(4))
            gesendet.remove(f.id)
        }
    }

    private func zuruecknehmen(_ q: Quittung) {
        nimmZurueck(q.frage.id)
        gesendet.remove(q.frage.id)
        withAnimation(Kurve.sn(0.25)) { quittung = nil; aktuell = q.frage.id }
    }
}

struct SnEntscheidenEcht: View {
    let modell: AppModell
    @ObservedObject var store: SenecaStore

    var body: some View {
        if let s = store.stand {
            if s.buendel?.abnahmen?.isEmpty == false {
                SnEntscheidenTafel(stand: s, antworte: { store.antworte(frage: $0, wahl: $1) }, handle: { store.handle($0, ziel: $1, text: $2) })
            } else {
                SnEntscheiden(stand: s, start: modell.route.id, zurueckName: modell.zurueckName, zurueck: { modell.zurueckGehen() },
                              antworte: { id, wahl, text in
                                  #if DEBUG
                                  SnEntscheidenSpur.gesendet.append("\(id)|\(wahl)|\(text ?? "")")
                                  #endif
                                  if let text { store.handle("frage.antwort", ziel: id, wert: ["wahl": .text(wahl), "text": .text(text)]) } else { store.antworte(frage: id, wahl: wahl) }
                              },
                              nimmZurueck: { id in
                                  #if DEBUG
                                  SnEntscheidenSpur.zurueck.append(id)
                                  #endif
                                  store.handle("rueckgaengig", ziel: id) })
            }
        } else {
            SnHeuteSkelett()
        }
    }
}

#if DEBUG
@MainActor
enum SnEntscheidenSpur {
    static var aktuell = ""; static var mehr = false; static var quittung = false
    static var gesendet: [String] = []; static var zurueck: [String] = []
}

@MainActor
enum SnEntscheidenProbe {
    static func laufe(modell: AppModell) async {
        guard let log = ProcessInfo.processInfo.environment["SENECA_ENTSCHEIDEN_ABLAUF"] else { return }
        let probeId = ProcessInfo.processInfo.environment["SENECA_ENTSCHEIDEN_PROBE"] ?? ""
        var p: [String] = []
        func notiere(_ t: String) { p.append(t); try? (p.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8) }
        func ok(_ was: String, _ b: Bool) { notiere((b ? "OK      " : "FEHLER  ") + was) }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        NSApp.setActivationPolicy(.accessory)
        for _ in 0..<120 { if modell.store.stand != nil, modell.hauptfenster?.contentView != nil { break }; await warte(500) }
        guard let f = modell.hauptfenster, let host = f.contentView, let s = modell.store.stand else { return notiere("FEHLER  kein Fenster oder kein Stand") }
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        f.makeKeyAndOrderFront(nil)
        await warte(3000)
        let ordner = (log as NSString).deletingLastPathComponent
        func bild(_ name: String) {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(name).png"))
        }
        func punkt(_ id: String) -> CGPoint? { snProbeOrte[id].map { CGPoint(x: $0.midX, y: $0.midY) } }
        func taste(_ zeichen: String, _ code: UInt16) async {
            for art in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: art, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, characters: zeichen, charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code) { f.sendEvent(e) }
            }
            await warte(500)
        }
        modell.gehe(Route.heute)
        await warte(1500)
        bild("1-heute")
        if let q = punkt("dock-Entscheiden") { await SnBedienProbe.klick(host, q) }
        ok("Klick auf Entscheiden im Dock öffnet den Bildschirm: Seite \(modell.route.seite.rawValue)", modell.route.seite == .entscheidungen)
        await warte(1000)
        bild("2-entscheiden")
        let liste = SnEntscheidenLogik.sortiert(s.offeneFragen)
        for (i, q) in liste.enumerated() { notiere("FRAGE \(i + 1) | \(q.id) | \(q.von ?? "") | \(q.text) | haengt=\((q.haengt ?? []).count) | frist=\(q.frist.map { String(Int($0)) } ?? "-")") }
        ok("Erste angezeigte Frage ist die erste der Sortierung: \(SnEntscheidenSpur.aktuell.prefix(60))", SnEntscheidenSpur.aktuell.hasPrefix(liste.first?.id ?? "?"))
        if let q = punkt("entscheiden-mehr") { await SnBedienProbe.klick(host, q) }
        ok("Klick auf „Mehr verstehen“ blendet den Verlauf ein", SnEntscheidenSpur.mehr)
        bild("3-mehr")
        await taste("\u{1B}", 53)
        ok("Esc blendet den Verlauf wieder aus (Seite bleibt \(modell.route.seite.rawValue))", !SnEntscheidenSpur.mehr && modell.route.seite == .entscheidungen)
        let vor = SnEntscheidenSpur.aktuell
        await taste("\u{F703}", 124)
        ok("Pfeil rechts zeigt die nächste Frage: \(SnEntscheidenSpur.aktuell.split(separator: "|").last.map(String.init)?.prefix(60) ?? "")", SnEntscheidenSpur.aktuell != vor || liste.count < 2)
        bild("4-naechste")
        if !probeId.isEmpty {
            for _ in 0..<12 where !SnEntscheidenSpur.aktuell.hasPrefix(probeId) { await taste("\u{F703}", 124) }
            ok("Probefrage erreicht", SnEntscheidenSpur.aktuell.hasPrefix(probeId))
            await taste("\u{F701}", 125)
            await taste("\r", 36)
            ok("Enter sendet die gewählte Antwort der Probefrage: \(SnEntscheidenSpur.gesendet)", SnEntscheidenSpur.gesendet.last?.hasPrefix(probeId + "|zwei") == true)
            bild("5-quittung")
            ok("Quittung steht im Bild", SnEntscheidenSpur.quittung)
            if let q = punkt("entscheiden-zuruecknehmen") { await SnBedienProbe.klick(host, q) }
            ok("Klick auf Zurücknehmen: \(SnEntscheidenSpur.zurueck), Frage wieder da", SnEntscheidenSpur.zurueck.last == probeId && !SnEntscheidenSpur.quittung)
            await warte(1500)
            bild("6-zurueckgenommen")
            await taste("1", 18)
            ok("Taste 1 sendet die erste Antwort: \(SnEntscheidenSpur.gesendet.last ?? "")", SnEntscheidenSpur.gesendet.last?.hasPrefix(probeId + "|eins") == true)
            await warte(6200)
            ok("Nach 5 s ist die Quittung weg", !SnEntscheidenSpur.quittung)
            bild("7-nach-5s")
        }
        await taste("\u{1B}", 53)
        await warte(800)
        ok("Esc ohne Verlauf bringt zurück zu Heute: Seite \(modell.route.seite.rawValue)", modell.route.seite == .heute)
        bild("8-heute-zurueck")
        exit(0)
    }
}
#endif
