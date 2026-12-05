import SwiftUI

struct SnStatZahl: View {
    var wert: String
    var einheit: String
    var unter: String?
    var groesse: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(wert).font(Schrift.grotesk(groesse, .medium)).kerning(-groesse / 50).foregroundStyle(Color.white)
                Text(einheit).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise)
            }
            if let unter { Text(unter).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise) }
        }
    }
}

struct SnStatBalken: View {
    var werte: [Double]
    var farbe: Color
    var beschriftung: [String]?
    var ziel: Double?

    var body: some View {
        let hoch = max(werte.max() ?? 0, ziel ?? 0, 0.0001), leer = !werte.contains { $0 > 0 }
        VStack(spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .bottomLeading) {
                    if leer { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1) }
                    HStack(alignment: .bottom, spacing: werte.count > 20 ? 2 : 6) {
                        ForEach(Array(werte.enumerated()), id: \.offset) { _, v in
                            RoundedRectangle(cornerRadius: werte.count > 20 ? 1 : 3).fill(v > 0 ? farbe : Color.white.opacity(leer ? 0 : 0.12))
                                .frame(height: v > 0 ? max(4, g.size.height * v / hoch) : 2).frame(maxWidth: .infinity)
                        }
                    }
                    if let ziel {
                        Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1).offset(y: -g.size.height * ziel / hoch)
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
            }
            if let beschriftung {
                HStack(spacing: 6) { ForEach(beschriftung, id: \.self) { Text($0).font(Schrift.mono(10)).foregroundStyle(TafelFarbe.aus).frame(maxWidth: .infinity) } }
            }
        }
    }
}

struct SnWegZu100: View {
    var weg: [StatWegWoche]

    var body: some View {
        GeometryReader { g in
            let breite = g.size.width - 44, hoehe = g.size.height - 30, schritt = breite / CGFloat(max(1, weg.count))
            let y = { (v: Double) in (1 - CGFloat(v / 100)) * hoehe }
            let heute = weg.lastIndex { !$0.plan } ?? 0
            let bester = weg.indices.filter { !weg[$0].plan }.max { weg[$0].lang < weg[$1].lang }
            ZStack(alignment: .topLeading) {
                ForEach([30.0, 60.0], id: \.self) { v in
                    Rectangle().fill(Color.white.opacity(0.07)).frame(width: breite + 44, height: 1).offset(y: y(v))
                    Text("\(Int(v)) km").font(Schrift.mono(10)).foregroundStyle(TafelFarbe.aus).offset(y: y(v) - 15)
                }
                Path { p in p.move(to: CGPoint(x: 0, y: y(100))); p.addLine(to: CGPoint(x: breite + 30, y: y(100))) }.stroke(TafelFarbe.gruen.opacity(0.4), lineWidth: 1)
                Text("100 km am Stück").font(Schrift.mono(10)).foregroundStyle(TafelFarbe.gruen).offset(y: y(100) - 16)
                Text("ca. Juni").font(Schrift.mono(10)).foregroundStyle(TafelFarbe.gruen).position(x: breite + 4, y: y(100) - 12)
                Circle().fill(TafelFarbe.gruen).frame(width: 9, height: 9).position(x: breite + 30, y: y(100))
                ForEach(Array(weg.enumerated()), id: \.offset) { i, w in
                    let mitte = CGFloat(i) * schritt + schritt / 2 + 22
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 1.5).fill(w.km > 0 ? (w.plan ? TafelFarbe.himmel.opacity(0.22) : TafelFarbe.gruen.opacity(0.4)) : Color.white.opacity(0.1)).frame(height: max(2, hoehe * w.km / 100))
                        RoundedRectangle(cornerRadius: 1.5).fill(w.plan ? TafelFarbe.himmel.opacity(0.55) : TafelFarbe.gruen).frame(height: w.lang > 0 ? hoehe * w.lang / 100 : 0)
                    }
                    .frame(width: schritt * 0.62, height: hoehe, alignment: .bottom).position(x: mitte, y: hoehe / 2)
                    if i == 0 || StatistikLogik.monatKurz(w.iso) != StatistikLogik.monatKurz(weg[i - 1].iso) {
                        Text(StatistikLogik.monatKurz(w.iso)).font(Schrift.mono(10)).foregroundStyle(TafelFarbe.aus).position(x: mitte + 8, y: hoehe + 18)
                    }
                    if i == bester, w.lang > 0 {
                        Text(StatistikLogik.zahl(w.lang)).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.gruen).position(x: mitte, y: y(w.lang) - 10)
                    }
                    if i == heute {
                        Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: hoehe - y(70)).position(x: mitte, y: (hoehe + y(70)) / 2)
                        Text("HEUTE").font(Schrift.mono(10)).foregroundStyle(Color.white).position(x: mitte, y: y(70) - 10)
                    }
                }
            }
        }
    }
}
