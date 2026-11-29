import Foundation
import WebKit

enum SeiteDokument {
    static let schema = "seneca-seite"
    static let richtlinie = "default-src 'none'; script-src seneca-seite: 'unsafe-inline'; style-src seneca-seite: 'unsafe-inline'; font-src seneca-seite:; img-src data:; connect-src 'none'; frame-src 'none'; worker-src 'none'; form-action 'none'; base-uri 'none'; object-src 'none'; sandbox allow-scripts"
    static let grenzeByte = 300_000

    static func bauen(_ html: String) -> String {
        let kopf = """
        <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="\(richtlinie.replacingOccurrences(of: "; sandbox allow-scripts", with: ""))">\
        <link rel="stylesheet" href="seneca-seite://fundament/fundament.css"><script src="seneca-seite://fundament/plot.js"></script><script src="seneca-seite://fundament/fundament.js"></script>
        """
        if let i = nachTag(html, "head") { return html.replacingCharacters(in: i..<i, with: kopf) }
        if let i = nachTag(html, "html") { return html.replacingCharacters(in: i..<i, with: "<head>\(kopf)</head>") }
        return "<!doctype html><html><head>\(kopf)</head><body>\(html)</body></html>"
    }

    private static func nachTag(_ html: String, _ tag: String) -> String.Index? {
        guard let r = html.range(of: "<\(tag)[\\s>]", options: [.regularExpression, .caseInsensitive]), let ende = html[r.lowerBound...].firstIndex(of: ">") else { return nil }
        return html.index(after: ende)
    }

    static func vorspann(gemerkt: [String: Any], thema: String) -> String {
        let start = (try? JSONSerialization.data(withJSONObject: ["gemerkt": gemerkt, "thema": thema])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (() => {
          const m = (o) => { try { window.webkit.messageHandlers.seneca.postMessage(o); } catch (e) {} };
          window.__sn = \(start);
          addEventListener("error", (e) => m({ t: "fehler", meldung: (e.message || "Fehler") + (e.lineno ? " (Zeile " + e.lineno + ")" : "") }), true);
          addEventListener("unhandledrejection", (e) => m({ t: "fehler", meldung: String((e.reason && e.reason.message) || e.reason) }));
          addEventListener("securitypolicyviolation", (e) => m({ t: "sperre", meldung: e.violatedDirective + " " + e.blockedURI }));
          const fehler = console.error;
          console.error = (...a) => { m({ t: "fehler", meldung: a.map(String).join(" ") }); fehler.apply(console, a); };
          for (const n of ["localStorage", "sessionStorage", "indexedDB", "caches", "openDatabase"]) {
            try { Object.defineProperty(window, n, { configurable: false, get() { m({ t: "sperre", meldung: "speicher " + n }); throw new DOMException("Kein Speicher in einer Seite", "SecurityError"); } }); } catch (e) {}
          }
          try { Object.defineProperty(Document.prototype, "cookie", { configurable: false, get() { return ""; }, set() {} }); } catch (e) {}
          window.open = () => { m({ t: "sperre", meldung: "fenster" }); return null; };
        })();
        """
    }

    static let sperrListe = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^seneca-seite:"},"action":{"type":"ignore-previous-rules"}}]"#

    nonisolated(unsafe) private static var regelListe: WKContentRuleList?

    @MainActor
    static func regeln() async throws -> WKContentRuleList {
        if let l = regelListe { return l }
        guard let l = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "seneca-seite-sperre", encodedContentRuleList: sperrListe) else { throw SeiteFehler.sperreFehlt }
        regelListe = l
        return l
    }
}

enum SeiteFehler: Error { case sperreFehlt }

@MainActor
final class SeiteSchema: NSObject, WKURLSchemeHandler {
    private let dokument: String
    private let schrift: (String) -> Data?

    init(dokument: String, schrift: @escaping (String) -> Data? = SeiteSchema.ausBuendel) {
        self.dokument = dokument
        self.schrift = schrift
    }

    nonisolated static func ausBuendel(_ name: String) -> Data? {
        let teile = name.split(separator: ".").map(String.init)
        guard teile.count == 2, let url = Bundle.main.url(forResource: teile[0], withExtension: teile[1]) ?? Bundle.main.url(forResource: teile[0], withExtension: teile[1], subdirectory: "Fonts") else { return nil }
        return try? Data(contentsOf: url)
    }

    func inhalt(_ url: URL) -> (typ: String, daten: Data)? {
        let pfad = url.path
        switch (url.host, pfad) {
        case ("seite", "/index.html"): return ("text/html; charset=utf-8", Data(dokument.utf8))
        case ("fundament", "/fundament.css"): return ("text/css; charset=utf-8", Data(FundamentText.css.utf8))
        case ("fundament", "/fundament.js"): return ("text/javascript; charset=utf-8", Data(FundamentText.js.utf8))
        case ("fundament", "/plot.js"): return ("text/javascript; charset=utf-8", Data(FundamentPlot.js.utf8))
        case ("fundament", _) where pfad.hasPrefix("/SpaceGrotesk-") && pfad.hasSuffix(".ttf") && !pfad.dropFirst().contains("/"):
            return schrift(String(pfad.dropFirst())).map { ("font/ttf", $0) }
        default: return nil
        }
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let url = task.request.url
        let treffer = url.flatMap { inhalt($0) }
        let kopf = ["Content-Type": treffer?.typ ?? "text/plain", "Content-Security-Policy": SeiteDokument.richtlinie, "Access-Control-Allow-Origin": "*", "Cache-Control": "no-store"]
        guard let url, let antwort = HTTPURLResponse(url: url, statusCode: treffer == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: kopf) else {
            task.didFailWithError(URLError(.badURL)); return
        }
        task.didReceive(antwort)
        task.didReceive(treffer?.daten ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
