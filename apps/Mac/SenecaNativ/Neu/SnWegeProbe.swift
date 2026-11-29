#if DEBUG
import AppKit

@MainActor
enum SnWegeProbe {
    static func laufe(modell: AppModell) async {
        let env = ProcessInfo.processInfo.environment
        guard let log = env["SENECA_WEGE_ABLAUF"] else { return }
        var p: [String] = []
        func notiere(_ t: String) { p.append(t); try? (p.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8) }
        func ok(_ was: String, _ b: Bool) { notiere((b ? "OK      " : "FEHLER  ") + was) }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        NSApp.setActivationPolicy(.accessory)
        for _ in 0..<120 { if modell.store.stand != nil, modell.hauptfenster?.contentView != nil { break }; await warte(500) }
        guard let f = modell.hauptfenster, let host = f.contentView, let s = modell.store.stand else { return notiere("FEHLER  kein Fenster oder kein Stand") }
        let mass = (env["SENECA_WEGE_GROESSE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        if mass.count == 2 { f.setContentSize(NSSize(width: mass[0], height: mass[1])) }
        f.makeKeyAndOrderFront(nil)
        await warte(2500)
        let ordner = (log as NSString).deletingLastPathComponent
        let tag = env["SENECA_WEGE_NAME"] ?? "w"
        var nr = 0
        func bild(_ name: String) {
            nr += 1
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(tag)-\(String(format: "%02d", nr))-\(name).png"))
        }
        func punkt(_ id: String) -> CGPoint? { snProbeOrte[id].map { CGPoint(x: $0.midX, y: $0.midY) } }
        func klicke(_ id: String) async -> Bool {
            guard let q = punkt(id) else { return false }
            await SnBedienProbe.klick(host, q)
            await warte(600)
            return true
        }
        func esc() async {
            for art in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: art, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53) { f.sendEvent(e) }
            }
            await warte(600)
        }
        func zurueck() async { modell.geheZurueck(f); await warte(700) }
        func rolle(_ v: NSView) -> NSScrollView? { (v as? NSScrollView).flatMap { $0.documentView.map { $0.frame.height > host.bounds.height - 100 } == true ? $0 : nil } ?? v.subviews.lazy.compactMap(rolle).first }
        func rolleBis(_ y: CGFloat) async {
            guard let sv = rolle(host) else { return notiere("HINWEIS  nichts zum Rollen") }
            let c = sv.contentView
            c.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(c)
            await warte(500)
        }
        let fragen = SnEntscheidenLogik.sortiert(s.offeneFragen)
        notiere("DATEN \(fragen.count) offene Fragen, \(s.blaetter?.count ?? 0) Blätter, Gegenüber \(modell.gegenueber.name)")
        for q in fragen { notiere("FRAGE \(q.id) | \(q.von ?? "") | \(q.text)") }

        modell.gehe(Route.heute)
        await warte(2500)
        bild("heute")
        let heuteFragen = Array(fragen.prefix(3))
        for fr in heuteFragen {
            guard await klicke("heute-frage-\(fr.id)") else { ok("Heute: Zeile für „\(fr.text.prefix(40))“ gefunden", false); continue }
            ok("Heute: Klick auf „\(fr.text.prefix(48))“ öffnet genau diese Frage (Route \(modell.route.id ?? "–"), zeigt \(SnEntscheidenSpur.aktuell.prefix(8)))", modell.route.seite == .entscheidungen && modell.route.id == fr.id && SnEntscheidenSpur.aktuell.hasPrefix(fr.id))
            bild("heute-zu-frage")
            await esc()
            ok("Esc führt zurück zu Heute (Seite \(modell.route.seite.rawValue))", modell.route.seite == .heute)
        }
        if let ersteWeitere = fragen.dropFirst().first {
            modell.gehe(Route(.entscheidungen, id: fragen[0].id))
            await warte(1200)
            let vorher = SnEntscheidenSpur.aktuell
            await rolleBis(600)
            if await klicke("entscheiden-weitere-0") {
                ok("Entscheiden: Klick auf die erste Zeile unter „Noch \(fragen.count - 1) Fragen“ wechselt zu dieser Frage (\(SnEntscheidenSpur.aktuell.prefix(8)) statt \(vorher.prefix(8)))", SnEntscheidenSpur.aktuell != vorher && SnEntscheidenSpur.aktuell.hasPrefix(ersteWeitere.id))
            } else { ok("Entscheiden: Liste weiterer Fragen gefunden", false) }
            bild("entscheiden-weitere")
            await esc()
        }

        modell.oeffneChat(key: "agent:produkt:main", agentId: "produkt")
        await warte(1500)
        bild("chat-produkt")
        let pf = fragen.first { $0.von == "Produkt" } ?? fragen[0]
        modell.gehe(Route(.entscheidungen, id: pf.id))
        await warte(1200)
        ok("Aus dem Chat mit Produkt: Zurück-Name „\(modell.zurueckName)“ (erwartet Produkt), Frage \(SnEntscheidenSpur.aktuell.prefix(8))", modell.zurueckName == "Produkt" && SnEntscheidenSpur.aktuell.hasPrefix(pf.id))
        bild("entscheiden-aus-chat")
        await esc()
        ok("Esc bringt zurück in den Chat mit Produkt (Seite \(modell.route.seite.rawValue), Gegenüber \(modell.gegenueber.ziel?.agentId ?? "–"))", modell.route.seite == .chat && modell.gegenueber.ziel?.agentId == "produkt")
        modell.zeigeGespraechSeite()
        await warte(1200)
        ok("Chat schließen führt zurück (Seite \(modell.route.seite.rawValue)); Eingabefeld heißt „Schreib \(modell.gegenueber.name) …“", modell.route.seite == .heute && modell.gegenueber.name == "Produkt")
        bild("heute-feld-produkt")

        if let b = s.blaetter?.first(where: { bl in fragen.contains { $0.id == bl.frage } }), let bf = b.frage {
            modell.blattId = b.id
            await warte(1500)
            bild("blatt")
            if await klicke("blatt-frage") {
                await warte(600)
                ok("Auftragsblatt „\(b.titel.prefix(40))“: „Frage beantworten →“ öffnet die Frage dieses Auftrags (\(SnEntscheidenSpur.aktuell.prefix(8)), erwartet \(bf.prefix(8)))", modell.route.seite == .entscheidungen && modell.blattId == nil && SnEntscheidenSpur.aktuell.hasPrefix(bf))
                bild("blatt-zu-frage")
                await esc()
                ok("Esc führt zurück zu Heute (Seite \(modell.route.seite.rawValue))", modell.route.seite == .heute)
            } else { ok("Knopf „Frage beantworten →“ gefunden", false) }
        } else { notiere("HINWEIS  kein Blatt mit offener Frage") }

        if await klicke("heute-zum-stand") {
            ok("Heute → Stand (Seite \(modell.route.seite.rawValue))", modell.route.seite == .stand)
            bild("stand")
            if await klicke("stand-antworten") {
                let erste = SnStandLogik.zeilen(s).first { $0.art == .dich }?.frage ?? "–"
                ok("Stand: „Antworten →“ öffnet genau die Frage der Zeile (\(SnEntscheidenSpur.aktuell.prefix(8)), erwartet \(erste.prefix(8)))", modell.route.seite == .entscheidungen && SnEntscheidenSpur.aktuell.hasPrefix(erste))
                ok("Zurück-Name auf Entscheiden: „← \(modell.zurueckName)“ (erwartet Stand)", modell.zurueckName == "Stand")
                await esc()
                ok("Esc führt zurück in die Stand-Übersicht (Seite \(modell.route.seite.rawValue))", modell.route.seite == .stand)
            } else { ok("„Antworten →“ in der Stand-Übersicht gefunden", false) }
            await rolleBis(400)
            bild("stand-gerollt")
            await zurueck()
            ok("Zurück aus der Stand-Übersicht (Seite \(modell.route.seite.rawValue))", modell.route.seite == .heute)
        }

        modell.gehe(Route.heute)
        await warte(800)
        await rolleBis(300)
        bild("heute-gerollt")
        for (name, seite) in [("projekte", Seite.projekte), ("kalender", .kalender), ("statistik", .statistik)] {
            modell.gehe(Route(seite))
            await warte(1500)
            bild(name)
            await rolleBis(300)
            bild("\(name)-gerollt")
        }
        modell.gehe(Route(.entscheidungen, id: fragen[0].id))
        await warte(1200)
        await rolleBis(300)
        bild("entscheiden-gerollt")
        exit(0)
    }
}
#endif
