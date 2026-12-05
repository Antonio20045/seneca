import SwiftUI

struct EintragZeile: Identifiable, Equatable {
    var id: String
    var wann: String
    var titel: String
    var zahl: Double
    var einheit: String

    var feld: String { einheit == "Min" ? "m" : einheit }
    var schritt: Double { einheit == "Min" ? 1 : 0.1 }

    func text(_ wert: Double) -> String {
        "\(wert.formatted(.number.precision(.fractionLength(schritt < 1 ? 1 : 0)).locale(Locale(identifier: "de_DE")))) \(einheit)"
    }

    static func lesen(_ z: [String]) -> EintragZeile? {
        let teile = z.count > 3 ? z[2].split(separator: " ") : []
        guard teile.count == 2, let zahl = Double(teile[0].replacingOccurrences(of: ",", with: ".")), ["kg", "km", "Min"].contains(String(teile[1])) else { return nil }
        return EintragZeile(id: z[3], wann: z[0], titel: z[1], zahl: zahl, einheit: String(teile[1]))
    }
}

@MainActor
final class EintraegeModell: ObservableObject {
    @Published private(set) var zeilen: [EintragZeile] = []
    @Published private(set) var weg: Set<String> = []

    func laden(store: SenecaStore, geraet: String) async {
        #if DEBUG
        if let pfad = ProcessInfo.processInfo.environment["SENECA_EINTRAEGE_DATEN"], let d = FileManager.default.contents(atPath: pfad), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { zeilen = Self.lesen(j); return }
        #endif
        guard !store.demo, let antwort = try? await store.rufe("seneca.stand", params: ["geraet": geraet, "sicht": "eintraege"]) else { return }
        zeilen = Self.lesen(antwort)
        weg = weg.filter { id in !zeilen.contains { $0.id == id } }
    }

    private static func lesen(_ antwort: [String: Any]) -> [EintragZeile] {
        (antwort["zeilen"] as? [[String]] ?? []).compactMap(EintragZeile.lesen)
    }

    func setze(_ z: EintragZeile, _ wert: Double, store: SenecaStore) {
        if let i = zeilen.firstIndex(of: z) { zeilen[i].zahl = wert }
        store.handle("eintrag.aendern", ziel: z.id, wert: [z.feld: .zahl(wert)])
    }

    func loesche(_ z: EintragZeile, _ ja: Bool, store: SenecaStore) {
        if ja { weg.insert(z.id) } else { weg.remove(z.id) }
        store.handle(ja ? "eintrag.loeschen" : "eintrag.wiederherstellen", ziel: z.id)
    }
}

struct EintraegeListe: View {
    var store: SenecaStore
    var geraet: String
    @StateObject private var modell = EintraegeModell()
    @State private var offen: String?
    @State private var neu = 0.0
    @State private var zug: [String: CGFloat] = [:]
    @Environment(\.tafelSchrift) private var schrift

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !modell.zeilen.isEmpty { Text("Zuletzt eingetragen").font(schrift(14)).foregroundStyle(TafelFarbe.leise).padding(.bottom, 6) }
            ForEach(modell.zeilen) { z in zeile(z) }
        }
        .accessibilityIdentifier("eintraege-liste")
        .task { await modell.laden(store: store, geraet: geraet) }
        .onDisappear { schliesse() }
    }

    @ViewBuilder private func zeile(_ z: EintragZeile) -> some View {
        if modell.weg.contains(z.id) {
            HStack {
                Text("\(z.titel) gelöscht").font(schrift(17)).foregroundStyle(TafelFarbe.leise)
                Spacer()
                Button("Rückgängig") { modell.loesche(z, false, store: store) }.buttonStyle(.plain).font(schrift(15)).foregroundStyle(TafelFarbe.himmel)
            }
            .frame(minHeight: 52)
        } else if offen == z.id {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(z.titel) · \(z.wann)").font(schrift(14)).foregroundStyle(TafelFarbe.leise)
                HStack(spacing: 12) {
                    schritt("−", z) { neu = max(0, neu - z.schritt) }
                    Text(z.text(neu)).font(schrift(30)).foregroundStyle(.white).frame(maxWidth: .infinity)
                    schritt("+", z) { neu += z.schritt }
                }
                HStack {
                    Button("Löschen") { loesche(z) }.buttonStyle(.plain).foregroundStyle(TafelFarbe.koralle)
                    Spacer()
                    Button("Fertig") { schliesse() }.buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel)
                }
                .font(schrift(15)).frame(minHeight: 44)
            }
            .padding(.vertical, 12)
        } else {
            Button { schliesse(); offen = z.id; neu = z.zahl } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(z.titel).font(schrift(17)).foregroundStyle(.white).lineLimit(1)
                        Text(z.wann).font(schrift(14)).foregroundStyle(TafelFarbe.leise)
                    }
                    Spacer()
                    Text(z.text(z.zahl)).font(schrift(17)).foregroundStyle(TafelFarbe.zweit)
                }
                .padding(.vertical, 8).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: min(0, zug[z.id] ?? 0))
            .simultaneousGesture(DragGesture(minimumDistance: 20).onChanged { w in if abs(w.translation.width) > abs(w.translation.height) { zug[z.id] = w.translation.width } }
                .onEnded { w in
                    withAnimation(.easeOut(duration: 0.2)) { zug[z.id] = 0 }
                    if w.translation.width < -80, abs(w.translation.height) < abs(w.translation.width) { modell.loesche(z, true, store: store) }
                })
        }
    }

    private func schritt(_ zeichen: String, _ z: EintragZeile, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(zeichen).font(schrift(24)).foregroundStyle(.white).frame(width: 52, height: 52).background(Circle().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain).accessibilityLabel(zeichen == "+" ? "Mehr" : "Weniger")
    }

    private func loesche(_ z: EintragZeile) {
        offen = nil
        modell.loesche(z, true, store: store)
    }

    private func schliesse() {
        guard let id = offen, let z = modell.zeilen.first(where: { $0.id == id }) else { offen = nil; return }
        offen = nil
        if abs(neu - z.zahl) > 0.0001 { modell.setze(z, neu, store: store) }
    }
}
