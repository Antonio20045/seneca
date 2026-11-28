import AppKit
import SwiftUI

struct SnChatBild: View {
    var stand: SenecaStand
    @State var agent: String
    var frageId: String?
    var strom: String?
    @StateObject private var store = SenecaStore()
    @State private var eingabe = ""
    @State private var gesendet = 0

    init(stand: SenecaStand, agent: String, frageId: String?, strom: String?) {
        self.stand = stand
        _agent = State(initialValue: agent)
        self.frageId = frageId
        self.strom = strom
    }

    private var key: String { "agent:\(agent):main" }

    var body: some View {
        SnChatBildInhalt(stand: stand, agent: agent, frage: SnChatSeite.mehrFrage(stand, agent: agent, id: frageId), chat: store.chat, verlauf: store.chat.speicher,
                         eingabe: $eingabe, gesendet: gesendet,
                         waehle: { id in agent = id; store.chat.speicher.oeffne("agent:\(id):main"); SnChatProbe.notiz.append("gewechselt zu \(id)") },
                         senden: { t in eingabe = ""; gesendet += 1; SnChatProbe.gesendet(t) })
            .task { await spiele() }
    }

    private func spiele() async {
        guard let pfad = strom, let d = try? Data(contentsOf: URL(fileURLWithPath: pfad)),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { store.chat.speicher.oeffne(key); return }
        store.isConnected = true
        ChatPartner.agentNamen = Dictionary((stand.team ?? []).compactMap { m in m.id.map { ($0, m.name) } }, uniquingKeysWith: { a, _ in a })
        store.chat.speicher.ersetze(key, zeilen: j["vorher"] as? [[String: Any]] ?? [])
        store.chat.speicher.oeffne(key)
        guard let frage = j["frage"] as? String else { return }
        let e = (j["ereignisse"] as? [[String: Any]] ?? []).map { ($0["ms"] as? Double ?? 0, $0["event"] as? String ?? "chat", $0["payload"] as? [String: Any] ?? [:]) }
        #if DEBUG
        if let log = ProcessInfo.processInfo.environment["SENECA_CHAT_ABLAUF"] {
            let k = key
            SnChatProbe.senden = { text in Task { await store.chat.spieleWieder(text, sitzung: k, ereignisse: e) } }
            await SnChatProbe.ablauf(store.chat, key: k, log: log)
            return
        }
        try? await Task.sleep(for: .milliseconds(Int((j["start_ms"] as? Double) ?? 1500)))
        await store.chat.spieleWieder(frage, sitzung: key, ereignisse: e)
        #endif
    }
}

@MainActor
enum SnChatProbe {
    static var notiz: [String] = []
    static var senden: (String) -> Void = { _ in }
    static var gesendetUm: CFAbsoluteTime?
    static func gesendet(_ t: String) { gesendetUm = CFAbsoluteTimeGetCurrent(); notiz.append("Enter: „\(t)“ gesendet"); senden(t) }

    #if DEBUG
    static func ablauf(_ chat: ChatService, key: String, log: String) async {
        var p: [String] = []
        func ok(_ was: String, _ b: Bool) { p.append((b ? "OK      " : "FEHLER  ") + was); try? (p.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8) }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        NSApp.setActivationPolicy(.accessory)
        await warte(2500)
        guard let f = NSApp.windows.first(where: { $0.contentView is NSHostingView<AnyView> || $0.contentView != nil }), let host = f.contentView else { return }
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        f.makeKeyAndOrderFront(nil)
        await warte(300)
        func ruhe() async { for _ in 0..<6 { await warte(16); host.layoutSubtreeIfNeeded(); CATransaction.flush() } }
        func alle<T: NSView>(_ v: NSView, _ t: T.Type) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { alle($0, t) } }
        func flaeche() -> NSScrollView? { alle(host, NSScrollView.self).filter { $0.documentView is NSView && $0.frame.width > 400 }.max { $0.frame.height < $1.frame.height } }
        func y() -> CGFloat { flaeche()?.contentView.bounds.minY ?? -1 }
        func unten() -> CGFloat { guard let s = flaeche() else { return 0 }; return max(0, (s.documentView?.frame.height ?? 0) - s.contentView.bounds.height) }
        func punkt(_ id: String) -> CGPoint? { snProbeOrte[id].map { CGPoint(x: $0.midX, y: $0.midY) } }
        func ereignis(_ art: NSEvent.EventType, _ oben: CGPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: art, location: NSPoint(x: oben.x, y: host.bounds.height - oben.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: f.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: art == .leftMouseUp ? 0 : 1)
        }
        func zug(_ wege: [CGPoint]) async {
            guard let a = wege.first, let b = wege.last, let runter = ereignis(.leftMouseDown, a) else { return }
            for w in wege.dropFirst() { if let e = ereignis(.leftMouseDragged, w) { NSApp.postEvent(e, atStart: false) } }
            if let hoch = ereignis(.leftMouseUp, b) { NSApp.postEvent(hoch, atStart: false) }
            f.sendEvent(runter)
            await ruhe()
        }
        func klick(_ oben: CGPoint) async { await zug([oben]) }
        func sichtbar(_ id: String) -> CGPoint? { guard let q = punkt(id), q.y > 100, q.y < host.bounds.height - 140 else { return nil }; return q }
        func rad(_ dy: Int32, _ schritte: Int) async {
            let mitte = CGPoint(x: 800, y: 480)
            for i in 0...schritte + 1 {
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: i == 0 || i == schritte + 1 ? 0 : dy, wheel2: 0, wheel3: 0) else { continue }
                cg.location = CGPoint(x: f.frame.minX + mitte.x, y: (NSScreen.screens.first?.frame.height ?? 0) - f.frame.maxY + mitte.y)
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : (i == schritte + 1 ? 4 : 2))
                cg.setIntegerValueField(CGEventField(rawValue: 91)!, value: Int64(f.windowNumber))
                cg.setIntegerValueField(CGEventField(rawValue: 92)!, value: Int64(f.windowNumber))
                cg.setIntegerValueField(CGEventField(rawValue: 51)!, value: Int64(f.windowNumber))
                if let e = NSEvent(cgEvent: cg) { if let sv = flaeche() { sv.scrollWheel(with: e) } }
                await warte(16)
            }
            await ruhe()
        }
        func bild(_ name: String) {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: (log as NSString).deletingLastPathComponent + "/\(name).png"))
        }

        bild("1-start")
        let start = y()
        ok(String(format: "Start am Ende: y=%.0f von %.0f", start, unten()), abs(start - unten()) < 4)
        var n = 0
        while y() > 0, n < 40 { await rad(240, 6); n += 1 }
        ok("Mausrad nach oben (echte Rad-Ereignisse): ganz oben nach \(n) Wischern, y=\(Int(y()))", y() <= 1)
        bild("2-oben")
        if let a = punkt("ans-ende") { await klick(a); await warte(700) }
        ok(String(format: "Klick auf „Ans Ende“: y=%.0f, Ende=%.0f", y(), unten()), abs(y() - unten()) < 4)
        n = 0
        while y() > 0, n < 3 { await rad(240, 6); n += 1 }
        n = 0
        while y() < unten() - 2, n < 40 { await rad(-240, 6); n += 1 }
        ok("Mausrad nach unten: wieder am Ende nach \(n) Wischern", abs(y() - unten()) < 4)

        var antwort: (String, String)?
        SnChatProbe.antwortet = { antwort = ($0, $1) }
        if let z = sichtbar("frage-zeile-1"), sichtbar("frage-waehlen") != nil { await klick(z); await warte(200) }
        let ziel = sichtbar("frage-waehlen") ?? snProbeOrte.keys.sorted().filter { $0.hasPrefix("frage-knopf") }.lazy.compactMap { sichtbar($0) }.first
        notiz.append("Frage-Knopf bei \(ziel.map { "\(Int($0.x)),\(Int($0.y))" } ?? "nicht sichtbar")")
        if let k = ziel { await klick(k) }
        await warte(400)
        ok("Frage per Klick beantwortet: \(antwort.map { "\($0.0) → \($0.1)" } ?? "keine Antwort angekommen")", antwort != nil)
        bild("3-frage-beantwortet")
        if let z = punkt("frage-zurueck") { await klick(z); await warte(300) }
        ok("„Zurücknehmen“ geklickt: \(SnChatProbe.zurueck.joined(separator: ","))", !SnChatProbe.zurueck.isEmpty)

        let feld = alle(host, NSTextView.self).first { $0.isEditable }
        if let feld {
            let r = feld.convert(feld.bounds, to: nil)
            await klick(CGPoint(x: r.midX, y: host.bounds.height - r.midY))
            ok("Klick ins Eingabefeld gibt den Fokus", f.firstResponder === feld)
            for z in "Wie weit ist Staging?" {
                for art in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: art, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil,
                                                characters: String(z), charactersIgnoringModifiers: String(z), isARepeat: false, keyCode: 0) { NSApp.sendEvent(e) }
                }
                await warte(12)
            }
            ok("Getippt (Tasten-Ereignisse): „\(feld.string)“", feld.string == "Wie weit ist Staging?")
        } else { ok("Eingabefeld gefunden", false) }
        let vorher = chat.speicher.bloecke.count
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil,
                                    characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { NSApp.sendEvent(e) }
        var eigene: Double?, zeile: Double?, zeichen: Double?
        let t0 = gesendetUm ?? CFAbsoluteTimeGetCurrent()
        while zeichen == nil, CFAbsoluteTimeGetCurrent() - t0 < 30 {
            host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
            if eigene == nil, chat.speicher.bloecke.count > vorher { eigene = ms }
            if zeile == nil, chat.lives[key] != nil { zeile = ms }
            if zeichen == nil, !(chat.lives[key]?.text ?? "").isEmpty { zeichen = ms }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(2))
        }
        ok(String(format: "Enter bis eigene Nachricht im Bild: %.0f ms (Ziel unter 50)", eigene ?? -1), (eigene ?? 999) < 50)
        ok(String(format: "Enter bis Arbeitszeile: %.0f ms, bis erstes Antwortzeichen: %.0f ms (Probe-Strom)", zeile ?? -1, zeichen ?? -1), zeile != nil)
        await warte(900)
        bild("4-stroemt")
        await rad(240, 4)
        let hoch = y()
        await warte(1500)
        ok(String(format: "Beim Strömen hochgerollt: Verlauf bleibt stehen (y %.0f → %.0f), „Ans Ende“ da: %@", hoch, y(), punkt("ans-ende") != nil ? "ja" : "nein"), abs(y() - hoch) < 4)
        bild("5-hochgerollt")
        if let a = punkt("ans-ende") { await klick(a) }
        var w = 0
        while chat.lives[key] != nil, w < 400 { await warte(100); w += 1 }
        await warte(2500)
        ok(String(format: "Antwort fertig, Verlauf folgt bis ans Ende: y=%.0f Ende=%.0f", y(), unten()), abs(y() - unten()) < 4)
        bild("6-fertig")

        var link: URL?
        SenecaLinkOeffnen.probe = { link = $0 }
        let texte = alle(host, NSTextView.self).filter { !$0.isEditable && ($0.textStorage?.length ?? 0) > 0 }
        var linkOrt: (NSTextView, NSRange)?
        for t in texte.reversed() {
            t.textStorage?.enumerateAttribute(.link, in: NSRange(location: 0, length: t.textStorage?.length ?? 0)) { v, r, stop in if v != nil, linkOrt == nil { linkOrt = (t, r); stop.pointee = true } }
            if linkOrt != nil { break }
        }
        if let (t, r) = linkOrt, let lm = t.layoutManager, let tc = t.textContainer {
            let g = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            let rect = t.convert(lm.boundingRect(forGlyphRange: g, in: tc), to: nil)
            await klick(CGPoint(x: rect.minX + 6, y: host.bounds.height - rect.midY))
            ok("Klick auf Link „\(t.textStorage?.attributedSubstring(from: r).string ?? "")“ öffnet \(link?.absoluteString ?? "nichts")", link != nil)
        } else { ok("Link in der Antwort gefunden", false) }
        SenecaLinkOeffnen.probe = nil

        if let t = texte.last {
            let r = t.convert(t.bounds, to: nil)
            let a = CGPoint(x: r.minX + 2, y: host.bounds.height - r.maxY + 8), b = CGPoint(x: r.minX + 380, y: host.bounds.height - r.maxY + 50)
            let alt = NSPasteboard.general.string(forType: .string)
            await zug((0...8).map { i in CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 8, y: a.y + (b.y - a.y) * CGFloat(i) / 8) })
            let markiert = t.selectedRange().length
            NSApp.sendAction(#selector(NSText.copy(_:)), to: t, from: nil)
            let kopiert = NSPasteboard.general.string(forType: .string) ?? ""
            ok("Text mit der Maus markiert (\(markiert) Zeichen) und kopiert: „\(kopiert.prefix(60))…“", markiert > 10 && kopiert.count > 10)
            NSPasteboard.general.clearContents()
            if let alt { NSPasteboard.general.setString(alt, forType: .string) }
            bild("7-markiert")
        }

        if let t = punkt("team-engineer") ?? snProbeOrte.first(where: { $0.key.hasPrefix("team-") && !$0.key.hasSuffix("produkt") && !$0.key.hasSuffix("seneca") }).map({ CGPoint(x: $0.value.midX, y: $0.value.midY) }) {
            await klick(t); await warte(500)
            ok("Klick auf einen Namen links wechselt den Mitarbeiter: \(notiz.last ?? "-") · Sitzung \(chat.speicher.sitzung)", notiz.last?.hasPrefix("gewechselt") == true)
            bild("8-gewechselt")
        } else { ok("Name links gefunden", false) }
        try? ((p + ["", "Ablauf:"] + notiz).joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
        exit(0)
    }
    #endif
    static var antwortet: (String, String) -> Void = { _, _ in }
    static var zurueck: [String] = []
}

private struct SnChatBildInhalt: View {
    var stand: SenecaStand
    var agent: String
    var frage: SenecaStand.Frage?
    @ObservedObject var chat: ChatService
    @ObservedObject var verlauf: ChatSpeicher
    @Binding var eingabe: String
    var gesendet: Int
    var waehle: (String) -> Void
    var senden: (String) -> Void

    var body: some View {
        GeometryReader { g in
            let seneca = agent == Hauptagent.id
            let (links, breite, rand) = SnChatSeite.spalte(g.size.width, seneca: seneca, frage: frage != nil)
            let name = stand.team?.first { $0.id == agent }?.name ?? "Seneca"
            let lauf = chat.lives[verlauf.sitzung].map { var k = $0; k.text = ""; k.activity = nil; return k }
            ZStack(alignment: .topLeading) {
                SnGespraechLeiste(stand: stand, aktiv: agent, waehle: waehle, neu: {}, fragt: frage)
                    .padding(.leading, 40).padding(.top, 108).padding(.bottom, 40).frame(height: g.size.height, alignment: .top)
                SnVerlauf(verlauf: verlauf, chat: chat, lauf: lauf, name: name, gesendet: gesendet, stand: stand, agent: agent,
                          fragen: SnChatSeite.fragen(stand, name: name), markiert: frage?.id,
                          tun: SnFrageTun(antworte: { SnChatProbe.antwortet($0, $1) }, zuruecknehmen: { SnChatProbe.zurueck.append($0) }))
                    .equatable()
                    .frame(width: breite).padding(.leading, links).padding(.top, 92).padding(.bottom, SnDock.freiraum).frame(height: g.size.height)
                if rand > 0 { SnGespraechRand(stand: stand, agent: agent, frage: frage, zuProjekten: {}).padding(.leading, g.size.width - 40 - rand).padding(.top, 108) }
                HStack(spacing: 14) {
                    SnAnZeile(name: name, seneca: seneca)
                    SnMehrzeilenFeld(text: $eingabe, maxZeilen: 8, fokusAnfrage: 0, senden: { senden(eingabe) }, escape: {}, einfuegenAnhang: { _ in false })
                        .overlay(alignment: .topLeading) { if eingabe.isEmpty { SnAnZeile.platzhalter(seneca: seneca).allowsHitTesting(false) } }
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .medium)).foregroundStyle(eingabe.isEmpty ? Color.white : TafelFarbe.aufHimmel)
                        .frame(width: 34, height: 34).background(Circle().fill(eingabe.isEmpty ? Color.white.opacity(0.12) : TafelFarbe.himmel))
                }
                .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 14).frame(width: breite)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.09)))
                .padding(.leading, links).padding(.top, g.size.height - 40 - 62)
            }
        }
    }
}
