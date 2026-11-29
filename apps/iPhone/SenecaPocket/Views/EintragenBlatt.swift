import SwiftUI

struct EintragenBlatt: View {
    var eintragen: (String, [String: JSONWert]) -> Void

    @EnvironmentObject private var store: SenecaStore

    enum Art: String { case lesen, gewicht, laufen }

    @Environment(\.dismiss) private var schliessen
    @State private var art = Art.lesen
    @State private var minuten = 30
    @State private var andere = ""
    @State private var gestern = false
    @State private var buch = ""
    @State private var zahl1 = ""
    @State private var zahl2 = ""
    @AppStorage("seneca.letztesBuch") private var letztesBuch = ""

    private var wert: Int { Int(andere) ?? minuten }
    private func zahl(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        BlattRahmen(titel: "Eintragen", groesse: .halb, fertig: true) {
            VStack(alignment: .leading, spacing: 0) {
                schalter
                switch art {
                case .lesen: lesenTeil
                case .gewicht: feld("kg", $zahl1).padding(.top, 24)
                case .laufen: VStack(spacing: 12) { feld("km", $zahl2); feld("Minuten", $zahl1) }.padding(.top, 24)
                }
                EintraegeListe(store: store, geraet: "iphone").padding(.top, 40)
            }
        }
        .unten {
            Button(action: senden) {
                Text(knopfText).font(Sundartha.grotesk(16, .medium)).foregroundStyle(TafelFarbe.aufHimmel)
                    .frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(.white))
            }
            .buttonStyle(.plain).disabled(!gueltig).opacity(gueltig ? 1 : 0.4)
        }
        .onAppear { buch = letztesBuch }
    }

    private var lesenTeil: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Buch", text: $buch).font(Sundartha.grotesk(20)).foregroundStyle(TafelFarbe.akzent).frame(minHeight: 44).padding(.top, 16)
            HStack(spacing: 8) {
                ForEach([15, 30, 45], id: \.self) { n in
                    Button { minuten = n; andere = "" } label: { kachel("\(n)", "Min", an: andere.isEmpty && minuten == n) }.buttonStyle(.plain)
                }
                TextField("andere", text: $andere).keyboardType(.numberPad).multilineTextAlignment(.center)
                    .font(Sundartha.grotesk(20, .medium)).foregroundStyle(andere.isEmpty ? TafelFarbe.text : TafelFarbe.aufHimmel)
                    .frame(maxWidth: .infinity).frame(height: 72)
                    .background(RoundedRectangle(cornerRadius: 16).fill(andere.isEmpty ? Color.white.opacity(0.07) : TafelFarbe.akzent))
            }
            .padding(.top, 12)
            HStack {
                Button { gestern = false } label: { tag("Heute", an: !gestern) }.buttonStyle(.plain)
                Button { gestern = true } label: { tag("Gestern", an: gestern) }.buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 14)
        }
    }

    private var schalter: some View {
        HStack(spacing: 4) {
            ForEach([(Art.lesen, "Lesen"), (.gewicht, "Gewicht"), (.laufen, "Laufen")], id: \.0) { a, t in
                Button { art = a } label: {
                    Text(t).font(Sundartha.grotesk(14, .medium)).foregroundStyle(a == art ? .white : TafelFarbe.zweit)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(a == art ? Color.white.opacity(0.16) : .clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4).background(RoundedRectangle(cornerRadius: 13).fill(Color.black.opacity(0.2)))
    }

    private var gueltig: Bool {
        switch art {
        case .lesen: return wert > 0 && !buch.trimmingCharacters(in: .whitespaces).isEmpty
        case .gewicht: return zahl(zahl1) != nil
        case .laufen: return zahl(zahl2) != nil && zahl(zahl1) != nil
        }
    }

    private var knopfText: String {
        switch art {
        case .lesen: return "\(wert) Minuten eintragen"
        case .gewicht: return "\(zahl1.isEmpty ? "Gewicht" : "\(zahl1) kg") eintragen"
        case .laufen: return "\(zahl2.isEmpty ? "Lauf" : "\(zahl2) km") eintragen"
        }
    }

    private func senden() {
        switch art {
        case .lesen:
            let titel = buch.trimmingCharacters(in: .whitespaces)
            letztesBuch = titel
            eintragen("lesen", ["m": .zahl(Double(wert)), "b": .text(titel), "tag": .text(gestern ? "gestern" : "heute")])
        case .gewicht:
            guard let kg = zahl(zahl1) else { return }
            eintragen("gewicht", ["kg": .zahl(kg)])
        case .laufen:
            guard let km = zahl(zahl2), let min = zahl(zahl1) else { return }
            eintragen("lauf", ["km": .zahl(km), "dauer_s": .zahl((min * 60).rounded())])
        }
        schliessen()
    }

    private func kachel(_ a: String, _ b: String, an: Bool) -> some View {
        VStack(spacing: 4) {
            Text(a).font(Sundartha.grotesk(24, .medium))
            Text(b).font(Sundartha.grotesk(13)).opacity(0.7)
        }
        .foregroundStyle(an ? TafelFarbe.aufHimmel : .white)
        .frame(maxWidth: .infinity).frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 16).fill(an ? TafelFarbe.akzent : Color.white.opacity(0.07)))
    }

    private func tag(_ t: String, an: Bool) -> some View {
        Text(t).font(Sundartha.grotesk(14, .medium)).foregroundStyle(an ? .white : TafelFarbe.zweit)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Capsule().fill(an ? Color.white.opacity(0.16) : .clear))
    }

    private func feld(_ name: String, _ text: Binding<String>) -> some View {
        HStack {
            TextField("0", text: text).keyboardType(.decimalPad).font(Sundartha.grotesk(24, .medium)).foregroundStyle(.white)
            Text(name).font(Sundartha.grotesk(14)).foregroundStyle(TafelFarbe.leise)
        }
        .padding(.horizontal, 16).frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.07)))
    }
}
