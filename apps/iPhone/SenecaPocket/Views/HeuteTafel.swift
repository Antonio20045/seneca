import SwiftUI

struct TafelGrund: View {
    var body: some View {
        GeometryReader { g in
            let mitte = UnitPoint(x: 0.82, y: 0.04)
            let r = hypot(max(mitte.x, 1 - mitte.x) * g.size.width, max(mitte.y, 1 - mitte.y) * g.size.height)
            ZStack {
                LinearGradient(colors: [TafelFarbe.hex(0x123264), TafelFarbe.hex(0x061632)], startPoint: .top, endPoint: .bottom)
                RadialGradient(stops: [.init(color: TafelFarbe.himmel.opacity(0.24), location: 0), .init(color: TafelFarbe.himmel.opacity(0.09), location: 0.2),
                                       .init(color: TafelFarbe.himmel.opacity(0), location: 0.4)], center: mitte, startRadius: 0, endRadius: r)
            }
        }
        .ignoresSafeArea()
    }
}

extension String {
    var ruhig: String {
        let klein: Set<String> = ["von", "seit", "heute", "km", "kg", "mal", "bis", "pro", "je", "aus", "und", "im", "am", "um", "ab", "noch", "min", "s"]
        let lassen: Set<String> = ["GPS", "BMI", "HF", "HRV", "PR", "KW", "VO2"]
        var erstes = true
        return split(separator: " ", omittingEmptySubsequences: false).map { teil -> String in
            let w = String(teil), buchst = w.filter(\.isLetter)
            defer { if !buchst.isEmpty { erstes = false } }
            guard buchst.count >= 2, buchst == buchst.uppercased(), !lassen.contains(buchst) else { return w }
            let l = w.lowercased()
            if buchst == "STD" { return l.replacingOccurrences(of: "std", with: "Std.") }
            if ["km", "kg", "mal", "min"].contains(buchst.lowercased()) || (klein.contains(buchst.lowercased()) && !erstes) { return l }
            return l.prefix(1).uppercased() + l.dropFirst()
        }.joined(separator: " ")
    }
}

extension View {
    @ViewBuilder func zeilenHoehe(_ punkte: CGFloat, schrift: CGFloat) -> some View {
        if #available(iOS 26, *) { lineHeight(.exact(points: punkte)) } else { lineSpacing(max(0, punkte - schrift * 1.28)) }
    }

    func mono(_ groesse: CGFloat, _ gewicht: Sundartha.Weight = .regular, abstand: CGFloat = 0) -> some View {
        font(.custom(gewicht == .medium ? "IBMPlexMono-Medium" : "IBMPlexMono-Regular", fixedSize: groesse)).tracking(abstand)
    }
}

private struct GespraecheHinweis: View {
    @ObservedObject var chat: ChatService
    var frage: Bool
    var body: some View {
        HStack(spacing: 6) {
            if frage || !chat.neu.isEmpty { Circle().fill(frage ? TafelFarbe.bernstein : TafelFarbe.himmel).frame(width: 7, height: 7) }
            Text("Gespräche ›").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).frame(height: 44)
        }
    }
}

struct HeuteTafel: View {
    var stand: SenecaStand
    var wartend: Set<String>
    var erledige: (String) -> Void
    var antworte: (SenecaStand.Frage, String) -> Void
    var oeffne: (Ziel) -> Void
    var allowTap: () -> Bool

    enum Ziel { case gespraeche, aufgaben, laeuft, frage, einstellungen }

    @State private var wartetBeiAusfall: Set<String> = []
    @State private var nachgereicht: Set<String> = []
    @State private var nachklang = 0
    @EnvironmentObject private var store: SenecaStore

    private var offline: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SENECA_DEMO_OFFLINE"] == "1" { return true }
        #endif
        return store.macUnerreichbar
    }

    private var ohneNetz: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SENECA_DEMO_OHNE_NETZ"] == "1" { return true }
        #endif
        return store.ohneNetz
    }

    private var ebenBeantwortet: SenecaStand.Frage? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SENECA_DEMO_BEANTWORTET"] == "1", var f = stand.braucht_dich?.first {
            f.antwort = SenecaStand.Antwort(wahl: f.optionen?.first?.wert ?? "ja", geraet: "uhr", zeit: stand.jetzt)
            return f
        }
        #endif
        return nachklang >= 0 ? HeuteTafelLogik.ebenBeantwortet(stand, jetzt: store.clock()).first : nil
    }

    var body: some View {
        let frage = HeuteTafelLogik.frage(stand).flatMap { f in ebenBeantwortet?.id == f.id ? nil : f }
        let todos = HeuteTafelLogik.todosHeute(stand)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(HeuteTafelLogik.datumZeile(stand.jetzt)).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                    .onLongPressGesture(minimumDuration: 0.6) { oeffne(.einstellungen) }
                    .accessibilityIdentifier("day.date")
                Spacer()
                Button { if allowTap() { oeffne(.einstellungen) } } label: { Image(systemName: "gearshape").font(.system(size: 16)).foregroundStyle(TafelFarbe.leise).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Einstellungen").accessibilityIdentifier("heute.einstellungen")
                Button { if allowTap() { oeffne(.gespraeche) } } label: { GespraecheHinweis(chat: store.chat, frage: stand.wartet != nil) }
                    .buttonStyle(.plain)
            }
            if let satz = HeuteTafelLogik.satz(stand, folge: true) {
                (Text(satz.vor + " ").font(Sundartha.serif(34)).foregroundColor(.white)
                    + Text(satz.akzent).font(Sundartha.serif(34, italic: true)).foregroundColor(TafelFarbe.akzent)).tracking(-0.3).zeilenHoehe(37, schrift: 34)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .accessibilityIdentifier("heute.satz")
            }
            if offline {
                Text("Stand \(HeuteTafelLogik.uhr(stand.jetzt)). Seneca ist gerade nicht erreichbar. Antworten geht erst wieder mit Verbindung, Abhaken und Eintragen wartet hier.")
                    .font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(18, schrift: 13).padding(.top, 20)
            }
            if let frage {
                frageBlock(frage).padding(.top, 36).disabled(offline).opacity(offline ? 0.45 : 1)
            } else if let f = ebenBeantwortet, let a = f.antwort {
                VStack(alignment: .leading, spacing: 8) {
                    Text(f.text).font(Sundartha.grotesk(17)).foregroundStyle(.white).zeilenHoehe(24, schrift: 17)
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(TafelFarbe.gruen)
                        Text(HeuteTafelLogik.antwortZeile(f, a)).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.gruen)
                    }
                }
                .padding(.top, 36).transition(.opacity)
            } else if !offline, let w = HeuteTafelLogik.wartenZeile(stand) {
                HStack(spacing: 8) {
                    Circle().fill(TafelFarbe.bernstein).frame(width: 7, height: 7)
                    Text(w).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(18, schrift: 13)
                }
                .padding(.top, 28)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(todos.prefix(3)) { t in todoZeile(t) }
                if todos.count > 3 {
                    Button { if allowTap() { oeffne(.aufgaben) } } label: {
                        Text("Alle \(todos.count) To-dos ›").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).frame(height: 44)
                    }
                    .buttonStyle(.plain).padding(.leading, 40)
                }
            }
            .padding(.top, frage == nil ? 28 : 20)
            ForEach(offline ? [] : Self.hinweisZeilen(stand.hinweise ?? []), id: \.self) { h in
                Text(h).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).zeilenHoehe(18, schrift: 13)
                    .padding(.leading, 40).padding(.top, 4)
            }
            Spacer(minLength: 0)
            laufZeile
            if let a = store.abgleich {
                HStack(spacing: 10) {
                    Text(a.text).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.text)
                    if a.ansehen { Button("Ansehen") { oeffne(.aufgaben) }.font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.himmel).buttonStyle(.plain) }
                }
                .frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            } else if !nachgereicht.isEmpty {
                Text("Wieder verbunden · \(nachgereicht.count) \(nachgereicht.count == 1 ? "Sache" : "Sachen") nachgereicht").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.gruen)
                    .frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            } else if !offline, let z = HeuteTafelLogik.teamZeile(stand) {
                Button { if allowTap() { oeffne(.laeuft) } } label: {
                    HStack(spacing: 10) {
                        Circle().fill(TafelFarbe.gruen).frame(width: 7, height: 7)
                        Text(z).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(18, schrift: 13).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        Text("›").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 62)
        .padding(.bottom, 34)
        .foregroundStyle(TafelFarbe.text)
        .background(TafelGrund())
        .onChange(of: wartend) { if offline { wartetBeiAusfall.formUnion(wartend) } }
        .task(id: stand.revision) {
            guard stand.eben_beantwortet?.isEmpty == false else { return }
            try? await Task.sleep(for: .seconds(stand.regeln?["frage_nachklang_s"] ?? 6))
            Bewegung.mit(.wechsel) { nachklang += 1 }
        }
        .onChange(of: offline) { _, jetzt in
            if jetzt { wartetBeiAusfall = wartend; return }
            guard !wartetBeiAusfall.isEmpty else { return }
            zeigeNachgereicht(wartetBeiAusfall)
            wartetBeiAusfall = []
        }
        #if DEBUG
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if env["SENECA_DEMO_ABGEHAKT"] == "1", let t = HeuteTafelLogik.todosHeute(stand).first { erledige(t.id) }
            if env["SENECA_DEMO_WIEDER"] == "1", let t = HeuteTafelLogik.todosHeute(stand).first { zeigeNachgereicht([t.id]) }
            if let a = env["SENECA_DEMO_ABGLEICH"] { store.abgleich = SenecaStore.Abgleich(text: a, ansehen: a.hasSuffix("Ging nicht mehr")) }
        }
        #endif
    }

    static func hinweisZeilen(_ alle: [String]) -> [String] {
        let ablage = alle.filter { $0.contains(" habe ich nach ") && $0.hasSuffix(" gelegt.") }
        let rest = alle.filter { !ablage.contains($0) }
        guard ablage.count > 1 else { return Array(alle.prefix(2)) }
        let orte = Set(ablage.compactMap { $0.components(separatedBy: " habe ich nach ").last?.replacingOccurrences(of: " gelegt.", with: "").split(separator: "/").first.map(String.init) })
        let wo = orte.count == 1 ? "nach \(orte.first!)" : "in deine Ablage"
        return Array(rest.prefix(1)) + ["\(ablage.count) neue Dateien habe ich \(wo) einsortiert."]
    }

    private var laufZeile: some View {
        Button { if allowTap() { Bewegung.mit(.wechsel) { LaufAufnahme.shared.vorbereiten(plan: nil, liste: []) } } } label: {
            HStack(spacing: 10) {
                Image(systemName: "figure.run").font(.system(size: 13)).foregroundStyle(TafelFarbe.leise)
                Text("Laufen starten").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).frame(maxWidth: .infinity, alignment: .leading)
                Text("›").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("heute-laufen")
    }

    private func zeigeNachgereicht(_ ids: Set<String>) {
        Bewegung.mit(.wechsel) { nachgereicht = ids }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            Bewegung.mit(.wechsel) { nachgereicht = [] }
        }
    }

    private func frageBlock(_ f: SenecaStand.Frage) -> some View {
        let wahl = TeamLogik.waehlbar(f)
        let haupt = wahl.first
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(TafelFarbe.bernstein).frame(width: 7, height: 7)
                Text("\(f.von ?? "Seneca") fragt" + (f.seit.map { " · seit \(TeamLogik.seit($0, stand))" } ?? "")).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.bernstein)
            }
            Text(f.text).font(Sundartha.grotesk(17)).foregroundStyle(.white).zeilenHoehe(24, schrift: 17).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            if let k = f.kontext?.worum {
                Text(k).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(18, schrift: 13).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
            Fliess(abstand: 4) {
                ForEach(Array(wahl.enumerated()), id: \.offset) { _, o in
                    if let wert = o.wert { knopf(o.text ?? wert, haupt: o.wert == haupt?.wert) { antworte(f, wert) } }
                }
                if !TeamLogik.eigenesSpaeter(f) { knopf("Später", haupt: false) { antworte(f, "spaeter") } }
                knopf("Mehr", haupt: false) { oeffne(.frage) }
            }
            .padding(.top, 14)
        }
    }

    private func knopf(_ titel: String, haupt: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button { if allowTap() { aktion() } } label: {
            Text(titel).font(Sundartha.grotesk(17, .medium)).lineLimit(1)
                .foregroundStyle(haupt ? TafelFarbe.aufHimmel : TafelFarbe.zweit)
                .padding(.horizontal, haupt ? 20 : 12).frame(height: 44)
                .background(Capsule().fill(haupt ? TafelFarbe.himmel : .clear))
        }
        .buttonStyle(.plain)
    }

    private func todoZeile(_ t: SenecaStand.Todo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            todoKnopf(t)
            if HeuteTafelLogik.ueberfaellig(t, stand) {
                Button { if allowTap() { oeffne(.aufgaben) } } label: {
                    Text("Neue Frist").font(Sundartha.grotesk(13, .medium)).foregroundStyle(TafelFarbe.himmel).frame(height: 36)
                }
                .buttonStyle(.plain).padding(.leading, 40)
            }
        }
    }

    private func meta(_ t: SenecaStand.Todo, erledigt: Bool, wartet: Bool) -> String {
        let bereich = TafelFarbe.bereichWort(t.bereich)
        if erledigt { return [bereich, "erledigt \(HeuteTafelLogik.uhr(stand.jetzt))"].compactMap { $0 }.joined(separator: " · ") }
        if wartet && !offline { return "abgehakt, wird übertragen" }
        if HeuteTafelLogik.ueberfaellig(t, stand), let bis = t.bis_wann { return [bereich, HeuteTafelLogik.fristWar(bis, stand)].compactMap { $0 }.joined(separator: " · ") }
        return [bereich, t.bis_wann.map { HeuteTafelLogik.frist($0, jetzt: stand.jetzt) }, t.dauer_min.map { "\(Int($0)) Min" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func todoKnopf(_ t: SenecaStand.Todo) -> some View {
        let wartet = wartend.contains(t.id), erledigt = nachgereicht.contains(t.id), haken = wartet || erledigt
        return Button { if allowTap(), !wartet { erledige(t.id) } } label: {
            HStack(spacing: 16) {
                ZStack {
                    let voll = offline || erledigt
                    if voll && haken { Circle().fill(TafelFarbe.gruen) } else {
                        Circle().strokeBorder(wartet ? TafelFarbe.gruen : TafelFarbe.leise, style: StrokeStyle(lineWidth: 1.5, dash: wartet ? [3, 2.4] : []))
                    }
                    if haken {
                        Path { p in p.move(to: CGPoint(x: 2.5, y: 6.25)); p.addLine(to: CGPoint(x: 4.75, y: 8.5)); p.addLine(to: CGPoint(x: 9.5, y: 3.75)) }
                            .stroke(voll ? TafelFarbe.aufHimmel : TafelFarbe.gruen, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)).frame(width: 12, height: 12)
                    }
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.titel).font(Sundartha.grotesk(17)).foregroundStyle(haken ? TafelFarbe.aus : .white).strikethrough(haken)
                        .zeilenHoehe(22, schrift: 17).fixedSize(horizontal: false, vertical: true)
                    if case let m = meta(t, erledigt: erledigt, wartet: wartet), !m.isEmpty {
                        Text(m).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).zeilenHoehe(18, schrift: 13)
                    }
                    if wartet && offline {
                        Text(ohneNetz ? "abgehakt · wartet aufs Netz" : "abgehakt · geht raus, sobald die Verbindung steht").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 10).fill(TafelFarbe.gruen.opacity(erledigt ? 0.1 : 0)).padding(.horizontal, -10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Erledigt: \(t.titel)")
    }
}

struct HeuteSkelett: View {
    private let flaeche = Color.white.opacity(0.08)

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 48
            ZStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    balken(w * 0.46, 11)
                    balken(w * 0.92, 30).padding(.top, 18)
                    balken(w * 0.70, 30).padding(.top, 8)
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 2).padding(.top, 34)
                    ForEach([0.80, 0.64, 0.72], id: \.self) { a in
                        HStack(spacing: 14) {
                            Circle().fill(flaeche).frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 6) {
                                balken((w - 38) * a, 14)
                                balken((w - 38) * 0.4, 10)
                            }
                        }
                        .padding(.top, 22)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24).padding(.top, 64)
                Text("Seneca holt deinen Tag. Nur beim ersten Mal.").font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise)
                    .frame(maxWidth: .infinity).padding(.bottom, 90)
            }
        }
        .background(LinearGradient(colors: [TafelFarbe.hex(0x123264), TafelFarbe.hex(0x061632)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func balken(_ breite: CGFloat, _ hoehe: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(flaeche).frame(width: breite, height: hoehe)
    }
}
