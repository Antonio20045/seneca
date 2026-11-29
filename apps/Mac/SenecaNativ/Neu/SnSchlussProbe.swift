#if DEBUG
import AppKit

@MainActor
enum SnSchlussProbe {
    static func laufe(modell: AppModell) async {
        let env = ProcessInfo.processInfo.environment
        guard let ordner = env["SENECA_SCHLUSS"] else { return }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        NSApp.setActivationPolicy(.accessory)
        for _ in 0..<120 { if modell.store.stand != nil, modell.hauptfenster?.contentView != nil { break }; await warte(500) }
        guard let f = modell.hauptfenster, let host = f.contentView, let s = modell.store.stand else {
            try? "kein Fenster oder Stand: \(modell.zustand) Stand \(modell.store.stand != nil)\n".write(toFile: "\(ordner)/\(env["SENECA_WEGE_NAME"] ?? "s")-log.txt", atomically: true, encoding: .utf8); return
        }
        let mass = (env["SENECA_WEGE_GROESSE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        if mass.count == 2 { f.setContentSize(NSSize(width: mass[0], height: mass[1])) }
        f.makeKeyAndOrderFront(nil)
        await warte(2500)
        let tag = env["SENECA_WEGE_NAME"] ?? "s"
        var nr = 0
        var log: [String] = []
        func bild(_ name: String) {
            nr += 1
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(tag)-\(String(format: "%02d", nr))-\(name).png"))
        }
        func notiere(_ t: String) { log.append(t); try? (log.joined(separator: "\n") + "\n").write(toFile: "\(ordner)/\(tag)-log.txt", atomically: true, encoding: .utf8) }
        func druecke(_ oben: CGPoint) async {
            let ort = NSPoint(x: oben.x, y: host.bounds.height - oben.y)
            for (art, ms) in [(NSEvent.EventType.leftMouseDown, 60), (.leftMouseDragged, 60), (.leftMouseUp, 300)] {
                if let e = NSEvent.mouseEvent(with: art, location: ort, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { f.sendEvent(e) }
                await warte(ms)
            }
        }
        func klicke(_ id: String) async -> Bool {
            guard let r = snProbeOrte[id] else { return false }
            await druecke(CGPoint(x: r.midX, y: r.midY))
            return true
        }
        func rolle(_ v: NSView) -> NSScrollView? { (v as? NSScrollView).flatMap { $0.documentView.map { $0.frame.height > host.bounds.height - 100 } == true ? $0 : nil } ?? v.subviews.lazy.compactMap(rolle).first }
        func rolleBis(_ y: CGFloat) async {
            guard let sv = rolle(host) else { return }
            sv.contentView.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(sv.contentView)
            await warte(500)
        }
        let z = SnKalZustand.gemeinsam
        let seiten = (env["SENECA_SCHLUSS_SEITEN"] ?? "projekte,kalender,statistik,chat").split(separator: ",").map(String.init)
        for name in seiten {
            switch name {
            case "projekte", "statistik", "chat":
                modell.gehe(Route(Seite(rawValue: name) ?? .heute)); await warte(2500); bild(name)
                await rolleBis(10_000); bild("\(name)-unten"); await rolleBis(0)
            case "team":
                modell.gehe(Route(.chat)); await warte(2000)
                for id in ["engineer", "trainer"] {
                    if let r = snProbeOrte["team-\(id)"] { await SnBedienProbe.klick(host, CGPoint(x: r.midX, y: r.midY)); await warte(2500); bild("team-\(id)"); await rolleBis(10_000); bild("team-\(id)-unten"); await rolleBis(0) } else { notiere("FEHLER kein Eintrag team-\(id)") }
                }
            case "kalender":
                modell.gehe(Route(.kalender)); await warte(2500)
                z.woche = nil; z.ansicht = .woche; await warte(600); bild("woche-diese")
                z.woche = s.wochenplan.map { KalenderLogik.wocheVon($0, jetzt: s.jetzt) + 1 }; await warte(600); bild("woche-naechste")
                if let r = snProbeOrte["kal-block-training-2026-12-01-fuss"] {
                    await druecke(CGPoint(x: r.midX, y: r.maxY + 150))
                    notiere("Klick auf leere Fläche: Entwurf \(z.entwurf != nil)"); z.entwurf = nil
                }
                let ids = s.wochenplan?.tage.flatMap(\.bloecke).filter { $0.titel.hasPrefix("Training: Fu") }.map(\.id) ?? []
                if let id = ids.first, await klicke("kal-block-\(id)") {
                    notiere("Klick auf \(id) bei \(snProbeOrte["kal-block-\(id)"].map { "\($0)" } ?? "?") im Fenster \(host.bounds): Auswahl \(z.auswahl ?? "nichts")"); if z.auswahl == nil { z.auswahl = id }; await warte(500); bild("woche-termin-offen")
                    z.loesche?(); await warte(600)
                    notiere("Löschen: ausgeblendet \(z.geloescht.contains(id)), Auswahl \(z.auswahl ?? "nichts")"); bild("woche-termin-geloescht")
                } else { notiere("FEHLER kein Block gefunden zum Klicken") }
                z.ansicht = .tag; await warte(600); bild("tag")
                z.ansicht = .monat; await warte(600); bild("monat")
                z.ansicht = .woche; z.woche = nil
            default: break
            }
        }
        exit(0)
    }
}
#endif
