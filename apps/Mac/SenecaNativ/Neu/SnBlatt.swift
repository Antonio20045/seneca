import SwiftUI

extension EnvironmentValues { @Entry var blattOeffnen: (String) -> Void = { _ in } }

extension SnStandZeile.Art { var rang: Int { switch self { case .dich: 0; case .laeuft: 1; case .haelt: 2; case .naechstes: 3; case .fertig: 4 } } }

enum SnBlattLogik {
    typealias B = SenecaStand.Blatt

    static func art(_ b: B) -> SnStandZeile.Art {
        if b.zustand == "erledigt" { return .fertig }
        if b.auf_dich { return .dich }
        if b.lauf?.zustand == "haengt" || ["geparkt", "wartet", "wartet_auf_abnahme"].contains(b.zustand) { return .haelt }
        return b.lauf != nil ? .laeuft : .naechstes
    }

    static func wort(_ b: B) -> String {
        switch art(b) {
        case .fertig: return "fertig"
        case .dich: return "wartet auf dich"
        case .laeuft: return "läuft"
        case .naechstes: return "kommt als Nächstes"
        case .haelt: return b.zustand == "geparkt" ? "angehalten" : b.lauf?.zustand == "haengt" ? "hängt" : "wartet"
        }
    }

    static func seit(_ b: B) -> Double { art(b) == .laeuft ? (b.lauf?.seit ?? b.geaendert) : b.geaendert }
    static func kannAnhalten(_ b: B) -> Bool { ["bereit", "laeuft", "wartet"].contains(b.zustand) }

    static func unter(_ b: B, _ jetzt: Double) -> String {
        [b.wer, "\(wort(b)) \(art(b) == .fertig ? "" : "seit ")\(SnStandLogik.kurz(seit(b), jetzt))"].joined(separator: " · ")
    }

    static func weg(_ b: B, _ jetzt: Double) -> [(String, Double)] {
        [("angelegt", b.erstellt), b.lauf?.seit.map { ("begonnen", $0) }, b.lauf?.schritt_um.map { ("letzter Schritt", $0) },
         b.zustand == "erledigt" ? ("fertig", b.geaendert) : (b.zustand == "geparkt" ? ("angehalten", b.geaendert) : nil)].compactMap { $0 }
    }
}

struct SnAuftragsZeile: View {
    var b: SenecaStand.Blatt
    var jetzt: Double
    var ort: String
    @Environment(\.blattOeffnen) private var oeffne

    var body: some View {
        Button { oeffne(b.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                SnZeichen(art: SnBlattLogik.art(b))
                VStack(alignment: .leading, spacing: 2) {
                    Text(klar: b.titel).font(Schrift.grotesk(15)).lineHeight(.exact(points: 21)).foregroundStyle(b.zustand == "erledigt" ? TafelFarbe.leise : TafelFarbe.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(SnBlattLogik.unter(b, jetzt)).font(Schrift.grotesk(13)).foregroundStyle(SnBlattLogik.art(b) == .dich ? TafelFarbe.bernstein : TafelFarbe.leise).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).snProbeOrt("blatt-zeile-\(ort)-\(b.id)").accessibilityIdentifier("blatt-zeile-\(ort)-\(b.id)")
    }
}

struct SnBlattInhalt: View {
    var b: SenecaStand.Blatt
    var jetzt: Double
    var handle: (String, String) -> Void
    var schreiben: (String) -> Void
    var zurFrage: () -> Void
    var zu: () -> Void
    @State private var gesendet: String?

    private func zeit(_ t: Double) -> String { SnStandLogik.kurz(t, jetzt) }

    var body: some View {
        let art = SnBlattLogik.art(b)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                SnZeichen(art: art)
                Text(SnBlattLogik.wort(b)).font(Schrift.grotesk(15)).foregroundStyle(art == .dich ? TafelFarbe.bernstein : TafelFarbe.zweit)
                Text("  seit \(zeit(SnBlattLogik.seit(b)))").font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.leise).opacity(art == .fertig ? 0 : 1)
                Spacer()
                Button("Esc", action: zu).buttonStyle(.plain).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise).accessibilityIdentifier("blatt-zu")
            }
            Text(klar: b.titel).font(Schrift.serif(30)).lineHeight(.exact(points: 33)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.top, 22)
            if let z = b.ziel, !z.isEmpty { Text(klar: z).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.zweit).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
            Text([b.wer, b.projekt, b.pruefer == true ? "Prüfer schaut mit" : nil].compactMap { $0 }.joined(separator: " · ")).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 10)
            if let n = b.nr, let v = b.von, v > 0 {
                HStack(spacing: 4) { ForEach(0..<Int(v), id: \.self) { i in Capsule().fill(Double(i) < n ? TafelFarbe.gruen : Color.white.opacity(0.14)).frame(height: 3) } }.padding(.top, 22)
                Text("Schritt \(Int(n)) von \(Int(v))").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.top, 8)
            }
            feld("Jetzt", b.lauf?.schritt ?? b.stand)
            feld("Als Nächstes", b.naechster)
            feld(art == .dich ? "Wartet auf" : "Hält wegen", b.wartet.map { $0.replacingOccurrences(of: "frage:", with: "Frage ") })
            if let f = b.frist { feld("Frist", zeit(f)) }
            Text(SnBlattLogik.weg(b, jetzt).map { "\($0.0) \(zeit($0.1))" }.joined(separator: "  →  ")).font(Schrift.grotesk(13)).lineHeight(.exact(points: 19)).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true).padding(.top, 26)
            Spacer(minLength: 24)
            HStack(spacing: 8) {
                if b.frage != nil { Button("Frage beantworten →", action: zurFrage).buttonStyle(SnTafelKnopf(art: .voll, groesse: 14)).accessibilityIdentifier("blatt-frage") }
                if SnBlattLogik.kannAnhalten(b) {
                    Button(gesendet == "anhalten" ? "Wird angehalten …" : "Anhalten") { gesendet = "anhalten"; handle("auftrag.anhalten", b.id) }
                        .buttonStyle(SnTafelKnopf(art: .rand, groesse: 14)).disabled(gesendet != nil).accessibilityIdentifier("blatt-anhalten")
                } else if b.zustand == "geparkt" {
                    Button(gesendet == "fortsetzen" ? "Wird fortgesetzt …" : "Fortsetzen") { gesendet = "fortsetzen"; handle("auftrag.fortsetzen", b.id) }
                        .buttonStyle(SnTafelKnopf(art: .rand, groesse: 14)).disabled(gesendet != nil).accessibilityIdentifier("blatt-fortsetzen")
                }
                Button("Mit \(b.wer) schreiben") { schreiben(b.wer_id ?? b.wer) }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 14)).accessibilityIdentifier("blatt-schreiben")
            }
        }
        .padding(.horizontal, 36).padding(.top, 34).padding(.bottom, 32)
        .frame(width: 500).frame(maxHeight: .infinity, alignment: .topLeading)
        .background(SnTafelGrund(glanz: TafelFarbe.himmel, stufen: [(0.24, 0), (0, 0.5)]).background(TafelFarbe.hex(0x0A1B38)))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .white.opacity(0.05), location: 0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
        .shadow(color: Color(hex: 0x020816, deckkraft: 0.6), radius: 44, x: -10, y: 22)
        .shadow(color: Farbe.himmel.opacity(0.1), radius: 70, x: -24)
        .onChange(of: b.zustand) { _, _ in gesendet = nil }
        .accessibilityIdentifier("auftragsblatt")
    }

    @ViewBuilder private func feld(_ k: String, _ t: String?) -> some View {
        if let t, !t.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(k).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                Text(klar: t).font(Schrift.grotesk(15)).lineHeight(.exact(points: 22)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 22)
        }
    }
}

private struct SnBlattEin: ViewModifier {
    var weg: Bool
    func body(content: Content) -> some View {
        content.opacity(weg ? 0 : 1).scaleEffect(weg ? 0.965 : 1, anchor: .trailing).offset(x: weg ? 44 : 0)
    }
}

struct SnBlattBuehne<Inhalt: View>: View {
    var an: Bool
    var zu: () -> Void
    @ViewBuilder var inhalt: () -> Inhalt
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        ZStack(alignment: .trailing) {
            if an {
                Color(hex: 0x030A18, deckkraft: 0.5).contentShape(Rectangle()).onTapGesture(perform: zu).accessibilityIdentifier("blatt-daneben")
                    .transition(.opacity)
                inhalt()
                    .padding(.vertical, 16).padding(.trailing, 16)
                    .transition(ruhig ? .opacity : .modifier(active: SnBlattEin(weg: true), identity: SnBlattEin(weg: false)))
                    .background { Button("", action: zu).keyboardShortcut(.cancelAction).opacity(0) }
            }
        }
        .animation(ruhig ? .easeOut(duration: 0.18) : an ? .spring(response: 0.46, dampingFraction: 0.88) : Kurve.sn(0.22), value: an)
    }
}

struct SnBlattHost: View {
    @ObservedObject var modell: AppModell
    @ObservedObject var store: SenecaStore

    var body: some View {
        let s = store.stand
        let b = modell.blattId.flatMap { id in s?.blaetter?.first { $0.id == id } }
        SnBlattBuehne(an: b != nil, zu: { modell.blattId = nil }) {
            if let b, let s {
                SnBlattInhalt(b: b, jetzt: s.jetzt, handle: { store.handle($0, ziel: $1) },
                              schreiben: { w in modell.blattId = nil; modell.gegenueber.oeffneChat(key: "agent:\(w):main", agentId: w); modell.gespraechAn = true; modell.gehe(Route(.chat)) },
                              zurFrage: { modell.blattId = nil; modell.gehe(Route(.entscheidungen)) }, zu: { modell.blattId = nil })
            }
        }
    }
}

enum SnBlattBeispiel {
    static func blatt(_ jetzt: Double) -> SenecaStand.Blatt? {
        let t = Int(jetzt)
        let roh = """
        {"id":"b1","titel":"Hermes: Mail- und SMS-Funktion löschen","ziel":"Mail- und SMS-Funktion sind aus Hermes ganz gelöscht (Code, Schema, Tests), keine Zusammenfassungs-Mail nach Anrufen.","zustand":"wartet","wer":"Produkt","wer_id":"produkt","projekt":"Hermes","erstellt":\(t - 90_000_000),"geaendert":\(t - 60_000_000),"auf_dich":true,"pruefer":true,"stand":"Nachgefasst, nichts Neues. Das Nummern-Paket bei Hermes konnte ich nicht neu lesen, weil mir hier der Link zum Hermes-Repo fehlt.","naechster":"Sobald Antonio antwortet: bei „Jetzt bauen“ baut Engineer den Speicher-Teil auf master, dann Prüfer. Bei „Erst warten“ warten, bis das Nummern-Paket gemergt ist.","wartet":"Antonios Entscheidung zum Speicher-Teil (hängt am Nummern-Paket mit Konflikten)"}
        """
        return try? JSONDecoder().decode(SenecaStand.Blatt.self, from: Data(roh.utf8))
    }
}
