import SwiftUI

private typealias TJ = TeamJetzt

struct SnTeamJetzt: View {
    var stand: SenecaStand
    var verbunden: Bool
    var fuer: String? = nil
    var schmal = false
    var antworten: (String) -> Void
    var schreiben: (String) -> Void = { _ in }
    @State private var mehr: Set<String> = []
    @Environment(\.blattOeffnen) private var blattOeffnen

    private var z: (aktiv: [TJ.Zeile], frei: [TJ.Frei], ruhend: [String]) {
        var e = TJ.zeilen(stand, auch: fuer)
        if let i = e.aktiv.firstIndex(where: { $0.id == fuer }) { e.aktiv.insert(e.aktiv.remove(at: i), at: 0) }
        return e
    }
    private func blatt(_ id: String?) -> String? { id.flatMap { i in stand.blaetter?.contains { $0.id == i } == true ? i : nil } }

    var body: some View {
        let e = z, alter = TJ.alter(stand, verbunden: verbunden)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Team jetzt").font(schmal ? Schrift.grotesk(13) : Schrift.serif(40)).lineHeight(.exact(points: schmal ? 19 : 48)).foregroundStyle(schmal ? TafelFarbe.zweit : .white)
                Spacer(minLength: 8)
                Text(alter.text).font(Schrift.grotesk(13)).foregroundStyle(alter.live ? TafelFarbe.zweit : TafelFarbe.aus).accessibilityIdentifier("team-alter")
            }
            if !schmal { Text(TJ.kopf(stand.zahlen).isEmpty ? "Gerade ruht alles." : TJ.kopf(stand.zahlen)).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise).padding(.top, 6) }
            if let a = stand.abweichung { Text(a).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 8) }
            VStack(alignment: .leading, spacing: schmal ? 20 : 34) {
                ForEach(e.aktiv) { zeile($0, klein: schmal && $0.id != fuer) }
                if !e.frei.isEmpty { Text(TJ.freiZeile(e.frei)).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("team-frei") }
                if !e.ruhend.isEmpty { Text(e.ruhend.joined(separator: ", ") + (e.ruhend.count == 1 ? " ruht." : " ruhen.")).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.aus) }
            }
            .padding(.top, schmal ? 18 : 40)
        }
        .foregroundStyle(TafelFarbe.text)
        .accessibilityIdentifier("team-jetzt")
    }

    private func zeile(_ r: TJ.Zeile, klein: Bool) -> some View {
        let wort: [TJ.Punkt: String] = [.dich: "wartet auf dich", .haelt: "hält", .arbeitet: "arbeitet", .frei: "frei"]
        let wichtig: [TJ.Satz] = [r.dich.first, r.haelt.first, r.jetzt].compactMap { $0 }
        return HStack(alignment: .top, spacing: 14) {
            punkt(r.punkt).frame(width: 10).padding(.top, 7)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Button { schreiben(r.id) } label: { Text(r.name).font(Schrift.grotesk(schmal ? 15 : 17, .medium)).foregroundStyle(.white) }.buttonStyle(.plain).accessibilityIdentifier("team-name-\(r.id)")
                    Text(wort[r.punkt] ?? "").font(Schrift.grotesk(13)).foregroundStyle(r.punkt == .dich ? TafelFarbe.bernstein : TafelFarbe.leise)
                }
                if klein {
                    if let s = wichtig.first { satz(s, art: r.dich.first == s ? .dich : .normal) }
                    if let l = r.leise, wichtig.isEmpty { Text(l).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise) }
                } else {
                    if let s = r.jetzt { satz(s, art: .normal) }
                    liste(r.dich, r.id + "d", art: .dich)
                    liste(r.haelt, r.id + "h", art: .haelt)
                    if let p = r.paketSatz { pakete(r, p) }
                    if let l = r.leise { Text(l).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 2) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("team-zeile-\(r.id)")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte["team-zeile-\(r.id)"] = $0 }
    }

    private enum Art { case normal, dich, haelt }

    @ViewBuilder private func punkt(_ p: TJ.Punkt) -> some View {
        switch p {
        case .dich: Circle().fill(TafelFarbe.bernstein).frame(width: 8, height: 8)
        case .haelt: Circle().strokeBorder(TafelFarbe.zweit, lineWidth: 1.5).frame(width: 8, height: 8)
        case .arbeitet: Circle().fill(Color.white.opacity(0.9)).frame(width: 8, height: 8)
        default: Circle().fill(Color.white.opacity(0.18)).frame(width: 8, height: 8)
        }
    }

    @ViewBuilder private func liste(_ s: [TJ.Satz], _ schluessel: String, art: Art) -> some View {
        let alle = mehr.contains(schluessel)
        let grenze = art == .dich ? 99 : 2
        ForEach(alle ? s : Array(s.prefix(grenze))) { satz($0, art: art) }
        if s.count > grenze {
            Button { withAnimation(Kurve.sn(0.25)) { if alle { mehr.remove(schluessel) } else { mehr.insert(schluessel) } } } label: {
                Text(alle ? "weniger" : "\(s.count - grenze) weitere ›").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.zweit).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("team-mehr-\(schluessel)")
        }
    }

    @ViewBuilder private func satz(_ s: TJ.Satz, art: Art) -> some View {
        let inhalt = VStack(alignment: .leading, spacing: 1) {
            (Text(klar: s.text).font(Schrift.grotesk(15)).foregroundColor(art == .dich ? TafelFarbe.bernstein : art == .haelt ? TafelFarbe.zweit : TafelFarbe.text)
             + Text(art == .dich ? "  Antworten ›" : "").font(Schrift.grotesk(13)).foregroundColor(TafelFarbe.bernstein))
                .lineHeight(.exact(points: 21)).lineLimit(schmal ? 3 : 2).fixedSize(horizontal: false, vertical: true)
            if let u = s.unter, !u.isEmpty { Text(klar: u).font(Schrift.grotesk(13)).lineHeight(.exact(points: 18)).foregroundStyle(TafelFarbe.leise).lineLimit(schmal ? 3 : 2).fixedSize(horizontal: false, vertical: true) }
        }
        if let f = s.frage {
            Button { antworten(f) } label: { inhalt.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
                .accessibilityIdentifier("team-dich-\(f)").onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte["team-dich-\(f)"] = $0 }
        } else if let b = blatt(s.auftrag) {
            Button { blattOeffnen(b) } label: { inhalt.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
        } else { inhalt }
    }

    @ViewBuilder private func pakete(_ r: TJ.Zeile, _ satz: String) -> some View {
        let k = "p" + r.id, auf = mehr.contains(k)
        Button { withAnimation(Kurve.sn(0.25)) { if auf { mehr.remove(k) } else { mehr.insert(k) } } } label: {
            Text("Hermes-Pakete: \(satz) \(auf ? "‹" : "›")").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.zweit).multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("team-pakete-\(r.id)")
        if auf { ForEach(r.pakete) { p in self.satz(p, art: .normal) }.padding(.leading, 12) }
    }
}

struct SnTeamSeite: View {
    let modell: AppModell
    @ObservedObject var store: SenecaStore

    var body: some View {
        if let s = store.stand {
            GeometryReader { g in
                ScrollView(.vertical, showsIndicators: false) {
                    SnTeamJetzt(stand: s, verbunden: store.isConnected && store.getrenntSeit == nil, antworten: { modell.gehe(Route(.entscheidungen, id: $0)) },
                                schreiben: { id in modell.gegenueber.oeffneChat(key: "agent:\(id):main", agentId: id); modell.gespraechAn = true; modell.gehe(Route(.chat)) })
                        .frame(width: min(760, g.size.width - 80), alignment: .leading)
                        .padding(.top, 104).padding(.bottom, 140).frame(width: g.size.width)
                }
                .snRandAus()
            }
            .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.26, 0), (0.11, 0.14), (0, 0.30)]))
            .background { Button("") { modell.zurueckGehen() }.keyboardShortcut(.cancelAction).opacity(0).disabled(modell.blattId != nil) }
            .accessibilityIdentifier("seite-team")
        } else { SnHeuteSkelett() }
    }
}
