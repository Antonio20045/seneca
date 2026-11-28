import SwiftUI
import AppKit


struct LaufQuelle {
    let chat: ChatService
    let key: String
}

enum FrischArt { case voll, weich }

struct SnFrageTun {
    var antworte: (String, String) -> Void = { _, _ in }
    var zuruecknehmen: (String) -> Void = { _ in }
    var mehr: (String) -> Void = { _ in }
}

final class SnGesehen {
    private var sitzung: String?
    private var bekannt: Set<String>?
    func pruefe(_ ids: [String], sitzung neu: String, geladen: Bool) {
        if neu != sitzung { sitzung = neu; bekannt = nil }
        if bekannt == nil, geladen { bekannt = Set(ids) }
    }
    func istNeu(_ id: String) -> Bool { bekannt.map { !$0.contains(id) } ?? false }
}

nonisolated(unsafe) var snProbeOrte: [String: CGRect] = [:]

extension View {
    @ViewBuilder func snProbeOrt(_ id: String) -> some View {
        #if DEBUG
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { snProbeOrte[id] = $0 }
        #else
        self
        #endif
    }
}

struct SnVerlauf: View, Equatable {
    @ObservedObject var verlauf: ChatSpeicher
    var chat: ChatService
    var lauf: ChatLive?
    var name: String
    var leerSatz: String? = nil
    var hinweis: String? = nil
    var gesendet = 0
    var erneut: (String) -> Void = { _ in }
    var stand: SenecaStand?
    var agent = ""
    var fragen: [SenecaStand.Frage] = []
    var markiert: String? = nil
    var tun = SnFrageTun()
    var neuLaden: () -> Void = {}
    var zuruecklegen: (SenecaStand.Zuruecklegen) -> Void = { _ in }
    var bearbeiten: (String) -> Void = { _ in }
    var vorschlag: (Bool) -> Void = { _ in }
    @State private var folgt = true
    @State private var gesehen = SnGesehen()
    @State private var halter = Rollhalter()
    @State private var bisher: Int?

    static func == (a: SnVerlauf, b: SnVerlauf) -> Bool {
        a.verlauf === b.verlauf && a.chat === b.chat && a.lauf == b.lauf && a.name == b.name && a.hinweis == b.hinweis && a.gesendet == b.gesendet
            && a.leerSatz == b.leerSatz && a.stand?.verlauf == b.stand?.verlauf && a.agent == b.agent && a.fragen == b.fragen && a.markiert == b.markiert
    }

    struct Zeile: Identifiable { var block: ZugBlock; var tag: String?; var ts: Double?; var id: String { block.id } }
    static let abstand: CGFloat = 28

    static func zeilen(_ bloecke: [ZugBlock]) -> [Zeile] {
        var vorher: Double?
        return bloecke.map { b in
            let ts: Double?
            switch b {
            case .zug(let z): ts = z.start?.ts ?? z.von
            case .reset(_, let t): ts = t
            case .zwischen(let g): ts = g.eintraege.first?.ts
            }
            guard let t = ts, t != 0 else { return Zeile(block: b, tag: nil, ts: nil) }
            defer { vorher = t }
            return Zeile(block: b, tag: Formate.trenner(t, vorher: vorher), ts: t)
        }
    }

    static var aeltere: some View {
        VStack(alignment: .leading, spacing: 8) {
            SchimmerFlaeche(radius: 5).frame(width: 312, height: 10)
            RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.07)).frame(width: 224, height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func vermerk(_ v: SenecaStand.Vermerk) -> some View {
        VStack(spacing: 4) { Text(v.satz).foregroundStyle(.white); Text(v.unter).foregroundStyle(TafelFarbe.leise) }
            .font(Schrift.grotesk(14)).frame(maxWidth: .infinity)
    }

    static func trenner(_ t: String) -> some View {
        HStack(spacing: 14) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Text(t).font(Schrift.mono(11)).kerning(1.2).foregroundStyle(TafelFarbe.leise).fixedSize()
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }

    private func zustand(_ z: Zug) -> ZustellZustand? {
        guard case .user(let id, _, _, true)? = z.start else { return nil }
        return verlauf.zustaende[id]
    }

    private func schluessel(_ z: Zug) -> String? {
        guard case .user(let id, _, _, true)? = z.start, id.hasPrefix("lokal-") else { return nil }
        return String(id.dropFirst(6))
    }

    var body: some View {
        let bloecke = verlauf.bloecke
        let _ = gesehen.pruefe(bloecke.map(\.id), sitzung: verlauf.sitzung, geladen: !verlauf.laedt)
        let alle = Self.zeilen(bloecke)
        let vermerke = VerlaufLogik.verteile(agent == Hauptagent.id ? stand?.verlauf?.zeilen ?? [] : [], auf: alle.map(\.ts))
        let eigene = bloecke.compactMap { b -> (id: String, ts: Double?)? in if case .zug(let z) = b, case .user(_, _, let ts, _)? = z.start { return (z.id, ts) }; return nil }
        let ort = GL.frageOrte(antworten: bloecke.compactMap { b -> (id: String, ts: Double?)? in
            if case .zug(let z) = b, let a = z.antwort, !z.laeuft { return (z.id, a.ts ?? z.bis ?? z.von) }; return nil }, fragen: fragen, zeilen: alle.map(\.ts))
        let letzterLaeuft: Bool = { if case .zug(let z)? = bloecke.last { return z.laeuft }; return false }()
        let quelle = lauf.map { _ in LaufQuelle(chat: chat, key: verlauf.sitzung) }
        let leer = eigene.isEmpty && fragen.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if verlauf.hatMehr { Self.aeltere.padding(.bottom, Self.abstand) }
                if verlauf.laedt && bloecke.isEmpty && lauf == nil {
                    Text("Der Verlauf wird geladen.").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.bottom, Self.abstand)
                } else if leer && lauf == nil && verlauf.fehler == nil {
                    Text(leerSatz ?? "Du hast \(name) noch nicht geschrieben.").font(Schrift.serif(24, kursiv: true)).foregroundStyle(TafelFarbe.zweit)
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 40).padding(.bottom, Self.abstand)
                }
                ForEach(ort.lose[-1] ?? []) { f in loseFrage(f) }
                ForEach(Array(alle.enumerated()), id: \.element.id) { nr, zeile in
                    VStack(alignment: .leading, spacing: Self.abstand) {
                        ForEach(vermerke[nr]) { Self.vermerk($0) }
                        if let tag = zeile.tag { Self.trenner(tag) }
                        switch zeile.block {
                        case .reset(_, let ts): kontextstrich(ts)
                        case .zwischen(let g): ZwischenView(g: g)
                        case .zug(let z):
                            SnWortwechsel(zug: z, lauf: z.laeuft ? quelle : nil, zustand: zustand(z), neu: gesehen.istNeu(z.id), name: name,
                                          quittung: VerlaufLogik.quittung(stand, sitzung: verlauf.sitzung, von: z.startTs, bis: eigene.first { ($0.ts ?? 0) > (z.startTs ?? .infinity) }?.ts),
                                          zuruecklegen: zuruecklegen, erneut: { erneut(z.startText) },
                                          angehalten: verlauf.angehalten.first { z.antwort?.id.hasPrefix($0.key + ":") == true }?.value,
                                          weiter: { erneut("Mach weiter, wo du aufgehört hast.") },
                                          zuruecknehmen: schluessel(z).map { k in { Task { await chat.store?.zuruecknehmen(k) } } },
                                          vorziehen: { if let k = schluessel(z) { Task { await chat.store?.vorziehen(k) } } },
                                          bearbeiten: { if let k = schluessel(z) { bearbeiten(z.startText); Task { await chat.store?.zuruecknehmen(k) } } },
                                          sitzung: verlauf.sitzung, fragen: ort.an[z.id] ?? [], markiert: markiert, tun: tun)
                                .equatable()
                        }
                        ForEach(ort.lose[nr] ?? []) { f in loseFrage(f) }
                    }
                    .padding(.bottom, Self.abstand)
                    .id(zeile.id)
                }
                ForEach(vermerke[alle.count]) { Self.vermerk($0).padding(.bottom, Self.abstand) }
                if agent == Hauptagent.id, let v = stand?.todo_vorschlag, v.um >= (eigene.last?.ts ?? 0) {
                    SnTodoVorschlag(v: v, antwort: vorschlag).padding(.bottom, Self.abstand)
                }
                if let quelle, !letzterLaeuft {
                    SnMitarbeiterLive(quelle: quelle, zug: nil, name: name).padding(.bottom, Self.abstand).id("live")
                }
                if let hinweis {
                    Text(hinweis).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.zweit).textSelection(.enabled).padding(.bottom, Self.abstand)
                }
                if let fehler = verlauf.fehler {
                    HStack(spacing: 12) {
                        Text(lauf == nil ? fehler : fehler + " Die Antwort erscheint, sobald die Verbindung wieder steht.").font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.koralle)
                        Button("Erneut versuchen", action: neuLaden).buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
                    }
                    .padding(.bottom, Self.abstand)
                    .accessibilityIdentifier("verlauf-fehler")
                }
                Color.clear.frame(height: 1).id("ende")
            }
            .padding(.top, 34)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            .background(RollFuehler(halter: halter, erste: alle.first?.id))
            .coordinateSpace(.named("verlauf-inhalt"))
        }
        .id(verlauf.sitzung)
        .transition(.opacity)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 34)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: folgt ? 0 : 28)
                Color.clear.frame(height: folgt ? 0 : 44)
            }
            .animation(Kurve.sn(0.2), value: folgt)
        }
        .onChange(of: gesendet) { _, _ in halter.ansEnde() }
        .task(id: markiert) {
            guard let m = markiert else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if let y = snFrageY[m] { halter.zeige(oben: max(0, y - 120)) }
        }
        .onAppear {
            halter.obenNah = { [verlauf] in Task { await verlauf.aelterLaden() } }
            let b = $folgt
            halter.meldeFolgt = { neu in DispatchQueue.main.async { if b.wrappedValue != neu { withAnimation(Kurve.sn(0.2)) { b.wrappedValue = neu } } } }
        }
        .onChange(of: folgt) { _, f in bisher = f ? nil : alle.count }
        .overlay(alignment: .bottom) {
            if !folgt {
                SnNeuKnopf(n: max(0, alle.count - (bisher ?? alle.count))) { halter.ansEnde() }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .snProbeOrt("ans-ende")
                    .accessibilityIdentifier("neuenachrichten")
            }
        }
        .accessibilityIdentifier("verlauf")
    }

    private func loseFrage(_ f: SenecaStand.Frage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SnKopf(name: name, zeit: f.seit)
            SnFrageAnhang(frage: f, markiert: markiert == f.id, tun: tun)
        }
        .padding(.bottom, Self.abstand)
    }

    private func kontextstrich(_ ts: Double?) -> some View {
        HStack(spacing: 14) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Text("Neuer Kontext\((ts ?? 0) != 0 ? " · \(Formate.hhmm(ts!))" : "")").font(Schrift.mono(11)).kerning(1).foregroundStyle(TafelFarbe.himmel).fixedSize()
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
        .accessibilityIdentifier("kontextstrich")
    }
}

nonisolated(unsafe) var snFrageY: [String: CGFloat] = [:]

extension Zug {
    var startText: String { if case .user(_, let t, _, _)? = start { return t }; return "" }
    var startTs: Double? { if case .user(_, _, let ts, _)? = start { return ts }; return nil }
}


struct SnKopf: View {
    var name: String
    var zeit: Double?
    var body: some View {
        HStack(spacing: 0) {
            Text(name.uppercased())
            if let z = zeit, z > 0 { Text(" · " + Formate.hhmm(z)).transition(.opacity) }
        }
        .font(Schrift.mono(11)).kerning(1).foregroundStyle(TafelFarbe.leise)
        .animation(Kurve.sn(0.2), value: zeit)
    }
}

struct SnWortwechsel: View, Equatable {
    var zug: Zug
    var lauf: LaufQuelle?
    var zustand: ZustellZustand?
    var neu = false
    var name: String
    var quittung: SenecaStand.Quittung?
    var zuruecklegen: (SenecaStand.Zuruecklegen) -> Void = { _ in }
    var erneut: () -> Void = {}
    var angehalten: Double? = nil
    var weiter: () -> Void = {}
    var zuruecknehmen: (() -> Void)? = nil
    var vorziehen: () -> Void = {}
    var bearbeiten: () -> Void = {}
    var offline: Bool? = nil
    var sitzung = ""
    var fragen: [SenecaStand.Frage] = []
    var markiert: String? = nil
    var tun = SnFrageTun()
    @State private var spurOffen = false
    @State private var zeigt = false

    static func == (a: SnWortwechsel, b: SnWortwechsel) -> Bool {
        a.zug == b.zug && (a.lauf == nil) == (b.lauf == nil) && a.zustand == b.zustand && a.neu == b.neu && a.name == b.name && a.quittung == b.quittung
            && a.angehalten == b.angehalten && a.offline == b.offline && a.fragen == b.fragen && a.markiert == b.markiert
    }

    static func antwortId(_ zugId: String) -> String { "antwort-" + zugId }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch zug.start {
            case .user(_, let text, let ts, let pending)?:
                eigene(text, pending: pending, ts: ts)
            case .ereignis(let e)?:
                Group {
                    if Unterhaltung.istAuftragsErgebnis(zug) {
                        Text(Unterhaltung.auftragsVermerk).font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.leise).accessibilityIdentifier("auftrags-vermerk")
                    } else if e.art == .nachricht { KanalNachrichtView(e: e) } else { EreignisZeileView(e: e) }
                }
                .padding(.bottom, 14)
            default: EmptyView()
            }
            if let lauf {
                SnMitarbeiterLive(quelle: lauf, zug: zug, name: name).padding(.top, zug.start == nil ? 0 : 22)
            } else if let a = zug.antwort {
                VStack(alignment: .leading, spacing: 10) {
                    SnKopf(name: name, zeit: a.ts)
                    if let n = angehalten {
                        SnLesetext(text: a.text, live: false).opacity(0.6)
                        HStack(spacing: 12) {
                            Text("angehalten nach " + VerlaufLogik.uhrDauer(n)).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise)
                            Button("Weitermachen", action: weiter).buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
                            Button("Neu fragen", action: erneut).buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
                        }
                    } else {
                        SnAntwortFlaeche(text: HierStelle.teile(a.text).text, sitzung: sitzung)
                        SpurView(zug: zug, frisch: false)
                        if let q = quittung { QuittungErgebnis(quittung: q, zuruecklegen: zuruecklegen) }
                    }
                    ForEach(fragen) { f in SnFrageAnhang(frage: f, markiert: markiert == f.id, tun: tun).padding(.top, 8) }
                }
                .padding(.top, zug.start == nil ? 0 : 22)
                .id(Self.antwortId(zug.id))
            } else if !zug.schritte.isEmpty, zug.widgets.isEmpty {
                HStack(spacing: 10) {
                    Text(VerlaufLogik.abbruch(zug.schritte.filter { $0.art != .gedanke }.count)).font(Schrift.grotesk(14)).foregroundStyle(TafelFarbe.zweit)
                    Button("Nochmal fragen", action: erneut).buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
                    Button("Schritte") { withAnimation(Kurve.sn(0.25)) { spurOffen.toggle() } }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
                }
                .padding(.top, 22)
                if spurOffen { SpurView(zug: zug, frisch: false, anfangsOffen: true) }
            }
            if lauf == nil {
                ForEach(zug.widgets, id: \.id) { w in WidgetKarte(quelle: .ansicht(w.viewId), titel: w.titel.isEmpty ? "Ansicht" : w.titel).padding(.top, 12) }
            }
            ForEach(zug.bilder, id: \.id) { b in Label(b.alt, systemImage: "photo").font(Schrift.grotesk(12)).foregroundStyle(TafelFarbe.zweit).padding(.top, 8) }
            ForEach(zug.hinweise, id: \.id) { h in EreignisZeileView(e: h, klein: true).padding(.top, 8) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func eigene(_ text: String, pending: Bool, ts: Double?) -> some View {
        let teile = ChatAnhang.zerlege(text)
        let wartet = pending && (offline ?? (lauf?.chat.store?.isConnected == false))
        let form = UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 6, topTrailingRadius: 18, style: .continuous)
        VStack(alignment: .trailing, spacing: 6) {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(Array(teile.namen.enumerated()), id: \.offset) { _, n in SnAnhangChip(name: n) }
                if !teile.text.isEmpty || teile.namen.isEmpty {
                    Text(klar: teile.text, nummern: false)
                        .font(Schrift.grotesk(15)).foregroundStyle(Color.white).lineHeight(.exact(points: 22))
                        .textSelection(.enabled)
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .background(Color(hex: 0x142B4C).opacity(wartet ? 0 : 1), in: form)
                        .overlay { if wartet || zustand == .fehlgeschlagen { form.strokeBorder(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])) } }
                }
            }
            .frame(maxWidth: 520, alignment: .trailing)
            .erscheint(.steigt, wenn: neu)
            if zustand == .fehlgeschlagen {
                HStack(spacing: 8) {
                    Text("Nicht gesendet").foregroundStyle(TafelFarbe.koralle)
                    Button("Erneut senden", action: erneut).buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel)
                }
                .font(Schrift.grotesk(12.5))
            } else if pending, let lauf, let ts {
                TimelineView(.periodic(from: .now, by: 1)) { takt in
                    if let z = VerlaufLogik.zustand(zustand, phase: lauf.chat.lives[lauf.key]?.phase, verbunden: lauf.chat.store?.isConnected ?? true, ts: ts, jetzt: takt.date.timeIntervalSince1970 * 1000) {
                        HStack(spacing: 12) {
                            if zeigt, let zuruecknehmen, z.text.hasPrefix("in der Reihe") || z.text.hasPrefix("angekommen") {
                                if z.text.hasPrefix("in der Reihe") { Button("Vorziehen", action: vorziehen).buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel) }
                                Button("Zurücknehmen", action: zuruecknehmen).buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel)
                            }
                            SnZustandZeile(zeichen: z.zeichen, text: z.text)
                        }
                        .font(Schrift.grotesk(12.5)).onHover { zeigt = $0 }
                    }
                }
                if wartet, let zuruecknehmen { SnWartetKnoepfe(bearbeiten: bearbeiten, zuruecknehmen: zuruecknehmen) }
            } else if let ts, ts > 0 {
                Text(Formate.hhmm(ts)).font(Schrift.mono(11)).foregroundStyle(TafelFarbe.leise)
            }
            if let q = quittung { SnQuittungZeile(teile: q.teile) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("frage")
    }
}


struct SnLeseStueck: View, Equatable {
    var text: String
    var art: Inhaltsspeicher.Art
    var body: some View {
        ForEach(Array(teile(text).enumerated()), id: \.offset) { _, teil in
            switch teil {
            case .text(let t):
                let g = art == .fertig ? Inhaltsspeicher.teile(t) : Inhaltsspeicher.baue(t, art: art)
                if !g.allSatisfy(\.istLeer) { Abschnitte(teile: g, live: art != .fertig) }
            case .karte(let k): KarteAnsicht(karte: k).padding(.vertical, 6)
            case .baut: BautKarte().padding(.vertical, 6)
            }
        }
    }
}

struct SnLesetext: View {
    var text: String
    var live: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if live {
                let s = StromSchnitt.teile(text)
                ForEach(s.fest.indices, id: \.self) { i in SnLeseStueck(text: s.fest[i], art: .fest).equatable() }
                SnLeseStueck(text: s.offen, art: .offen)
            } else {
                SnLeseStueck(text: text, art: .fertig)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
enum SnStromTakt {
    private static var takte: [String: (lauf: String, takt: WortTakt)] = [:]
    static func takt(_ key: String, lauf: String) -> WortTakt {
        if let t = takte[key], t.lauf == lauf { return t.takt }
        let t = WortTakt()
        takte[key] = (lauf, t)
        return t
    }
    static func nachlauf(_ key: String, text: String) -> WortTakt? {
        guard let t = takte[key]?.takt, !t.beendet, !t.sichtbar.isEmpty, text.hasPrefix(t.sichtbar) else { return nil }
        return t
    }
}

struct SnStrom: View {
    @ObservedObject var takt: WortTakt
    var text: String
    var final = false
    var body: some View {
        SnLesetext(text: takt.sichtbar, live: true)
            .onAppear { takt.setzeText(text, final: final) }
            .onChange(of: text) { _, neu in takt.setzeText(neu, final: final) }
    }
}

struct SnNachlauf: View {
    @ObservedObject var takt: WortTakt
    var text: String
    var body: some View {
        if takt.beendet { SnLesetext(text: text, live: false) }
        else { SnLesetext(text: takt.sichtbar, live: true).onAppear { takt.setzeText(text, final: true) } }
    }
}

struct SnAntwortFlaeche: View {
    var text: String
    var sitzung: String
    @State private var ueber = false
    @State private var kopiert = false

    var body: some View {
        Group {
            if let t = SnStromTakt.nachlauf(sitzung, text: text) { SnNachlauf(takt: t, text: text) }
            else { SnLesetext(text: text, live: false) }
        }
        .overlay(alignment: .bottomTrailing) { kopierKnopf.offset(y: 30) }
        .onHover { ueber = $0 }
        .snProbeOrt("antwort")
        .accessibilityIdentifier("antwort")
    }

    private var kopierKnopf: some View {
        Button {
            let md = NSEvent.modifierFlags.contains(.option)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(md ? KopierText.markdown(text) : KopierText.text(text), forType: .string)
            kopiert = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { kopiert = false }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: kopiert ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .medium))
                Text(kopiert ? "Kopiert" : "Kopieren").font(Schrift.grotesk(11.5))
            }
            .foregroundStyle(kopiert ? TafelFarbe.gruen : TafelFarbe.leise)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(ueber || kopiert ? 1 : 0)
        .animation(Kurve.sn(0.15), value: ueber)
        .help("Kopieren (⌥ für Markdown)")
        .accessibilityIdentifier("antwort-kopieren")
    }
}


struct SnMitarbeiterLive: View {
    @ObservedObject private var chat: ChatService
    private let key: String
    var zug: Zug?
    var name: String

    init(quelle: LaufQuelle, zug: Zug?, name: String) {
        _chat = ObservedObject(wrappedValue: quelle.chat)
        key = quelle.key
        self.zug = zug
        self.name = name
    }

    final class Merker { var text = ""; var w = Werkzeugtext.Ergebnis(rest: "", schritte: [], bereinigt: false); var gefuellt = false; var zuletzt = Date(); var gezeigt = false; var satz: String?; var satzZeit = Date.distantPast }
    @State private var merker = Merker()
    @State private var spurOffen = false

    private func bereinigt(_ live: ChatLive) -> Werkzeugtext.Ergebnis {
        if merker.gefuellt, merker.text == live.text { return merker.w }
        let w = Werkzeugtext.bereinige(live.text)
        merker.text = live.text; merker.w = w; merker.gefuellt = true; merker.zuletzt = Date()
        return w
    }

    private func satz(_ neu: String?, _ nun: Date) -> String? {
        if neu != merker.satz, nun.timeIntervalSince(merker.satzZeit) >= Laufzeile.satzTakt { merker.satz = neu; merker.satzZeit = nun }
        return merker.satz
    }

    var body: some View {
        if let live = chat.lives[key] { inhalt(live) }
    }

    private func inhalt(_ live: ChatLive) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let nun = ctx.date
            let w = bereinigt(live)
            let alle = (zug?.schritte ?? []).filter { $0.art != .gedanke } + w.schritte
            let ruhigMs = nun.timeIntervalSince(merker.zuletzt) * 1000
            let sofort = alle.isEmpty && !w.rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let schreibt = merker.gezeigt || sofort || Antwortform.antwortartig(w.rest, ruhigMs: ruhigMs)
            let _ = (merker.gezeigt = schreibt && !w.rest.isEmpty)
            let z = Laufzeile.teile(name: name, phase: live.phase, taetigkeit: satz(live.activity, nun), schritte: alle.count,
                                    seit: max(0, nun.timeIntervalSince(live.startedAt)), ruhig: nun.timeIntervalSince(merker.zuletzt), letzterSchritt: alle.last?.ts)
            let verbunden = chat.store?.isConnected ?? true
            VStack(alignment: .leading, spacing: 10) {
                SnKopf(name: name, zeit: nil)
                ZStack(alignment: .topLeading) {
                    if schreibt {
                        SnStrom(takt: SnStromTakt.takt(key, lauf: live.schluessel), text: w.rest).transition(.opacity)
                    } else {
                        SnWarteZeile(satz: Self.ohneName(z.haupt, name), seit: nun.timeIntervalSince(live.startedAt), schritte: alle.count, offen: $spurOffen)
                            .transition(.opacity)
                    }
                }
                .animation(Kurve.sn(0.16), value: schreibt)
                if spurOffen, !schreibt, !alle.isEmpty, let zug { SpurView(zug: zug, frisch: false, anfangsOffen: true) }
                if z.haengt, !schreibt {
                    HStack(spacing: 8) {
                        Button("Nachfragen") { Task { _ = try? await chat.send("Wie weit bist du?", sessionKey: key) } }.buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
                        Button("Anhalten") { Task { await chat.stop() } }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
                    }
                }
                if !verbunden {
                    Text("Die Verbindung ist weg. Die Antwort erscheint, sobald sie wieder steht.").font(Schrift.grotesk(13)).foregroundStyle(TafelFarbe.leise)
                }
            }
            .task(id: z.haengt) {
                guard z.haengt else { return }
                try? await Task.sleep(for: .seconds(Laufzeile.anhaltenNach - Laufzeile.haengtNach))
                if !Task.isCancelled { await chat.stop() }
            }
        }
        .accessibilityIdentifier("arbeitszeile")
    }

    static func ohneName(_ s: String, _ name: String) -> String {
        let t = s.hasPrefix(name + " ") ? String(s.dropFirst(name.count + 1)) : s
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " …."))
    }
}

struct SnWarteZeile: View {
    var satz: String
    var seit: TimeInterval
    var schritte: Int
    @Binding var offen: Bool
    @State private var atmet = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle().fill(TafelFarbe.gruen).frame(width: 6, height: 6).opacity(atmet ? 0.9 : 0.3)
                .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: atmet)
            Text(satz).font(Schrift.grotesk(15)).foregroundStyle(TafelFarbe.zweit)
                .contentTransition(.opacity).animation(Kurve.sn(0.24), value: satz)
            if seit >= 8 { Text("· " + (seit < 60 ? "\(Int(seit)) s" : "\(Int(seit / 60)) min")).font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise) }
            if schritte > 0 {
                Button { withAnimation(Kurve.sn(0.25)) { offen.toggle() } } label: {
                    Text("· \(schritte) \(schritte == 1 ? "Schritt" : "Schritte") \(offen ? "▾" : "▸")").font(Schrift.mono(12)).foregroundStyle(TafelFarbe.leise).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 25)
        .onAppear { atmet = true }
    }
}


struct SnFrageAnhang: View {
    var frage: SenecaStand.Frage
    var markiert = false
    var tun = SnFrageTun()
    @State private var wahl: String?
    @State private var gewaehlt: (wert: String, text: String, um: Date)?
    @State private var ruecknahme = false

    private struct Wahl: Identifiable { var wert: String; var text: String; var id: String { wert } }

    private var optionen: [Wahl] {
        (frage.optionen ?? []).compactMap { o in
            guard let w = o.wert ?? o.text, w != "spaeter" else { return nil }
            return Wahl(wert: w, text: GL.ohneNummern(o.knopf ?? o.titel ?? o.text ?? w))
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            RoundedRectangle(cornerRadius: 1).fill(TafelFarbe.bernstein.opacity(markiert ? 0.95 : 0.6)).frame(width: 2)
            VStack(alignment: .leading, spacing: 10) {
                if let g = gewaehlt { quittung(g.text, g.um.timeIntervalSince1970 * 1000) }
                else if let a = frage.antwort { quittung(optionen.first { $0.wert == a.wahl }?.text ?? (a.wahl == "spaeter" ? "Später" : a.wahl), a.zeit) }
                else { offen }
            }
            .padding(.vertical, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .animation(Kurve.sn(0.22), value: gewaehlt?.wert)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("verlauf-inhalt")).minY } action: { snFrageY[frage.id] = $0 }
        .accessibilityIdentifier("frage-anhang")
    }

    @ViewBuilder private var offen: some View {
        let o = optionen
        let kurz = o.count <= 3 && !o.contains { GL.langesEtikett($0.text) }
        let empfohlen = frage.empfehlung ?? o.first?.wert
        Text("FRAGT DICH").font(Schrift.mono(10.5, .medium)).kerning(1.3).foregroundStyle(TafelFarbe.bernstein)
        let titel = frage.kurz ?? GL.ersterSatz(frage.text)
        Text(klar: titel).font(Schrift.grotesk(16, .medium)).lineHeight(.exact(points: 23)).foregroundStyle(Color.white)
            .lineLimit(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        if let w = frage.kontext?.worum ?? (frage.text.count > titel.count + 2 ? String(frage.text.dropFirst(titel.count)).trimmingCharacters(in: .whitespaces) : nil), !w.isEmpty, w != titel {
            Text(klar: w).font(Schrift.grotesk(14)).lineHeight(.exact(points: 21)).foregroundStyle(TafelFarbe.zweit).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        if !kurz {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(o.prefix(4).enumerated()), id: \.element.id) { i, w in
                    let an = (wahl ?? empfohlen) == w.wert
                    Button { wahl = w.wert } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Circle().strokeBorder(an ? TafelFarbe.himmel : Color.white.opacity(0.3), lineWidth: 1.5).frame(width: 14, height: 14)
                                .overlay { if an { Circle().fill(TafelFarbe.himmel).padding(3.5) } }.padding(.top, 3)
                            Text(w.text).font(Schrift.grotesk(14)).lineHeight(.exact(points: 20)).foregroundStyle(an ? Color.white : TafelFarbe.zweit)
                                .lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 5).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .snProbeOrt("frage-zeile-\(i)")
                }
            }
        }
        HStack(spacing: 8) {
            if let u = frage.adresse { SnOeffnenKnopf(url: u) }
            if kurz {
                ForEach(Array(o.enumerated()), id: \.element.id) { i, w in
                    Button(w.text) { waehle(w) }.buttonStyle(SnTafelKnopf(art: w.wert == empfohlen ? .voll : .rand, groesse: 13)).snProbeOrt("frage-knopf-\(i)")
                }
            } else if let w = o.first(where: { $0.wert == (wahl ?? empfohlen) }) ?? o.first {
                Button("Wählen") { waehle(w) }.buttonStyle(SnTafelKnopf(groesse: 13)).snProbeOrt("frage-waehlen")
            }
            Button("Später") { waehle(Wahl(wert: "spaeter", text: "Später")) }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
            if frage.kontext != nil || frage.bericht != nil || (frage.text.count > 140) {
                Button("Mehr") { tun.mehr(frage.id) }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
            }
        }
        .padding(.top, 2)
    }

    private func quittung(_ text: String, _ um: Double?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(TafelFarbe.gruen)
            Text(klar: GL.ohneNummern(frage.kurz ?? GL.ersterSatz(frage.text))).lineLimit(1).foregroundStyle(TafelFarbe.leise)
            Text("· " + text + (um.map { " · " + Formate.hhmm($0) } ?? "")).foregroundStyle(TafelFarbe.zweit).fixedSize()
            if ruecknahme {
                Button("Zurücknehmen") { gewaehlt = nil; ruecknahme = false; tun.zuruecknehmen(frage.id) }
                    .buttonStyle(.plain).foregroundStyle(TafelFarbe.himmel).snProbeOrt("frage-zurueck")
            }
        }
        .font(Schrift.grotesk(13.5))
        .transition(.opacity)
        .accessibilityIdentifier("frage-quittung")
    }

    private func waehle(_ w: Wahl) {
        gewaehlt = (w.wert, w.text, Date())
        ruecknahme = true
        tun.antworte(frage.id, w.wert)
        Task { try? await Task.sleep(for: .seconds(5)); withAnimation(Kurve.sn(0.2)) { ruecknahme = false } }
    }
}


struct SnNeuKnopf: View {
    var n: Int
    var tun: () -> Void
    var body: some View {
        Button(action: tun) {
            HStack(spacing: 8) {
                Text(n == 0 ? "Ans Ende" : n == 1 ? "1 neue Nachricht" : "\(n) neue Nachrichten")
                Image(systemName: "arrow.down").font(.system(size: 11, weight: .semibold))
            }
            .font(Schrift.grotesk(13.5, .medium)).foregroundStyle(TafelFarbe.aufHimmel)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(TafelFarbe.himmel))
        }
        .buttonStyle(.plain)
    }
}

struct SnTodoVorschlag: View {
    var v: SenecaStand.TodoVorschlag
    var antwort: (Bool) -> Void
    var body: some View {
        HStack(spacing: 10) {
            Text("Als To-do merken? ").foregroundColor(TafelFarbe.zweit) + Text(v.titel).foregroundColor(.white)
            Spacer(minLength: 12)
            Button("Merken") { antwort(true) }.buttonStyle(SnTafelKnopf(art: .rand, groesse: 13))
            Button("Nein") { antwort(false) }.buttonStyle(SnTafelKnopf(art: .leise, groesse: 13))
        }
        .font(Schrift.grotesk(14))
        .accessibilityIdentifier("todo-vorschlag")
    }
}
