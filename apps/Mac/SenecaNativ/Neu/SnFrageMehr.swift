import SwiftUI

private func klein(_ t: String, _ farbe: Color = TafelFarbe.leise) -> some View {
    Text(t).font(Schrift.mono(10, .medium)).kerning(1.3).foregroundStyle(farbe)
}

private func randKnopf(_ t: String, groesse: CGFloat, _ tun: @escaping () -> Void) -> some View {
    Button(action: tun) {
        Text(t).font(Schrift.grotesk(groesse, .medium)).foregroundStyle(TafelFarbe.akzent).fixedSize()
            .padding(.horizontal, groesse > 14 ? 18 : 14).padding(.vertical, groesse > 14 ? 10 : 6)
            .overlay(Capsule(style: .circular).strokeBorder(TafelFarbe.himmel.opacity(0.5), lineWidth: 1)).contentShape(Capsule())
    }
    .buttonStyle(.plain)
}

struct SnAuswahlZeile: View {
    var text: String
    var gewaehlt: Bool
    var tippe: () -> Void
    var body: some View {
        Button(action: tippe) {
            HStack(alignment: .top, spacing: 12) {
                Circle().strokeBorder(gewaehlt ? TafelFarbe.himmel : Color.white.opacity(0.3), lineWidth: 1.5).frame(width: 18, height: 18)
                    .overlay { if gewaehlt { Circle().fill(TafelFarbe.himmel).padding(4) } }.padding(.top, 2)
                Text(klar: text).font(Schrift.grotesk(15)).lineHeight(.exact(points: 21)).foregroundStyle(gewaehlt ? .white : TafelFarbe.zweit)
                    .lineLimit(3).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(gewaehlt ? 0.09 : 0.04) as Color))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(gewaehlt ? TafelFarbe.himmel.opacity(0.55) as Color : Color.white.opacity(0.06), lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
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
