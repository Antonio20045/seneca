import SwiftUI

struct SnUebersichtenSeite: View {
    @ObservedObject var modell: AppModell
    @ObservedObject private var seiten = SnSeitenModell.gemeinsam
    @ObservedObject private var store: SenecaStore
    @State private var tafelnDa = false
    @State private var tafelnAn = false

    init(modell: AppModell) {
        self.modell = modell
        _store = ObservedObject(wrappedValue: modell.store)
    }

    var body: some View {
        if seiten.seiten.isEmpty { SnTafelnSeite(store: store) }
        else {
            HStack(alignment: .top, spacing: 0) {
                liste.frame(width: 280)
                Group {
                    if tafelnAn { SnTafelnSeite(store: store) } else if let s = seiten.aktuell { SnSeiteFenster(modell: modell, info: s).id("fenster") }
                }
                .frame(maxWidth: .infinity)
            }
            .task(id: store.stand?.revision) { tafelnDa = ((try? await store.rufe("seneca.stand", params: ["geraet": "mac", "sicht": "tafel"])).flatMap { TafelSicht.lesen($0) }?.tafeln.isEmpty == false) }
            .accessibilityIdentifier("seite-uebersichten")
        }
    }

    private var liste: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(SeiteLogik.gruppen(seiten.seiten), id: \.titel) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(g.titel.uppercased()).font(Schrift.mono(11, .medium)).kerning(1.3).foregroundStyle(TafelFarbe.leise).padding(.bottom, 6)
                        ForEach(g.seiten) { s in zeile(s.titel, "\(s.von) · \(Self.wann(s.geaendert))", an: !tafelnAn && seiten.aktuell?.id == s.id, neu: s.neu && !seiten.angesehen.contains(s.id)) { tafelnAn = false; seiten.gewaehlt = s.id; seiten.ansehen(s.id, store: store) } }
                    }
                }
                if tafelnDa { zeile("Tafeln", "bisherige Statistik", an: tafelnAn, neu: false) { tafelnAn = true } }
            }
            .padding(.leading, 56).padding(.trailing, 20).padding(.top, 116).padding(.bottom, 140)
        }
    }

    private func zeile(_ titel: String, _ unter: String, an: Bool, neu: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titel).font(Schrift.grotesk(15, .medium)).foregroundStyle(an ? Color.white : TafelFarbe.zweit).lineLimit(2)
                    Text(unter).font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.leise).lineLimit(1)
                }
                Spacer(minLength: 0)
                if neu { Circle().fill(TafelFarbe.himmel).frame(width: 7, height: 7).padding(.top, 6) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(an ? Color.white.opacity(0.08) : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("seiten-zeile")
    }

    static func wann(_ ms: Double) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000)
        return Calendar.current.isDateInToday(d) ? "heute" : Calendar.current.isDateInYesterday(d) ? "gestern" : TafelLogik.tagKurz(ms)
    }
}

struct SnSeiteFenster: View {
    @ObservedObject var modell: AppModell
    var info: SeiteInfo
    @StateObject private var host = SeiteHost(speicher: SnSeitenModell.gemeinsam.speicher)
    @ObservedObject private var seiten = SnSeitenModell.gemeinsam
    @State private var quelle: SeiteQuelle?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf.padding(.horizontal, 40).padding(.top, 104).padding(.bottom, 14)
            ZStack {
                SeiteAnsicht(host: host)
                if case .fehler(let t) = host.zustand { Text(t).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise).frame(maxWidth: 420) }
                else if host.zustand == .laedt { Text("Lädt …").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.aus) }
            }
            .padding(.horizontal, 8).padding(.bottom, 96)
        }
        .onAppear {
            let q = seiten.probeQuelle ?? { let s = SnSeitenQuelle(modell: modell); s.seite = info; return s }()
            quelle = q
            host.quelle = q
            seiten.host = host
            host.zeige(info)
        }
        .onChange(of: info) { _, neu in (quelle as? SnSeitenQuelle)?.seite = neu; host.zeige(neu) }
        .onChange(of: modell.store.stand?.revision) { _, _ in host.aenderung() }
        .onChange(of: seiten.stoss) { _, _ in host.aenderung() }
        .onDisappear { host.schliesse() }
        .accessibilityIdentifier("seite-fenster")
    }

    private var kopf: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(info.titel).font(Schrift.grotesk(20)).foregroundStyle(Color.white).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 20)) { t in
                    let satz = SeiteLogik.hinweis(host.alter, jetzt: t.date.timeIntervalSince1970 * 1000, verbunden: seiten.verbunden(modell.store), getrenntSeit: seiten.getrennt(modell.store), grenzeS: AppRegel.wert("tafel_alt_min", 60) * 60)
                    Text([info.von, satz].compactMap { $0 }.joined(separator: " · ")).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).lineLimit(1)
                        .accessibilityIdentifier("seite-alter")
                }
                if let h = host.hinweis { Text(h).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.bernstein).lineLimit(2).accessibilityIdentifier("seite-hinweis") }
            }
            Spacer()
            Button { modell.zeigeGespraechSeite() } label: { Text("Gespräch ›").font(Schrift.grotesk(14, .medium)).foregroundStyle(TafelFarbe.himmel).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityIdentifier("seite-zum-chat")
        }
    }
}
