#if DEBUG
import AppKit

@MainActor
enum SnHeuteProbe {
    static func laufe(modell: AppModell) async {
        let env = ProcessInfo.processInfo.environment
        guard let log = env["SENECA_HEUTE_NEU_ABLAUF"] else { return }
        var p: [String] = []
        func notiere(_ t: String) { p.append(t); try? (p.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8) }
        func ok(_ was: String, _ b: Bool) { notiere((b ? "OK      " : "FEHLER  ") + was) }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        NSApp.setActivationPolicy(.accessory)
        for _ in 0..<120 { if modell.store.stand != nil, modell.hauptfenster?.contentView != nil { break }; await warte(500) }
        guard let f = modell.hauptfenster, let host = f.contentView, modell.store.stand != nil else { return notiere("FEHLER  kein Fenster oder kein Stand") }
        let mass = (env["SENECA_HEUTE_GROESSE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        f.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        if mass.count == 2 { f.setContentSize(NSSize(width: mass[0], height: mass[1])) }
        f.makeKeyAndOrderFront(nil)
        let ordner = (log as NSString).deletingLastPathComponent
        let tag = env["SENECA_HEUTE_NAME"] ?? "heute"
        func bild(_ name: String) {
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(tag)-\(name).png"))
        }
        func punkt(_ id: String) -> CGPoint? { snProbeOrte[id].map { CGPoint(x: $0.midX, y: $0.midY) } }
        func taste(_ zeichen: String, _ code: UInt16) async {
            for art in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: art, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, characters: zeichen, charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code) { f.sendEvent(e) }
            }
            await warte(40)
        }
        func feld(_ v: NSView) -> NSTextField? { (v as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? v.subviews.lazy.compactMap(feld).first }
        modell.gehe(Route.heute)
        await warte(3000)
        let h = host.bounds.height
        ok(String(format: "Fenster %.0f×%.0f: Tageskalender von %.0f bis %.0f, ganz sichtbar ohne Rollen", host.bounds.width, h, SnHeuteMass.kalender.minY, SnHeuteMass.kalender.maxY), SnHeuteMass.kalender.height > 0 && SnHeuteMass.kalender.minY >= 0 && SnHeuteMass.kalender.maxY <= h - 84)
        bild("a")
        if env["SENECA_HEUTE_NUR_BILD"] != nil { return }
        let titel = "Probe Heute Mac"
        if let tf = feld(host) {
            let m = tf.convert(NSPoint(x: tf.bounds.midX, y: tf.bounds.midY), to: nil)
            await SnBedienProbe.klick(host, CGPoint(x: m.x, y: h - m.y))
            for z in titel.map(String.init) + ["\r"] { await taste(z, z == "\r" ? 36 : 0) }
            for _ in 0..<40 where !(modell.store.stand?.todos ?? []).contains(where: { $0.titel == titel }) { await warte(250) }
            let neu = (modell.store.stand?.todos ?? []).first { $0.titel == titel }
            ok("Notizfeld: Klick, „\(titel)“ getippt, Enter legt das To-do an (in der Liste: \(neu != nil)), Feld danach leer: „\(feld(host)?.stringValue ?? "?")“", neu != nil && feld(host)?.stringValue == "")
            bild("todo-angelegt")
            if let neu {
                modell.store.todo("loeschen", neu.id)
                for _ in 0..<40 where (modell.store.stand?.todos ?? []).contains(where: { $0.id == neu.id }) { await warte(250) }
                ok("Probe-To-do wieder gelöscht", !(modell.store.stand?.todos ?? []).contains { $0.id == neu.id })
            }
        } else { ok("Notizfeld gefunden", false) }
        if let q = punkt("heute-zum-stand") { await SnBedienProbe.klick(host, q) }
        ok("Klick auf die Zeile zur Stand-Übersicht: Seite \(modell.route.seite.rawValue)", modell.route.seite == .stand)
        bild("stand")
        modell.gehe(Route.heute)
        await warte(1500)
        if let q = punkt("heute-entscheiden") { await SnBedienProbe.klick(host, q) }
        ok("Klick auf Entscheiden: Seite \(modell.route.seite.rawValue)", modell.route.seite == .entscheidungen)
        await warte(800)
        bild("entscheiden")
        await taste("\u{1B}", 53)
        await warte(800)
        ok("Esc führt zurück zu Heute: Seite \(modell.route.seite.rawValue)", modell.route.seite == .heute)
        let jetzt = modell.store.stand?.jetzt ?? 0
        if let m = SnTageskalender.heute(modell.store.stand!, jetzt).first(where: SnTageskalender.istMeeting), let q = punkt("heute-meeting-\(m.uid)") {
            await SnBedienProbe.klick(host, q)
            await warte(800)
            ok("Klick auf Meeting „\(m.titel)“ öffnet das Meeting-Blatt: \(modell.meetingTermin == m.uid)", modell.meetingTermin == m.uid)
            bild("meeting")
            await taste("\u{1B}", 53)
            await warte(800)
            ok("Esc schließt das Meeting-Blatt", modell.meetingTermin == nil)
        } else { notiere("HINWEIS  heute steht kein Meeting im echten Kalender, Meeting-Blatt nicht anklickbar") }
    }
}
#endif
