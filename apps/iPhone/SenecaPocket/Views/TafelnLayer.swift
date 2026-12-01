import SwiftUI

@MainActor
final class TafelnModel: ObservableObject {
    @Published private(set) var sicht: TafelSicht?
    private static let merk = "seneca.tafeln.letzte"

    init() {
        #if DEBUG
        if let probe = TafelnProbe.sicht(ProcessInfo.processInfo.environment) { sicht = probe; return }
        #endif
        if let d = UserDefaults.standard.data(forKey: Self.merk) { sicht = try? JSONDecoder().decode(TafelSicht.self, from: d) }
    }

    func laden(store: SenecaStore) async {
        #if DEBUG
        if let probe = TafelnProbe.sicht(ProcessInfo.processInfo.environment) { sicht = probe; return }
        #endif
        guard !store.demo, let antwort = try? await store.rufe("seneca.stand", params: ["geraet": "iphone", "sicht": "tafel"]), let neu = TafelSicht.lesen(antwort) else { return }
        sicht = neu
        if let d = try? JSONSerialization.data(withJSONObject: antwort) { UserDefaults.standard.set(d, forKey: Self.merk) }
    }
}

struct TafelnLayer: View {
    var m: Metrics
    var back: () -> Void
    var gesturesChanged: (PageGestures) -> Void = { _ in }
    var allowTap: () -> Bool = { true }

    @EnvironmentObject private var store: SenecaStore
    @Environment(\.wege) private var wege
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = TafelnModel()
    @StateObject private var stat = StatistikModel()
    @ObservedObject private var bestand = SeitenBestand.gemeinsam
    @State private var laeufe = false
    @State private var gewaehlt: String?
    @State private var ziehen: CGFloat = 0
    @State private var waagrecht = false
    @State private var eintragen = false
    @State private var gemeldet: Set<String> = []
    @StateObject private var meetings = MeetingListeModell(geraet: "iphone")

    private struct Anlass: Equatable { var revision: Int?; var verbunden: Bool }

    private var verbunden: Bool {
        #if DEBUG
        if let v = TafelnProbe.verbunden(ProcessInfo.processInfo.environment) { return v }
        #endif
        return store.isConnected
    }

    private var getrenntSeit: Date? {
        #if DEBUG
        if let s = TafelnProbe.getrenntSeit(ProcessInfo.processInfo.environment) { return s }
        #endif
        return store.getrenntSeit
    }

    private var jetzt: Double { model.sicht?.jetzt ?? store.stand?.jetzt ?? Date().timeIntervalSince1970 * 1000 }
    private var tafeln: [TafelDaten] { model.sicht?.tafeln ?? [] }
    private static let teamId = "team", meetingsId = "meetings"
    private var seitenIds: [String] { (store.stand == nil ? [] : [Self.teamId, Self.meetingsId]) + bestand.geordnet.map { SeitenBestand.vorsatz + $0.id } + tafeln.map(\.id) }
    private func eigene(_ id: String) -> SeiteInfo? { id.hasPrefix(SeitenBestand.vorsatz) ? bestand.seiten.first { $0.id == id.dropFirst(SeitenBestand.vorsatz.count) } : nil }
    private func titel(_ id: String) -> String { id == Self.teamId ? "Team" : id == Self.meetingsId ? "Meetings" : eigene(id)?.titel ?? tafeln.first { $0.id == id }?.titel ?? "" }
    private var index: Int { seitenIds.firstIndex(of: gewaehlt ?? "") ?? 0 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TafelGrund()
            VStack(alignment: .leading, spacing: 0) {
                titelzeile.padding(.top, 62)
                if seitenIds.isEmpty { leer } else { seiten }
            }
            if laeufe {
                LaufenBereich(model: stat, zurueck: { wechsle(laeufe: false) }) { id in Task { await stat.lauf(id: id, store: store) } }
                    .transition(.move(edge: .trailing))
            }
        }
        .environment(\.tafelSchrift) { Sundartha.grotesk($0) }
        .environment(\.tafelMass, .telefon)
        .frame(width: m.size.width, height: m.size.height, alignment: .topLeading)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { back() }
        .accessibilityIdentifier("seite-tafeln")
        .onAppear { gesturesChanged(PageGestures(holdsBack: index > 0 || laeufe)) }
        .onChange(of: laeufe) { _, offen in gesturesChanged(PageGestures(holdsBack: offen || index > 0)) }
        .onChange(of: index) { _, neu in
            gesturesChanged(PageGestures(holdsBack: neu > 0 || laeufe))
            if neu < seitenIds.count { melde(seitenIds[neu]) }
        }
        .onChange(of: seitenIds, initial: true) { _, ids in if !ids.isEmpty { melde(ids[min(index, ids.count - 1)]) } }
        .onChange(of: bestand.wunsch, initial: true) { _, id in
            guard let id, seitenIds.contains(SeitenBestand.vorsatz + id) else { return }
            gewaehlt = SeitenBestand.vorsatz + id
            bestand.wunsch = nil
        }
        .sheet(isPresented: $eintragen) {
            EintragenBlatt { art, werte in
                _ = store.daten?.handeln("eintrag.neu", wert: .objekt(["art": .text(art), "werte": .objekt(werte)]))
            }
        }
        .task(id: Anlass(revision: store.stand?.revision, verbunden: store.isConnected)) {
            meetings.lesen = { [store] p in try await store.rufe("seneca.lesen", params: p) }
            await model.laden(store: store); await meetings.lade()
        }
        .task(id: laeufe) { if laeufe || stat.daten == nil { await stat.laden(store: store) } }
        .task {
            if !store.demo { await StatHealthSync.shared.abgleichen(grund: .statistikOffen, fragen: true) }
            #if DEBUG
            if ProcessInfo.processInfo.environment["SENECA_TAFEL_LAEUFE"] == "1" { laeufe = true }
            if ProcessInfo.processInfo.environment["SENECA_TAFEL_EINTRAGEN"] == "1" { eintragen = true }
            if let f = ProcessInfo.processInfo.environment["SENECA_SEITEN_WISCHEN"].flatMap(Double.init) { await seitenPause(5); ziehen = -m.size.width * f }
            if let n = ProcessInfo.processInfo.environment["SENECA_SEITEN_ZURUECK"].flatMap(Double.init) { await seitenPause(n); wege.oeffne(.chat()) }
            if let n = ProcessInfo.processInfo.environment["SENECA_TAFEL_SEITE"].flatMap(Int.init), n >= 0, n < seitenIds.count { gewaehlt = seitenIds[n] }
            #endif
        }
    }

    private func melde(_ id: String) {
        guard id != Self.teamId, id != Self.meetingsId, !gemeldet.contains(id) else { return }
        gemeldet.insert(id)
        if let s = eigene(id) { bestand.ansehen(s.id, store: store) } else { store.handle("anzeige.angesehen", ziel: id) }
    }

    private func wechsle(laeufe offen: Bool) { Bewegung.mit(.wechsel) { laeufe = offen } }

    private func wechsle(_ id: String) {
        guard allowTap() else { return }
        Bewegung.mit(.seite) { gewaehlt = id; ziehen = 0 }
    }

    private var titelzeile: some View {
        HStack(spacing: 0) {
            ScrollViewReader { leiste in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 20) {
                        ForEach(seitenIds, id: \.self) { id in
                            Button { wechsle(id) } label: {
                                Text(titel(id)).font(Sundartha.grotesk(TafelMass.telefon.klein)).lineLimit(1)
                                    .foregroundStyle(id == seitenIds[min(index, seitenIds.count - 1)] ? Color.white : TafelFarbe.leise)
                                    .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).id(id).accessibilityIdentifier("tafel-titel-\(id)")
                            .accessibilityAddTraits(id == seitenIds[min(index, seitenIds.count - 1)] ? .isSelected : [])
                        }
                    }
                    .padding(.leading, 24).padding(.trailing, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
                .onChange(of: index) { _, neu in
                    guard neu < seitenIds.count else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { leiste.scrollTo(seitenIds[neu], anchor: .center) }
                }
            }
            Button { if allowTap() { wege.oeffne(.chat()) } } label: {
                Text("Chat ›").font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.himmel)
                    .padding(.horizontal, 24).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("tafeln-chat")
        }
        .frame(height: 44)
    }

    private var seiten: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(seitenIds.enumerated()), id: \.element) { i, id in
                seite(id)
                    .frame(width: m.size.width)
                    .accessibilityHidden(i != index)
            }
        }
        .offset(x: -CGFloat(index) * m.size.width + ziehen)
        .frame(width: m.size.width, alignment: .leading)
        .clipped()
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged(zieh).onEnded(los))
        .animation(Bewegung.seite.kurve(reduziert: reduceMotion), value: index)
    }

    @ViewBuilder private func seite(_ id: String) -> some View {
        if id == Self.teamId, let s = store.stand { teamSeite(s) }
        else if id == Self.meetingsId { MeetingsSicht(m: m, liste: meetings) }
        else if let e = eigene(id) {
            if abs((seitenIds.firstIndex(of: id) ?? 0) - index) <= 1 { SeitenFenster(m: m, info: e, aktiv: id == seitenIds[min(index, seitenIds.count - 1)]) } else { Color.clear }
        }
        else if let t = tafeln.first(where: { $0.id == id }) { tafelSeite(t) }
    }

    private func teamSeite(_ s: SenecaStand) -> some View {
        ScrollViewReader { rolle in
            ScrollView(.vertical, showsIndicators: false) {
                TeamJetztSicht(stand: s, verbunden: verbunden && getrenntSeit == nil,
                               frage: { id in if allowTap() { wege.oeffne(.arbeit(.frage(id))) } },
                               chat: { id in if allowTap() { wege.oeffne(.chat(mitarbeiter: id)) } })
                    .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, m.safeBottom + 56)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(height: 1).id("team-ende")
            }
            .scrollBounceBehavior(.basedOnSize)
            #if DEBUG
            .task {
                let env = ProcessInfo.processInfo.environment
                try? await Task.sleep(for: .seconds(2))
                if env["SENECA_TEAM_ENDE"] == "1" { rolle.scrollTo("team-ende", anchor: .bottom) }
                if env["SENECA_TEAM_FRAGE"] == "1", let id = TeamJetzt.zeilen(s).aktiv.lazy.compactMap({ $0.dich.first?.frage }).first { wege.oeffne(.arbeit(.frage(id))) }
            }
            #endif
        }
    }

    private func tafelSeite(_ t: TafelDaten) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                TafelZeichner(tafel: t, jetzt: jetzt, hinweis: TafelLogik.hinweis(t, jetzt: jetzt, verbunden: verbunden, getrenntSeit: getrenntSeit, grenzeS: TafelLogik.grenzeS()),
                              laeufe: { if allowTap() { wechsle(laeufe: true) } })
                Button { if allowTap() { eintragen = true } } label: {
                    Text("Lesen, Gewicht oder Lauf eintragen ›").font(Sundartha.grotesk(TafelMass.telefon.klein)).foregroundStyle(TafelFarbe.leise)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 36).accessibilityIdentifier("tafeln-eintragen")
            }
            .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, m.safeBottom + 56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func zieh(_ w: DragGesture.Value) {
        let dx = w.translation.width, dy = w.translation.height
        if !waagrecht {
            guard abs(dx) >= 1.7 * abs(dy) else { return }
            waagrecht = true
        }
        let letzte = seitenIds.count - 1
        if dx > 0 && index == 0 { ziehen = 0 } else if dx < 0 && index >= letzte { ziehen = dx / 6 } else { ziehen = dx }
    }

    private func los(_ w: DragGesture.Value) {
        defer { waagrecht = false; withAnimation(Bewegung.seite.kurve(reduziert: reduceMotion)) { ziehen = 0 } }
        guard waagrecht else { return }
        let dx = w.translation.width, ende = w.predictedEndTranslation.width
        let schritt = (dx < -m.size.width * 0.22 || ende < -m.size.width * 0.5) ? 1 : (dx > m.size.width * 0.22 || ende > m.size.width * 0.5) ? -1 : 0
        let ziel = min(max(index + schritt, 0), seitenIds.count - 1)
        if ziel != index { gewaehlt = seitenIds[ziel] }
    }

    private var leer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.sicht == nil && verbunden {
                HeuteSkelett()
            } else {
                Text(verbunden ? "Noch keine Tafel." : TafelLogik.keineVerbindung(getrenntSeit: getrenntSeit, jetzt: jetzt) + ".")
                    .font(Sundartha.grotesk(TafelMass.telefon.gross)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Text(verbunden ? "Sag einem Mitarbeiter, was du hier sehen willst." : "Sobald die Verbindung steht, erscheinen die Tafeln.")
                    .font(Sundartha.grotesk(TafelMass.telefon.mittel)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24).padding(.top, 48)
    }
}

#if DEBUG
enum TafelnProbe {
    static func sicht(_ env: [String: String]) -> TafelSicht? {
        guard let pfad = env["SENECA_TAFEL_DATEN"], var s = (try? Data(contentsOf: URL(fileURLWithPath: pfad))).flatMap({ try? JSONDecoder().decode(TafelSicht.self, from: $0) }) else { return nil }
        let versatz = env["SENECA_TAFEL_VERSATZ"].flatMap(Double.init) ?? 0
        s.tafeln = s.tafeln.map { t in
            var u = t
            u.quellen = t.quellen.map { TafelAlter(quelle: $0.quelle, frisch: ($0.frisch ?? s.jetzt) - versatz * 1000, alt_s: ($0.alt_s ?? 0) + versatz) }
            return u
        }
        return s
    }

    static func verbunden(_ env: [String: String]) -> Bool? { env["SENECA_TAFEL_DATEN"] == nil ? nil : env["SENECA_TAFEL_GETRENNT"] == nil }

    static func getrenntSeit(_ env: [String: String]) -> Date? { env["SENECA_TAFEL_GETRENNT"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } }
}
#endif
