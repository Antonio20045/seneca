import SwiftUI

private extension View {
    func hoehe(_ punkte: CGFloat) -> some View { lineHeight(.exact(points: punkte)) }
}

struct SnProjektDetail: View {
    var p: SenecaStand.Projekt
    var jetzt: Double
    var zurueck: () -> Void
    var haken: (SenecaStand.Einheit, Bool) -> Void
    var zumTermin: (SenecaStand.Einheit) -> Void
    @State private var umgeschaltet: Set<Int>
    @State private var aufgeklappt: Set<String>

    init(p: SenecaStand.Projekt, jetzt: Double, zurueck: @escaping () -> Void, haken: @escaping (SenecaStand.Einheit, Bool) -> Void, zumTermin: @escaping (SenecaStand.Einheit) -> Void,
         umgeschaltet: Set<Int> = [], aufgeklappt: Set<String> = []) {
        self.p = p; self.jetzt = jetzt; self.zurueck = zurueck; self.haken = haken; self.zumTermin = zumTermin
        _umgeschaltet = State(initialValue: umgeschaltet); _aufgeklappt = State(initialValue: aufgeklappt)
    }

    private var phasen: [SenecaStand.Phase] { p.phasen ?? [] }
    private var aktuell: Int? { phasen.firstIndex { $0.zustand == "jetzt" } ?? phasen.firstIndex { $0.zustand != "fertig" } }
    private let linie = Color.white.opacity(0.10)

    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: zurueck) { Text("← Projekte").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise) }
                        .buttonStyle(.plain).accessibilityIdentifier("projekt-zurueck")
                    Text(klar: [p.name, p.untertitel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 36)
                    if let w = p.worum { Text(klar: w).font(Schrift.serif(40)).hoehe(48).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.top, 10) }
                    if let s = p.satz { Text(klar: s).font(Schrift.grotesk(17)).hoehe(26).foregroundStyle(TafelFarbe.himmel).fixedSize(horizontal: false, vertical: true).padding(.top, 14) }
                    Text(Self.fortschritt(phasen)).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(phasen.enumerated()), id: \.offset) { i, ph in meilenstein(i, ph) }
                    }
                    .overlay(alignment: .top) { linie.frame(height: 1) }
                    .padding(.top, 40)
                }
                .frame(width: min(780, g.size.width - 48), alignment: .leading)
                .padding(.top, 104).padding(.bottom, 140)
                .frame(width: g.size.width)
            }
            .snRandAus()
        }
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.26, 0), (0.11, 0.14), (0, 0.30)]))
        .foregroundStyle(TafelFarbe.text)
        .background { Button("", action: zurueck).keyboardShortcut(.cancelAction).opacity(0) }
        .accessibilityIdentifier("seite-projekt-detail")
    }

    static func fortschritt(_ ph: [SenecaStand.Phase]) -> String {
        let alle = ph.flatMap { $0.eintraege ?? [] }, fertig = alle.filter(\.erledigt).count
        let i = ph.firstIndex { $0.zustand == "jetzt" } ?? ph.firstIndex { $0.zustand != "fertig" }
        let teile = [i.map { "Meilenstein \($0 + 1) von \(ph.count)" }, alle.isEmpty ? nil : "\(fertig) von \(alle.count) Einheiten geschafft"].compactMap { $0 }
        return teile.isEmpty ? "Noch keine Meilensteine eingetragen." : teile.joined(separator: " · ")
    }

    private func meilenstein(_ i: Int, _ ph: SenecaStand.Phase) -> some View {
        let offen = (i == aktuell) != umgeschaltet.contains(i), e = ph.eintraege ?? []
        return VStack(alignment: .leading, spacing: 0) {
            Button { if umgeschaltet.contains(i) { umgeschaltet.remove(i) } else { umgeschaltet.insert(i) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    TafelZeichen(art: ph.zustand == "fertig" ? .fertig : ph.zustand == "jetzt" ? .laeuft : .naechstes)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(klar: ph.name).font(Schrift.grotesk(20, i == aktuell ? .medium : .regular)).foregroundStyle(ph.zustand == "offen" ? TafelFarbe.zweit : .white)
                        if let z = ph.ziel { Text(klar: z).font(Schrift.grotesk(14)).hoehe(20).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 24)
                    VStack(alignment: .trailing, spacing: 4) {
                        if let b = ph.bis { Text("bis \(Self.datum(b))").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.zweit) }
                        if !e.isEmpty { Text("\(e.filter(\.erledigt).count) von \(e.count)").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise) }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("meilenstein-\(i)")
            if offen { einheiten(e).padding(.leading, 28).padding(.top, 18) }
        }
        .padding(.vertical, 22)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
    }

    @ViewBuilder private func einheiten(_ e: [SenecaStand.Einheit]) -> some View {
        let tage = Dictionary(grouping: e) { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0.wann / 1000)) }.sorted { $0.key < $1.key }
        if tage.isEmpty {
            Text("Noch keine Einheiten eingetragen.").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise)
        } else {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(tage, id: \.key) { t in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Formate.tagesLabel(t.key.timeIntervalSince1970 * 1000, jetzt: Date(timeIntervalSince1970: jetzt / 1000)))
                            .font(Schrift.grotesk(13, .medium)).foregroundStyle(Calendar.current.isDate(t.key, inSameDayAs: Date(timeIntervalSince1970: jetzt / 1000)) ? TafelFarbe.himmel : TafelFarbe.leise).padding(.bottom, 4)
                        ForEach(t.value.sorted { $0.wann < $1.wann }) { einheit($0) }
                    }
                }
            }
        }
    }

    private func einheit(_ x: SenecaStand.Einheit) -> some View {
        let auf = aufgeklappt.contains(x.id), hatDetails = !(x.details ?? "").isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Button { haken(x, !x.erledigt) } label: {
                    Image(systemName: x.erledigt ? "checkmark.circle.fill" : "circle").font(.system(size: 17)).foregroundStyle(x.erledigt ? TafelFarbe.gruen : TafelFarbe.leise)
                }
                .buttonStyle(.plain).accessibilityIdentifier("haken-\(x.titel)")
                Text(Formate.hhmm(x.wann)).font(Schrift.mono(13)).foregroundStyle(TafelFarbe.leise).frame(width: 42, alignment: .leading)
                Button { if x.termin_id != nil { zumTermin(x) } else if hatDetails { umklappen(x) } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(klar: x.titel).font(Schrift.grotesk(16)).foregroundStyle(x.erledigt ? TafelFarbe.zweit : .white).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 12)
                        if let d = x.dauer_min { Text("\(Int(d)) min").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("einheit-\(x.titel)")
                if hatDetails {
                    Button { umklappen(x) } label: { Image(systemName: auf ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .medium)).foregroundStyle(TafelFarbe.leise).frame(width: 22, height: 22) }
                        .buttonStyle(.plain).accessibilityIdentifier("details-\(x.titel)")
                }
            }
            if auf, let d = x.details {
                Text(klar: d).font(Schrift.grotesk(14)).hoehe(21).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true).padding(.leading, 17 + 14 + 42 + 14).padding(.trailing, 36).padding(.top, 6)
            }
        }
        .padding(.vertical, 9)
    }

    private func umklappen(_ x: SenecaStand.Einheit) {
        if aufgeklappt.contains(x.id) { aufgeklappt.remove(x.id) } else { aufgeklappt.insert(x.id) }
    }

    static func datum(_ ms: Double) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d. MMMM"; return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}
