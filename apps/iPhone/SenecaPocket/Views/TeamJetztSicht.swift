import SwiftUI

private typealias TJ = TeamJetzt

struct TeamJetztSicht: View {
    var stand: SenecaStand
    var verbunden: Bool
    var frage: (String) -> Void
    var chat: (String) -> Void
    @State private var mehr: Set<String> = []

    var body: some View {
        let e = TJ.zeilen(stand), alter = TJ.alter(stand, verbunden: verbunden), kopf = TJ.kopf(stand.zahlen)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Team jetzt").font(Sundartha.grotesk(TafelMass.telefon.gross)).foregroundStyle(.white)
                Spacer(minLength: 8)
                Text(alter.text).font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(alter.live ? TafelFarbe.zweit : TafelFarbe.aus).accessibilityIdentifier("team-alter")
            }
            Text(kopf.isEmpty ? "Gerade ruht alles." : kopf).font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.leise).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            if let a = stand.abweichung { Text(a).font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.leise).padding(.top, 8).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 26) {
                ForEach(e.aktiv) { zeile($0) }
                if !e.frei.isEmpty { Text(TJ.freiZeile(e.frei)).font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("team-frei") }
                if !e.ruhend.isEmpty { Text(e.ruhend.joined(separator: ", ") + (e.ruhend.count == 1 ? " ruht." : " ruhen.")).font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.aus) }
            }
            .padding(.top, 28)
        }
        .foregroundStyle(TafelFarbe.text)
        .accessibilityIdentifier("team-jetzt")
    }

    private enum Art { case normal, dich, haelt }

    private func zeile(_ r: TJ.Zeile) -> some View {
        let wort: [TJ.Punkt: String] = [.dich: "wartet auf dich", .haelt: "hält", .arbeitet: "arbeitet"]
        return HStack(alignment: .top, spacing: 12) {
            punkt(r.punkt).frame(width: 10).padding(.top, 8)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Button { chat(r.id) } label: { Text(r.name).font(Sundartha.grotesk(17, .medium)).foregroundStyle(.white).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityIdentifier("team-name-\(r.id)")
                    Text(wort[r.punkt] ?? "").font(Sundartha.grotesk(13)).foregroundStyle(r.punkt == .dich ? TafelFarbe.bernstein : TafelFarbe.leise)
                    Spacer(minLength: 0)
                }
                .padding(.top, -8).padding(.bottom, -14)
                if let s = r.jetzt { satz(s, art: .normal) }
                liste(r.dich, r.id + "d", art: .dich)
                liste(r.haelt, r.id + "h", art: .haelt)
                if let p = r.paketSatz { pakete(r, p) }
                if let l = r.leise { Text(l).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("team-zeile-\(r.id)")
    }

    @ViewBuilder private func punkt(_ p: TJ.Punkt) -> some View {
        switch p {
        case .dich: Circle().fill(TafelFarbe.bernstein).frame(width: 8, height: 8)
        case .haelt: Circle().strokeBorder(TafelFarbe.zweit, lineWidth: 1.5).frame(width: 8, height: 8)
        case .arbeitet: Circle().fill(Color.white.opacity(0.9)).frame(width: 8, height: 8)
        default: Circle().fill(Color.white.opacity(0.18)).frame(width: 8, height: 8)
        }
    }

    @ViewBuilder private func liste(_ s: [TJ.Satz], _ schluessel: String, art: Art) -> some View {
        let alle = mehr.contains(schluessel), grenze = art == .dich ? 99 : 2
        ForEach(alle ? s : Array(s.prefix(grenze))) { satz($0, art: art) }
        if s.count > grenze {
            Button { withAnimation(.easeOut(duration: 0.25)) { if alle { mehr.remove(schluessel) } else { mehr.insert(schluessel) } } } label: {
                Text(alle ? "weniger" : "\(s.count - grenze) weitere ›").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("team-mehr-\(schluessel)")
        }
    }

    @ViewBuilder private func satz(_ s: TJ.Satz, art: Art) -> some View {
        let inhalt = VStack(alignment: .leading, spacing: 1) {
            (Text(s.text).font(Sundartha.grotesk(15)).foregroundColor(art == .dich ? TafelFarbe.bernstein : art == .haelt ? TafelFarbe.zweit : TafelFarbe.text)
             + Text(art == .dich ? "  Antworten ›" : "").font(Sundartha.grotesk(13)).foregroundColor(TafelFarbe.bernstein))
                .fixedSize(horizontal: false, vertical: true)
            if let u = s.unter, !u.isEmpty { Text(u).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true) }
        }
        if let f = s.frage {
            Button { frage(f) } label: { inhalt.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier("team-dich-\(f)")
        } else { inhalt }
    }

    @ViewBuilder private func pakete(_ r: TJ.Zeile, _ satz: String) -> some View {
        let k = "p" + r.id, auf = mehr.contains(k)
        Button { withAnimation(.easeOut(duration: 0.25)) { if auf { mehr.remove(k) } else { mehr.insert(k) } } } label: {
            Text("Hermes-Pakete: \(satz) \(auf ? "‹" : "›")").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).multilineTextAlignment(.leading).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("team-pakete-\(r.id)")
        if auf { ForEach(r.pakete) { p in self.satz(p, art: .normal) }.padding(.leading, 12) }
    }
}
