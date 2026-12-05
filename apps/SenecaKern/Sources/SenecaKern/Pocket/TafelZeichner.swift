import SwiftUI

private struct TafelSchriftSchluessel: EnvironmentKey {
    static let defaultValue: @Sendable (CGFloat) -> Font = { .system(size: $0) }
}

extension EnvironmentValues {
    var tafelSchrift: @Sendable (CGFloat) -> Font {
        get { self[TafelSchriftSchluessel.self] }
        set { self[TafelSchriftSchluessel.self] = newValue }
    }
}

enum TafelGroesse {
    static let klein: CGFloat = 15, mittel: CGFloat = 20, gross: CGFloat = 40
}

struct TafelMass: Equatable {
    var klein = TafelGroesse.klein, mittel = TafelGroesse.mittel, gross = TafelGroesse.gross
    var schmal = false
    static let mac = TafelMass()
    static let telefon = TafelMass(klein: 14, mittel: 17, gross: 30, schmal: true)
}

private struct TafelMassSchluessel: EnvironmentKey {
    static let defaultValue = TafelMass.mac
}

extension EnvironmentValues {
    var tafelMass: TafelMass {
        get { self[TafelMassSchluessel.self] }
        set { self[TafelMassSchluessel.self] = newValue }
    }
}

struct TafelPuls: View {
    @State private var an = false
    var body: some View {
        Circle().fill(TafelFarbe.text).frame(width: 9, height: 9).opacity(an ? 1 : 0.3)
            .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: an)
            .onAppear { an = true }
    }
}

struct TafelZeichen: View {
    var art: TafelZeichenArt
    var body: some View {
        Group {
            switch art {
            case .dich: Circle().fill(TafelFarbe.bernstein).frame(width: 11, height: 11)
            case .haelt: HStack(spacing: 2.5) { Capsule().frame(width: 2.5, height: 11); Capsule().frame(width: 2.5, height: 11) }.foregroundStyle(TafelFarbe.text)
            case .laeuft: TafelPuls()
            case .naechstes: Circle().strokeBorder(TafelFarbe.leise, lineWidth: 1.5).frame(width: 9, height: 9)
            case .fertig: Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(TafelFarbe.leise)
            }
        }
        .frame(width: 28, alignment: .leading)
    }
}

struct TafelZeichner: View {
    var tafel: TafelDaten
    var jetzt: Double
    var hinweis: String?
    var laeufe: (() -> Void)?
    @Environment(\.tafelSchrift) private var schrift
    @Environment(\.tafelMass) private var mass

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            if let f = tafel.fehler {
                Text(TafelLogik.ruhig(f)).font(schrift(mass.mittel)).foregroundStyle(TafelFarbe.zweit).padding(.top, mass.schmal ? 28 : 40)
            } else {
                if case .reihen(let r)? = tafel.baustein {
                    TafelStatistik(zahlen: tafel.zahlen, reihen: r, jetzt: jetzt, laeufe: laeufe).padding(.top, mass.schmal ? 32 : 44)
                } else {
                    if !tafel.zahlen.isEmpty { zahlen.padding(.top, mass.schmal ? 32 : 44) }
                    if let b = tafel.baustein { baustein(b).padding(.top, mass.schmal ? 36 : 52) }
                }
            }
        }
        .accessibilityIdentifier("tafel-\(tafel.id)")
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let h = hinweis { Text(h).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.himmel).accessibilityIdentifier("tafel-hinweis") }
            if mass.schmal {
                Text(Anzeige.schreibung(tafel.titel)).font(schrift(mass.gross)).foregroundStyle(Color.white).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if tafel.fehler == nil { Text(TafelLogik.stand(tafel, jetzt)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise) }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(Anzeige.schreibung(tafel.titel)).font(schrift(mass.gross)).foregroundStyle(Color.white).lineLimit(2)
                    Spacer(minLength: 16)
                    if tafel.fehler == nil { Text(TafelLogik.stand(tafel, jetzt)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise) }
                }
            }
            if let s = tafel.satz, tafel.fehler == nil { Text(Anzeige.schreibung(s)).font(schrift(mass.mittel)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private var zahlen: some View {
        if mass.schmal { schmaleZahlen } else { breiteZahlen }
    }

    private var schmaleZahlen: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(tafel.zahlen) { z in
                VStack(alignment: .leading, spacing: 3) {
                    Text(TafelLogik.zahlText(z.wert)).font(schrift(mass.gross)).foregroundStyle(Color.white).lineLimit(1).minimumScaleFactor(0.6)
                    if let n = nach(z) { Text(Anzeige.schreibung(n)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true) }
                    Text(Anzeige.schreibung(z.titel)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var breiteZahlen: some View {
        HStack(alignment: .top, spacing: 56) {
            ForEach(tafel.zahlen) { z in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(TafelLogik.zahlText(z.wert)).font(schrift(mass.gross)).foregroundStyle(Color.white)
                        if let n = nach(z) { Text(n).font(schrift(mass.mittel)).foregroundStyle(TafelFarbe.zweit) }
                    }
                    Text(Anzeige.schreibung(z.titel)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise)
                }
            }
        }
    }

    private func nach(_ z: TafelZahl) -> String? {
        if let ziel = z.ziel { return TafelLogik.zielText(ziel, z.einheit) }
        return z.einheit
    }

    @ViewBuilder private func baustein(_ b: TafelBaustein) -> some View {
        switch b {
        case .liste(let zeilen, let mehr): liste(zeilen, mehr)
        case .vergleich(let balken): vergleich(balken)
        case .verlauf(let menge, let punkte): verlauf(menge, punkte)
        case .fortschritt(let fertig, let gesamt, let schritte): fortschritt(fertig, gesamt, schritte)
        case .reihen: EmptyView()
        }
    }

    private func liste(_ zeilen: [TafelZeile], _ mehr: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(zeilen) { z in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    TafelZeichen(art: TafelZeichenArt(rawValue: z.zeichen) ?? .naechstes)
                    if !mass.schmal { Text(z.wer ?? "").font(schrift(mass.klein)).foregroundStyle(TafelFarbe.zweit).frame(width: 112, alignment: .leading) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(z.titel).font(schrift(mass.mittel)).foregroundStyle(z.zeichen == "fertig" || z.zeichen == "naechstes" ? TafelFarbe.leise : Color.white).fixedSize(horizontal: false, vertical: true)
                        if mass.schmal, let w = z.wer, !w.isEmpty { Text(w).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.zweit).lineLimit(1) }
                        if let g = z.grund { Text(Anzeige.schreibung(g)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise).lineLimit(mass.schmal ? 2 : 1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, mass.schmal ? 9 : 6)
            }
            if mehr > 0 { Text("und \(mehr) weitere").font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise).padding(.top, 8).padding(.leading, 28) }
            if zeilen.isEmpty { Text("Nichts zu zeigen.").font(schrift(mass.mittel)).foregroundStyle(TafelFarbe.leise) }
        }
    }

    private func kurz(_ ms: Double) -> String {
        Calendar.current.isDate(HeuteTafelLogik.datum(ms), inSameDayAs: HeuteTafelLogik.datum(jetzt)) ? HeuteTafelLogik.uhr(ms) : TafelLogik.tagKurz(ms)
    }

    private func vergleich(_ balken: [TafelBalken]) -> some View {
        let spitze = max(balken.map(\.wert).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(balken.enumerated()), id: \.element.id) { i, b in
                HStack(spacing: mass.schmal ? 12 : 16) {
                    Text(Anzeige.schreibung(b.name)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.zweit).frame(width: mass.schmal ? 104 : 160, alignment: .leading).lineLimit(1)
                    GeometryReader { g in
                        Capsule().fill(i == 0 ? TafelFarbe.himmel : TafelFarbe.aus).frame(width: max(6, g.size.width * b.wert / spitze), height: 8).frame(maxHeight: .infinity, alignment: .center)
                    }.frame(height: 20)
                    Text(TafelLogik.zahlText(b.wert)).font(schrift(mass.mittel)).foregroundStyle(Color.white).frame(width: 48, alignment: .trailing)
                }
            }
        }
    }

    private func verlauf(_ menge: Bool, _ punkte: [TafelPunkt]) -> some View {
        let spitze = max(punkte.map(\.wert).max() ?? 1, 1), tiefe = punkte.map(\.wert).min() ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                if menge {
                    HStack(alignment: .bottom, spacing: max(3, g.size.width / CGFloat(max(punkte.count, 1)) * 0.25)) {
                        ForEach(Array(punkte.enumerated()), id: \.element.id) { i, p in
                            RoundedRectangle(cornerRadius: 2).fill(i == punkte.count - 1 ? TafelFarbe.himmel : TafelFarbe.aus)
                                .frame(height: max(3, g.size.height * p.wert / spitze))
                        }
                    }
                } else {
                    let spanne = max(spitze - tiefe, 0.0001)
                    let ort: (Int, Double) -> CGPoint = { i, w in CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(punkte.count - 1, 1)), y: g.size.height * (1 - CGFloat((w - tiefe) / spanne)) * 0.9 + 4) }
                    Path { p in for (i, q) in punkte.enumerated() { i == 0 ? p.move(to: ort(i, q.wert)) : p.addLine(to: ort(i, q.wert)) } }
                        .stroke(TafelFarbe.aus, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let l = punkte.last { Circle().fill(TafelFarbe.himmel).frame(width: 9, height: 9).position(ort(punkte.count - 1, l.wert)) }
                }
            }
            .frame(height: 180)
            if let a = punkte.first, let z = punkte.last {
                HStack { Text(TafelLogik.kurzTag(a.tag)); Spacer(); Text(TafelLogik.zahlText(z.wert)).foregroundStyle(TafelFarbe.himmel) }
                    .font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise)
            }
        }
    }

    private func fortschritt(_ fertig: Int, _ gesamt: Int, _ schritte: [TafelSchritt]) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 16) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(TafelFarbe.aus.opacity(0.45)).frame(height: 4)
                        Capsule().fill(TafelFarbe.himmel).frame(width: gesamt > 0 ? g.size.width * CGFloat(fertig) / CGFloat(gesamt) : 0, height: 4)
                    }.frame(maxHeight: .infinity, alignment: .center)
                }.frame(height: 20)
                Text("\(fertig) von \(gesamt)").font(schrift(mass.mittel)).foregroundStyle(Color.white)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(schritte) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        TafelZeichen(art: TafelZeichenArt(rawValue: s.zeichen) ?? .naechstes)
                        Text(s.name).font(schrift(mass.mittel)).foregroundStyle(s.zeichen == "fertig" ? TafelFarbe.leise : Color.white).frame(maxWidth: .infinity, alignment: .leading)
                        if let b = s.bis { Text(kurz(b)).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.zweit).padding(.leading, 16) }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}
