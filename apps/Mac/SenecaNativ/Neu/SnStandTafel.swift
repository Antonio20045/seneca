import SwiftUI

private extension View {
    func hoehe(_ punkte: CGFloat) -> some View { lineHeight(.exact(points: punkte)) }
    func probe(_ id: String) -> some View { onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte[id] = $0 } }
}

struct SnStandZeile: Identifiable, Equatable {
    enum Art { case dich, haelt, laeuft, naechstes, fertig }
    var id: String
    var art: Art
    var wer: String
    var werId: String?
    var titel: String
    var unter: String?
    var seit: Double?
    var ort: String?
    var weg: [String] = []
    var blatt: String?
    var frage: String?
}

enum SnStandLogik {
    static let phasen = ["bau": "baut", "ci": "wird geprüft", "merge": "wird zusammengeführt", "entscheiden": "entscheidet", "wartet-pr": "wartet auf ein anderes Paket",
                         "pruefer": "wird geprüft", "wartet-platz": "wartet, bis etwas frei ist", "fertig": "fertig", "halt": "hält"]

    static func kurz(_ ms: Double?, _ jetzt: Double) -> String {
        guard let ms else { return "" }
        let k = Calendar.current, d = Date(timeIntervalSince1970: ms / 1000)
        if k.isDate(d, inSameDayAs: Date(timeIntervalSince1970: jetzt / 1000)) { return Formate.hhmm(ms) }
        let c = k.dateComponents([.day, .month], from: d)
        return "\(c.day ?? 0).\(c.month ?? 0)."
    }

    static func ortWort(_ o: String?) -> String { (o ?? "").lowercased().contains("mac") ? "Mac" : "Server" }

    static func weg(_ teile: [(String, Double?)], _ jetzt: Double) -> [String] {
        teile.compactMap { t in t.1.map { "\(t.0) \(kurz($0, jetzt))" } ?? (t.0.contains(" ") ? t.0 : nil) }
    }

    static func plaetze(_ p: String) -> String? {
        let z = p.matches(of: /\d+/).compactMap { Int($0.output) }
        guard z.count == 5 else { return nil }
        let baut = z[0] > z[1] ? "baut gerade \(z[0]) Pakete, erlaubt sind \(z[1])" : "baut gerade \(z[0]) Pakete (\(z[1]) gehen gleichzeitig)"
        return "Hermes \(baut), \(z[2]) warten. Der Mac hilft mit \(z[3]) (bis zu \(z[4]) möglich)."
    }

    static func bahnWort(_ b: SenecaStand.Uebersicht.Bahn) -> String { b.phase == "wartet-pr" ? "wartet auf \(b.auf ?? "ein anderes Paket")" : b.phase == "halt" ? "wartet auf den Neustart" : phasen[b.phase] ?? b.phase }

    static func zeilen(_ s: SenecaStand) -> [SnStandZeile] {
        let team = s.team ?? [], u = s.uebersicht, j = s.jetzt
        let id: (String) -> String? = { n in team.first { $0.name == n }?.id }
        let name: (String) -> String = { i in team.first { $0.id == i }?.name ?? i }
        func bl(_ id: String?) -> String? { id.flatMap { i in s.blaetter?.contains { $0.id == i } == true ? i : nil } }
        var z: [SnStandZeile] = s.offeneFragen.map { f in
            SnStandZeile(id: "f\(f.id)", art: .dich, wer: f.von ?? "Seneca", werId: id(f.von ?? "") ?? Hauptagent.id, titel: f.text,
                         unter: f.kontext?.worum ?? f.grund, seit: f.seit, weg: weg([("gestellt", f.seit)], j), frage: f.id)
        }
        z += (u?.dich ?? []).map { e in
            SnStandZeile(id: "d\(e.id)", art: .dich, wer: name(e.wer), werId: e.wer, titel: e.titel, unter: e.grund, seit: e.seit, weg: weg([("angelegt", e.erstellt), ("wartet", e.seit)], j), blatt: bl(e.id))
        }
        z += (u?.haelt ?? []).map { e in
            SnStandZeile(id: "h\(e.id)", art: .haelt, wer: name(e.wer), werId: e.wer, titel: e.titel, unter: e.grund, seit: e.seit,
                         weg: weg([("angelegt", e.erstellt), ("hält", e.seit)], j), blatt: bl(e.id))
        }
        z += (u?.bahnen ?? []).filter { $0.zustand == "halt" || $0.zustand == "vergessen" }.map { b in
            SnStandZeile(id: "b\(b.issue)", art: .haelt, wer: "Hermes", werId: "produkt", titel: b.titel ?? "Paket \(b.issue)", unter: b.grund, seit: b.seit, ort: b.ort,
                         weg: weg([("Paket \(b.issue), \(bahnWort(b)), seit", b.seit)], j))
        }
        z += team.filter { $0.zustand == "arbeitet" }.map { m in
            SnStandZeile(id: "l\(m.auftrag_id ?? m.name)", art: .laeuft, wer: m.name, werId: m.id, titel: m.titel ?? m.satz ?? "arbeitet", unter: nil, seit: m.seit, ort: ortWort(m.ort),
                         weg: weg([("angelegt", m.arbeit?.erteilt), ("begonnen", m.seit)], j), blatt: bl(m.auftrag_id))
        }
        z += (u?.bahnen ?? []).filter { $0.zustand == "laeuft" && $0.phase != "wartet-pr" }.map { b in
            SnStandZeile(id: "bl\(b.issue)", art: .laeuft, wer: "Hermes", werId: "produkt", titel: b.titel ?? "Paket \(b.issue)", unter: bahnWort(b), seit: b.seit, ort: b.ort,
                         weg: weg([("Paket \(b.issue), seit", b.seit)], j))
        }
        z += (u?.naechstes ?? []).map { e in
            SnStandZeile(id: "n\(e.id)", art: .naechstes, wer: name(e.wer), werId: e.wer, titel: e.titel, unter: e.nach.map { "nach „\($0)“" } ?? e.ab.map { "ab \(kurz($0, j))" },
                         weg: weg([("angelegt", e.erstellt)], j), blatt: bl(e.id))
        }
        z += (u?.bahnen ?? []).filter { $0.zustand == "wartet" || ($0.zustand == "laeuft" && $0.phase == "wartet-pr") }.map { b in
            SnStandZeile(id: "bn\(b.issue)", art: .naechstes, wer: "Hermes", werId: "produkt", titel: b.titel ?? "Paket \(b.issue)", unter: b.zustand == "wartet" ? "wartet, bis etwas frei ist" : bahnWort(b), ort: b.ort, weg: [])
        }
        z += (s.heute_erledigt ?? []).map { e in
            SnStandZeile(id: "e\(e.id)", art: .fertig, wer: e.wer ?? "", werId: id(e.wer ?? ""), titel: e.titel, seit: e.um, weg: weg([("fertig", e.um)], j), blatt: bl(e.id))
        }
        z += (u?.bahnen ?? []).filter { $0.zustand == "fertig" && $0.seit >= (s.tag_beginn ?? 0) }.map { b in
            SnStandZeile(id: "bf\(b.issue)", art: .fertig, wer: "Hermes", werId: "produkt", titel: b.titel ?? "Paket \(b.issue)", seit: b.seit, ort: b.ort, weg: weg([("Paket \(b.issue), fertig", b.seit)], j))
        }
        return z
    }

    static func zeile(_ s: SenecaStand) -> String? {
        let z = zeilen(s)
        let a = z.filter { $0.art == .laeuft }.count, h = z.filter { $0.art == .haelt }.count, d = z.filter { $0.art == .dich }.count
        let teile = [a > 0 ? "\(a) arbeiten" : nil, h > 0 ? (h == 1 ? "1 hält" : "\(h) halten") : nil, d > 0 ? (d == 1 ? "1 wartet auf dich" : "\(d) warten auf dich") : nil].compactMap { $0 }
        return teile.isEmpty ? nil : teile.joined(separator: " · ")
    }
}

struct SnPuls: View {
    @State private var an = false
    var body: some View {
        Circle().fill(TafelFarbe.text).frame(width: 9, height: 9).opacity(an ? 1 : 0.3)
            .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: an)
            .onAppear { an = true }
    }
}

struct SnZeichen: View {
    var art: SnStandZeile.Art
    var body: some View {
        Group {
            switch art {
            case .dich: Circle().fill(TafelFarbe.bernstein).frame(width: 11, height: 11)
            case .haelt: HStack(spacing: 2.5) { Capsule().frame(width: 2.5, height: 11); Capsule().frame(width: 2.5, height: 11) }.foregroundStyle(TafelFarbe.text)
            case .laeuft: SnPuls()
            case .naechstes: Circle().strokeBorder(TafelFarbe.leise, lineWidth: 1.5).frame(width: 9, height: 9)
            case .fertig: Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(TafelFarbe.leise)
            }
        }
        .frame(width: 28, alignment: .leading)
    }
}

struct SnStandTafel: View {
    var stand: SenecaStand
    var zurueckName = "Heute"
    var blattOffen = false
    var zurueck: () -> Void
    var antworten: (String) -> Void
    var schreiben: (String) -> Void
    @State private var offen: String?
    @Environment(\.blattOeffnen) private var blattOeffnen

    var body: some View {
        let z = SnStandLogik.zeilen(stand)
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: zurueck) { Text("← \(zurueckName)").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise) }
                        .buttonStyle(.plain).probe("stand-zurueck").accessibilityIdentifier("stand-zurueck")
                    kopf(z).padding(.top, 36)
                    gruppe(z.filter { $0.art == .dich }.dropFirst().map { $0 }, gross: true).padding(.top, 28)
                    gruppe(z.filter { $0.art == .haelt }, gross: false).padding(.top, 36)
                    gruppe(z.filter { $0.art == .laeuft }, gross: false).padding(.top, 36)
                    if let p = stand.uebersicht?.plaetze.flatMap(SnStandLogik.plaetze) { Text(p).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 14) }
                    HStack(alignment: .top, spacing: 24) {
                        gruppe(z.filter { $0.art == .naechstes }, gross: false, leise: true).frame(maxWidth: .infinity, alignment: .leading)
                        gruppe(z.filter { $0.art == .fertig }, gross: false, leise: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 44)
                }
                .frame(width: min(960, g.size.width - 48), alignment: .leading)
                .padding(.top, 104).padding(.bottom, 140)
                .frame(width: g.size.width)
            }
            .snRandAus()
        }
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.26, 0), (0.11, 0.14), (0, 0.30)]))
        .foregroundStyle(TafelFarbe.text)
        .background { Button("", action: zurueck).keyboardShortcut(.cancelAction).opacity(0).disabled(blattOffen) }
        .accessibilityIdentifier("seite-stand")
    }

    @ViewBuilder private func kopf(_ z: [SnStandZeile]) -> some View {
        if let f = z.first(where: { $0.art == .dich }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    SnZeichen(art: .dich)
                    Text(klar: f.titel).font(Schrift.serif(40)).hoehe(48).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 0) {
                    Color.clear.frame(width: 28, height: 1)
                    Text(klar: "\(f.wer) fragt. \(f.unter ?? "")").font(Schrift.grotesk(15)).hoehe(24).foregroundStyle(TafelFarbe.zweit)
                    if let fid = f.frage { Button("Antworten →") { antworten(fid) }.buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel).padding(.leading, 16)
                        .probe("stand-antworten").accessibilityIdentifier("stand-antworten") }
                }
            }
        } else {
            Text(SnStandLogik.zeile(stand).map { "\($0)." } ?? "Gerade ruht alles.").font(Schrift.serif(40)).hoehe(48).foregroundStyle(.white)
        }
    }

    private func gruppe(_ z: [SnStandZeile], gross: Bool, leise: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) { ForEach(z) { zeile($0, gross: gross, leise: leise) } }
    }

    private func zeile(_ z: SnStandZeile, gross: Bool, leise: Bool) -> some View {
        let auf = offen == z.id, j = stand.jetzt
        return VStack(alignment: .leading, spacing: 0) {
            Button { if let b = z.blatt { blattOeffnen(b) } else { withAnimation(Kurve.sn(0.2)) { offen = auf ? nil : z.id } } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    SnZeichen(art: z.art)
                    if !leise { Text(z.wer).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit).frame(width: 112, alignment: .leading) }
                    VStack(alignment: .leading, spacing: 2) {
                        (Text(klar: z.titel).font(Schrift.grotesk(gross ? 20 : 15)).foregroundColor(z.art == .naechstes || z.art == .fertig ? TafelFarbe.leise : (gross || auf ? .white : TafelFarbe.text))
                         + Text(z.ort.map { "  \($0)" } ?? "").font(Schrift.grotesk(15)).foregroundColor(TafelFarbe.zweit))
                            .hoehe(gross ? 28 : 24)
                        if let u = z.unter, !leise || z.art == .naechstes { Text(klar: u).font(Schrift.grotesk(15)).hoehe(22).foregroundStyle(TafelFarbe.zweit).lineLimit(auf ? nil : 2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    Text(z.art == .fertig ? SnStandLogik.kurz(z.seit, j) : z.seit.map { "seit \(SnStandLogik.kurz($0, j))" } ?? "")
                        .font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit).padding(.leading, 16)
                }
                .padding(.vertical, gross ? 8 : 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain).probe("stand-zeile-\(z.id)").accessibilityIdentifier("stand-zeile-\(z.id)")
            if auf {
                HStack(spacing: 0) {
                    Color.clear.frame(width: z.art == .naechstes || z.art == .fertig ? 28 : 140, height: 1)
                    Text(z.weg.joined(separator: "  →  ")).font(Schrift.grotesk(15)).hoehe(22).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 16)
                    if let fid = z.frage { Button("Antworten →") { antworten(fid) }.buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel) }
                    else if let w = z.werId {
                        Button("Mit \(stand.team?.first { $0.id == w }?.name ?? w) schreiben") { schreiben(w) }
                            .buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel)
                            .probe("stand-schreiben-\(z.id)").accessibilityIdentifier("stand-schreiben-\(z.id)")
                    }
                }
                .padding(.top, 2).padding(.bottom, 12).transition(.opacity)
            }
        }
        .opacity(z.art == .naechstes ? 0.75 : z.art == .fertig ? 0.7 : 1)
    }
}

struct SnStandEcht: View {
    let modell: AppModell
    @ObservedObject var store: SenecaStore

    var body: some View {
        if let s = store.stand {
            SnStandTafel(stand: s, zurueckName: modell.zurueckName, blattOffen: modell.blattId != nil, zurueck: { modell.zurueckGehen() }, antworten: { modell.gehe(Route(.entscheidungen, id: $0)) },
                         schreiben: { id in modell.gegenueber.oeffneChat(key: "agent:\(id):main", agentId: id); modell.gespraechAn = true; modell.gehe(Route(.chat)) })
        } else {
            SnHeuteSkelett()
        }
    }
}

#if DEBUG
@MainActor
enum SnStandProbe {
    static func laufe(modell: AppModell) async {
        guard let log = ProcessInfo.processInfo.environment["SENECA_STAND_ABLAUF"] else { return }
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
        func hole(_ id: String) async -> CGPoint? {
            func rolle(_ v: NSView) -> NSScrollView? { (v as? NSScrollView).flatMap { $0.documentView.map { $0.frame.height > host.bounds.height } == true ? $0 : nil } ?? v.subviews.lazy.compactMap(rolle).first }
            for _ in 0..<30 { if let q = punkt(id), q.y > 60, q.y < host.bounds.height - 60 { return q }; if let sv = rolle(host) { let c = sv.contentView; c.scroll(to: NSPoint(x: 0, y: c.bounds.origin.y + 300)); sv.reflectScrolledClipView(c) }; await warte(250) }
            return nil
        }
        modell.gehe(Route.heute)
        await warte(1500)
        bild("1-heute")
        notiere("Heute: „\(SnStandLogik.zeile(s) ?? "–")“")
        if let q = punkt("heute-zum-stand") { await SnBedienProbe.klick(host, q) }
        ok("Klick auf die Zeile in Heute öffnet den Stand-Bildschirm: Seite \(modell.route.seite.rawValue)", modell.route.seite == .stand)
        await warte(800)
        bild("2-stand")
        for z in SnStandLogik.zeilen(s) {
            notiere("ZEILE \(z.art) | \(z.wer) | \(z.titel) | \(z.ort ?? "") | \(SnStandLogik.kurz(z.seit, s.jetzt)) | \(z.unter ?? "")")
        }
        let h = SnStandLogik.zeilen(s).first { $0.art == .haelt }
        if let h, let q = await hole("stand-zeile-\(h.id)") {
            await SnBedienProbe.klick(host, q)
            await warte(500)
            bild("3-aufgeklappt")
            ok("Klick auf die Zeile „\(h.titel)“ klappt den Weg auf: „\(h.weg.joined(separator: " → "))“", punkt("stand-schreiben-\(h.id)") != nil)
            if let w = await hole("stand-schreiben-\(h.id)"), let id = h.werId {
                await SnBedienProbe.klick(host, w)
                await warte(1200)
                ok("Klick auf „Mit … schreiben“ öffnet den Chat mit \(id): Seite \(modell.route.seite.rawValue), Gegenüber \(modell.gegenueber.ziel?.agentId ?? "–")", modell.route.seite == .chat && modell.gegenueber.ziel?.agentId == id)
                bild("4-chat")
                ok("Chat-Kopfzeile in normaler Schreibweise (Bild 4-chat.png)", true)
            }
        } else { notiere("FEHLER  keine haltende Zeile zum Aufklappen; Orte: \(snProbeOrte.filter { $0.key.hasPrefix("stand-zeile") }.map { "\($0.key)=\(Int($0.value.minY))" }.sorted().prefix(12)) Fensterhöhe \(Int(host.bounds.height))") }
        exit(0)
    }
}
#endif
