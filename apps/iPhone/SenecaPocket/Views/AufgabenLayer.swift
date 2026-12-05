import SwiftUI

struct AufgabenLayer: View {
    var m: Metrics
    var now: Date
    var back: () -> Void
    var allowTap: () -> Bool = { true }
    var gesturesChanged: (PageGestures) -> Void = { _ in }

    @EnvironmentObject private var store: SenecaStore
    @EnvironmentObject private var berichte: BerichteModel
    @Environment(\.wege) private var wege
    @State private var projekt: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TafelReiter(auswahl: $berichte.tab, optionen: [(.aufgaben, "Aufgaben"), (.projekte, "Projekte"), (.berichte, "Berichte")]).padding(.horizontal, 24)
            if berichte.tab == .berichte {
                if let b = store.stand?.berichte { BerichteTafel(berichte: b).transition(.wechsel) } else { HeuteSkelett() }
            } else if berichte.tab == .projekte {
                if let stand = store.stand { ProjekteTafel(stand: stand, oeffne: { name in Bewegung.mit(.seite) { projekt = name } }).transition(.wechsel) } else { HeuteSkelett() }
            } else if let stand = store.stand {
                AufgabenTafel(stand: stand, jetzt: store.demo ? stand.jetzt : now.timeIntervalSince1970 * 1000, offline: offline).transition(.wechsel)
            } else {
                HeuteSkelett()
            }
        }
        .padding(.top, 62)
        .foregroundStyle(TafelFarbe.text)
        .background(TafelGrund())
        .environment(\.listeOben) { gesturesChanged(PageGestures(holdsBack: !$0)) }
        .overlay { projektDetail }
        .frame(width: m.size.width, height: m.size.height, alignment: .topLeading)
        .onAppear(perform: demoStart)
        .onChange(of: projekt) { _, neu in gesturesChanged(PageGestures(holdsBack: neu != nil)) }
        .onDisappear { berichte.tab = .aufgaben; projekt = nil }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { back() }
        .accessibilityAction(named: "Zurück zu heute") { back() }
    }

    @ViewBuilder private var projektDetail: some View {
        if let name = projekt, let stand = store.stand, let p = stand.projekte?.liste?.first(where: { $0.name == name }) {
            let schliessen = { Bewegung.mit(.seite) { projekt = nil } }
            ProjektDetail(p: p, jetzt: store.demo ? stand.jetzt : now.timeIntervalSince1970 * 1000, zurueck: schliessen,
                          haken: { e, ja in store.handle("projekt.abhaken", ziel: e.id, wert: ["wert": .text(ja ? "ja" : "nein")]) },
                          zumTermin: { e in wege.oeffne(.kalender(tag: Date(timeIntervalSince1970: e.wann / 1000))) })
                .wischZurueck(schliessen).transition(.move(edge: .trailing))
        }
    }

    private var offline: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SENECA_DEMO_OFFLINE"] == "1" { return true }
        #endif
        return !store.demo && store.isConfigured && !store.isConnected
    }

    private func demoStart() {
        #if DEBUG
        guard store.demo else { return }
        let env = ProcessInfo.processInfo.environment
        if env["SENECA_DEMO_BERICHTE"] != nil { berichte.tab = .berichte }
        if env["SENECA_DEMO_PROJEKTE"] != nil { berichte.tab = .projekte }
        #endif
    }
}
