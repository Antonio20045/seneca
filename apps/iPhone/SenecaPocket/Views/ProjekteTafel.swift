import SwiftUI

enum ProjekteLogik {
    static let wegName = "Der Weg zu 100 km"
}

struct ProjekteTafel: View {
    var stand: SenecaStand
    @EnvironmentObject private var store: SenecaStore
    @StateObject private var model = StatistikModel()

    @State private var aufgeklappt: String?

    static func zustandWort(_ z: String) -> String { z == "braucht" ? "braucht dich" : z == "wartet" ? "wartet" : "läuft" }

    private var liste: [SenecaStand.Projekt] { stand.projekte?.liste ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let k = stand.projekte?.kopf {
                    TafelSatz(vor: k + ".", akzent: (stand.projekte?.satz ?? []).joined(separator: " ")).padding(.bottom, 12)
                }
                ForEach(liste) { p in
                    let offen = aufgeklappt == p.name
                    Button { Bewegung.mit(.wechsel) { aufgeklappt = offen ? nil : p.name } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 10) {
                                Circle().fill(p.zustand == "braucht" ? TafelFarbe.bernstein : TafelFarbe.leise).frame(width: 7, height: 7)
                                Text(p.name).font(Sundartha.grotesk(17)).foregroundStyle(.white)
                            }
                            Text(Self.zustandWort(p.zustand)).font(Sundartha.grotesk(13)).foregroundStyle(p.zustand == "braucht" ? TafelFarbe.bernstein : TafelFarbe.leise)
                            if let s = p.satz ?? p.untertitel { Text(s).font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(20, schrift: 14).fixedSize(horizontal: false, vertical: true) }
                            if offen {
                                ForEach(Array((p.phasen ?? []).enumerated()), id: \.offset) { _, ph in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Image(systemName: ph.zustand == "fertig" ? "checkmark" : "circle").font(.system(size: 10, weight: .bold)).foregroundStyle(ph.zustand == "fertig" ? TafelFarbe.gruen : TafelFarbe.leise).frame(width: 14)
                                        Text(ph.name).font(Sundartha.grotesk(14)).foregroundStyle(ph.zustand == "fertig" ? TafelFarbe.leise : .white).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.top, 6)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14).contentShape(Rectangle())
                        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
                    }
                    .buttonStyle(.plain)
                }
                if !liste.contains(where: { $0.name == ProjekteLogik.wegName }) { weg }
            }
            .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .listeOben()
        .task { await model.laden(store: store) }
    }

    private var weg: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ProjekteLogik.wegName).font(Sundartha.serif(26)).foregroundStyle(.white)
            (Text("Wachstum · ").foregroundColor(TafelFarbe.bereich("wachstum")) + Text("Lauf im Juni").foregroundColor(TafelFarbe.leise)).font(Sundartha.grotesk(12)).padding(.bottom, 10)
            WegZu100(k: model.laufDaten?.kennzahlen?.lauf)
        }
        .padding(.vertical, 18)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }
}
