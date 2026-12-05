#if DEBUG
import SwiftUI
import AppKit

@MainActor
final class SnProbeQuelle: SeiteQuelle {
    var verbunden = true
    var offline = false
    var haengt = false
    var getan: [String] = []
    var echt: String?
    var gesehen: [String] = []
    let modell: AppModell
    var auftraege: [[String: Any]] = [
        ["id": "a1", "titel": "Register umbauen", "wer": "Engineering", "zustand": "fertig", "fortschritt": 100],
        ["id": "a2", "titel": "Pforte lesen", "wer": "Engineering", "zustand": "fertig", "fortschritt": 100],
        ["id": "a3", "titel": "Seiten-Host bauen", "wer": "Engineering", "zustand": "laeuft", "fortschritt": 60],
        ["id": "a4", "titel": "Probe am Server", "wer": "Produkt", "zustand": "haelt", "fortschritt": 30, "frage": "Soll die Probe vorher den Test auf dem Telefon abwarten?", "frage_id": "f1"],
        ["id": "a5", "titel": "Zeichner zurückbauen", "wer": "Produkt", "zustand": "naechstes", "fortschritt": 0],
    ]

    init(modell: AppModell) { self.modell = modell }

    func lese(weg: String, filter: [String: Any], seite: String?) async throws -> [String: Any] {
        if offline { throw SenecaError.offline }
        if let echt {
            gesehen.append("\(weg):\(seite ?? "ohne")")
            let datei = "\(echt)/\(weg)" + ((filter["name"] as? String).map { "-" + $0 } ?? "") + ".json"
            guard let d = FileManager.default.contents(atPath: datei), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw SenecaError.message("Keine Probe-Daten für \(weg)") }
            return o
        }
        let jetzt = Date().timeIntervalSince1970 * 1000
        switch weg {
        case "auftraege": return ["daten": ["auftraege": auftraege], "frisch": jetzt, "alt_s": 0]
        case "kennzahlen":
            let tag = { (v: Int) in ISO8601DateFormatter().string(from: Date().addingTimeInterval(Double(-v) * 86400)).prefix(10).description }
            let km: [Double] = [0, 6.2, 0, 4.1, 0, 3.9, 0], h: [Double] = [6.8, 7.4, 7.1, 6.2, 7.9, 7.3, 7.6]
            return ["daten": ["km": 14.2, "ziel": 30, "kraft": 2, "schlaf": 7.2,
                              "tage": (0..<7).map { ["tag": tag(6 - $0), "km": km[$0]] }, "schlafTage": (0..<7).map { ["tag": tag(6 - $0), "h": h[$0]] }],
                    "frisch": jetzt - (haengt ? 7_200_000 : 40_000), "alt_s": haengt ? 7200 : 40]
        default: throw SenecaError.message("Unbekannter Leseweg")
        }
    }

    func tue(art: String, ziel: String?, wert: [String: Any]?, seite: String) -> Bool {
        getan.append(art + ":" + (ziel ?? "") + ":" + String(describing: wert?["wahl"] ?? ""))
        if art == "frage.antwort", let i = auftraege.firstIndex(where: { $0["frage_id"] as? String == ziel }) { auftraege[i]["zustand"] = "laeuft"; auftraege[i]["frage"] = nil; SnSeitenModell.gemeinsam.stoss += 1 }
        modell.uebersicht.hinweis(SeiteLogik.meldung(art), aktion: "Rückgängig")
        return true
    }

    func sage(_ text: String, aus seite: String) {}
    func oeffne(_ ziel: String) {}
    func melde(_ art: String, seite: String, fassung: String, text: String) { getan.append("melde \(art) \(fassung): \(text)") }
}

@MainActor
enum SnSeitenProbe {
    static func html(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "html").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "<p>fehlt</p>" }

    static func laufe(modell: AppModell) async {
        let env = ProcessInfo.processInfo.environment
        guard let ordner = env["SENECA_SEITEN"] else { return }
        func warte(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        try? "gestartet\n".write(toFile: "\(ordner)/seiten-log.txt", atomically: true, encoding: .utf8)
        NSApp.setActivationPolicy(.accessory)
        let ansicht = SnSeitenProbeBild(modell: modell)
        let f = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1440, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        let wurzel = NSHostingView(rootView: ansicht.environmentObject(modell.ansichten).environmentObject(modell.uebersicht).environmentObject(modell))
        f.contentView = wurzel
        let m = SnSeitenModell.gemeinsam, q = SnProbeQuelle(modell: modell)
        var log: [String] = []
        func notiere(_ t: String) { log.append(t); try? (log.joined(separator: "\n") + "\n").write(toFile: "\(ordner)/seiten-log.txt", atomically: true, encoding: .utf8) }
        f.makeKeyAndOrderFront(nil)
        var nr = 0
        func bild(_ name: String) async {
            nr += 1
            wurzel.layoutSubtreeIfNeeded()
            guard let rep = wurzel.bitmapImageRepForCachingDisplay(in: wurzel.bounds) else { return }
            wurzel.cacheDisplay(in: wurzel.bounds, to: rep)
            let aus = NSImage(size: wurzel.bounds.size)
            aus.lockFocus()
            NSImage(size: wurzel.bounds.size, flipped: false) { _ in rep.draw(in: wurzel.bounds); return true }.draw(in: wurzel.bounds)
            aus.unlockFocus()
            if let t = aus.tiffRepresentation, let r = NSBitmapImageRep(data: t) { try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(ordner)/\(String(format: "%02d", nr))-\(name).png")) }
        }
        func text(_ js: String) async -> String { (await m.host?.auswerten(js)).map { String(describing: $0) } ?? "–" }
        func bis(_ s: Double, _ b: () async -> Bool) async -> Bool { for _ in 0..<Int(s * 10) { if await b() { return true }; await warte(100) }; return false }
        let jetzt = Date().timeIntervalSince1970 * 1000
        if let echt = env["SENECA_SEITEN_ECHT"] {
            let id = env["SENECA_SEITE_ID"] ?? "echt"
            q.echt = echt
            let info = SeiteInfo(id: id, titel: "Hermes-Umbau", besitzer: "produkt", von: "Produkt", frage: "Wie weit ist der Hermes-Umbau und was hält gerade?", geaendert: jetzt - 1_800_000, fassung: "e1", html: try? String(contentsOfFile: echt + "/seite.html", encoding: .utf8), neu: true)
            m.probeQuelle = q
            m.setze([info])
            m.gewaehlt = id; m.ansehen(id, store: modell.store)
            f.setContentSize(NSSize(width: 1440, height: 2300))
            notiere("Seite offen, bereit: \(await bis(10) { m.host?.zustand == .bereit })")
            await warte(1200)
            let satz = await text("document.getElementById('satz').innerText")
            notiere("Satz: \(satz)")
            notiere("Etappen: \(await text("document.querySelectorAll('#etappen li').length")), wartet auf dich: \(await text("document.querySelectorAll('#dich details').length")), hält sonst: \(await text("document.querySelectorAll('#haelt details').length")), Zeilen: \(await text("document.querySelectorAll('#liste tbody tr').length"))")
            await bild("hermes-echt")
            _ = await m.host?.auswerten("document.querySelector('#dich details').open = true; document.querySelector('#haelt details').open = true")
            await warte(500)
            await bild("hermes-echt-aufgeklappt")
            _ = await m.host?.auswerten("document.querySelector('#schalter button:nth-child(2)').click()")
            await warte(500)
            notiere("Filter Hält: \(await text("document.querySelectorAll('#liste tbody tr').length")) Zeilen, gemerkt: \(await text("JSON.stringify(seneca.gemerkt)"))")
            await bild("hermes-echt-filter-haelt")
            _ = await m.host?.auswerten("document.querySelector('#schalter button:nth-child(1)').click()")
            let spaeter = echt + "/spaeter"
            if FileManager.default.fileExists(atPath: spaeter) {
                q.echt = spaeter
                let t0 = Date()
                m.stoss += 1
                let vorher = await text("document.getElementById('haelt').innerText + document.getElementById('liste').innerText")
                let live = await bis(8) { await text("document.getElementById('haelt').innerText + document.getElementById('liste').innerText") != vorher }
                notiere("Zustandswechsel (echte Daten von später) ohne Zutun sichtbar: \(live) nach \(String(format: "%.1f", Date().timeIntervalSince(t0))) s, hält sonst: \(await text("document.querySelectorAll('#haelt details').length")), Alter im Kopf: \(m.host?.alter.map { $0.weg } ?? [])")
                await warte(600)
                await bild("hermes-echt-spaeter")
            }
            notiere("Lesen mit Seiten-Id: \(Set(q.gesehen).sorted())")
            exit(0)
        }
        let hermes = SeiteInfo(id: "hermes", titel: "Hermes-Umbau", besitzer: "produkt", von: "Produkt", frage: "Wie weit ist der Hermes-Umbau, und was hält?", geaendert: jetzt - 600_000, fassung: "h1", html: html("Beispiel-Seite-Hermes"), neu: true)
        let training = SeiteInfo(id: "training", titel: "Training", besitzer: "trainer", von: "Trainer", bereich: "wachstum", frage: "Wie läuft die Woche?", geaendert: jetzt - 90_000_000, fassung: "t1", html: html("Beispiel-Seite-Training"))
        m.probeQuelle = q
        m.setze([hermes, training])
        modell.gegenueber.oeffneChat(key: "agent:produkt:main", agentId: "produkt")
        SnSeitenProbeBild.zeigt.chat = true
        await warte(2500)
        notiere("Chip im Chat für Produkt: \(SeiteLogik.chip(m.seiten, besitzer: "produkt", angesehen: m.angesehen)?.titel ?? "FEHLT")")
        await bild("chat-mit-chip")
        m.gewaehlt = "hermes"; m.ansehen("hermes", store: modell.store)
        SnSeitenProbeBild.zeigt.chat = false
        notiere("Seite offen, bereit: \(await bis(8) { m.host?.zustand == .bereit })")
        await warte(800)
        notiere("Chip nach dem Ansehen weg: \(SeiteLogik.chip(m.seiten, besitzer: "produkt", angesehen: m.angesehen) == nil)")
        await bild("uebersichten-hermes")
        let vorher = await text("document.getElementById('satz').innerText")
        q.auftraege[2]["zustand"] = "fertig"; q.auftraege[2]["fortschritt"] = 100; q.auftraege[3]["zustand"] = "laeuft"; q.auftraege[3]["frage"] = nil
        let t0 = Date()
        m.stoss += 1
        let live = await bis(6) { await text("document.getElementById('satz').innerText") != vorher }
        notiere("Zustandswechsel ohne Zutun sichtbar: \(live) nach \(String(format: "%.1f", Date().timeIntervalSince(t0))) s (\(vorher) -> \(await text("document.getElementById('satz').innerText")))")
        await warte(600)
        await bild("nach-aenderung")
        _ = await m.host?.auswerten("document.querySelector('#filter button:nth-child(4)').click()")
        await warte(500)
        notiere("Filter Fertig: \(await text("document.querySelectorAll('#liste details').length")) Zeilen, gemerkt: \(await text("JSON.stringify(seneca.gemerkt)"))")
        await bild("filter-fertig")
        _ = await m.host?.auswerten("document.querySelector('#filter button:nth-child(1)').click()")
        q.auftraege[2]["zustand"] = "haelt"; q.auftraege[2]["fortschritt"] = 60; q.auftraege[2]["frage"] = "Soll der Host zuerst auf dem iPhone getestet werden?"; q.auftraege[2]["frage_id"] = "f2"
        m.stoss += 1
        await warte(2500)
        _ = await m.host?.auswerten("document.querySelector('#liste details:nth-child(3)').open = true")
        await warte(400)
        await bild("antwort-offen")
        _ = await m.host?.auswerten("document.querySelector('#antwort-a3').click()")
        await warte(1800)
        notiere("Antwort aus der Seite: \(q.getan.filter { $0.hasPrefix("frage.antwort") }), Meldung mit Rückgängig: \(modell.uebersicht.toasts.map(\.text))")
        await bild("nach-antwort")
        m.gewaehlt = "training"
        q.haengt = true
        _ = await bis(8) { await text("document.getElementById('satz').innerText") != "" && m.host?.zustand == .bereit }
        await warte(800)
        await bild("training")
        m.stoss += 1
        await warte(2000)
        await bild("training-garmin-haengt")
        q.offline = true; m.offline = true; m.getrenntProbe = Date().addingTimeInterval(-780)
        m.stoss += 1
        await warte(2000)
        await bild("keine-verbindung")
        q.offline = false; m.offline = false; q.haengt = false
        m.gewaehlt = "hermes"
        await warte(2500)
        var kaputt = hermes
        kaputt.fassung = "h2"; kaputt.html = "<p>neu</p><script>seneca.lesen('auftraege',{});setTimeout(()=>{throw new Error('kaputt gebaut')},50)</script>"; kaputt.geaendert = jetzt
        m.setze([kaputt, training])
        _ = await bis(8) { m.host?.hinweis != nil }
        notiere("Kaputte neue Fassung: Hinweis \(m.host?.hinweis ?? "FEHLT"), gezeigt bleibt \(m.host?.angezeigt ?? "nichts"), gemeldet \(q.getan.filter { $0.hasPrefix("melde") })")
        await bild("fassung-kaputt-letzte-gute")
        f.setContentSize(NSSize(width: 1000, height: 720))
        await warte(2000)
        await bild("schmal")
        exit(0)
    }
}


final class SnSeitenProbeZustand: ObservableObject { @Published var chat = false }

struct SnSeitenProbeBild: View {
    @ObservedObject var modell: AppModell
    @ObservedObject var z = SnSeitenProbeBild.zeigt
    static let zeigt = SnSeitenProbeZustand()
    @StateObject private var steuerung: SnChatSteuerung

    init(modell: AppModell) {
        self.modell = modell
        _steuerung = StateObject(wrappedValue: SnChatSteuerung(modell: modell))
    }

    var body: some View {
        ZStack {
            SnGrund(fortschritt: 0)
            if z.chat { SnChatSeite(modell: modell, steuerung: steuerung, schliesse: {}) } else { SnUebersichtenSeite(modell: modell) }
            VStack { SnOrteKapsel(aktiv: z.chat ? .gespraeche : .statistik, fragen: 0, waehle: { _ in }).padding(.top, 24); Spacer() }
            VStack { Spacer(); VStack(spacing: 8) { ForEach(modell.uebersicht.toasts) { t in Text(t.text + (t.aktion.map { " · " + $0 } ?? "")).font(Schrift.grotesk(14)).foregroundStyle(Farbe.ink1).padding(.horizontal, 18).padding(.vertical, 12).background(Farbe.papier2, in: Capsule()) } }.padding(.bottom, 120) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
