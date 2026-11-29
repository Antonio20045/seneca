import MapKit
import SwiftUI

struct MeineLaeufe: View {
    var zurueck: () -> Void
    @StateObject private var v = LaufVerlauf()
    @State private var offen: MeinLauf?

    var body: some View {
        ZStack {
            liste
            if let l = offen {
                MeinLaufDetail(lauf: l, v: v) { Bewegung.mit(.wechsel) { offen = nil } }
                    .background(TafelGrund()).transition(.move(edge: .trailing))
            }
        }
        .task {
            await v.laden()
            #if DEBUG
            if ProcessInfo.processInfo.environment["SENECA_DEMO_LAUF"] == "meine-einzel" { offen = v.laeufe?.first }
            #endif
        }
    }

    private var liste: some View {
        let alle = v.laeufe ?? []
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                LaufZurueck(text: "Laufen", tun: zurueck)
                Text("MEINE LÄUFE · AUS APPLE HEALTH").mono(11, abstand: 1.1).foregroundStyle(TafelFarbe.leise).padding(.top, 10)
                if v.laeufe == nil {
                    Text("Lädt …").font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 20)
                } else if alle.isEmpty {
                    TafelSatz(vor: "Noch kein Lauf", akzent: "in Apple Health.").padding(.top, 8)
                    Text("Läufe von Garmin, Strava oder aus Seneca erscheinen hier, sobald sie in Health liegen. Falls nicht: Einstellungen › Health › Datenzugriff › Seneca › Training und Route erlauben.")
                        .font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 16)
                } else {
                    TafelSatz(vor: "\(alle.count) Läufe, \(LaufRechnen.zahl(alle.reduce(0) { $0 + $1.meter } / 1000, 0)) km.", akzent: "Der letzte am \(LaufRechnen.datum(alle[0].start, "d. MMMM")).")
                        .padding(.top, 8).padding(.bottom, 8)
                    ForEach(monate(alle), id: \.id) { m in
                        HStack {
                            Text(m.name.uppercased()).mono(11, abstand: 1.1).foregroundStyle(TafelFarbe.zweit)
                            Spacer()
                            Text("\(LaufRechnen.zahl(m.laeufe.reduce(0) { $0 + $1.meter } / 1000)) KM · \(m.laeufe.count)").mono(11).foregroundStyle(TafelFarbe.leise)
                        }
                        .padding(.top, 22).padding(.bottom, 6)
                        ForEach(m.laeufe) { zeile($0) }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
    }

    private func monate(_ l: [MeinLauf]) -> [(id: String, name: String, laeufe: [MeinLauf])] {
        var m: [(id: String, name: String, laeufe: [MeinLauf])] = []
        for x in l {
            let id = LaufRechnen.datum(x.start, "yyyy-MM")
            if m.last?.id == id { m[m.count - 1].laeufe.append(x) } else { m.append((id, LaufRechnen.datum(x.start, "MMMM yyyy"), [x])) }
        }
        return m
    }

    private func zeile(_ l: MeinLauf) -> some View {
        Button { Bewegung.mit(.wechsel) { offen = l } } label: {
            HStack(spacing: 14) {
                Text(LaufRechnen.datum(l.start, "EEEEEE").replacingOccurrences(of: ".", with: "").uppercased() + LaufRechnen.datum(l.start, " d.")).mono(11).foregroundStyle(TafelFarbe.leise).frame(width: 52, alignment: .leading)
                ZStack {
                    if let f = v.formen[l.id], !f.isEmpty { StreckenForm(form: f, breite: 1.2) } else { Circle().strokeBorder(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [2, 2])) }
                }
                .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(LaufRechnen.zahl(l.meter / 1000, 2)) km").font(Sundartha.grotesk(16, .medium)).monospacedDigit().foregroundStyle(.white)
                    Text("\(LaufRechnen.dauer(l.s)) · \(LaufRechnen.pace(l.pace)) pro km").font(Sundartha.grotesk(12)).foregroundStyle(TafelFarbe.leise)
                }
                Spacer()
                Text("›").font(Sundartha.grotesk(15)).foregroundStyle(TafelFarbe.aus)
            }
            .frame(height: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
        .task { await v.formLaden(l.id) }
        .accessibilityIdentifier("mein-lauf")
    }
}

struct MeinLaufDetail: View {
    var lauf: MeinLauf
    @ObservedObject var v: LaufVerlauf
    var schliessen: () -> Void
    @State private var d: LaufDetail?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LaufZurueck(text: "Meine Läufe", tun: schliessen)
                Text("\(LaufRechnen.datum(lauf.start, "EEEE, d. MMMM · HH:mm").uppercased()) · \(lauf.quelle.uppercased())").mono(11, abstand: 1.1).foregroundStyle(TafelFarbe.leise).padding(.top, 10)
                TafelSatz(vor: "\(LaufRechnen.zahl(lauf.meter / 1000, 2)) km in \(LaufRechnen.dauer(lauf.s)).", akzent: "Pace \(LaufRechnen.pace(lauf.pace)).").padding(.top, 8).padding(.bottom, 18)
                karte
                werte
                splits
                puls
            }
            .padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .accessibilityAction(.escape, schliessen)
        .task { d = await v.detail(lauf.id) }
    }

    @ViewBuilder private var karte: some View {
        let k = (d?.orte ?? []).map(\.coordinate)
        if k.count > 1 {
            Map(initialPosition: .rect(MKPolyline(coordinates: k, count: k.count).boundingMapRect.insetBy(dx: -400, dy: -400)), interactionModes: []) {
                MapPolyline(coordinates: k).stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Annotation("", coordinate: k[0]) { Circle().fill(TafelFarbe.gruen).frame(width: 9, height: 9) }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            .accessibilityIdentifier("mein-lauf-karte")
        } else if d != nil {
            Text("Keine Strecke für diesen Lauf in Apple Health.").font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise)
        }
    }

    private var werte: some View {
        let p = d?.pulsMittel, m = d?.pulsMax
        let zellen: [(String, String)] = [(LaufRechnen.zahl(lauf.meter / 1000, 2), "km"), (LaufRechnen.dauer(lauf.s), "Zeit"), (LaufRechnen.pace(lauf.pace), "Pace pro km"),
                                          (p.map { "\(Int($0.rounded()))" } ?? "–", "Ø Puls"), (m.map { "\(Int($0))" } ?? "–", "Höchster Puls"), ((d?.aufstieg ?? 0) > 0 ? "\(Int(d!.aufstieg))" : "–", "Meter hoch")]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: 3), alignment: .leading, spacing: 16) {
            ForEach(Array(zellen.enumerated()), id: \.offset) { _, z in
                VStack(alignment: .leading, spacing: 4) {
                    Text(z.0).font(Sundartha.grotesk(22, .medium)).monospacedDigit().foregroundStyle(.white)
                    Text(z.1).font(Sundartha.grotesk(12)).foregroundStyle(TafelFarbe.leise)
                }
            }
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1) }
        .padding(.top, 8)
    }

    @ViewBuilder private var splits: some View {
        if let km = d?.km, !km.isEmpty {
            let schnell = km.min() ?? 0, langsam = km.max() ?? 1
            LaufTitel(text: "Kilometer")
            VStack(spacing: 3) {
                ForEach(Array(km.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").mono(11).foregroundStyle(TafelFarbe.aus).frame(width: 22, alignment: .leading)
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 2).fill(s == schnell && km.count > 1 ? Color.white : TafelFarbe.himmel.opacity(0.55))
                                .frame(width: g.size.width * (0.35 + 0.65 * schnell / max(s, 1)) * (langsam > 0 ? 1 : 0), height: 4).frame(maxHeight: .infinity)
                        }
                        Text(LaufRechnen.pace(s)).mono(11).foregroundStyle(s == schnell && km.count > 1 ? .white : TafelFarbe.leise).frame(width: 40, alignment: .trailing)
                    }
                    .frame(height: 17)
                    .accessibilityIdentifier("mein-km-\(i + 1)")
                }
            }
        }
    }

    @ViewBuilder private var puls: some View {
        if let p = d?.puls, p.count > 2 {
            let punkte = LaufVerlaufRechnen.ausduennen(p), lo = (p.map { $0[1] }.min() ?? 0) - 5, hi = (p.map { $0[1] }.max() ?? 1) + 5, ende = max(1, p.last?[0] ?? 1)
            LaufTitel(text: "Puls", rechts: "\(Int(lo + 5)) BIS \(Int(hi - 5)) SCHLÄGE")
            GeometryReader { g in
                Path { pfad in
                    pfad.addLines(punkte.map { CGPoint(x: g.size.width * $0[0] / ende, y: g.size.height * (1 - ($0[1] - lo) / (hi - lo))) })
                }
                .stroke(TafelFarbe.jetzt, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
            .frame(height: 90)
            .accessibilityIdentifier("mein-puls")
        } else if d != nil {
            Text("Kein Puls in diesem Lauf.").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 20)
        }
    }
}
