import SwiftUI

@MainActor
final class BerichteModel: ObservableObject {
    enum Tab { case aufgaben, berichte, projekte }
    @Published var tab: Tab = .aufgaben
}

struct BerichteTafel: View {
    var berichte: SenecaStand.Berichte

    @Environment(\.wege) private var wege
    @Environment(\.openURL) private var oeffne
    @State private var aufgeklappt: Set<String> = []

    static func zeilen(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\\s*Beleg:.*?(?=\\s*Fehlt:|\\n|$)", with: "", options: .regularExpression)
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TafelSatz(vor: berichte.satz.first ?? "", akzent: berichte.satz.dropFirst().joined(separator: " "))
                        .padding(.top, 10).padding(.bottom, 8)
                    if !berichte.neu.isEmpty {
                        kopf("Neu")
                        ForEach(berichte.neu) { b in
                            karte(b.kopf, b.um, Self.zeilen(b.text.replacingOccurrences(of: " €", with: "\u{00A0}€")), id: b.id) {
                                HStack(spacing: 18) {
                                    if let l = b.beleg.flatMap(URL.init(string:)), ["http", "https"].contains(l.scheme ?? "") { link("Lesen") { oeffne(l) } }
                                    link("Mit \(b.wer_name) besprechen") { wege.oeffne(.chat(mitarbeiter: b.wer)) }
                                }
                                .padding(.top, 4)
                            }
                        }
                    }
                    if !berichte.unveraendert.isEmpty {
                        kopf("Unverändert")
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(berichte.unveraendert) { b in
                                HStack(spacing: 12) {
                                    Text(b.text).font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(20, schrift: 14)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text("seit \(b.seit_tage) \(b.seit_tage == 1 ? "Tag" : "Tagen")").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.aus).fixedSize()
                                }
                                .frame(minHeight: 28)
                            }
                        }
                        .padding(.vertical, 8).overlay(alignment: .top) { linie }
                    }
                    if let s = berichte.seneca {
                        kopf("Von Seneca")
                        karte(s.kopf, s.um, Self.zeilen(s.text), id: "seneca") {
                            if let g = s.gestern { Text("Gestern Abend: „\(g)“").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 6) }
                        }
                    }
                    HStack(alignment: .top, spacing: 10) {
                        SenecaPunkt().padding(.top, 4)
                        Text("Berichte ohne Änderung fasse ich zusammen. Sobald sich etwas ändert, steht es oben.")
                            .font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).zeilenHoehe(19, schrift: 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 28)
                }
                .padding(.horizontal, 24).padding(.bottom, 120)
            }
            .listeOben()
        }
        .accessibilityIdentifier("berichte.liste")
    }

    private var linie: some View { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }

    private func kopf(_ t: String) -> some View {
        Text(t).font(Sundartha.grotesk(13, .medium)).foregroundStyle(TafelFarbe.leise).padding(.top, 10).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    private static let sichtbar = 6

    private func karte(_ k: String, _ um: Double, _ zeilen: [String], id: String, @ViewBuilder unten: () -> some View) -> some View {
        let alle = aufgeklappt.contains(id)
        let gezeigt = alle ? zeilen : Array(zeilen.prefix(Self.sichtbar))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(k).font(Sundartha.grotesk(13))
                Spacer(minLength: 8)
                Text(HeuteTafelLogik.uhr(um)).font(Sundartha.grotesk(13))
            }
            .foregroundStyle(TafelFarbe.leise)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(gezeigt.enumerated()), id: \.offset) { _, z in
                    Text(z).font(Sundartha.grotesk(16)).foregroundStyle(.white).zeilenHoehe(22, schrift: 16)
                        .lineLimit(alle ? nil : 3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 6)
            if zeilen.count > Self.sichtbar || (!alle && zeilen.contains { $0.count > 150 }) {
                link(alle ? "Weniger" : "Alles lesen") { Bewegung.mit(.wechsel) { if alle { aufgeklappt.remove(id) } else { aufgeklappt.insert(id) } } }
            }
            unten()
        }
        .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { linie }
    }

    private func link(_ t: String, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) { Text(t).font(Sundartha.grotesk(14, .medium)).foregroundStyle(TafelFarbe.himmel).frame(height: 44) }.buttonStyle(.plain)
    }
}
