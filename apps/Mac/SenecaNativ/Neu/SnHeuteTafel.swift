import SwiftUI

private extension View {
    func hoehe(_ punkte: CGFloat) -> some View { lineHeight(.exact(points: punkte)) }
    func rein(_ an: Bool, _ verzug: Double) -> some View {
        opacity(an ? 1 : 0).offset(y: an ? 0 : 14).animation(Kurve.sn(0.9).delay(verzug), value: an)
    }
}

enum SnHeuteMass {
    static var kalender: CGRect = .zero
    static var notiert: [String] = []
}

struct SnHeuteTafel: View {
    var stand: SenecaStand
    var wartend: Set<String>
    var erledige: (String) -> Void
    var notiere: (String) -> Void = { _ in }
    var antworte: (String, String) -> Void = { _, _ in }
    var handle: (String, String, String?) -> Void = { _, _, _ in }
    var zumChat: (SenecaStand.Frage) -> Void = { _ in }
    var zumMeeting: (SenecaStand.Termin) -> Void = { _ in }
    var zumStand: () -> Void = {}
    var zumEntscheiden: (String?) -> Void = { _ in }
    var neu: Set<String> = []
    var laeuft = true

    @Environment(\.blattOeffnen) private var blattOeffnen
    @State private var da = false
    @State private var beantwortet: [String: (wahl: String, um: Date)] = [:]
    @State private var alleTodos = false
    @State private var aufgeklappt: Set<String> = []
    @State private var notiz = ""
    @State private var notiert: [String] = []
    @FocusState private var notizFokus: Bool
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private typealias L = HeuteTafelLogik
    private typealias K = SnTageskalender
    static func kennung(_ m: SenecaStand.Mitglied) -> String { "team:\(m.name):\(m.satz ?? m.zuletzt?.satz ?? m.zustand)" }
    private let linie = Color.white.opacity(0.07)
    private var an: Bool { da || !laeuft || ruhig }

    var body: some View {
        TimelineView(.everyMinute) { t in
            let jetzt = laeuft ? max(stand.jetzt, t.date.timeIntervalSince1970 * 1000) : stand.jetzt
            GeometryReader { g in
                let abstand: CGFloat = g.size.width < 1308 ? 48 : 80
                let breite = min(820, g.size.width - 48 - abstand - K.breite)
                HStack(alignment: .top, spacing: abstand) {
                    ScrollView(.vertical, showsIndicators: false) {
                        haupt(jetzt).frame(width: breite, alignment: .topLeading).padding(.top, 104).padding(.bottom, SnDock.freiraum)
                    }
                    .frame(width: breite, height: g.size.height)
                    .snRandAus()
                    kalender(jetzt, hoehe: max(420, g.size.height - 104 - 150)).padding(.top, 104).rein(an, 0.3)
                }
                .padding(.leading, max(24, (g.size.width - breite - abstand - K.breite) / 2))
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            }
        }
        .foregroundStyle(TafelFarbe.text)
        .onAppear { da = true }
    }

    private func stunde(_ jetzt: Double) -> Int {
        #if DEBUG
        if let h = ProcessInfo.processInfo.environment["SENECA_HEUTE_STUNDE"].flatMap({ Int($0) }) { return h }
        #endif
        return Calendar.current.component(.hour, from: L.datum(jetzt))
    }

    private func haupt(_ jetzt: Double) -> some View {
        let h = stunde(jetzt)
        let fertige = erledigt
        return VStack(alignment: .leading, spacing: 0) {
            Text(L.datumZeile(jetzt)).font(Schrift.serif(44)).tracking(-0.5).hoehe(48).foregroundStyle(.white).rein(an, 0.05)
            zahlen.padding(.top, 20).rein(an, 0.12)
            if h >= 19 {
                rueckblick.padding(.top, 48).rein(an, 0.22)
            } else {
                braucht.padding(.top, 48).rein(an, 0.22)
                if !fertige.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        kopf("Neu fertig", nil)
                        ForEach(fertige) { e in fertigZeile(e) }
                    }
                    .padding(.top, 48).rein(an, 0.3)
                }
            }
            todos(jetzt).padding(.top, 48).rein(an, 0.36)
        }
    }

    private var alleErledigt: [SenecaStand.Erledigt] { (stand.heute_erledigt ?? []).sorted { ($0.um ?? 0) > ($1.um ?? 0) } }
    private var erledigt: [SenecaStand.Erledigt] { Array(alleErledigt.prefix(3)) }

    private func fertigZeile(_ e: SenecaStand.Erledigt) -> some View {
        leseZeile(.fertig, e.titel, [stand.team?.first { $0.id == e.wer }?.name ?? e.wer, e.um.map { L.uhr($0) }].compactMap { $0 }.joined(separator: " · "), blatt: e.id)
    }

    @ViewBuilder private func alleZeile(_ schluessel: String, _ gesamt: Int) -> some View {
        if gesamt > 3 {
            Button { withAnimation(Kurve.sn(0.3)) { if aufgeklappt.contains(schluessel) { aufgeklappt.remove(schluessel) } else { aufgeklappt.insert(schluessel) } } } label: {
                Text(aufgeklappt.contains(schluessel) ? "weniger ‹" : "alle \(gesamt) ›").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.himmel)
                    .padding(.top, 12).frame(maxWidth: .infinity, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(aufgeklappt.contains(schluessel) ? "Weniger zeigen" : "Alle \(gesamt) zeigen").snProbeOrt("heute-alle-\(schluessel)").accessibilityIdentifier("heute-alle-\(schluessel)")
        }
    }

    private var zahlen: some View {
        let z = SnStandLogik.zeilen(stand)
        let a = z.filter { $0.art == .laeuft }.count, hl = z.filter { $0.art == .haelt }.count
        let teile: [(SnStandZeile.Art, String)] = [(.laeuft, "\(a) arbeiten"), (.haelt, hl == 1 ? "1 hält" : "\(hl) halten")]
        let zahl = [a, hl]
        return Group {
            if a + hl > 0 {
                Button(action: zumStand) {
                    HStack(spacing: 22) {
                        ForEach(Array(teile.enumerated().filter { zahl[$0.offset] > 0 }), id: \.offset) { _, t in
                            HStack(spacing: 0) { TafelZeichen(art: t.0); Text(t.1).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.text) }
                        }
                        Text("→").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(teile.map(\.1).joined(separator: " · ")).accessibilityIdentifier("heute-zum-stand")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte["heute-zum-stand"] = $0 }
            }
        }
    }

    private func kopf(_ titel: String, _ rechts: String?, id: String? = nil, aktion: (() -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titel).font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.zweit)
            Spacer(minLength: 8)
            if let rechts {
                if let aktion {
                    Button(rechts + " →", action: aktion).buttonStyle(.plain).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.himmel)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if let id { snProbeOrte[id] = $0 } }
                } else {
                    Text(rechts).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                }
            }
        }
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
    }

    @ViewBuilder private func leseZeile(_ art: SnStandZeile.Art, _ titel: String, _ unter: String?, blatt: String? = nil) -> some View {
        if let id = blatt, stand.blaetter?.contains(where: { $0.id == id }) == true {
            Button { blattOeffnen(id) } label: { leseInhalt(art, titel, unter) }.buttonStyle(.plain).snProbeOrt("heute-zeile-\(id)").accessibilityIdentifier("heute-zeile-\(id)")
        } else { leseInhalt(art, titel, unter) }
    }

    private func leseInhalt(_ art: SnStandZeile.Art, _ titel: String, _ unter: String?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            TafelZeichen(art: art).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(klar: titel).font(Schrift.grotesk(17)).hoehe(23).foregroundStyle(TafelFarbe.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let unter, !unter.isEmpty { Text(unter).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
    }

    private var offeneFragen: [SenecaStand.Frage] { stand.offeneFragen }

    private var braucheZeilen: [SenecaStand.Frage] {
        let alle = SnEntscheidenLogik.sortiert(offeneFragen)
        var zeigen = alle
        for id in beantwortet.keys where !zeigen.contains(where: { $0.id == id }) {
            if let f = (alle + (stand.eben_beantwortet ?? [])).first(where: { $0.id == id }) { zeigen.insert(f, at: 0) }
        }
        return zeigen
    }

    private var braucht: some View {
        let alle = offeneFragen.count, zeigen = braucheZeilen
        return VStack(alignment: .leading, spacing: 0) {
            kopf(alle == 0 ? "Deine Fragen" : "Deine Fragen (\(alle))", alle == 0 ? nil : "Entscheiden", id: "heute-entscheiden", aktion: { zumEntscheiden(nil) })
            if zeigen.isEmpty {
                Text("Nichts wartet auf dich." + (stand.buendel?.fenster.map { " Neue Fragen kommen gesammelt um \(L.uhr($0))." } ?? "")).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.aus).padding(.top, 14)
            }
            ForEach(zeigen) { f in frageZeile(f) }
        }
    }

    private func direktAntwort(_ f: SenecaStand.Frage) -> SnEntscheidenLogik.Antwort? {
        let a = SnEntscheidenLogik.antworten(f)
        guard let w = a.first(where: { $0.wert == f.empfehlung }) ?? a.first, !GL.langesEtikett(w.titel) else { return nil }
        return w
    }

    private func frageZeile(_ f: SenecaStand.Frage) -> some View {
        let direkt = direktAntwort(f)
        return Group {
            if let b = beantwortet[f.id] {
                quittung(f, b.wahl, seit: b.um).padding(.vertical, 14)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    Button { zumEntscheiden(f.id) } label: {
                        HStack(alignment: .center, spacing: 14) {
                            TafelZeichen(art: .dich)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(klar: f.text).font(Schrift.grotesk(17)).hoehe(23).foregroundStyle(.white).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                Text("\(f.von ?? "Seneca") · \(herkunft(f))").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 14).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).snProbeOrt("heute-frage-\(f.id)").accessibilityIdentifier("heute-frage-\(f.id)")
                    if let d = direkt { Button(d.titel) { senden(f, d.wert) }.buttonStyle(SnHeuteKnopf(art: .haupt)) }
                }
            }
        }
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
        .modifier(SnNeuHell(an: neu.contains(f.id)))
    }

    private var rueckblick: some View {
        let entschieden = stand.entscheiden?.heute ?? []
        let fertige = stand.heute_erledigt ?? []
        let nacht = (stand.team ?? []).filter { $0.zustand == "arbeitet" }
        let morgen = SnEntscheidenLogik.sortiert(offeneFragen).first
        return VStack(alignment: .leading, spacing: 48) {
            if !entschieden.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    kopf("Heute entschieden", "\(entschieden.count)")
                    ForEach(Array((aufgeklappt.contains("entschieden") ? entschieden : Array(entschieden.prefix(3))).enumerated()), id: \.offset) { _, e in leseZeile(.fertig, e.titel, e.unter) }
                    alleZeile("entschieden", entschieden.count)
                }
            }
            if !fertige.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    kopf("Heute fertig", "\(fertige.count)")
                    ForEach(aufgeklappt.contains("fertig") ? alleErledigt : erledigt) { e in fertigZeile(e) }
                    alleZeile("fertig", fertige.count)
                }
            }
            if !nacht.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    kopf("Läuft über Nacht", "\(nacht.count)")
                    ForEach(Array((aufgeklappt.contains("nacht") ? nacht : Array(nacht.prefix(3))).enumerated()), id: \.offset) { _, m in leseZeile(.laeuft, m.name, m.satz ?? m.zuletzt?.satz, blatt: m.auftrag_id) }
                    alleZeile("nacht", nacht.count)
                }
            }
            if let morgen {
                VStack(alignment: .leading, spacing: 0) {
                    kopf("Morgen zuerst", offeneFragen.count > 1 ? "\(offeneFragen.count) Fragen" : nil, id: "heute-entscheiden", aktion: { zumEntscheiden(nil) })
                    Button { zumEntscheiden(morgen.id) } label: { leseInhalt(.dich, morgen.text, "\(morgen.von ?? "Seneca") · wartet auf dich") }.buttonStyle(.plain)
                }
            } else if let t = offeneTodos.first {
                VStack(alignment: .leading, spacing: 0) { kopf("Morgen zuerst", nil); leseZeile(.naechstes, t.titel, nil) }
            }
        }
    }

    private func herkunft(_ f: SenecaStand.Frage) -> String {
        let cal = Calendar.current
        let seit = f.seit.map { cal.isDate(L.datum($0), inSameDayAs: L.datum(stand.jetzt)) ? "seit \(L.uhr($0))" : "seit gestern" }
        let fenster = stand.buendel?.fragen?.contains { $0.id == f.id } == true ? stand.buendel?.fenster.map { "sonst um \(L.uhr($0))" } : nil
        return [seit, f.frist.map { L.frist($0, jetzt: stand.jetzt) } ?? fenster].compactMap { $0 }.joined(separator: " · ")
    }

    private func senden(_ f: SenecaStand.Frage, _ wahl: String) {
        if wahl != "spaeter" { antworte(f.id, wahl) }
        withAnimation(Kurve.sn(0.3)) { beantwortet[f.id] = (wahl, Date()) }
        let frist = stand.regeln?["rueckgaengig_s"] ?? 5
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(frist))
            guard beantwortet[f.id] != nil else { return }
            if wahl == "spaeter" { antworte(f.id, wahl) }
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(Kurve.sn(0.5)) { beantwortet[f.id] = nil }
        }
    }

    private func quittung(_ f: SenecaStand.Frage, _ wahl: String, seit: Date) -> some View {
        let o = f.optionen?.first { $0.wert == wahl }
        let frist = stand.regeln?["rueckgaengig_s"] ?? 5
        let text = wahl == "spaeter" ? "Kommt um \(L.uhr(f.spaeter_bis ?? stand.buendel?.fenster ?? stand.jetzt)) wieder" : o?.quittung ?? o?.text ?? wahl
        return TimelineView(.periodic(from: seit, by: 0.1)) { t in
            let rest = max(0, frist - t.date.timeIntervalSince(seit))
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(TafelFarbe.gruen)
                    Text(klar: text).font(Schrift.grotesk(16, .medium)).foregroundStyle(.white).lineLimit(2)
                    Spacer()
                    if rest > 0 {
                        Button("Rückgängig") {
                            if wahl != "spaeter" { handle("rueckgaengig", f.id, nil) }
                            withAnimation(Kurve.sn(0.3)) { beantwortet[f.id] = nil }
                        }
                        .buttonStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.himmel)
                    }
                }
                .frame(height: 31)
                GeometryReader { g in
                    Capsule().fill(Color.white.opacity(0.12)).overlay(alignment: .leading) { Capsule().fill(TafelFarbe.zweit).frame(width: g.size.width * rest / frist) }
                }
                .frame(height: 3).opacity(rest > 0 ? 1 : 0)
            }
        }
    }

    private var offeneTodos: [SenecaStand.Todo] {
        let liste = L.todosHeute(stand)
        return liste.filter { $0.wichtig == true } + liste.filter { $0.wichtig != true }
    }

    private func todos(_ jetzt: Double) -> some View {
        let liste = offeneTodos
        let eigene = notiert.filter { n in !liste.contains { $0.titel == n } }
        let zeigen = alleTodos || liste.count <= 6 ? liste : Array(liste.prefix(5))
        return VStack(alignment: .leading, spacing: 0) {
            kopf("Deine To-dos", liste.isEmpty ? nil : "\(liste.count)")
            notizFeld
            ForEach(eigene, id: \.self) { n in zeile(n, unter: "wird übertragen", kreis: TafelFarbe.gruen, gestrichelt: true) }
            ForEach(zeigen) { t in todoZeile(t) }
            if liste.count > zeigen.count {
                Button { withAnimation(Kurve.sn(0.4)) { alleTodos = true } } label: {
                    HStack {
                        Text("\(liste.count - zeigen.count) weitere").foregroundStyle(TafelFarbe.leise)
                        Spacer()
                        Text("alle zeigen").foregroundStyle(TafelFarbe.himmel)
                    }
                    .font(Schrift.grotesk(14)).padding(.top, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var notizFeld: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(TafelFarbe.leise).frame(width: 18, height: 18).frame(width: 22, alignment: .leading)
            TextField("", text: $notiz, prompt: Text("Für mich notieren …").foregroundColor(TafelFarbe.leise))
                .textFieldStyle(.plain).font(Schrift.grotesk(15)).foregroundStyle(.white).focused($notizFokus)
                .onSubmit {
                    let t = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    notiere(t)
                    notiert.append(t)
                    notiz = ""
                    notizFokus = true
                }
            if notizFokus && !notiz.isEmpty { Text("⏎").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise) }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { notizFokus = true }
    }

    private func todoZeile(_ t: SenecaStand.Todo) -> some View {
        let w = wartend.contains(t.id)
        let frist = t.bis_wann.map { L.ueberfaellig(t, stand) ? L.fristWar($0, stand) : L.frist($0, jetzt: stand.jetzt) }
        let unter = w ? "wird übertragen" : ([TafelFarbe.bereichWort(t.bereich), frist] as [String?]).compactMap { $0 }.joined(separator: " · ")
        return Button { if !w { erledige(t.id) } } label: {
            zeile(t.titel, unter: unter, kreis: w ? TafelFarbe.gruen : t.wichtig == true ? TafelFarbe.bernstein : TafelFarbe.bereich(t.bereich).opacity(0.75), gestrichelt: w, durch: w, wichtig: t.wichtig == true)
        }
        .buttonStyle(.plain)
    }

    private func zeile(_ titel: String, unter: String, kreis: Color, gestrichelt: Bool, durch: Bool = false, wichtig: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().strokeBorder(kreis, style: StrokeStyle(lineWidth: 1.5, dash: gestrichelt ? [3, 2.4] : []))
                .frame(width: 18, height: 18).frame(width: 22, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(titel).font(Schrift.grotesk(15)).hoehe(21).strikethrough(durch).foregroundStyle(durch ? TafelFarbe.aus : TafelFarbe.text).fixedSize(horizontal: false, vertical: true)
                }
                if !unter.isEmpty { Text(unter).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { linie.frame(height: 1) }
        .contentShape(Rectangle())
    }

    private func kalender(_ jetzt: Double, hoehe: CGFloat) -> some View {
        let p = K.plan(stand, jetzt: jetzt, hoehe: hoehe - 40)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dein Tag").font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.zweit)
                Spacer()
                if !p.ganztag.isEmpty { Text(p.ganztag.joined(separator: " · ")).font(Schrift.grotesk(12.5)).foregroundStyle(TafelFarbe.leise).lineLimit(1) }
            }
            .frame(height: 40, alignment: .top)
            ZStack(alignment: .topLeading) {
                ForEach(p.stunden, id: \.self) { h in
                    let y = p.y(Double(h))
                    Rectangle().fill(linie).frame(height: 1).offset(x: 40, y: y).frame(width: K.breite - 40)
                    if h % 2 == 0 && (p.jetztY.map { abs($0 - y) > 12 } ?? true) {
                        Text(String(format: "%02d", h)).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.aus).offset(y: y - 7)
                    }
                }
                ForEach(p.bloecke) { b in block(b, jetzt) }
                if let y = p.jetztY {
                    Text(L.uhr(jetzt)).font(Schrift.mono(11, .medium)).foregroundStyle(TafelFarbe.jetzt).offset(y: y - 7)
                    Rectangle().fill(TafelFarbe.jetzt).frame(width: K.breite - 40, height: 1.5).offset(x: 40, y: y - 0.75)
                    Circle().fill(TafelFarbe.jetzt).frame(width: 7, height: 7).offset(x: 37, y: y - 3.5)
                }
            }
            .frame(width: K.breite, height: hoehe - 40, alignment: .topLeading)
        }
        .frame(width: K.breite, height: hoehe, alignment: .topLeading)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SnHeuteMass.kalender = $0 }
    }

    @ViewBuilder private func block(_ b: SnTageskalender.Block, _ jetzt: Double) -> some View {
        let t = b.termin
        let vorbei = t.ende <= jetzt
        let farbe = t.art == "fokus" ? TafelFarbe.zweit : TafelFarbe.bereich(t.bereich)
        let meeting = K.istMeeting(t)
        let form = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let inhalt = HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(t.titel).font(Schrift.grotesk(13, .medium)).foregroundStyle(vorbei ? TafelFarbe.leise : .white).lineLimit(b.hoehe >= 44 ? 2 : 1)
                if b.hoehe >= 34 {
                    Text("\(L.uhr(t.start)) · \(K.dauer(t.ende - t.start))").font(Schrift.mono(11)).foregroundStyle(TafelFarbe.leise).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if b.hoehe < 34 { Text(L.uhr(t.start)).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.leise) }
            if meeting {
                Text("Meeting").font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.koralle)
            }
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.top, b.hoehe >= 34 ? 5 : 2)
        .frame(width: b.breite, height: b.hoehe, alignment: .topLeading)
        .background(form.fill(farbe.opacity(vorbei ? 0.06 : t.art == "fokus" ? 0.08 : 0.16)))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(farbe.opacity(vorbei ? 0.4 : 1)).frame(width: 3).padding(.vertical, 2) }
        .clipShape(form)
        .offset(x: b.x, y: b.y)
        if meeting {
            Button { zumMeeting(t) } label: { inhalt.contentShape(form) }.buttonStyle(.plain)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte["heute-meeting-\(t.uid)"] = $0 }
        } else {
            inhalt
        }
    }

}

enum SnTageskalender {
    static let breite: CGFloat = 360
    private static let minute = 60_000.0
    struct Block: Identifiable { var termin: SenecaStand.Termin; var x: CGFloat; var y: CGFloat; var breite: CGFloat; var hoehe: CGFloat; var id: String { termin.uid } }
    struct Plan {
        var von: Double; var bis: Double; var proStunde: CGFloat; var bloecke: [Block]; var ganztag: [String]; var jetztY: CGFloat?
        var stunden: [Int] { Array(Int(von)...Int(bis)) }
        func y(_ h: Double) -> CGFloat { CGFloat(h - von) * proStunde }
    }

    static func heute(_ s: SenecaStand, _ jetzt: Double) -> [SenecaStand.Termin] {
        (s.termine ?? []).filter { $0.ganztag != true && Calendar.current.isDate(HeuteTafelLogik.datum($0.start), inSameDayAs: HeuteTafelLogik.datum(jetzt)) }.sorted { $0.start < $1.start }
    }

    static func istMeeting(_ t: SenecaStand.Termin) -> Bool { t.meeting != nil }

    static func stunde(_ ms: Double) -> Double {
        let k = Calendar.current.dateComponents([.hour, .minute], from: HeuteTafelLogik.datum(ms))
        return Double(k.hour ?? 0) + Double(k.minute ?? 0) / 60
    }

    static func dauer(_ ms: Double) -> String {
        let min = Int((ms / minute).rounded())
        if min < 60 { return "\(min) Min" }
        return min % 60 == 0 ? "\(min / 60) Std" : String(format: "%d:%02d Std", min / 60, min % 60)
    }

    static func plan(_ s: SenecaStand, jetzt: Double, hoehe: CGFloat) -> Plan {
        let liste = heute(s, jetzt)
        let von = min(7, (liste.map { stunde($0.start) }.min() ?? 7).rounded(.down))
        let bis = max(21, min(24, (liste.map { stunde($0.ende) + ($0.ende - $0.start > 20 * 3_600_000 ? 24 : 0) }.max() ?? 21).rounded(.up)))
        let pro = hoehe / CGFloat(bis - von)
        var spuren: [Double] = [], gruppe: [(SenecaStand.Termin, Int)] = [], bloecke: [Block] = []
        func schliesse() {
            let n = CGFloat(max(1, spuren.count)), w = (breite - 44) / n
            bloecke += gruppe.map { t, i in
                let a = stunde(t.start), e = max(a + 0.25, Calendar.current.isDate(HeuteTafelLogik.datum(t.ende), inSameDayAs: HeuteTafelLogik.datum(t.start)) ? stunde(t.ende) : 24)
                return Block(termin: t, x: 44 + CGFloat(i) * w, y: CGFloat(a - von) * pro + 1, breite: w - 3, hoehe: max(18, CGFloat(e - a) * pro - 2))
            }
            spuren = []; gruppe = []
        }
        for t in liste {
            if !spuren.isEmpty && spuren.allSatisfy({ $0 <= t.start }) { schliesse() }
            let i = spuren.firstIndex { $0 <= t.start } ?? spuren.count
            if i == spuren.count { spuren.append(t.ende) } else { spuren[i] = t.ende }
            gruppe.append((t, i))
        }
        schliesse()
        let h = stunde(jetzt)
        let ganztag = (s.termine ?? []).filter { $0.ganztag == true && Calendar.current.isDate(HeuteTafelLogik.datum($0.start), inSameDayAs: HeuteTafelLogik.datum(jetzt)) }.map(\.titel)
        return Plan(von: von, bis: bis, proStunde: pro, bloecke: bloecke, ganztag: ganztag, jetztY: h >= von && h <= bis ? CGFloat(h - von) * pro : nil)
    }
}

struct SnHeuteKnopf: ButtonStyle {
    enum Art { case haupt, neben, leise }
    var art: Art
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            configuration.label
                .textSelection(.disabled)
                .fixedSize()
                .font(Schrift.grotesk(15, .medium))
                .foregroundStyle(art == .haupt ? TafelFarbe.aufHimmel : art == .neben ? TafelFarbe.text : TafelFarbe.zweit)
                .padding(.horizontal, art == .leise ? 12 : 20).frame(height: 44)
                .background {
                    if art == .haupt {
                        Capsule().fill(TafelFarbe.himmel.opacity(hover ? 0.9 : 1))
                    } else if art == .neben {
                        Capsule().fill(Color.white.opacity(hover ? 0.12 : 0.08)).overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    } else {
                        Capsule().fill(Color.white.opacity(hover ? 0.05 : 0))
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
        }
        .animation(Kurve.snFeder, value: configuration.isPressed)
        .animation(Kurve.sn(0.2), value: hover)
        .onHover { hover = $0 }
    }
}

struct SnHeuteSkelett: View {
    var body: some View {
        VStack(spacing: 18) {
            ForEach([0.4, 0.8, 0.6, 0.9, 0.7], id: \.self) { a in
                RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)).frame(width: 860 * a, height: 14).frame(width: 860, alignment: .leading)
            }
            Text("Seneca holt deinen Tag. Nur beim ersten Mal.").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 30)
        }
        .padding(.top, 140)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct SnNeuHell: ViewModifier {
    var an: Bool
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(an ? 0.08 : 0)).padding(.horizontal, -10))
            .animation(Kurve.sn(0.6), value: an)
    }
}
