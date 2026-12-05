import SwiftUI

struct TafelStatistik: View {
    var zahlen: [TafelZahl]
    var reihen: [TafelReihe]
    var jetzt: Double
    var laeufe: (() -> Void)?
    @State private var gewaehlt = 0
    @Environment(\.tafelSchrift) private var schrift
    @Environment(\.tafelMass) private var mass

    private var reihe: TafelReihe? { reihen.indices.contains(gewaehlt) ? reihen[gewaehlt] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: mass.schmal ? 36 : 52) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(zahlen.enumerated()), id: \.offset) { i, z in
                    Button { if gewaehlt == i, istLauf(z) { laeufe?() } else { withAnimation(.easeInOut(duration: 0.25)) { gewaehlt = i } } } label: { zahl(z, gewaehlt == i) }
                        .buttonStyle(.plain).accessibilityIdentifier("tafel-zahl-\(i)").accessibilityAddTraits(gewaehlt == i ? [.isButton, .isSelected] : .isButton)
                }
            }
            if let r = reihe {
                verlauf(r).id(gewaehlt).transition(.opacity).accessibilityIdentifier("tafel-verlauf")
            }
            if let l = laeufe, zahlen.indices.contains(gewaehlt), istLauf(zahlen[gewaehlt]) {
                Button(action: l) { Text("Laufen ›").font(schrift(mass.klein)).foregroundStyle(TafelFarbe.himmel).frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).padding(.top, -20).accessibilityIdentifier("tafel-laufen")
            }
        }
    }

    private func istLauf(_ z: TafelZahl) -> Bool { laeufe != nil && z.einheit == "km" }

    private func zahl(_ z: TafelZahl, _ an: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(z.anzeige ?? TafelLogik.zahlText(z.wert)).font(schrift(mass.gross)).foregroundStyle(an ? TafelFarbe.himmel : Color.white).lineLimit(1).minimumScaleFactor(0.6)
            if let n = z.ziel.map({ TafelLogik.zielText($0, z.einheit) }) ?? z.einheit { Text(n).font(schrift(mass.mittel)).foregroundStyle(TafelFarbe.zweit).lineLimit(1).minimumScaleFactor(0.7) }
            Text(z.titel).font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    private func verlauf(_ r: TafelReihe) -> some View {
        let werte = r.punkte.map(\.wert), spitze = max(werte.max() ?? 1, r.ziel ?? 0, 1), tiefe = r.menge ? 0 : min(werte.min() ?? 0, r.ziel ?? .infinity), spanne = max(spitze - tiefe, 0.0001)
        return VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                let hoehe: (Double) -> CGFloat = { g.size.height * CGFloat(($0 - tiefe) / spanne) }
                ZStack(alignment: .bottomLeading) {
                    if r.menge {
                        HStack(alignment: .bottom, spacing: max(3, g.size.width / CGFloat(max(r.punkte.count, 1)) * 0.3)) {
                            ForEach(Array(r.punkte.enumerated()), id: \.offset) { i, p in
                                RoundedRectangle(cornerRadius: 2).fill(i == r.punkte.count - 1 ? TafelFarbe.himmel : TafelFarbe.aus.opacity(0.7)).frame(height: max(3, hoehe(p.wert)))
                            }
                        }
                    } else {
                        let ort: (Int, Double) -> CGPoint = { i, w in CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(r.punkte.count - 1, 1)), y: g.size.height - hoehe(w) * 0.9 - 4) }
                        Path { p in for (i, q) in r.punkte.enumerated() { i == 0 ? p.move(to: ort(i, q.wert)) : p.addLine(to: ort(i, q.wert)) } }
                            .stroke(TafelFarbe.aus, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        if let l = r.punkte.last { Circle().fill(TafelFarbe.himmel).frame(width: 9, height: 9).position(ort(r.punkte.count - 1, l.wert)) }
                    }
                    if let z = r.ziel {
                        Rectangle().fill(TafelFarbe.leise.opacity(0.55)).frame(height: 1).offset(y: r.menge ? -hoehe(z) : -(hoehe(z) * 0.9 + 4))
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
            }
            .frame(height: 200)
            HStack {
                Text(r.punkte.first.map { TafelLogik.kurzTag($0.tag) } ?? "")
                Spacer()
                if let z = r.ziel { Text("Ziel \(TafelLogik.zahlText(z))") }
                Spacer()
                Text("diese Woche")
            }
            .font(schrift(mass.klein)).foregroundStyle(TafelFarbe.leise)
        }
    }
}
