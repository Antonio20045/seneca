import SwiftUI

struct MeetingsSicht: View {
    var m: Metrics
    @ObservedObject var liste: MeetingListeModell
    @State private var detail = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Suchen in Titeln und Mitschriften", text: $liste.suche)
                    .font(Sundartha.grotesk(15)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Capsule().fill(Color.white.opacity(0.08))).accessibilityIdentifier("meetings-suche")
                ForEach(MeetingLogik.tage(liste.liste, jetzt: Date()), id: \.titel) { tag in
                    Text(tag.titel.uppercased()).font(Sundartha.grotesk(12, .medium)).kerning(1.2).foregroundStyle(TafelFarbe.leise).padding(.top, 26).padding(.bottom, 4)
                    ForEach(tag.meetings) { k in
                        Button { detail = true; Task { await liste.oeffne(k.id) } } label: { zeile(k) }.buttonStyle(.plain).accessibilityIdentifier("meeting-\(k.aufnahme)")
                    }
                }
                if liste.geladen && liste.liste.isEmpty {
                    Text(liste.suche.isEmpty ? "Noch keine Meetings. Am Mac aufgenommen, stehen sie hier mit Mitschrift und Zusammenfassung." : "Kein Meeting enthält „\(liste.suche)“.")
                        .font(Sundartha.grotesk(TafelMass.telefon.mittel)).foregroundStyle(TafelFarbe.leise).padding(.top, 26).fixedSize(horizontal: false, vertical: true)
                }
                if let f = liste.fehler { Text(f).font(Sundartha.grotesk(14)).foregroundStyle(Sundartha.koralle).padding(.top, 18).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, m.safeBottom + 56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheet(isPresented: $detail) { MeetingDetailSicht(liste: liste) }
        .accessibilityIdentifier("seite-meetings")
    }

    private func zeile(_ k: MeetingKopf) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k.titel).font(Sundartha.grotesk(TafelMass.telefon.mittel, .medium)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
            Text(MeetingLogik.zeile(k)).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
            if let t = k.treffer { Text(t).font(Sundartha.serif(15, italic: true)).foregroundStyle(TafelFarbe.text).lineLimit(2) }
            Text(MeetingLogik.senecaSatz(k.seneca, stand: k.stand)).font(Sundartha.grotesk(13)).foregroundStyle(k.seneca?.zustand == "erledigt" ? TafelFarbe.gruen : TafelFarbe.leise).lineLimit(2)
        }
        .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

struct MeetingDetailSicht: View {
    @ObservedObject var liste: MeetingListeModell
    @State private var offenePunkt: Int?
    @Environment(\.dismiss) private var zu

    var body: some View {
        ZStack(alignment: .topLeading) {
            TafelGrund()
            if let m = liste.offen, !liste.laedtOffen { inhalt(m) } else { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 120) }
            Button("Schließen") { zu() }.font(Sundartha.grotesk(15)).foregroundStyle(TafelFarbe.himmel).padding(.horizontal, 24).frame(minHeight: 44)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 8).accessibilityIdentifier("meeting-schliessen")
        }
        .presentationBackground(.clear)
        .accessibilityIdentifier("meeting-detail")
    }

    private func inhalt(_ m: MeetingVoll) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text((MeetingLogik.tagTitel(MeetingLogik.datum(m.beginn), jetzt: Date()) + " · " + MeetingLogik.dauer(m.dauer_s)).uppercased())
                    .font(Sundartha.grotesk(12, .medium)).kerning(1.2).foregroundStyle(Sundartha.koralle).padding(.bottom, 8)
                Text(m.titel).font(Sundartha.serif(32)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Text("Sprecher: " + m.sprecher.joined(separator: ", ")).font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 6)
                Text(MeetingLogik.senecaSatz(m.seneca, stand: m.stand)).font(Sundartha.grotesk(15)).foregroundStyle(m.seneca?.zustand == "erledigt" ? TafelFarbe.gruen : TafelFarbe.text).padding(.top, 10)
                if !m.worum.isEmpty { titel("WORUM ES GING"); Text(m.worum).font(Sundartha.grotesk(16)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true) }
                punkte("ENTSCHEIDUNGEN", m.entscheidungen)
                punkte("AUFGABEN", m.aufgaben.map(\.text))
                ergebnisse(m.seneca?.punkte ?? [])
                punkte("OFFENE FRAGEN", m.offen)
                titel("MITSCHRIFT")
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(m.mitschrift.enumerated()), id: \.offset) { _, b in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(b.wer + " · " + MeetingLogik.uhr(b.t)).font(Sundartha.grotesk(13, .medium)).foregroundStyle(TafelFarbe.leise)
                            ForEach(MeetingLogik.absaetze(b.text), id: \.self) { Text($0).font(Sundartha.grotesk(16)).foregroundStyle(TafelFarbe.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 64).padding(.bottom, 80)
        }
    }

    private func titel(_ t: String) -> some View {
        Text(t).font(Sundartha.grotesk(12, .medium)).kerning(1.2).foregroundStyle(TafelFarbe.leise).padding(.top, 28).padding(.bottom, 8)
    }

    @ViewBuilder private func ergebnisse(_ l: [MeetingPunkt]) -> some View {
        if !l.isEmpty {
            titel("WAS DARAUS WURDE")
            ForEach(Array(l.enumerated()), id: \.offset) { i, p in
                Button { offenePunkt = offenePunkt == i ? nil : i } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 10) { Text("–").foregroundStyle(TafelFarbe.leise); Text(MeetingLogik.punktZeile(p)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true) }
                        if offenePunkt == i, let z = p.ziel { Text(z.art == "datei" ? "Liegt am Mac in der Ablage: \(z.pfad ?? "")" : "Siehe den Auftrag in Team und Projekte.").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.himmel).padding(.leading, 20) }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).font(Sundartha.grotesk(16)).padding(.vertical, 3)
            }
        }
    }

    @ViewBuilder private func punkte(_ t: String, _ l: [String]) -> some View {
        if !l.isEmpty {
            titel(t)
            ForEach(Array(l.enumerated()), id: \.offset) { _, x in
                HStack(alignment: .top, spacing: 10) { Text("–").foregroundStyle(TafelFarbe.leise); Text(x).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true) }
                    .font(Sundartha.grotesk(16)).padding(.vertical, 3)
            }
        }
    }
}
