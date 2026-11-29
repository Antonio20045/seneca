import Foundation
import Testing
@testable import SenecaVerbindung

@Suite("PF11 Team jetzt: Mac und iPhone zeigen aus derselben Datei dasselbe")
struct PF11TeamJetzt {
    static let json = """
    {"schema":1,"revision":7,"jetzt":1795994400000,
     "zahlen":{"mitarbeiter":{"arbeiten":1,"halten":1,"fragen":1,"frei":1,"ruhen":1},"fragen":2,"halten":2,"fertig":3},
     "mitarbeiter":[
      {"id":"trainer","name":"Trainer","punkt":"frei","jetzt":null,"haelt":[],"dich":[],"naechstes":null,"heute_fertig":5,"pakete":null},
      {"id":"sundartha","name":"Sundartha","punkt":"ruht","jetzt":null,"haelt":[],"dich":[],"naechstes":{"auftrag_id":"a9","titel":"Tafel","ab":1795997081495},"heute_fertig":0,"pakete":null},
      {"id":"pruefer","name":"Prüfer","punkt":"arbeitet","jetzt":{"auftrag_id":null,"titel":null,"satz":"prüft 3 Pakete in CI","schritt_um":null,"seit":1795994040000,"ort":"Server"},"haelt":[],"dich":[],"naechstes":null,"heute_fertig":6,"pakete":null},
      {"id":"produkt","name":"Produkt","punkt":"dich","jetzt":null,"naechstes":null,"heute_fertig":2,
       "haelt":[{"auftrag_id":"a1","titel":"Sprache gibt der Assistent vor","grund":"Merge von PR 6621 durch die Kette","seit":1795990800000,"satz":"hält seit 1 h, keiner schaut","ohne_frage":false},
                {"auftrag_id":"a2","titel":"Zweiter Auftrag","grund":null,"seit":1795990800000,"satz":null,"ohne_frage":false}],
       "dich":[{"frage_id":"f1","text":"Legst du den Schlüssel bei GitHub ab?","kurz":"Schlüssel an GitHub?","seit":1795990200000},{"frage_id":"f2","text":"Freigeben?","kurz":null,"seit":1795991000000}],
       "pakete":{"satz":"3 bauen, 7 in Prüfung","liste":[{"issue":"3374","titel":"Speicher laden","phase":"merge","ort":"Server","zustand":"laeuft"}]}}]}
    """

    func stand() -> SenecaStand { try! JSONDecoder().decode(SenecaStand.self, from: Data(Self.json.utf8)) }

    @Test("Reihenfolge dich, hält, arbeitet; Freie und Ruhende je eine Schlusszeile, jeder erscheint")
    func reihenfolge() {
        let s = stand(), z = TeamJetzt.zeilen(s, zone: TimeZone(identifier: "UTC")!)
        #expect(z.aktiv.map(\.name) == ["Produkt", "Prüfer"])
        #expect(z.frei.map(\.name) == ["Trainer"] && z.ruhend == ["Sundartha"])
        #expect(z.aktiv.count + z.frei.count + z.ruhend.count == s.mitarbeiter?.count)
        #expect(TeamJetzt.zeilen(s, auch: "trainer").aktiv.map(\.name) == ["Produkt", "Prüfer", "Trainer"])
    }

    @Test("Freie als eine Zeile; „arbeitet an <Titel>“ wiederholt den Titel nicht")
    func freiUndSchritt() {
        #expect(TeamJetzt.freiZeile([.init(id: "a", name: "Branding", fertig: 2), .init(id: "b", name: "Prüfer", fertig: 6), .init(id: "c", name: "Seneca", fertig: 0)]) == "frei: Branding (heute 2 fertig), Prüfer (6), Seneca")
        #expect(TeamJetzt.wiederholt("arbeitet an Bausystem: Merge-Schleife hält", titel: "Bausystem: Merge-Schleife hält"))
        #expect(!TeamJetzt.wiederholt("Tests laufen", titel: "Bausystem: Merge-Schleife hält"))
    }

    @Test("Der Grund steht wörtlich da, fehlt er, steht „Grund fehlt“; jede Frage genau einmal, Fragen führen zur echten Frage")
    func grundUndFragen() {
        let p = TeamJetzt.zeilen(stand(), zone: TimeZone(identifier: "UTC")!).aktiv[0]
        #expect(p.haelt[0].unter == "Merge von PR 6621 durch die Kette · hält seit 1 h, keiner schaut")
        #expect(p.haelt[1].unter?.hasPrefix("Grund fehlt") == true)
        #expect(p.dich.map(\.frage) == ["f1", "f2"])
        #expect(p.dich[1].text == "Freigeben?")
        #expect(p.jetzt == nil && p.paketSatz == "3 bauen, 7 in Prüfung" && p.pakete.count == 1)
    }

    @Test("Jetzt mit Beginn der Arbeit; Zahlen kommen aus dem Server, nicht aus den Zeilen")
    func jetztUndZahlen() {
        let s = stand(), z = TeamJetzt.zeilen(s, zone: TimeZone(identifier: "UTC")!)
        #expect(z.aktiv[1].jetzt?.text == "prüft 3 Pakete in CI" && z.aktiv[1].jetzt?.unter == "seit 23:14")
        #expect(TeamJetzt.kopf(s.zahlen) == "1 arbeiten · 1 halten · 2 Fragen warten auf dich")
        #expect(TeamJetzt.kopf(nil) == "")
    }

    @Test("Alter: live mit Verbindung, sonst „Stand von …“")
    func alter() {
        let s = stand(), utc = TimeZone(identifier: "UTC")!
        #expect(TeamJetzt.alter(s, verbunden: true, zone: utc) == (true, "live"))
        #expect(TeamJetzt.alter(s, verbunden: false, zone: utc) == (false, "Stand von 23:20"))
    }
}
