import Foundation
import WebKit
import Combine
#if os(macOS)
import AppKit
typealias SeiteGrundAnsicht = NSView
#else
import UIKit
typealias SeiteGrundAnsicht = UIView
#endif

@MainActor
protocol SeiteQuelle: AnyObject {
    var verbunden: Bool { get }
    func lese(weg: String, filter: [String: Any], seite: String?) async throws -> [String: Any]
    func tue(art: String, ziel: String?, wert: [String: Any]?, seite: String) -> Bool
    func sage(_ text: String, aus seite: String)
    func oeffne(_ ziel: String)
    func melde(_ art: String, seite: String, fassung: String, text: String)
}

final class SeiteBehaelter: SeiteGrundAnsicht {}

@MainActor
final class SeiteLauf: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    let kontroller: WKUserContentController
    let fassung: String
    let html: String
    weak var host: SeiteHost?
    var fehler: [String] = []
    var alter: [String: SeiteAlter] = [:]
    var uebernommen = false
    var abgebrochen = false
    var lesenZeiten: [Date] = []
    var letztesSagen: Date?
    private var gestartet = false

    init(web: WKWebView, kontroller: WKUserContentController, fassung: String, html: String) {
        self.web = web
        self.kontroller = kontroller
        self.fassung = fassung
        self.html = html
    }

    func stoppen() {
        abgebrochen = true
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        kontroller.removeAllScriptMessageHandlers()
        web.removeFromSuperview()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard !abgebrochen, let host else { return (nil, "Seite ist zu") }
        return await host.nachricht(self, message.body)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if !gestartet, navigationAction.targetFrame?.isMainFrame == true, navigationAction.request.url?.absoluteString == "seneca-seite://seite/index.html" {
            gestartet = true
            return .allow
        }
        host?.sperre(self, "navigation " + (navigationAction.request.url?.absoluteString ?? "?"))
        return .cancel
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { host?.fehler(self, "Laden gescheitert: " + error.localizedDescription) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { host?.fehler(self, "Laden gescheitert: " + error.localizedDescription) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { host?.fehler(self, "Die Seite ist abgestürzt") }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        host?.sperre(self, "fenster")
        return nil
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {}
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { false }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }
}

@MainActor
final class SeiteHost: NSObject, ObservableObject {
    enum Zustand: Equatable { case leer, laedt, bereit, fehler(String) }

    @Published private(set) var zustand: Zustand = .leer
    @Published private(set) var alter: [SeiteAlter] = []
    @Published private(set) var hinweis: String?
    @Published private(set) var sperren: [String] = []

    let behaelter = SeiteBehaelter()
    let speicher: SeiteSpeicher
    weak var quelle: SeiteQuelle?
    var thema = "dunkel"
    var frist: Duration = .seconds(8)
    var nurMelden = false
    var schriften: (String) -> Data? = SeiteSchema.ausBuendel

    private(set) var info: SeiteInfo?
    private(set) var angezeigt: String?
    var adresse: String? { (sichtbar ?? probe)?.web.url?.absoluteString }
    private var sichtbar: SeiteLauf?
    private var probe: SeiteLauf?
    private var verworfen: Set<String> = []
    private var antworten: [String: (antwort: [String: Any], um: Date)] = [:]
    private var aenderungsTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?

    init(speicher: SeiteSpeicher) { self.speicher = speicher }

    func zeige(_ neu: SeiteInfo) {
        if info?.id != neu.id {
            beenden()
            verworfen = []
            antworten = [:]
            alter = []
            hinweis = nil
            zustand = .laedt
        }
        info = neu
        guard neu.fassung != angezeigt, neu.fassung != probe?.fassung, !verworfen.contains(neu.fassung) else { return }
        guard let html = neu.html ?? speicher.html(neu.id, fassung: neu.fassung), html.utf8.count <= SeiteDokument.grenzeByte else {
            if sichtbar == nil, !rueckfall(ausser: neu.fassung) { zustand = .laedt }
            return
        }
        starte(html: html, fassung: neu.fassung)
    }

    func aenderung() {
        aenderungsTask?.cancel()
        aenderungsTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            _ = try? await self?.sichtbar?.web.evaluateJavaScript("window.seneca && window.seneca.aenderung && window.seneca.aenderung()")
        }
    }

    func schliesse() {
        beenden()
        info = nil
        zustand = .leer
    }

    func auswerten(_ js: String) async -> Any? { try? await sichtbar?.web.evaluateJavaScript(js) }

    func bild() async -> Data? {
        guard let web = sichtbar?.web else { return nil }
        let konfig = WKSnapshotConfiguration()
        let b: Data? = await withCheckedContinuation { weiter in
            web.takeSnapshot(with: konfig) { bild, _ in
                #if os(macOS)
                weiter.resume(returning: bild.flatMap { $0.tiffRepresentation }.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
                #else
                weiter.resume(returning: bild?.pngData())
                #endif
            }
        }
        return b
    }

    private func beenden() {
        startTask?.cancel()
        aenderungsTask?.cancel()
        sichtbar?.stoppen(); probe?.stoppen()
        sichtbar = nil; probe = nil; angezeigt = nil
    }

    private func rueckfall(ausser fassung: String) -> Bool {
        guard let id = info?.id, let gut = speicher.gut(id), gut.fassung != fassung, !verworfen.contains(gut.fassung) else { return false }
        starte(html: gut.html, fassung: gut.fassung)
        return true
    }

    private func starte(html: String, fassung: String) {
        probe?.stoppen(); probe = nil
        startTask?.cancel()
        let id = info?.id
        startTask = Task { [weak self] in
            guard let self, let regel = try? await SeiteDokument.regeln() else { self?.zustand = .fehler("Die Sperre ließ sich nicht aufbauen."); return }
            guard !Task.isCancelled, self.info?.id == id else { return }
            let lauf = self.baue(html: html, fassung: fassung, regel: regel)
            self.probe = lauf
            self.behaelter.addSubview(lauf.web)
            lauf.web.frame = self.behaelter.bounds
            lauf.web.load(URLRequest(url: URL(string: "seneca-seite://seite/index.html")!))
            if self.sichtbar == nil { self.zustand = .laedt }
            try? await Task.sleep(for: self.frist)
            if !Task.isCancelled, !lauf.uebernommen, !lauf.abgebrochen { self.fehler(lauf, "Die Seite wurde nicht rechtzeitig fertig oder holt keine Daten.") }
        }
    }

    private func baue(html: String, fassung: String, regel: WKContentRuleList) -> SeiteLauf {
        let konfig = WKWebViewConfiguration()
        konfig.websiteDataStore = .nonPersistent()
        konfig.preferences.javaScriptCanOpenWindowsAutomatically = false
        konfig.userContentController.add(regel)
        konfig.setURLSchemeHandler(SeiteSchema(dokument: SeiteDokument.bauen(html), schrift: schriften), forURLScheme: SeiteDokument.schema)
        konfig.userContentController.addUserScript(WKUserScript(source: SeiteDokument.vorspann(gemerkt: info.map { speicher.gemerkt($0.id) } ?? [:], thema: thema), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: behaelter.bounds, configuration: konfig)
        let lauf = SeiteLauf(web: web, kontroller: konfig.userContentController, fassung: fassung, html: html)
        lauf.host = self
        konfig.userContentController.addScriptMessageHandler(lauf, contentWorld: .page, name: "seneca")
        web.navigationDelegate = lauf
        web.uiDelegate = lauf
        #if os(macOS)
        web.setValue(false, forKey: "drawsBackground")
        web.autoresizingMask = [.width, .height]
        web.allowsMagnification = false
        #else
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.isDirectionalLockEnabled = true
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif
        web.underPageBackgroundColor = .clear
        return lauf
    }

    func sperre(_ lauf: SeiteLauf, _ was: String) {
        sperren.append(was)
        if let i = info { quelle?.melde("seite.sperre", seite: i.id, fassung: lauf.fassung, text: was) }
        if !lauf.uebernommen, !nurMelden { fehler(lauf, "Gesperrt: " + was) }
    }

    func fehler(_ lauf: SeiteLauf, _ text: String) {
        lauf.fehler.append(text)
        guard !lauf.abgebrochen, let i = info else { return }
        if nurMelden { return }
        if lauf.uebernommen {
            if lauf.fehler.count == 1 { quelle?.melde("seite.fehler", seite: i.id, fassung: lauf.fassung, text: text) }
            return
        }
        quelle?.melde("seite.fehler", seite: i.id, fassung: lauf.fassung, text: text)
        verworfen.insert(lauf.fassung)
        lauf.stoppen()
        if probe === lauf { probe = nil }
        if sichtbar == nil { if !rueckfall(ausser: lauf.fassung) { zustand = .fehler(text) } }
        else { hinweis = "Die neue Fassung ließ sich nicht laden. Es bleibt die letzte gute." }
    }

    private func uebernimm(_ lauf: SeiteLauf) {
        guard let i = info, probe === lauf else { return }
        lauf.uebernommen = true
        speicher.merke(i.id, fassung: lauf.fassung, html: lauf.html)
        let alt = sichtbar
        sichtbar = lauf
        probe = nil
        angezeigt = lauf.fassung
        alter = lauf.alter.values.sorted { $0.weg < $1.weg }
        hinweis = nil
        zustand = .bereit
        alt?.stoppen()
    }

    func nachricht(_ lauf: SeiteLauf, _ roh: Any) async -> (Any?, String?) {
        guard let m = roh as? [String: Any], let t = m["t"] as? String else { return (nil, "Ungültige Nachricht") }
        let sichtbarLauf = lauf === sichtbar
        switch t {
        case "lesen": return await lesen(lauf, m)
        case "bereit":
            if (m["inhalt"] as? NSNumber)?.intValue ?? 0 == 0 { fehler(lauf, "Die Seite zeigt nichts.") } else if !lauf.uebernommen { uebernimm(lauf) }
            return ("ok", nil)
        case "fehler": fehler(lauf, String((m["meldung"] as? String ?? "Fehler").prefix(300))); return ("ok", nil)
        case "sperre": sperre(lauf, String((m["meldung"] as? String ?? "?").prefix(200))); return ("ok", nil)
        default: break
        }
        guard sichtbarLauf, let i = info else { return (nil, "Nur die gezeigte Seite darf das") }
        switch t {
        case "tun":
            guard let art = m["art"] as? String, SeiteLogik.erlaubteArten.contains(art) else { sperre(lauf, "tun " + (m["art"] as? String ?? "?")); return (nil, "Diese Handlung ist nicht erlaubt") }
            let ziel = (m["ziel"] as? String).map { String($0.prefix(128)) }
            return quelle?.tue(art: art, ziel: ziel, wert: SeiteLogik.tunWert(art, m["wert"]), seite: i.titel) == true ? ("ok", nil) : (nil, "Ging nicht")
        case "sagen":
            guard let text = (m["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return (nil, "Leer") }
            if let l = lauf.letztesSagen, Date().timeIntervalSince(l) < 10 { return (nil, "Höchstens eine Nachricht je 10 Sekunden") }
            lauf.letztesSagen = Date()
            quelle?.sage(String(text.prefix(500)), aus: i.titel)
            return ("ok", nil)
        case "oeffne":
            guard let ziel = m["ziel"] as? String, ziel.count <= 128 else { return (nil, "Ungültig") }
            quelle?.oeffne(ziel)
            return ("ok", nil)
        case "merken":
            if let w = m["wert"] as? [String: Any] { speicher.merkeAnsicht(i.id, w) }
            return ("ok", nil)
        default: return (nil, "Unbekannte Nachricht")
        }
    }

    private func lesen(_ lauf: SeiteLauf, _ m: [String: Any]) async -> (Any?, String?) {
        let jetzt = Date()
        lauf.lesenZeiten = lauf.lesenZeiten.filter { jetzt.timeIntervalSince($0) < 1 }
        guard lauf.lesenZeiten.count < 20 else { return (nil, "Höchstens 20 Abfragen je Sekunde") }
        lauf.lesenZeiten.append(jetzt)
        guard let weg = m["weg"] as? String, !weg.isEmpty, weg.count <= 64, let quelle else { return (nil, "Ungültiger Leseweg") }
        let filter = m["filter"] as? [String: Any] ?? [:]
        let schluessel = weg + "|" + ((try? JSONSerialization.data(withJSONObject: filter, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "")
        var antwort: [String: Any]
        do {
            antwort = try await quelle.lese(weg: weg, filter: filter, seite: info?.id)
            guard JSONSerialization.isValidJSONObject(antwort), let n = try? JSONSerialization.data(withJSONObject: antwort).count, n <= 1_000_000 else { return (nil, "Die Antwort ist zu groß oder ungültig") }
            antworten[schluessel] = (antwort, Date())
        } catch {
            guard let alt = antworten[schluessel] else { return (nil, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription) }
            antwort = alt.antwort
            antwort["alt_s"] = ((alt.antwort["alt_s"] as? NSNumber)?.doubleValue ?? 0) + Date().timeIntervalSince(alt.um)
        }
        let jetztMs = Date().timeIntervalSince1970 * 1000
        lauf.alter[weg] = SeiteAlter(weg: weg, frisch: (antwort["frisch"] as? NSNumber)?.doubleValue ?? jetztMs, altS: (antwort["alt_s"] as? NSNumber)?.doubleValue ?? 0, gelesen: jetztMs)
        if lauf === sichtbar { alter = lauf.alter.values.sorted { $0.weg < $1.weg } }
        return (antwort, nil)
    }
}
