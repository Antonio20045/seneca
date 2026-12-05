import SwiftUI

struct ProjektDetail: View {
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
    private var heute: Date { Date(timeIntervalSince1970: jetzt / 1000) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: zurueck) {
                    HStack(spacing: 6) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium)); Text("Projekte").font(Sundartha.grotesk(15)) }
                        .foregroundStyle(TafelFarbe.leise).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("projekt-zurueck").accessibilityLabel("Zurück zu Projekte")
                Text([p.name, p.untertitel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 14)
                if let w = p.worum { Text(w).font(Sundartha.serif(30)).zeilenHoehe(35, schrift: 30).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
                if let s = p.satz { Text(s).font(Sundartha.grotesk(15)).zeilenHoehe(22, schrift: 15).foregroundStyle(TafelFarbe.himmel).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
                Text(Self.fortschritt(phasen)).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 8)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(phasen.enumerated()), id: \.offset) { i, ph in meilenstein(i, ph) }
                }
                .overlay(alignment: .top) { linie.frame(height: 1) }
                .padding(.top, 28)
            }
            .padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TafelGrund())
        .foregroundStyle(TafelFarbe.text)
        .accessibilityIdentifier("seite-projekt-detail")
        .accessibilityAction(.escape) { zurueck() }
    }

    static func fortschritt(_ ph: [SenecaStand.Phase]) -> String {
        let alle = ph.flatMap { $0.eintraege ?? [] }, fertig = alle.filter(\.erledigt).count
        let i = ph.firstIndex { $0.zustand == "jetzt" } ?? ph.firstIndex { $0.zustand != "fertig" }
        let teile = [i.map { "Meilenstein \($0 + 1) von \(ph.count)" }, alle.isEmpty ? nil : "\(fertig) von \(alle.count) Einheiten geschafft"].compactMap { $0 }
        return teile.isEmpty ? "Noch keine Meilensteine eingetragen." : teile.joined(separator: " · ")
    }

    private func zeichen(_ zustand: String) -> some View {
        Group {
            switch zustand {
            case "fertig": Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(TafelFarbe.gruen)
            case "jetzt": Circle().fill(TafelFarbe.himmel).frame(width: 8, height: 8)
            default: Circle().strokeBorder(TafelFarbe.leise, lineWidth: 1.2).frame(width: 8, height: 8)
            }
        }
        .frame(width: 22, alignment: .leading)
    }

    private func meilenstein(_ i: Int, _ ph: SenecaStand.Phase) -> some View {
        let offen = (i == aktuell) != umgeschaltet.contains(i), e = ph.eintraege ?? []
        return VStack(alignment: .leading, spacing: 0) {
            Button { if umgeschaltet.contains(i) { umgeschaltet.remove(i) } else { umgeschaltet.insert(i) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    zeichen(ph.zustand)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ph.name).font(Sundartha.grotesk(18, i == aktuell ? .medium : .regular)).foregroundStyle(ph.zustand == "offen" ? TafelFarbe.zweit : .white).fixedSize(horizontal: false, vertical: true)
                        if let z = ph.ziel { Text(z).font(Sundartha.grotesk(13)).zeilenHoehe(18, schrift: 13).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true) }
                        let rest = [ph.bis.map { "bis \(Self.datum($0))" }, e.isEmpty ? nil : "\(e.filter(\.erledigt).count) von \(e.count)"].compactMap { $0 }.joined(separator: " · ")
                        if !rest.isEmpty { Text(rest).font(Sundartha.grotesk(12)).monospacedDigit().foregroundStyle(TafelFarbe.aus).padding(.top, 2) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44, alignment: .top).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("meilenstein-\(i)")
            if offen { einheiten(e).padding(.top, 14) }
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
    }

    @ViewBuilder private func einheiten(_ e: [SenecaStand.Einheit]) -> some View {
        let tage = Dictionary(grouping: e) { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0.wann / 1000)) }.sorted { $0.key < $1.key }
        if tage.isEmpty {
            Text("Noch keine Einheiten eingetragen.").font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(tage, id: \.key) { t in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Self.tagLabel(t.key, heute: heute)).font(Sundartha.grotesk(13, .medium))
                            .foregroundStyle(Calendar.current.isDate(t.key, inSameDayAs: heute) ? TafelFarbe.himmel : TafelFarbe.leise).padding(.bottom, 2)
                        ForEach(t.value.sorted { $0.wann < $1.wann }) { einheit($0) }
                    }
                }
            }
        }
    }

    private func einheit(_ x: SenecaStand.Einheit) -> some View {
        let auf = aufgeklappt.contains(x.id), hatDetails = !(x.details ?? "").isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button { haken(x, !x.erledigt) } label: {
                    Image(systemName: x.erledigt ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(x.erledigt ? TafelFarbe.gruen : TafelFarbe.leise)
                        .frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("haken-\(x.titel)").accessibilityLabel(x.erledigt ? "\(x.titel), geschafft" : "\(x.titel) abhaken")
                Button { if x.termin_id != nil { zumTermin(x) } else if hatDetails { umklappen(x) } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Self.uhrzeit(x.wann)).font(Sundartha.grotesk(13)).monospacedDigit().foregroundStyle(TafelFarbe.leise)
                        Text(x.titel).font(Sundartha.grotesk(16)).foregroundStyle(x.erledigt ? TafelFarbe.zweit : .white).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        if let d = x.dauer_min { Text("\(Int(d)) min").font(Sundartha.grotesk(12)).monospacedDigit().foregroundStyle(TafelFarbe.leise) }
                    }
                    .padding(.vertical, 10).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("einheit-\(x.titel)")
                if hatDetails {
                    Button { umklappen(x) } label: {
                        Image(systemName: auf ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .medium)).foregroundStyle(TafelFarbe.leise).frame(width: 36, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("details-\(x.titel)").accessibilityLabel(auf ? "Details zuklappen" : "Details zeigen")
                }
            }
            if auf, let d = x.details {
                Text(d).font(Sundartha.grotesk(14)).zeilenHoehe(20, schrift: 14).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true).padding(.leading, 44).padding(.trailing, 12).padding(.bottom, 8)
            }
        }
    }

    private func umklappen(_ x: SenecaStand.Einheit) {
        Bewegung.mit(.klein) { if aufgeklappt.contains(x.id) { aufgeklappt.remove(x.id) } else { aufgeklappt.insert(x.id) } }
    }

    private static func format(_ muster: String, _ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = muster; return f.string(from: d)
    }
    static func datum(_ ms: Double) -> String { format("d. MMMM", Date(timeIntervalSince1970: ms / 1000)) }
    static func uhrzeit(_ ms: Double) -> String { format("HH:mm", Date(timeIntervalSince1970: ms / 1000)) }
    static func tagLabel(_ tag: Date, heute: Date) -> String {
        let n = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: heute), to: tag).day ?? 0
        return n == 0 ? "Heute" : n == 1 ? "Morgen" : n == -1 ? "Gestern" : format("EEEE, d. MMM", tag)
    }
}
