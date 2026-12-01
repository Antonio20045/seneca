import SwiftUI
import AVFoundation

struct MeetingKnopf: ButtonStyle {
    var voll = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Schrift.grotesk(14, .medium)).foregroundStyle(voll ? TafelFarbe.aufHimmel : TafelFarbe.text).padding(.horizontal, 14).padding(.vertical, 6)
            .background(Capsule().fill(voll ? TafelFarbe.himmel : .clear)).overlay { if !voll { Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1) } }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct MeetingKarte<Inhalt: View>: View {
    @ViewBuilder var inhalt: Inhalt
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { inhalt }.padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.1), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
    }
}

@MainActor
final class MeetingSpieler: ObservableObject {
    @Published private(set) var laeuft = false
    @Published private(set) var zeit: Double = 0
    private var spieler: [(AVAudioPlayer, Double)] = []
    private var takt: Timer?

    func lade(_ name: String?) {
        guard spieler.isEmpty, let name, let o = MeetingDienst.aufnahmenOrdner?.appendingPathComponent(name) else { return }
        let m = MeetingArchiv.liesMeta(o)
        spieler = [("mikrofon.wav", m?.versatzMikro ?? 0), ("systemton.wav", m?.versatzSystem ?? 0)].compactMap { d, v in (try? AVAudioPlayer(contentsOf: o.appendingPathComponent(d))).map { ($0, v) } }
    }

    func spiele(ab t: Double? = nil) {
        if laeuft, t == nil { spieler.forEach { $0.0.pause() }; laeuft = false; takt?.invalidate(); return }
        if let t { zeit = t }
        guard let start = spieler.first?.0.deviceCurrentTime else { return }
        for (p, v) in spieler { p.currentTime = max(0, zeit - v); p.play(atTime: start + 0.05) }
        laeuft = true
        takt?.invalidate()
        takt = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, let (p, v) = self.spieler.first else { return }; self.zeit = p.currentTime + v; if !p.isPlaying { self.laeuft = false } } }
    }

    func halt() { spieler.forEach { $0.0.pause() }; laeuft = false; takt?.invalidate() }
}

struct SnMeetingsSeite: View {
    let modell: AppModell
    @ObservedObject var store: SenecaStore
    @ObservedObject var liste: MeetingListeModell
    @ObservedObject private var dienst = MeetingDienst.gemeinsam
    @State private var gezeigt: String?

    private var eintraege: [MeetingKopf] {
        let da = Set(liste.liste.map(\.aufnahme)), q = liste.suche.trimmingCharacters(in: .whitespaces).lowercased()
        let lokal = dienst.lokal.filter { !da.contains($0.aufnahme) && (q.isEmpty || ([$0.titel, $0.worum] + $0.mitschrift.map(\.text)).joined(separator: " ").lowercased().contains(q)) }
            .map { MeetingKopf(id: $0.id, aufnahme: $0.aufnahme, titel: $0.titel, beginn: $0.beginn, dauer_s: $0.dauer_s, sprecher: $0.sprecher, stand: $0.stand, worum: $0.worum,
                               entscheidungen: $0.entscheidungen.count, aufgaben: $0.aufgaben.count, treffer: nil, seneca: nil) }
        return liste.liste + lokal
    }

    var body: some View {
        GeometryReader { g in
            HStack(alignment: .top, spacing: 56) {
                links.frame(width: 380)
                rechts.frame(maxWidth: 760, alignment: .leading)
            }
            .padding(.leading, 80).padding(.trailing, 60).padding(.top, 104)
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.26, 0), (0.11, 0.14), (0, 0.30)]))
        .background { Button("") { modell.zurueckGehen() }.keyboardShortcut(.cancelAction).opacity(0).disabled(modell.blattId != nil) }
        .task { await liste.lade(); waehle(); await dienst.gleicheAb() }
        .task(id: store.stand?.revision ?? 0) { await liste.lade() }
        .task(id: modell.route.pfad) {
            if let q = modell.route.q["suche"] { liste.suche = q }
            if let a = modell.route.id { await liste.lade(); if let k = eintraege.first(where: { $0.aufnahme == a }) { oeffne(k) } }
        }
        .onChange(of: dienst.abgeglichen) { Task { await liste.lade(); waehle() } }
        .accessibilityIdentifier("seite-meetings")
    }

    private func waehle() {
        let neu = dienst.zuletztFertig.flatMap { n in gezeigt == n ? nil : eintraege.first { $0.aufnahme == n } }
        if let k = neu { gezeigt = k.aufnahme; oeffne(k) } else if liste.offen == nil, let k = eintraege.first { oeffne(k) }
    }

    private func oeffne(_ k: MeetingKopf) {
        if let v = dienst.lokal.first(where: { $0.id == k.id }) { liste.zeige(v) } else { Task { await liste.oeffne(k.id) } }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Meetings").font(Schrift.serif(40)).foregroundStyle(.white)
            jetzt.padding(.top, 18)
            TextField("Suchen in Titeln und Mitschriften", text: $liste.suche).textFieldStyle(.plain).font(Schrift.grotesk(14)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10).snGlas(Capsule()).padding(.top, 18).accessibilityIdentifier("meetings-suche")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(dienst.ohneMitschrift) { a in
                        zeile(oben: "Aufnahme ohne Mitschrift", unten: HeuteTafelLogik.uhr(a.beginn.timeIntervalSince1970 * 1000) + " · " + MeetingLogik.dauer(a.dauer) + " · Ton gesichert", farbe: Farbe.warnText, an: false) {
                            Task { await dienst.werteErneutAus(a) } }.disabled(dienst.beschaeftigt)
                    }
                    ForEach(MeetingLogik.tage(eintraege, jetzt: Date()), id: \.titel) { tag in
                        Text(tag.titel.uppercased()).font(Schrift.mono(11, .medium)).kerning(1.3).foregroundStyle(TafelFarbe.leise).padding(.top, 26).padding(.bottom, 6)
                        ForEach(tag.meetings) { m in
                            zeile(oben: m.titel, unten: MeetingLogik.zeile(m), treffer: m.treffer,
                                  satz: m.id.hasPrefix("lokal-") ? "Nur auf diesem Mac, wird übertragen" : MeetingLogik.senecaSatz(m.seneca, stand: m.stand),
                                  farbe: m.seneca?.zustand == "erledigt" ? TafelFarbe.gruen : TafelFarbe.leise, an: liste.offen?.aufnahme == m.aufnahme) { oeffne(m) }
                                .accessibilityIdentifier("meeting-\(m.aufnahme)")
                        }
                    }
                    if liste.geladen && eintraege.isEmpty {
                        Text(liste.suche.isEmpty ? "Noch keine Meetings. Nimm eins auf, dann steht es hier mit Mitschrift und Zusammenfassung." : "Kein Meeting enthält „\(liste.suche)“.")
                            .font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 26).fixedSize(horizontal: false, vertical: true)
                    }
                    if let f = liste.fehler { Text(f).font(Schrift.grotesk(13)).foregroundStyle(Farbe.warnText).padding(.top, 18).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.bottom, 140)
            }
            .snRandAus(oben: 24, obenFrei: 0).padding(.top, 8)
        }
    }

    @ViewBuilder private var jetzt: some View {
        switch dienst.zustand {
        case .nimmtAuf:
            HStack { Text("● Aufnahme läuft · " + MeetingTranskript.zeit(dienst.dauer)).font(Schrift.grotesk(14, .medium)).foregroundStyle(TafelFarbe.koralle); Spacer()
                Button("Beenden") { Task { await dienst.stoppe() } }.buttonStyle(MeetingKnopf()).accessibilityIdentifier("meetings-beenden") }
        case .startet: Text("Aufnahme startet …").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise)
        case .wertAus(let t):
            MeetingKarte {
                Text("Meeting gesichert").font(Schrift.grotesk(15, .medium)).foregroundStyle(.white)
                Text("Der Ton liegt sicher auf diesem Mac. \(t) – Mitschrift und Zusammenfassung erscheinen gleich hier.").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true)
                ProgressView().controlSize(.small)
            }.accessibilityIdentifier("meetings-gesichert")
        case .fehler(let t):
            MeetingKarte { Text(t).font(Schrift.grotesk(13)).foregroundStyle(Farbe.warnText).fixedSize(horizontal: false, vertical: true)
                Button("Neue Aufnahme") { Task { await dienst.starte() } }.buttonStyle(MeetingKnopf(voll: false)) }
        case .ruht, .fertig:
            Button("Meeting aufnehmen") { Task { await dienst.starte() } }.buttonStyle(MeetingKnopf()).accessibilityIdentifier("meetings-start")
        }
    }

    private func zeile(oben: String, unten: String, treffer: String? = nil, satz: String? = nil, farbe: Color, an: Bool, tu: @escaping () -> Void) -> some View {
        Button(action: tu) {
            VStack(alignment: .leading, spacing: 3) {
                Text(oben).font(Schrift.grotesk(15, .medium)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                Text(unten).font(Schrift.grotesk(12.5)).foregroundStyle(TafelFarbe.leise)
                if let treffer { Text(treffer).font(Schrift.serif(13, kursiv: true)).foregroundStyle(TafelFarbe.text).lineLimit(2) }
                if let satz { Text(satz).font(Schrift.grotesk(12.5)).foregroundStyle(farbe).lineLimit(2) }
            }
            .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(an ? 0.09 : 0.001)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var rechts: some View {
        if liste.laedtOffen { ProgressView().padding(.top, 60) }
        else if let m = liste.offen { SnMeetingDetail(m: m, dienst: dienst).id(m.aufnahme) }
        else { Text("Wähle links ein Meeting.").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise).padding(.top, 60) }
    }
}

struct SnMeetingDetail: View {
    var m: MeetingVoll
    @ObservedObject var dienst: MeetingDienst
    @StateObject private var spieler = MeetingSpieler()

    private var aufnahme: MeetingAufnahme? { dienst.fruehere.first { $0.name == m.aufnahme } }
    private var kopf: String {
        let d = MeetingLogik.datum(m.beginn)
        return ("MEETING · " + MeetingLogik.tagTitel(d, jetzt: Date()) + " · " + HeuteTafelLogik.uhr(m.beginn) + " · " + MeetingLogik.dauer(m.dauer_s)).uppercased()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text(kopf).font(Schrift.mono(11)).kerning(1.2).foregroundStyle(TafelFarbe.koralle).padding(.bottom, 10)
                Text(m.titel).font(Schrift.serif(36)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Text("Sprecher: " + m.sprecher.joined(separator: ", ")).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.leise).padding(.top, 6)
                Text(m.id.hasPrefix("lokal-") ? "Nur auf diesem Mac. Geht an Seneca, sobald die Verbindung steht." : MeetingLogik.senecaSatz(m.seneca, stand: m.stand))
                    .font(Schrift.grotesk(14)).foregroundStyle(m.seneca?.zustand == "erledigt" ? TafelFarbe.gruen : TafelFarbe.text).padding(.top, 10).fixedSize(horizontal: false, vertical: true)
                aktionen.padding(.top, 16)
                if !m.worum.isEmpty { titel("WORUM ES GING"); Text(m.worum).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true) }
                punkte("ENTSCHEIDUNGEN", m.entscheidungen)
                punkte("AUFGABEN", m.aufgaben.map(\.text))
                ergebnisse(m.seneca?.punkte ?? [])
                punkte("OFFENE FRAGEN", m.offen)
                titel("MITSCHRIFT · \(m.mitschrift.count) BEITRÄGE")
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(m.mitschrift.enumerated()), id: \.offset) { _, b in
                        HStack(alignment: .top, spacing: 14) {
                            Button(MeetingLogik.uhr(b.t)) { spieler.spiele(ab: b.t) }.buttonStyle(.plain).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.himmel).frame(width: 44, alignment: .leading).disabled(aufnahme == nil)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(b.wer).font(Schrift.grotesk(12.5, .medium)).foregroundStyle(TafelFarbe.leise)
                                ForEach(MeetingLogik.absaetze(b.text), id: \.self) { Text($0).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 140)
        }
        .snRandAus(oben: 24, obenFrei: 0)
        .task { spieler.lade(aufnahme?.name) }
        .onDisappear { spieler.halt() }
        .accessibilityIdentifier("meeting-detail")
    }

    private var aktionen: some View {
        HStack(spacing: 10) {
            if aufnahme != nil {
                Button(spieler.laeuft ? "Pause · " + MeetingLogik.uhr(spieler.zeit) : "Anhören") { spieler.spiele() }.buttonStyle(MeetingKnopf(voll: false))
                Button("Im Finder zeigen") { dienst.zeigeInFinder(m.aufnahme) }.buttonStyle(MeetingKnopf(voll: false))
            }
            if let a = aufnahme, m.stand != "vollstaendig" {
                Button("Zusammenfassung nachholen") { Task { await dienst.werteErneutAus(a) } }.buttonStyle(MeetingKnopf()).disabled(dienst.beschaeftigt)
            }
        }
    }

    private func titel(_ t: String) -> some View {
        Text(t).font(Schrift.mono(11, .medium)).kerning(1.3).foregroundStyle(TafelFarbe.leise).padding(.top, 30).padding(.bottom, 10)
    }

    @Environment(\.blattOeffnen) private var blattOeffnen

    private func oeffne(_ z: MeetingZiel) {
        if z.art == "datei", let p = z.pfad { AppActions.dateiOeffnen(NSHomeDirectory() + "/Ablage/" + p) }
        else if let id = z.id { blattOeffnen(id) }
    }

    @ViewBuilder private func ergebnisse(_ l: [MeetingPunkt]) -> some View {
        if !l.isEmpty {
            titel("WAS DARAUS WURDE")
            ForEach(Array(l.enumerated()), id: \.offset) { _, p in
                Button { if let z = p.ziel { oeffne(z) } } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Text("–").foregroundStyle(TafelFarbe.leise)
                        Text(MeetingLogik.punktZeile(p)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true)
                        if let z = p.ziel { Text(z.art == "datei" ? "Datei öffnen →" : "Auftrag öffnen →").foregroundStyle(TafelFarbe.himmel).fixedSize() }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(p.ziel == nil).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).padding(.vertical, 3)
            }
        }
    }

    @ViewBuilder private func punkte(_ t: String, _ l: [String]) -> some View {
        if !l.isEmpty {
            titel(t)
            ForEach(Array(l.enumerated()), id: \.offset) { _, x in
                HStack(alignment: .top, spacing: 10) { Text("–").foregroundStyle(TafelFarbe.leise); Text(x).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true) }
                    .font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).padding(.vertical, 3)
            }
        }
    }
}
