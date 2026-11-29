import SwiftUI

struct GebuendelterSchritt: Identifiable {
    var id: Int
    var schritt: Schritt
    var n = 1
}

func buendeln(_ schritte: [Schritt]) -> [GebuendelterSchritt] {
    var out: [GebuendelterSchritt] = []
    for s in schritte {
        if let l = out.last, s.art != .gedanke, l.schritt.text == s.text, l.schritt.detail == s.detail {
            out[out.count - 1].n += 1
            continue
        }
        out.append(GebuendelterSchritt(id: out.count, schritt: s))
    }
    return out
}

func agentName(_ id: String?) -> String {
    guard let id, !id.isEmpty else { return "" }
    if id == Hauptagent.id { return "Seneca" }
    return id.prefix(1).uppercased() + id.dropFirst()
}

private struct Zeichen: View {
    var symbol: String
    var farbe: Color = Farbe.ink3
    var body: some View { Image(systemName: symbol).font(.system(size: 11, weight: .regular)).foregroundStyle(farbe).frame(width: 14, height: 14) }
}

private struct Pfeil: View {
    var offen: Bool
    var body: some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Farbe.ink3).opacity(0.7)
            .rotationEffect(.degrees(offen ? 180 : 0))
            .animation(Kurve.ease(0.35), value: offen)
    }
}

struct SpurView: View {
    var zug: Zug
    var frisch: Bool
    var anfangsOffen = false
    @State private var offen = false
    @State private var ueber = false
    @State private var roh = false

    static func kurzText(_ schritte: [Schritt]) -> String {
        let n = schritte.filter { $0.art != .gedanke }.count
        return n == 0 ? "Gedankengang" : n == 1 ? "1 Schritt" : "\(n) Schritte"
    }

    private var dauer: Double {
        if let von = zug.von, von != 0, let ts = zug.antwort?.ts, ts != 0 { return ts - von }
        if let von = zug.von, von != 0, let bis = zug.bis, bis != 0 { return bis - von }
        return 0
    }

    var body: some View {
        if !zug.schritte.isEmpty {
            let z = Arbeitsspur.zusammenfassung(zug.schritte, dauerMs: dauer)
            let k = VerlaufLogik.spur(zug.schritte, dauerMs: dauer, antwort: zug.antwort != nil)
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(Kurve.ease(0.4)) { offen.toggle() } } label: {
                    HStack(spacing: 6) { Text(k); Pfeil(offen: offen) }
                        .font(Schrift.grotesk(13)).foregroundStyle(ueber ? TafelFarbe.zweit : TafelFarbe.leise).lineLimit(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { ueber = $0 }
                .spurLandet(frisch)
                .accessibilityLabel(offen ? "Arbeitsweg zuklappen" : "Ansehen, wie die Antwort entstanden ist")
                .accessibilityValue(z.teile.map(\.text).joined(separator: ", "))
                .accessibilityIdentifier("spurzeile")
                if offen { liste }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { if anfangsOffen { offen = true } }
        }
    }

    private var liste: some View {
        let reihe = buendeln(zug.schritte.filter { $0.art != .gedanke })
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(reihe) { r in Self.zeile(r.schritt.ts, Arbeitsspur.mehrfach(r.schritt.text, r.n) + (r.n == 1 ? r.schritt.detail.map { " · " + $0 } ?? "" : ""), roh: roh ? r.schritt.tech ?? r.schritt.titel : nil, farbe: TafelFarbe.leise) }
                if let a = zug.antwort { Self.zeile(a.ts, "Antwort geschrieben", roh: nil, farbe: TafelFarbe.himmel) }
            }
            .padding(.leading, 4)
            .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1) }
            Button(roh ? "Rohprotokoll schließen" : "Rohprotokoll öffnen") { withAnimation(Kurve.ease(0.25)) { roh.toggle() } }
                .buttonStyle(.plain).font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.himmel)
        }
        .padding(.top, 6)
        .erscheint(.auf)
        .accessibilityIdentifier("spurliste")
    }

    static func zeile(_ ts: Double?, _ text: String, roh: String?, farbe: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(ts.map { Formate.hhmmss($0) } ?? "").font(Schrift.mono(11)).foregroundStyle(TafelFarbe.leise).monospacedDigit().frame(width: 76, alignment: .leading)
            Circle().fill(farbe).frame(width: 7, height: 7).frame(width: 14, alignment: .leading).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            Text(text).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.text).fixedSize(horizontal: false, vertical: true)
            if let roh, !roh.isEmpty { Text("  " + roh).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.aus).lineLimit(1) }
        }
        .frame(minHeight: 26)
    }
}

struct QuittungErgebnis: View {
    var quittung: SenecaStand.Quittung
    var zuruecklegen: (SenecaStand.Zuruecklegen) -> Void
    @Environment(\.festeZeit) private var festeZeit
    @State private var offen = false

    private var kurz: Bool { quittung.ergebnis.count <= 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { if !kurz { withAnimation(Kurve.ease(0.3)) { offen.toggle() } } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(VerlaufLogik.quittungSaetze(quittung.teile), id: \.self) { satz in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                            Text(satz)
                            if !kurz && !quittung.ergebnis.isEmpty { Pfeil(offen: offen) }
                        }
                    }
                }
                .font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if kurz || offen {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(quittung.ergebnis, id: \.self) { Text($0).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.zweit) }
                }
                .padding(.leading, 18)
            }
            HStack(spacing: 14) {
                if let z = quittung.zuruecklegen {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Button("Termin zurücklegen") { zuruecklegen(z) }.buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
                            .overlay(alignment: .bottomLeading) {
                                GeometryReader { g in Rectangle().fill(TafelFarbe.himmel).frame(width: g.size.width * VerlaufLogik.anteil(z, jetzt: festeZeit ?? t.date.timeIntervalSince1970 * 1000), height: 2).frame(maxHeight: .infinity, alignment: .bottom) }
                            }
                            .clipShape(Capsule())
                    }
                }
                if let r = quittung.raus { Text(r).font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise) }
            }
            .padding(.top, 2)
        }
        .accessibilityIdentifier("quittung")
    }
}

struct EreignisZeileView: View {
    var e: ZugEreignis
    var klein = false
    @State private var offen = false

    private var von: String { agentName(e.von) }
    private var titel: String {
        switch e.art {
        case .meldung:
            return e.titel == "Meldung" || e.titel == "Rückmeldung" ? "\(e.titel) von \(von.isEmpty ? "einem Agenten" : von)" : "\(e.titel)\(von.isEmpty ? "" : " · \(von)")"
        default: return e.titel
        }
    }
    private var symbol: String {
        e.art == .fehler || e.warnung ? "exclamationmark.triangle" : e.art == .automation ? "clock" : e.art == .meldung ? "arrow.turn.down.right" : "info.circle"
    }
    private var warnend: Bool { e.art == .fehler || e.warnung }
    private var vorschau: String {
        guard e.art == .meldung, let t = e.text else { return "" }
        return String(t.ersetzeAlle(#"[#*`_>|]"#, "").ersetzeAlle(#"\s+"#, " ").jsTrim.jsSlice(0, 110))
    }
    private var kannAuf: Bool { if let t = e.text?.jsTrim, !t.isEmpty, t != e.titel { return true }; return false }

    var body: some View {
        if e.art == .system, !kannAuf, !e.warnung {
            Text([e.ts.map { Formate.hhmm($0) }, titel].compactMap { $0 }.joined(separator: " · "))
                .font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise).frame(maxWidth: .infinity)
        } else {
            zeile
        }
    }

    private var zeile: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { if kannAuf { withAnimation(Kurve.ease(0.3)) { offen.toggle() } } } label: {
                HStack(spacing: 8) {
                    Zeichen(symbol: symbol, farbe: warnend ? Farbe.koralle : Farbe.himmel)
                    Text(titel)
                    if let ts = e.ts, ts != 0 { Text(Formate.hhmm(ts)).foregroundStyle(Farbe.ink4).monospacedDigit() }
                    if kannAuf { Pfeil(offen: offen) }
                }
                .font(Schrift.grotesk(klein ? 12 : 12.5)).foregroundStyle(Farbe.ink2)
                .lineLimit(1)
                .padding(.leading, klein ? 9 : 10).padding(.trailing, klein ? 11 : 13).padding(.vertical, klein ? 4 : 6)
                .background(warnend ? Farbe.warnFlaeche : Farbe.pille, in: Capsule())
                .overlay(Capsule().stroke(warnend ? Farbe.warnKante : Farbe.linie, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!kannAuf)
            if !offen, !vorschau.isEmpty {
                Text(vorschau + "…").font(Schrift.grotesk(12.5)).foregroundStyle(Farbe.ink3).lineLimit(1)
                    .padding(.leading, 12).overlay(alignment: .leading) { Rectangle().fill(Farbe.linie).frame(width: 1) }
                    .padding(.leading, 10).frame(maxWidth: 540, alignment: .leading)
            }
            if offen, let t = e.text {
                Group {
                    if e.art == .meldung { SenecaTextView(text: t, live: false) }
                    else { Text(t).font(Schrift.mono(12)).foregroundStyle(Farbe.ink2).textSelection(.enabled) }
                }
                .padding(.horizontal, 17).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Farbe.flaeche, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Farbe.linie, lineWidth: 1))
                .erscheint(.auf)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ereignis-\(e.art.rawValue)")
    }
}

struct KanalNachrichtView: View {
    var e: ZugEreignis

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Zeichen(symbol: "person.wave.2", farbe: Farbe.himmel)
                Text(e.titel).font(Schrift.grotesk(12.5, .medium)).foregroundStyle(Farbe.ink2)
                if let ts = e.ts, ts != 0 { Text(Formate.hhmm(ts)).font(Schrift.grotesk(12.5)).foregroundStyle(Farbe.ink4).monospacedDigit() }
            }
            .lineLimit(1)
            if let t = e.text?.jsTrim, !t.isEmpty {
                Text(t)
                    .font(Schrift.grotesk(15, .light)).foregroundStyle(Farbe.ink).lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(Farbe.flaeche, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Farbe.linie, lineWidth: 1))
                    .frame(maxWidth: 440, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("kanal-nachricht")
    }
}

struct SnWartetKnoepfe: View {
    var bearbeiten: () -> Void
    var zuruecknehmen: () -> Void
    var body: some View {
        HStack(spacing: 28) {
            Button("Bearbeiten", action: bearbeiten)
            Button("Zurücknehmen", action: zuruecknehmen)
        }
        .buttonStyle(.plain).font(Schrift.grotesk(13, .medium)).foregroundStyle(TafelFarbe.text).padding(.top, 8).padding(.trailing, 14)
    }
}

struct SnZustandZeile: View {
    var zeichen: String
    var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: zeichen).font(.system(size: 10, weight: .semibold))
            Text(text)
        }
        .font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise)
    }
}

struct SnQuittungZeile: View {
    var teile: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(VerlaufLogik.quittungSaetze(teile), id: \.self) { satz in
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                    Text(satz)
                }
            }
        }
        .font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise)
    }
}

struct ZwischenView: View {
    var g: Zwischendurch
    @State private var offen = false
    @State private var voll: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { withAnimation(Kurve.ease(0.3)) { offen.toggle() } } label: {
                HStack(spacing: 8) {
                    Zeichen(symbol: "tray.full", farbe: Farbe.himmel)
                    Text(g.kopf)
                    Pfeil(offen: offen)
                }
                .font(Schrift.grotesk(12.5)).foregroundStyle(Farbe.ink2)
                .lineLimit(1)
                .padding(.leading, 10).padding(.trailing, 13).padding(.vertical, 6)
                .background(Farbe.pille, in: Capsule())
                .overlay(Capsule().stroke(Farbe.linie, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("zwischendurch")
            if offen {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(g.eintraege) { e in zeile(e) }
                }
                .padding(.leading, 12).overlay(alignment: .leading) { Rectangle().fill(Farbe.linie).frame(width: 1) }
                .padding(.leading, 10).frame(maxWidth: 560, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func zeile(_ e: ZwischenEintrag) -> some View {
        let ganz = voll.contains(e.id)
        let kannMehr = (e.voll ?? "") != (e.kurz ?? "")
        VStack(alignment: .leading, spacing: 3) {
            Button {
                guard kannMehr else { return }
                withAnimation(Kurve.ease(0.25)) { if ganz { voll.remove(e.id) } else { voll.insert(e.id) } }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let ts = e.ts, ts != 0 { Text(Formate.hhmm(ts)).foregroundStyle(Farbe.ink4).monospacedDigit() }
                    Text(e.quelle.bezeichnung()).font(Schrift.grotesk(12.5, .medium)).foregroundStyle(Farbe.ink2)
                    if let k = e.kurz { Text("· " + k).foregroundStyle(Farbe.ink3).lineLimit(ganz ? 0 : 1) }
                }
                .font(Schrift.grotesk(12.5))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if ganz, let v = e.voll {
                Text(v).font(Schrift.grotesk(12.5)).foregroundStyle(Farbe.ink2).textSelection(.enabled)
            }
        }
    }
}
