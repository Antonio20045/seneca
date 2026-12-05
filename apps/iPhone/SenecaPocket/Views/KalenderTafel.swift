import SwiftUI

struct KalenderTafel<Monat: View>: View {
    var stand: SenecaStand
    @Binding var teil: KalenderTeil
    @Binding var tagWahl: Date?
    @ViewBuilder var monat: () -> Monat

    @State private var detail: SenecaStand.Termin?
    @State private var wocheVersatz = 0
    @Environment(\.wege) private var wege

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                reiter(.tag, "Tag"); reiter(.woche, "Woche"); reiter(.monat, "Monat")
            }
            .padding(.horizontal, 24)
            switch teil {
            case .tag: ScrollView { tag.padding(.horizontal, 24).padding(.bottom, 90) }.scrollIndicators(.hidden).transition(.wechsel)
            case .woche: ScrollView { woche.padding(.horizontal, 24).padding(.bottom, 30) }.scrollIndicators(.hidden).transition(.wechsel)
            case .monat: monat().transition(.wechsel)
            }
        }
        .overlay(alignment: .bottom) {
            if teil == .tag, gewaehlterTag == nil, let h = stand.kalender?.hinweis {
                HStack(alignment: .top, spacing: 10) {
                    SenecaPunkt().padding(.top, 5)
                    Text(h).font(Sundartha.grotesk(13)).zeilenHoehe(19, schrift: 13).foregroundStyle(TafelFarbe.zweit).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24).padding(.bottom, 28)
            }
        }
        .tafelBlatt(item: $detail, hoehe: detail.map(TerminDetail.hoehe) ?? 700) { t in TerminDetail(termin: t, erinnern: stand.regeln?["los_erinnern_min"]) }
        #if DEBUG
        .onAppear { if let id = ProcessInfo.processInfo.environment["SENECA_DEMO_KALENDER_OFFEN"] { detail = stand.termine?.first { $0.uid == id } } }
        #endif
    }

    private func reiter(_ t: KalenderTeil, _ name: String) -> some View {
        Button { Bewegung.mit(.wechsel) { teil = t } } label: {
            Text(name).font(Sundartha.serif(teil == t ? 30 : 21)).foregroundStyle(teil == t ? .white : TafelFarbe.leise)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(teil == t ? .isSelected : [])
    }

    private struct Zeile {
        var art: String; var uid: String?; var von: Double?; var titel: String?; var unter: String?; var jetzt: Bool?; var text: String?
        init(_ e: SenecaStand.Kalender.Eintrag) { art = e.art; uid = e.uid; von = e.von; titel = e.titel; unter = e.unter; jetzt = e.jetzt; text = e.text }
        init(_ b: SenecaStand.KalBlock) { art = b.art; uid = b.uid; von = b.start; titel = b.titel; unter = b.unter; jetzt = nil; text = nil }
    }

    private var cal: Calendar { KalenderLogik.cal() }
    private var plan: SenecaStand.Wochenplan? { stand.wochenplan }
    private var heuteTag: Date { cal.startOfDay(for: HeuteTafelLogik.datum(stand.jetzt)) }
    private var gewaehlterTag: Date? { tagWahl.map { cal.startOfDay(for: $0) }.flatMap { $0 == heuteTag ? nil : $0 } }

    private func pfeile(_ name: String, zurueck: (() -> Void)?, vor: (() -> Void)?, heute: (() -> Void)?) -> some View {
        HStack(spacing: 0) {
            if let heute { Button("Heute", action: heute).font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.himmel).frame(height: 44).padding(.trailing, 8).buttonStyle(.plain) }
            ForEach([(true, "chevron.left"), (false, "chevron.right")], id: \.0) { zu, bild in
                let aktion = zu ? zurueck : vor
                Button { if let aktion { Bewegung.mit(.wechsel) { aktion() } } } label: {
                    Image(systemName: bild).font(.system(size: 15)).foregroundStyle(TafelFarbe.zweit).frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(aktion == nil).opacity(aktion == nil ? 0.3 : 1)
                .accessibilityLabel(zu ? "Voriger \(name)" : "Nächster \(name)")
            }
        }
    }

    private func tagSchritt(_ n: Int) -> (() -> Void)? {
        guard let von = plan?.tage.first?.tag, let bis = plan?.tage.last?.tag, let ziel = cal.date(byAdding: .day, value: n, to: gewaehlterTag ?? heuteTag) else { return nil }
        let ms = ziel.timeIntervalSince1970 * 1000
        guard ms >= von - 3_600_000, ms <= bis + 3_600_000 else { return nil }
        return { tagWahl = cal.isDate(ziel, inSameDayAs: heuteTag) ? nil : ziel }
    }

    @ViewBuilder private var tag: some View {
        let d = gewaehlterTag ?? heuteTag
        let k = stand.kalender
        let kt = plan?.tage.first { cal.isDate(HeuteTafelLogik.datum($0.tag), inSameDayAs: d) }
        let bloecke = (kt?.bloecke ?? []).sorted { $0.start < $1.start }
        let zeilen: [Zeile] = gewaehlterTag == nil ? (k?.eintraege ?? []).map(Zeile.init) : bloecke.map(Zeile.init)
        let n = bloecke.filter { $0.art == "termin" }.count
        let satz: [String]? = gewaehlterTag == nil ? k?.satz : (n == 0 && (kt?.ganztag ?? []).isEmpty ? ["Nichts eingetragen.", d < heuteTag ? "" : "Der Tag gehört dir."] : [n == 0 ? "Kein Termin." : n == 1 ? "Ein Termin." : "\(n) Termine.", (kt?.ganztag ?? []).joined(separator: ", ")])
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(HeuteTafelLogik.datumZeile(d.timeIntervalSince1970 * 1000)).mono(12).foregroundStyle(TafelFarbe.leise)
                Spacer(minLength: 8)
                pfeile("Tag", zurueck: tagSchritt(-1), vor: tagSchritt(1), heute: gewaehlterTag == nil ? nil : { tagWahl = nil })
            }
            .padding(.top, 6)
            if let s = satz, s.count == 2 { TafelSatz(vor: s[0], akzent: s[1], groesse: 30, hoehe: 1.1).padding(.top, 4).padding(.bottom, 18) }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(zeilen.enumerated()), id: \.offset) { _, e in eintrag(e) }
            }
        }
    }

    @ViewBuilder private func eintrag(_ e: Zeile) -> some View {
        if e.art == "frei" {
            HStack(spacing: 10) {
                Rectangle().fill(Color.white.opacity(0.18)).frame(width: 18, height: 1)
                Text(e.text ?? "").font(Sundartha.grotesk(12)).foregroundStyle(TafelFarbe.aus)
            }
            .frame(height: 26).padding(.leading, 60)
        } else {
            let termin = e.uid.flatMap { u in stand.termine?.first { $0.uid == u } }
            let farbe: Color = switch e.art { case "bewegung": TafelFarbe.gruen; case "fokus", "todos": TafelFarbe.himmel; case "fenster": TafelFarbe.bernstein; default: termin.map { TafelFarbe.bereich($0.bereich) } ?? TafelFarbe.text }
            HStack(alignment: .top, spacing: 12) {
                Text(e.von.map { HeuteTafelLogik.uhr($0) } ?? "").mono(11).foregroundStyle(TafelFarbe.leise).padding(.top, 9).frame(width: 48, alignment: .leading)
                Button { if e.art == "fenster" { wege.oeffne(.arbeit(.fragen)) } else { detail = stand.termine?.first { $0.uid == e.uid } } } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.titel ?? "").font(Sundartha.grotesk(15, .medium)).zeilenHoehe(20, schrift: 15).foregroundStyle(.white)
                            if let u = e.unter, !u.isEmpty { Text(u).font(Sundartha.grotesk(12)).zeilenHoehe(17, schrift: 12).foregroundStyle(TafelFarbe.zweit) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if termin?.meeting != nil { Text("Meeting").font(Sundartha.grotesk(12)).foregroundStyle(TafelFarbe.koralle) }
                        if e.jetzt == true { Text("jetzt").font(Sundartha.grotesk(12)).foregroundStyle(TafelFarbe.jetzt) }
                    }
                    .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 6).frame(minHeight: 46)
                    .background { flaeche(e.art, farbe) }
                    .overlay(alignment: .leading) { Rectangle().fill(farbe).frame(width: 3) }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .allowsHitTesting(e.uid != nil || e.art == "fenster")
            }
        }
    }

    @ViewBuilder private func flaeche(_ art: String, _ farbe: Color) -> some View {
        switch art {
        case "fokus", "todos":
            ZStack {
                TafelFarbe.himmel.opacity(0.08)
                Canvas { c, g in
                    var x: CGFloat = -g.height
                    while x < g.width {
                        var p = Path(); p.move(to: CGPoint(x: x, y: g.height)); p.addLine(to: CGPoint(x: x + g.height, y: 0))
                        c.stroke(p, with: .color(TafelFarbe.himmel.opacity(0.08)), lineWidth: 6)
                        x += 12 * 1.414
                    }
                }
            }
        case "bewegung": TafelFarbe.gruen.opacity(0.1)
        case "fenster": TafelFarbe.bernstein.opacity(0.1)
        default: Color.white.opacity(0.08)
        }
    }

    private struct WTag {
        var datum: Double; var kurz: String; var nr: Int; var bloecke: [(von: Double, bis: Double, art: String)]; var text: String; var warnung: Bool
    }

    private struct WochenBild { var kopf: String; var satz: [String]; var tage: [WTag] }

    private var wochenBild: WochenBild? {
        guard let w = stand.kalender?.woche else { return nil }
        if wocheVersatz == 0 {
            return WochenBild(kopf: w.kopf, satz: w.satz, tage: w.tage.map { WTag(datum: $0.datum, kurz: $0.kurz, nr: $0.nr, bloecke: $0.bloecke.map { ($0.von, $0.bis, $0.art) }, text: $0.text, warnung: $0.warnung) })
        }
        guard let k = plan else { return nil }
        let i = KalenderLogik.wocheVon(k, jetzt: stand.jetzt) + wocheVersatz
        guard k.wochen.indices.contains(i) else { return nil }
        let namen = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        let tage = KalenderLogik.tage(k, woche: i).map { t -> WTag in
            let d = HeuteTafelLogik.datum(t.tag), termine = t.bloecke.filter { $0.art == "termin" }
            return WTag(datum: t.tag, kurz: namen[cal.component(.weekday, from: d) - 1], nr: cal.component(.day, from: d), bloecke: t.bloecke.map { ($0.start, $0.ende, $0.art) },
                        text: (t.ganztag + termine.map(\.titel)).joined(separator: " · "), warnung: false)
        }
        let n = KalenderLogik.tage(k, woche: i).reduce(0) { $0 + $1.bloecke.filter { $0.art == "termin" }.count } + Set(KalenderLogik.tage(k, woche: i).flatMap(\.ganztag)).count
        let von = HeuteTafelLogik.datum(k.wochen[i].von), bis = cal.date(byAdding: .day, value: 6, to: von) ?? von
        let gleich = cal.component(.month, from: von) == cal.component(.month, from: bis)
        let kopf = gleich ? "\(KalenderLogik.format(k.wochen[i].von, "d.")) bis \(KalenderLogik.format(bis.timeIntervalSince1970 * 1000, "d. MMMM"))"
                          : "\(KalenderLogik.format(k.wochen[i].von, "d. MMM")) bis \(KalenderLogik.format(bis.timeIntervalSince1970 * 1000, "d. MMM"))"
        return WochenBild(kopf: kopf,
                          satz: [k.wochen[i].titel + ".", n == 0 ? (wocheVersatz > 0 ? "Noch nichts eingetragen." : "Nichts eingetragen.") : n == 1 ? "Ein Termin." : "\(n) Termine."], tage: tage)
    }

    private func wocheSchritt(_ n: Int) -> (() -> Void)? {
        guard let k = plan, k.wochen.indices.contains(KalenderLogik.wocheVon(k, jetzt: stand.jetzt) + wocheVersatz + n) else { return nil }
        return { wocheVersatz += n }
    }

    @ViewBuilder private var woche: some View {
        if let w = wochenBild {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(w.kopf.ruhig).mono(12).foregroundStyle(TafelFarbe.leise).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    pfeile("Woche", zurueck: wocheSchritt(-1), vor: wocheSchritt(1), heute: wocheVersatz == 0 ? nil : { wocheVersatz = 0 })
                }
                .padding(.top, 6)
                if w.satz.count == 2 { TafelSatz(vor: w.satz[0], akzent: w.satz[1], groesse: 30, hoehe: 1.1).padding(.top, 4).padding(.bottom, 16) }
                ForEach(w.tage, id: \.nr) { t in wochenTag(t) }
                HStack {
                    ForEach(["08", "14", "20"], id: \.self) { u in Text((u).ruhig).mono(11).foregroundStyle(TafelFarbe.aus); if u != "20" { Spacer() } }
                }
                .padding(.leading, 58).padding(.top, 14)
            }
        }
    }

    private func wochenTag(_ t: WTag) -> some View {
        let heute = Calendar.current.isDate(HeuteTafelLogik.datum(t.datum), inSameDayAs: HeuteTafelLogik.datum(stand.jetzt))
        let vorbei = t.datum < (stand.tag_beginn ?? stand.jetzt) && !heute
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text((t.kurz).ruhig).mono(11, abstand: 0.8).foregroundStyle(heute ? TafelFarbe.jetzt : TafelFarbe.leise)
                Text("\(t.nr)").font(Sundartha.grotesk(22, .medium)).monospacedDigit().foregroundStyle(TafelFarbe.text)
            }
            .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.05))
                        ForEach(Array(t.bloecke.enumerated()), id: \.offset) { _, b in
                            let x = anteil(b.von), e = anteil(b.bis)
                            RoundedRectangle(cornerRadius: 3).fill(blockFarbe(b.art)).frame(width: max(4, (e - x) * g.size.width)).offset(x: x * g.size.width)
                        }
                        if heute, let f = fensterHeute {
                            RoundedRectangle(cornerRadius: 3).fill(blockFarbe("fenster")).frame(width: max(4, (anteil(f.bis) - anteil(f.von)) * g.size.width)).offset(x: anteil(f.von) * g.size.width)
                        }
                    }
                }
                .frame(height: 10)
                Text([t.text, heute ? fensterHeute?.text : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(Sundartha.grotesk(13)).zeilenHoehe(18, schrift: 13).foregroundStyle(t.warnung ? TafelFarbe.bernstein : TafelFarbe.zweit)
            }
        }
        .frame(minHeight: 58)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
        .opacity(vorbei ? 0.5 : 1)
    }

    private var fensterHeute: (von: Double, bis: Double, text: String)? {
        guard let e = stand.kalender?.eintraege?.first(where: { $0.art == "fenster" }), let von = e.von, let bis = e.bis else { return nil }
        return (von, bis, "\(e.titel ?? "Entscheiden") \(HeuteTafelLogik.uhr(von))")
    }

    private func anteil(_ ms: Double) -> CGFloat {
        let k = Calendar.current.dateComponents([.hour, .minute], from: HeuteTafelLogik.datum(ms))
        let stunde: Double = Double(k.hour ?? 0) + Double(k.minute ?? 0) / 60
        return CGFloat(min(1, max(0, (stunde - 8) / 12)))
    }

    private func blockFarbe(_ art: String) -> Color {
        switch art { case "bewegung": TafelFarbe.gruen.opacity(0.62); case "fokus": TafelFarbe.himmel.opacity(0.5); case "fenster": TafelFarbe.bernstein.opacity(0.8); default: Color.white.opacity(0.36) }
    }
}

struct TerminDetail: View {
    var termin: SenecaStand.Termin
    var erinnern: Double?

    static func hoehe(_ t: SenecaStand.Termin) -> CGFloat {
        let zeilen = [t.ankunft != nil, t.ort != nil, t.weg_min != nil, !(t.mit ?? []).isEmpty, TafelFarbe.bereichWort(t.bereich) != nil].filter { $0 }.count
        return min(700, 250 + CGFloat(zeilen) * 56 + (t.notiz != nil ? 190 : 0))
    }

    @Environment(\.openURL) private var oeffne
    @Environment(\.wege) private var wege
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let start = HeuteTafelLogik.datum(termin.start)
        let k = Calendar.current.dateComponents([.weekday, .day, .month], from: start)
        VStack(alignment: .leading, spacing: 0) {
            Text("\(AufgabeWort.wochentag[(k.weekday ?? 1) - 1]) \(k.day ?? 0). \(AufgabeWort.monat[(k.month ?? 1) - 1]) · \(HeuteTafelLogik.uhr(termin.start)) bis \(HeuteTafelLogik.uhr(termin.ende))")
                .mono(11, abstand: 1).foregroundStyle(TafelFarbe.leise).padding(.top, 20)
            Text(termin.titel).font(Sundartha.serif(34)).zeilenHoehe(35.4, schrift: 34).foregroundStyle(.white).padding(.top, 6).padding(.bottom, 14)
            if let a = termin.ankunft { zeile("Du bist da", HeuteTafelLogik.uhr(a), termin.bescheid) }
            if let o = termin.ort { zeile("Wo", o, termin.entfernung_m.map { ($0 / 1000).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) + " km" }) }
            if let w = termin.weg_min {
                let los = (termin.ankunft ?? termin.start) - w * 60_000
                zeile("Weg", "\(Int(w)) Min \(AbfahrtLogik.wort[termin.weg_art ?? "fuss"] ?? "zu Fuß")", "los \(HeuteTafelLogik.uhr(los))" + (erinnern == nil ? "" : " · Uhr und iPhone sagen Bescheid"))
            }
            if let m = termin.mit, !m.isEmpty {
                zeile("Mit", m.joined(separator: ", ")) {
                    Button("Schreiben") { schliessen(); wege.oeffne(.chat()) }.font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.himmel).buttonStyle(.plain)
                }
            }
            if let b = TafelFarbe.bereichWort(termin.bereich) { zeile("Bereich", b) }
            if let n = termin.notiz {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        SenecaPunkt()
                        Text("Seneca · \(HeuteTafelLogik.uhr(n.um))").mono(11).foregroundStyle(TafelFarbe.leise)
                    }
                    .padding(.bottom, 6)
                    Text(n.satz).font(Sundartha.grotesk(14)).zeilenHoehe(20, schrift: 14).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true)
                    Button("Im Gespräch ansehen ›") { schliessen(); wege.oeffne(.chat()) }.font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.himmel).buttonStyle(.plain).padding(.top, 6)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16).fill(TafelFarbe.himmel.opacity(0.08)))
                .padding(.top, 14)
            }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                if let o = termin.ort?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), let u = URL(string: "maps://?daddr=\(o)&dirflg=w") {
                    knopf("Route", hell: true) { oeffne(u) }
                }
                knopf("Bearbeiten", hell: termin.ort == nil) { if let u = URL(string: "calshow:\(termin.start / 1000 - 978_307_200)") { oeffne(u) } }
            }
            .padding(.bottom, 34)
        }
    }

    private func zeile(_ name: String, _ wert: String, _ unter: String? = nil, @ViewBuilder rechts: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text((name).ruhig).mono(11, abstand: 0.8).foregroundStyle(TafelFarbe.leise).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(wert).font(Sundartha.grotesk(15)).zeilenHoehe(21, schrift: 15).foregroundStyle(.white)
                if let unter { Text(unter).font(Sundartha.grotesk(12)).zeilenHoehe(17, schrift: 12).foregroundStyle(TafelFarbe.leise) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            rechts()
        }
        .frame(minHeight: 52)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private func knopf(_ titel: String, hell: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(titel).font(Sundartha.grotesk(15, .medium)).foregroundStyle(hell ? TafelFarbe.aufHimmel : .white)
                .frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(hell ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
