import SwiftUI

private extension View {
    func hoehe(_ punkte: CGFloat) -> some View { lineHeight(.exact(points: punkte)) }
}

struct SnProjekteTafel: View {
    var stand: SenecaStand
    var zuDenFragen: () -> Void
    var lauf: SenecaStatistik.Kennzahlen? = nil
    var oeffne: (String) -> Void = { _ in }

    private let linie = Color.white.opacity(0.10)

    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                inhalt
                    .padding(.horizontal, max(24, (g.size.width - 1248) / 2))
                    .padding(.top, 108).padding(.bottom, 140)
                    .frame(width: g.size.width, alignment: .topLeading)
            }
            .snRandAus()
        }
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.26, 0), (0.11, 0.14), (0, 0.30)]))
        .foregroundStyle(TafelFarbe.text)
        .accessibilityIdentifier("seite-projekte")
    }

    private var inhalt: some View {
        let p = stand.projekte
        let liste = p?.liste ?? []
        return VStack(alignment: .leading, spacing: 0) {
            Text(klar: p?.kopf ?? "").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.zweit).padding(.bottom, 14)
            if let s = HeuteTafelLogik.projekteSatz(stand) {
                (Text(s[0] + " ").font(Schrift.serif(44)).foregroundColor(.white) + Text(s[1]).font(Schrift.serif(44, kursiv: true)).foregroundColor(TafelFarbe.akzent))
                    .tracking(-0.5).hoehe(46.6).frame(maxWidth: 1060, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(Array(liste.enumerated()), id: \.element.id) { i, pr in zeile(pr, offen: i == 0) }
                if let lauf, !liste.contains(where: { $0.name == Self.wegName }) { wegZeile(lauf) }
            }
            .overlay(alignment: .top) { linie.frame(height: 1) }
            .padding(.top, 36)
            if let r = p?.ruhen { Text(klar: r).font(Schrift.grotesk(14)).hoehe(20).foregroundStyle(TafelFarbe.leise).padding(.top, 18) }
        }
    }

    private func zeile(_ p: SenecaStand.Projekt, offen: Bool) -> some View {
        let m = SnProjektLogik.auftraege(stand, p.name), j = stand.jetzt
        let pr = SnProjektLogik.prognose(m, jetzt: j), ri = SnProjektLogik.risiko(m, jetzt: j, ende: pr.ende)
        return HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 6) {
                Text(p.name).font(Schrift.serif(30)).hoehe(31.5).foregroundStyle(.white)
                (Text(TafelFarbe.bereichWort(p.bereich).map { (p.untertitel ?? "").isEmpty ? $0 : "\($0) · " } ?? "").foregroundStyle(TafelFarbe.bereich(p.bereich)) + Text(klar: p.untertitel ?? "").foregroundStyle(TafelFarbe.leise)).font(Schrift.grotesk(13)).hoehe(18)
            }
            .frame(width: 240, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                if let s = p.satz { Text(klar: s).font(Schrift.grotesk(16)).hoehe(24).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8) }
                Text(pr.satz).font(Schrift.grotesk(16)).hoehe(24).foregroundStyle(p.satz == nil ? .white : TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("projekt-prognose-\(p.name)")
                etappen(p, m).padding(.top, 16)
                ForEach(Array(ri.zeilen.enumerated()), id: \.offset) { _, t in
                    Text(t).font(Schrift.grotesk(14)).hoehe(20).foregroundStyle(ri.stufe > 1 ? TafelFarbe.bernstein : TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                                VStack(alignment: .leading, spacing: 0) { ForEach(m.prefix(offen ? 8 : 5)) { SnAuftragsZeile(b: $0, jetzt: j, ort: "projekt") } }.padding(.top, 14)
                if m.count > (offen ? 8 : 5) { Text("\(m.count - (offen ? 8 : 5)) weitere").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 4) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 6) {
                Text("Risiko \(ri.wort)").font(Schrift.grotesk(14, .medium)).foregroundStyle(ri.stufe > 1 ? TafelFarbe.bernstein : ri.stufe == 1 ? TafelFarbe.zweit : TafelFarbe.gruen)
                if let f = ri.frist { Text("Frist \(f)").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise) }
            }
            .frame(width: 180, alignment: .trailing)
        }
        .padding(.top, offen ? 24 : 22).padding(.bottom, offen ? 20 : 22)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
        .contentShape(Rectangle()).onTapGesture { oeffne(p.name) }
        .accessibilityIdentifier("projekt-\(p.name)")
    }

    private func etappen(_ p: SenecaStand.Projekt, _ m: [SenecaStand.Blatt]) -> some View {
        let teile: [(Color, String?)] = (p.phasen ?? []).isEmpty
            ? m.sorted { $0.erstellt < $1.erstellt }.map { b in (SnProjektLogik.farbe(SnBlattLogik.art(b)), nil) }
            : (p.phasen ?? []).map { ph in (ph.zustand == "fertig" ? TafelFarbe.gruen : ph.zustand == "jetzt" ? TafelFarbe.himmel : Color.white.opacity(0.12), ph.name) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: teile.count > 12 ? 3 : 10) {
                ForEach(Array(teile.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(t.0).frame(height: 3)
                        if let n = t.1 { Text(n).font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.leise).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text(SnProjektLogik.etappenSatz(p, m)).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise)
        }
    }

    static let wegName = "Der Weg zu 100 km"

    private func wegZeile(_ k: SenecaStatistik.Kennzahlen) -> some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.wegName).font(Schrift.serif(30)).hoehe(31.5).foregroundStyle(.white)
                Text("Lauf im Juni").font(Schrift.grotesk(13)).hoehe(18).foregroundStyle(TafelFarbe.leise)
            }
            .frame(width: 240, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(StatistikLogik.wegSatz(k)).font(Schrift.grotesk(16)).hoehe(24).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                SnWegZu100(weg: StatistikLogik.weg(k)).frame(height: 190).padding(.top, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            rechtsSpalte(zustand: (k.lauf.km.last ?? 0) > 0 ? "laeuft" : "wartet", frist: nil, texte: ["ca. Juni", "längster Lauf \(StatistikLogik.zahl(k.lauf.lang.max() ?? 0)) km"]).frame(width: 180, alignment: .trailing)
        }
        .padding(.top, 22).padding(.bottom, 22)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
    }

    private func rechtsSpalte(zustand: String, frist: Double?, texte r: [String]) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            switch zustand {
            case "braucht":
                Text("braucht dich").font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.bernstein)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(TafelFarbe.bernstein.opacity(0.16)))
            case "laeuft":
                HStack(spacing: 8) { Circle().fill(TafelFarbe.gruen).frame(width: 7, height: 7); Text("läuft") }
                    .font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.gruen)
            default:
                HStack(spacing: 8) { Circle().strokeBorder(TafelFarbe.leise, lineWidth: 1.5).frame(width: 7, height: 7); Text("wartet") }
                    .font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.zweit)
            }
            if let f = frist, zustand == "braucht" {
                Text(HeuteTafelLogik.frist(f, jetzt: stand.jetzt)).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.bernstein)
            }
            ForEach(Array(r.enumerated()), id: \.offset) { i, t in
                Text(t).font(Schrift.mono(12)).foregroundStyle(r.count > 1 && i == 0 ? TafelFarbe.zweit : TafelFarbe.leise)
            }
        }
    }
}

struct SnProjekteEcht: View {
    @ObservedObject var modell: AppModell
    @ObservedObject var store: SenecaStore
    @State private var statistik: SenecaStatistik?

    var body: some View {
        if let s = store.stand {
            if let id = modell.route.id, let p = s.projekte?.liste?.first(where: { $0.name == id }) {
                SnProjektDetail(p: p, jetzt: s.jetzt, zurueck: { modell.gehe(Route(.projekte)) },
                                haken: { e, ja in store.handle("projekt.abhaken", ziel: e.id, wert: ["wert": .text(ja ? "ja" : "nein")]) },
                                zumTermin: { springe($0, s) })
            } else {
                SnProjekteTafel(stand: s, zuDenFragen: { modell.gehe(Route(.entscheidungen)) }, lauf: statistik?.kennzahlen, oeffne: { modell.gehe(Route(.projekte, id: $0)) })
                    .task(id: s.revision) {
                        guard let j = try? await store.rufe("seneca.stand", params: ["geraet": "mac", "sicht": "statistik"]),
                              let roh = try? JSONSerialization.data(withJSONObject: j) else { return }
                        statistik = try? JSONDecoder().decode(SenecaStatistik.self, from: roh)
                    }
            }
        } else {
            SnHeuteSkelett()
        }
    }

    private func springe(_ e: SenecaStand.Einheit, _ s: SenecaStand) {
        let z = SnKalZustand.gemeinsam, block = s.wochenplan?.tage.lazy.flatMap(\.bloecke).first { $0.uid != nil && $0.uid == e.termin_id }
        z.ansicht = .tag; z.woche = nil; z.tag = block?.start ?? e.wann; z.auswahl = block?.id
        modell.gehe(Route(.kalender))
    }
}

enum SnProjektLogik {
    typealias B = SenecaStand.Blatt
    static let tag = 86_400_000.0

    static func auftraege(_ s: SenecaStand, _ name: String) -> [B] {
        (s.blaetter ?? []).filter { $0.projekt == name }.sorted { (SnBlattLogik.art($0).rang, -$0.geaendert) < (SnBlattLogik.art($1).rang, -$1.geaendert) }
    }

    static func farbe(_ a: SnStandZeile.Art) -> Color {
        switch a { case .fertig: TafelFarbe.gruen; case .dich: TafelFarbe.bernstein; case .laeuft: TafelFarbe.himmel; case .haelt: TafelFarbe.zweit; case .naechstes: Color.white.opacity(0.12) }
    }

    static func datum(_ ms: Double) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d. MMMM"; return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    static func tage(_ t: Double) -> String { let n = max(1, Int(t.rounded())); return n == 1 ? "einem Tag" : "\(n) Tagen" }

    static func etappenSatz(_ p: SenecaStand.Projekt, _ m: [B]) -> String {
        let ph = p.phasen ?? []
        if !ph.isEmpty {
            let f = ph.filter { $0.zustand == "fertig" }.count
            return "Etappe \(min(ph.count, f + 1)) von \(ph.count): \(ph.first { $0.zustand == "jetzt" }?.name ?? ph.first { $0.zustand != "fertig" }?.name ?? "fertig")"
        }
        let f = m.filter { $0.zustand == "erledigt" }.count, d = m.filter { SnBlattLogik.art($0) == .dich }.count, l = m.filter { SnBlattLogik.art($0) == .laeuft }.count
        return ["\(f) von \(m.count) fertig", l > 0 ? "\(l) läuft" : nil, d > 0 ? "\(d) warten auf dich" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    static func prognose(_ m: [B], jetzt: Double) -> (satz: String, ende: Double?) {
        let fertig = m.filter { $0.zustand == "erledigt" }, offen = m.count - fertig.count
        if m.isEmpty { return ("Noch keine Aufträge, daher keine Prognose.", nil) }
        if offen == 0 { return ("Alles erledigt, zuletzt am \(datum(fertig.map(\.geaendert).max() ?? jetzt)).", nil) }
        guard fertig.count >= 2, let start = m.map(\.erstellt).min(), let letzte = fertig.map(\.geaendert).max() else {
            return ("Noch keine Prognose: \(fertig.count) von \(m.count) erledigt, das reicht nicht für ein Tempo.", nil)
        }
        let schnell = Double(offen) / (Double(fertig.count) / max(1, (letzte - start) / tag)), langsam = Double(offen) / (Double(fertig.count) / max(1, (jetzt - start) / tag))
        let von = jetzt + schnell * tag, bis = jetzt + langsam * tag
        let zeit = abs(bis - von) < tag ? "um den \(datum(bis))" : "zwischen dem \(datum(von)) und dem \(datum(bis))"
        return ("Prognose: fertig \(zeit). Grundlage: \(fertig.count) von \(m.count) in \(tage((jetzt - start) / tag)) erledigt.", bis)
    }

    static func risiko(_ m: [B], jetzt: Double, ende: Double?) -> (stufe: Int, wort: String, zeilen: [String], frist: String?) {
        let offen = m.filter { $0.zustand != "erledigt" }
        var z: [String] = [], stufe = 0
        let dich = offen.filter(\.auf_dich)
        if let a = dich.map(\.geaendert).min() { z.append("\(dich.count == 1 ? "Eins wartet" : "\(dich.count) warten") auf dich, das älteste seit \(tage((jetzt - a) / tag))."); stufe = max(stufe, jetzt - a > 2 * tag ? 2 : 1) }
        for b in offen where b.lauf?.zustand == "haengt" { z.append("„\(b.titel)“ hängt seit \(SnStandLogik.kurz(b.lauf?.schritt_um ?? b.geaendert, jetzt))."); stufe = 2 }
        let still = offen.filter { !$0.auf_dich && $0.lauf == nil && $0.zustand != "geparkt" && jetzt - $0.geaendert > 3 * tag }
        if !still.isEmpty { z.append("\(still.count == 1 ? "Eins steht" : "\(still.count) stehen") seit über drei Tagen still."); stufe = max(stufe, 1) }
        let geparkt = offen.filter { $0.zustand == "geparkt" }.count
        if geparkt > 0 { z.append("\(geparkt) angehalten."); stufe = max(stufe, 1) }
        let frist = offen.compactMap(\.frist).min()
        if let f = frist { if f < jetzt { z.append("Frist ist vorbei."); stufe = 2 } else if let e = ende, e > f { z.append("Frist \(datum(f)) liegt vor der Prognose."); stufe = 2 } }
        return (stufe, ["gering", "mittel", "hoch"][stufe], z, frist.map(datum))
    }
}
