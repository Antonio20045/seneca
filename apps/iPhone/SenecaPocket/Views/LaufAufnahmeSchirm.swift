import MapKit
import SwiftUI

struct LaufStartKnopf: View {
    var plan: LaufPlan?
    var liste: [LaufDaten.Zeile]

    var body: some View {
        Button { LaufAufnahme.shared.vorbereiten(plan: plan, liste: liste) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lauf starten").font(Sundartha.grotesk(20, .medium))
                    Text(plan.map { "Heute: \($0.titel)" } ?? "Freier Lauf mit Karte und Ansagen").font(Sundartha.grotesk(13)).opacity(0.7)
                }
                Spacer()
                Image(systemName: "play.fill").font(.system(size: 20))
            }
            .foregroundStyle(Sundartha.aufHell)
            .padding(.horizontal, 22).frame(height: 72)
            .background(Sundartha.gruen, in: RoundedRectangle(cornerRadius: Stil.radius.gross, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("lauf-oeffnen")
    }
}

struct LaufAufnahmeSchirm: View {
    @ObservedObject private var a = LaufAufnahme.shared

    var body: some View {
        if a.phase != .aus {
            ZStack {
                Sundartha.grund.ignoresSafeArea()
                switch a.phase {
                case .bereit: LaufBereit(a: a)
                case .zaehlt(let n):
                    Text("\(n)").font(Sundartha.grotesk(220, .light)).foregroundStyle(Sundartha.ink).contentTransition(.numericText()).accessibilityIdentifier("lauf-countdown")
                case .laeuft: LaufUnterwegs(a: a)
                case .fertig: LaufFertig(a: a)
                case .aus: EmptyView()
                }
            }
            .transition(.move(edge: .bottom))
        }
    }
}

private struct LaufWert: View {
    var wert: String
    var name: String
    var groesse: CGFloat = 40
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(wert).font(Sundartha.grotesk(groesse, .light)).monospacedDigit().foregroundStyle(Sundartha.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(name).mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.leise)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LaufRund: View {
    var text: String
    var farbe: Color
    var groesse: CGFloat = 96
    var body: some View {
        Text(text).font(Sundartha.grotesk(groesse > 120 ? 30 : 17, .medium)).foregroundStyle(Sundartha.aufHell)
            .frame(width: groesse, height: groesse).background(farbe, in: Circle())
    }
}

private struct LaufBereit: View {
    @ObservedObject var a: LaufAufnahme
    @ObservedObject private var gurt = PulsGurt.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                LaufZurueck(text: "Zurück") { Bewegung.mit(.wechsel) { a.abbrechen() } }
                Spacer()
                gps
            }
            Text("Bereit, wenn du es bist.").font(Sundartha.serif(34)).foregroundStyle(Sundartha.ink).padding(.top, 28)
            VStack(spacing: 0) {
                if let p = a.plan {
                    wahl("Heute vom Trainer", [p.titel, p.pace.map { "Pace \(LaufRechnen.pace($0))" }].compactMap { $0 }.joined(separator: " · "), a.trainerGewaehlt) { a.trainerGewaehlt = true }
                }
                wahl("Freier Lauf", a.plan == nil ? "Der Trainer hat für heute nichts geplant." : "Ohne Ziel, einfach laufen.", !a.trainerGewaehlt || a.plan == nil) { a.trainerGewaehlt = false }
            }
            .padding(.top, 24)
            VStack(spacing: 16) {
                Toggle("Auto-Pause", isOn: $a.autoPause)
                Toggle("Ansage je Kilometer", isOn: $a.ansagen)
            }
            .padding(.top, 22)
            pulsZeile.padding(.top, 22)
            Spacer()
            Button { a.starten() } label: { LaufRund(text: "Start", farbe: Sundartha.gruen, groesse: 168) }
                .buttonStyle(.plain).frame(maxWidth: .infinity).padding(.bottom, 40)
                .accessibilityIdentifier("lauf-start")
        }
        .font(Sundartha.grotesk(16)).foregroundStyle(Sundartha.ink).tint(Sundartha.gruen)
        .padding(.horizontal, Stil.rand).padding(.top, 8)
    }

    private var pulsZeile: some View {
        let (farbe, text, hinweis): (Color, String, String?) = switch gurt.stand {
        case .verbunden(let n): (Sundartha.gruen, "PULS VERBUNDEN · \(gurt.bpm.map { "\($0)" } ?? n.uppercased())", nil)
        case .keinBluetooth: (Sundartha.bernstein, "Bluetooth aus oder nicht erlaubt", "Nur für einen Pulsgurt nötig. Zum Einschalten: iPhone-Einstellungen › Seneca › Bluetooth.")
        default: (Stil.tinte.leise, "Kein puls-sender", "Puls von der Garmin: an der Uhr „Herzfrequenz übertragen“ einschalten (Einstellungen › Sensoren & Zubehör › Handgelenk-Herzfrequenz).")
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { Circle().fill(farbe).frame(width: 8, height: 8); Text(text).mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.zweit) }
            if let hinweis { Text(hinweis).font(Sundartha.grotesk(13)).foregroundStyle(Stil.tinte.leise).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("lauf-puls")
    }

    private var gps: some View {
        let g = a.genauigkeit
        let (farbe, text): (Color, String) = a.standortAus ? (Sundartha.koralle, "Standort aus") : g.map { $0 <= 20 ? (Sundartha.gruen, "GPS BEREIT · \(Int($0)) M") : (Sundartha.bernstein, "GPS UNGENAU · \(Int($0)) M") } ?? (Sundartha.bernstein, "Gps sucht …")
        return HStack(spacing: 6) { Circle().fill(farbe).frame(width: 8, height: 8); Text(text).mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.zweit) }
            .accessibilityIdentifier("lauf-gps")
    }

    private func wahl(_ titel: String, _ unter: String, _ an: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titel).font(Sundartha.grotesk(17, .medium))
                    Text(unter).font(Sundartha.grotesk(14)).foregroundStyle(Stil.tinte.leise)
                }
                Spacer()
                Circle().strokeBorder(an ? Sundartha.gruen : Stil.tinte.linie, lineWidth: an ? 7 : 1.5).frame(width: 22, height: 22)
            }
            .frame(minHeight: 66).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Stil.tinte.linie).frame(height: 1) }
    }
}

private struct LaufKarte: View {
    var punkte: [LaufOrt]
    var folgen: Bool
    @State private var pos: MapCameraPosition

    init(punkte: [LaufOrt], folgen: Bool) {
        self.punkte = punkte
        self.folgen = folgen
        _pos = State(initialValue: folgen ? .userLocation(followsHeading: false, fallback: .automatic) : .automatic)
    }

    var body: some View {
        if punkte.isEmpty && !folgen {
            Text("Keine Strecke aufgezeichnet.").font(Sundartha.grotesk(14)).foregroundStyle(Stil.tinte.leise).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else { karte }
    }

    private var karte: some View {
        let k = punkte.map { CLLocationCoordinate2D(latitude: $0.la, longitude: $0.lo) }
        return Map(position: $pos, interactionModes: folgen ? [] : [.pan, .zoom]) {
            ForEach(Array(Set(punkte.map(\.s))).sorted(), id: \.self) { s in
                MapPolyline(coordinates: punkte.filter { $0.s == s }.map { CLLocationCoordinate2D(latitude: $0.la, longitude: $0.lo) })
                    .stroke(Sundartha.himmel, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let s = k.first { Annotation("", coordinate: s) { Circle().fill(Sundartha.gruen).frame(width: 10, height: 10) } }
            if folgen { UserAnnotation() } else if let e = k.last { Annotation("", coordinate: e) { Circle().fill(Sundartha.ink).frame(width: 10, height: 10) } }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .colorScheme(.dark)
    }
}

private struct LaufUnterwegs: View {
    @ObservedObject var a: LaufAufnahme
    @State private var halten = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let l = a.lauf
            let zeit = l?.aktiv(t.date) ?? 0, m = l?.meter ?? 0
            VStack(spacing: 0) {
                LaufKarte(punkte: l?.punkte ?? [], folgen: true).frame(maxHeight: .infinity).layoutPriority(-1)
                VStack(alignment: .leading, spacing: 18) {
                    if let l, l.pausiert != nil {
                        Text(l.gerettet ? "Gerettet · app war beendet" : l.auto ? "Auto-pause" : "Pausiert").mono(12, abstand: 1.2).foregroundStyle(Sundartha.bernstein)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(LaufRechnen.zahl(m / 1000, 2)).font(Sundartha.grotesk(96, .light)).monospacedDigit().foregroundStyle(Sundartha.ink)
                            .lineLimit(1).minimumScaleFactor(0.5).accessibilityIdentifier("lauf-distanz")
                        Text("Kilometer").mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.leise)
                    }
                    HStack(alignment: .top) {
                        LaufWert(wert: LaufRechnen.dauer(zeit), name: "Zeit").accessibilityIdentifier("lauf-zeit")
                        LaufWert(wert: LaufRechnen.pace(l?.paceJetzt(t.date)), name: "Pace")
                        LaufWert(wert: LaufRechnen.pace(m > 50 ? zeit / m * 1000 : nil), name: "Ø PACE")
                    }
                    if let p = a.pulsJetzt(t.date) { LaufWert(wert: "\(Int(p))", name: "Puls", groesse: 56) }
                    if let l, !l.km.isEmpty { liveSplits(l.splits) }
                    if let p = l?.plan { ziel(p, m: m, zeit: zeit) }
                }
                .padding(.horizontal, Stil.rand).padding(.top, 20)
                knoepfe(pausiert: l?.pausiert != nil).padding(.top, 22).padding(.bottom, 34)
            }
        }
        .ignoresSafeArea(edges: .top)
    }

    private func liveSplits(_ zeiten: [Double]) -> some View {
        let bestes = zeiten.min()
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(zeiten.enumerated().reversed()), id: \.offset) { i, s in
                    HStack {
                        Text("KM \(i + 1)").mono(12, abstand: 1.1).foregroundStyle(Stil.tinte.leise)
                        Spacer()
                        Text(LaufRechnen.pace(s)).font(Sundartha.grotesk(20, .light)).monospacedDigit().foregroundStyle(s == bestes && zeiten.count > 1 ? Sundartha.gruen : Sundartha.ink)
                    }
                    .frame(height: 30)
                    .accessibilityIdentifier("lauf-split-\(i + 1)")
                }
            }
        }
        .scrollIndicators(.hidden).frame(height: min(90, CGFloat(zeiten.count) * 30))
        .overlay(alignment: .top) { Rectangle().fill(Stil.tinte.linie).frame(height: 1) }
    }

    private func ziel(_ p: LaufPlan, m: Double, zeit: Double) -> some View {
        let rest = p.km.map { max(0, $0 * 1000 - m) }
        let teile = [p.km.map { "ZIEL \(LaufRechnen.zahl($0, 1)) KM" }, p.pace.map { "\(LaufRechnen.pace($0)) /KM" }, rest.map { $0 > 0 ? "NOCH \(LaufRechnen.zahl($0 / 1000, 2))" : "Ziel erreicht" }]
        return Text(teile.compactMap { $0 }.joined(separator: " · ")).mono(12, abstand: 1.1).foregroundStyle(Sundartha.gruen)
    }

    @ViewBuilder private func knoepfe(pausiert: Bool) -> some View {
        if pausiert {
            HStack(spacing: 44) {
                Button { a.fortsetzen() } label: { LaufRund(text: "Weiter", farbe: Sundartha.gruen) }.buttonStyle(.plain).accessibilityIdentifier("lauf-weiter")
                LaufRund(text: "Beenden", farbe: Sundartha.koralle)
                    .overlay { Circle().trim(from: 0, to: halten ? 1 : 0).stroke(Sundartha.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).padding(-7) }
                    .onLongPressGesture(minimumDuration: 1.2, pressing: { p in withAnimation(p ? .linear(duration: 1.2) : .easeOut(duration: 0.2)) { halten = p } }) {
                        Haptik.auswahl()
                        Bewegung.mit(.wechsel) { a.beenden() }
                    }
                    .accessibilityIdentifier("lauf-beenden")
            }
            Text("Zum Beenden halten").mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.leise).padding(.top, 12)
        } else {
            Button { a.pause() } label: { LaufRund(text: "Pause", farbe: Sundartha.bernstein) }.buttonStyle(.plain).accessibilityIdentifier("lauf-pause")
        }
    }
}

private struct LaufFertig: View {
    @ObservedObject var a: LaufAufnahme

    var body: some View {
        if let l = a.lauf, let ende = l.ende {
            let zeit = l.aktiv(ende), schnitt = l.meter > 50 ? zeit / l.meter * 1000 : nil
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    LaufKarte(punkte: l.punkte, folgen: false).frame(height: 300)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(LaufRechnen.kurz(l.start) + " · " + LaufRechnen.datum(l.start, "HH:mm")).mono(11, abstand: 1.1).foregroundStyle(Stil.tinte.leise).padding(.top, 22)
                        Text("\(LaufRechnen.zahl(l.meter / 1000, 2)) km gelaufen.").font(Sundartha.serif(36)).foregroundStyle(Sundartha.ink).padding(.top, 6)
                            .accessibilityIdentifier("lauf-fertig")
                        HStack(alignment: .top) {
                            LaufWert(wert: LaufRechnen.dauer(zeit), name: "Zeit", groesse: 30)
                            LaufWert(wert: LaufRechnen.pace(schnitt), name: "Ø PACE", groesse: 30)
                            LaufWert(wert: "\(Int(l.aufstieg))", name: "Höhenmeter", groesse: 30)
                            LaufWert(wert: "\(Int(l.kcal.rounded()))", name: "Kcal", groesse: 30).accessibilityIdentifier("lauf-kcal")
                            if let p = l.pulsMittel { LaufWert(wert: "\(Int(p))", name: "Ø PULS", groesse: 30) }
                        }
                        .padding(.top, 20)
                        Text(vergleich(l, schnitt: schnitt)).font(Sundartha.grotesk(15)).foregroundStyle(Stil.tinte.zweit).padding(.top, 18)
                        splits(l)
                        let v = l.verlauf
                        kurve("Pace", v.map(\.pace), farbe: Sundartha.himmel, umgekehrt: true)
                        kurve("Höhe", v.map(\.hoehe), farbe: Sundartha.bernstein)
                        if l.puls.count > 2 { kurve("Puls", l.puls.map { $0[1] }, farbe: Sundartha.koralle) }
                        Text(a.speicherStand ?? "").font(Sundartha.grotesk(13)).foregroundStyle(Stil.tinte.leise).padding(.top, 24).accessibilityIdentifier("lauf-gespeichert")
                        Button { Bewegung.mit(.wechsel) { a.schliessen() } } label: {
                            Text("Fertig").font(Sundartha.grotesk(17, .medium)).foregroundStyle(Sundartha.aufHell).frame(maxWidth: .infinity).frame(height: 56)
                                .background(Sundartha.ink, in: RoundedRectangle(cornerRadius: Stil.radius.mittel, style: .continuous))
                        }
                        .buttonStyle(.plain).padding(.top, 16).padding(.bottom, 40).accessibilityIdentifier("lauf-schliessen")
                    }
                    .padding(.horizontal, Stil.rand)
                }
            }
            .scrollIndicators(.hidden).ignoresSafeArea(edges: .top)
        }
    }

    private func vergleich(_ l: LaufAufzeichnung, schnitt: Double?) -> String {
        if let p = l.plan {
            var s = "Plan: \(p.titel)."
            if let km = p.km { s += l.meter >= km * 1000 - 50 ? " Distanz geschafft." : " \(LaufRechnen.zahl(km - l.meter / 1000, 2)) km unter dem Ziel." }
            if let ziel = p.pace, let schnitt { let d = Int((schnitt - ziel).rounded()); s += abs(d) < 5 ? " Pace genau getroffen." : " Ø \(abs(d)) s \(d < 0 ? "schneller" : "langsamer") als geplant." }
            return s
        }
        guard let schnitt, let v = a.liste.first(where: { abs($0.km - l.meter / 1000) <= max(1, l.meter / 5000) && $0.pace != nil }), let vp = v.pace else {
            return "Kein ähnlich langer Lauf zum Vergleichen."
        }
        let d = Int((schnitt - vp).rounded())
        return "Letzter ähnlicher Lauf (\(LaufRechnen.kurz(v.datum, tag: false).capitalized), \(LaufRechnen.zahl(v.km)) km): \(LaufRechnen.pace(vp)) /km. Heute \(abs(d)) s \(d <= 0 ? "schneller" : "langsamer")."
    }

    @ViewBuilder private func splits(_ l: LaufAufzeichnung) -> some View {
        let zeiten = l.splits
        if !zeiten.isEmpty, let lo = zeiten.min(), let hi = zeiten.max() {
            LaufTitel(text: "Kilometer", rechts: "Pace")
            ForEach(Array(zeiten.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 12) {
                    Text("\(i + 1)").mono(12).foregroundStyle(Stil.tinte.leise).frame(width: 22, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(s == lo ? Sundartha.gruen : Sundartha.himmel.opacity(0.55))
                            .frame(width: g.size.width * (0.45 + 0.55 * (hi - s) / max(1, hi - lo)), height: 8).frame(maxHeight: .infinity)
                    }
                    Text(LaufRechnen.pace(s)).mono(13).foregroundStyle(Sundartha.ink).frame(width: 48, alignment: .trailing)
                }
                .frame(height: 26)
            }
        }
    }

    @ViewBuilder private func kurve(_ name: String, _ werte: [Double?], farbe: Color, umgekehrt: Bool = false) -> some View {
        let w = werte.compactMap { $0 }
        if w.count > 2, let lo = w.min(), let hi = w.max() {
            LaufTitel(text: name, rechts: name == "Pace" ? "\(LaufRechnen.pace(lo))–\(LaufRechnen.pace(hi))" : "\(Int(lo))–\(Int(hi))")
            GeometryReader { g in
                Path { p in
                    let pkt = werte.enumerated().compactMap { i, v in v.map { CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(1, werte.count - 1)), y: g.size.height * CGFloat(umgekehrt ? ($0 - lo) / max(1, hi - lo) : (hi - $0) / max(1, hi - lo))) } }
                    p.addLines(pkt)
                }
                .stroke(farbe, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 70)
        }
    }
}
