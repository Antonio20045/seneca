import Foundation
import Testing
@testable import SenecaText

@Suite struct PF11Links {
    let pr = URL(string: "https://github.com/sundartha/hermes/pull/6411")!

    @Test func lesbareNamen() {
        #expect(LinkLogik.name(pr) == "PR 6411 bei Hermes")
        #expect(LinkLogik.name(URL(string: "https://github.com/sundartha/hermes/issues/12")!) == "Issue 12 bei Hermes")
        #expect(LinkLogik.name(URL(string: "https://www.example.com/a/b?c=1")!) == "example.com")
        #expect(LinkLogik.name(URL(string: "https://github.com/sundartha/hermes")!) == "Hermes auf GitHub")
    }

    @Test func erkenntAdressenMitSatzzeichen() {
        let t = "Siehe (https://github.com/sundartha/hermes/pull/6411), dann www.example.com/x. Ende"
        #expect(LinkLogik.adressen(in: t).map(\.url.absoluteString) == [pr.absoluteString, "https://www.example.com/x"])
        #expect(LinkLogik.ersteAdresse(in: "kein Link hier") == nil)
    }

    @Test func frageUeberschriftWirdKlickbar() {
        let a = MDInline.attributed("Bitte \(pr.absoluteString) approven")
        #expect(String(a.characters) == "Bitte PR 6411 bei Hermes ↗ approven")
        #expect(a.runs.compactMap(\.link) == [pr])
    }

    @Test func markdownLinkMitAdressAlsText() {
        let a = MDInline.attributed("[\(pr.absoluteString)](\(pr.absoluteString)) und [der Bericht](https://example.com/b)")
        #expect(String(a.characters) == "PR 6411 bei Hermes ↗ und der Bericht")
        #expect(a.runs.compactMap(\.link).count == 2)
    }

    @Test func kopierenBehaeltDieAdresse() {
        let t = "Lies \(pr.absoluteString) und `https://x.de` bitte"
        #expect(MDParser.klartext(t).contains(pr.absoluteString))
        #expect(MDInline.attributed("`https://x.de`").runs.allSatisfy { $0.link == nil })
    }

    @Test func knopfTitel() {
        #expect(LinkLogik.knopfTitel(pr) == "Auf GitHub öffnen ↗")
        #expect(LinkLogik.knopfTitel(URL(string: "https://example.com")!) == "Öffnen ↗")
    }
}
