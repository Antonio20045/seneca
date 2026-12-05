import SwiftUI

private func klein(_ t: String, _ farbe: Color = TafelFarbe.leise) -> some View {
    Text(t).font(Schrift.mono(10, .medium)).kerning(1.3).foregroundStyle(farbe)
}

extension SenecaStand.Frage {
    var adresse: URL? { LinkLogik.ersteAdresse(in: [text, kontext?.worum, kontext?.wenn_nicht, lage, grund].compactMap { $0 }.joined(separator: " ")) }
}

struct SnOeffnenKnopf: View {
    var url: URL
    var body: some View { Button(LinkLogik.knopfTitel(url)) { SenecaLinkOeffnen.oeffne(url) }.buttonStyle(SnTafelKnopf(groesse: 14)).accessibilityIdentifier("frage-oeffnen") }
}

struct SnFrageMehrRand: View {
    var frage: SenecaStand.Frage
    var stand: SenecaStand
    @State private var roh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            klein("WER FRAGT").padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Circle().fill(TafelFarbe.bernstein).frame(width: 8, height: 8)
                    Text(frage.von ?? "").font(Schrift.grotesk(16, .medium)).foregroundStyle(.white)
                }
                Text(["Wartet auf deine Antwort.", frage.lage.map(GL.ersterSatz)].compactMap { $0 }.joined(separator: " ")).font(Schrift.grotesk(13)).lineHeight(.exact(points: 19)).foregroundStyle(TafelFarbe.zweit)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)))
            if let d = frage.davor, !d.isEmpty {
                liste("WAS DAVOR GESCHAH", d.suffix(4).map { (HeuteTafelLogik.uhr($0.um ?? 0), GL.ersterSatz($0.satz ?? ""), $0.frage_id == frage.id) }).padding(.top, 24)
            }
            if let h = frage.haengt, !h.isEmpty {
                liste("WAS DARAN HÄNGT", h.prefix(3).map { (GL.wann($0.um, stand), GL.ersterSatz($0.text), false) }).padding(.top, 20)
            }
        }
        .frame(width: 312, alignment: .topLeading)
    }

    private var rohText: String {
        ((frage.optionen ?? []).map { "\($0.wert ?? ""): \($0.text ?? "") → \($0.folge ?? "")" } + ["empfehlung: \(frage.empfehlung ?? "")", "wenn_nichts: \(frage.kontext?.wenn_nicht ?? "")"]).joined(separator: "\n")
    }

    private func liste(_ kopf: String, _ z: [(String, String, Bool)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            klein(kopf).padding(.bottom, 6)
            ForEach(Array(z.enumerated()), id: \.offset) { _, e in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(e.0).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.aus).frame(width: 44, alignment: .leading)
                    Text(e.1).font(Schrift.grotesk(13)).lineHeight(.exact(points: 19)).foregroundStyle(e.2 ? .white : TafelFarbe.zweit).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            }
        }
    }
}

extension Notification.Name { static let snProbeWahl = Notification.Name("snProbeWahl") }
