import Testing
@testable import SenecaVerbindung

@Suite struct PF11Anzeige {
    @Test func ueberschriftFuerWeitereFragenFehltBeiNull() {
        #expect(Anzeige.weitereFragen(0) == nil)
        #expect(Anzeige.weitereFragen(-1) == nil)
        #expect(Anzeige.weitereFragen(1) == "Noch 1 Frage")
        #expect(Anzeige.weitereFragen(4) == "Noch 4 Fragen")
    }

    @Test func grossgeschriebeneDatenWerdenNormal() {
        #expect(Anzeige.schreibung("DEZ 2025") == "Dez 2025")
        #expect(Anzeige.schreibung("12 WOCHEN") == "12 Wochen")
        #expect(Anzeige.schreibung("SA 28. NOV 11:11") == "Sa 28. Nov 11:11")
        #expect(Anzeige.schreibung("DO 3. DEZ · 12:00 BIS 13:00") == "Do 3. Dez · 12:00 bis 13:00")
    }

    @Test func normalerTextBleibtUnveraendert() {
        #expect(Anzeige.schreibung("Diese Woche · 11,6 km") == "Diese Woche · 11,6 km")
        #expect(Anzeige.schreibung("PR 6411") == "PR 6411")
        #expect(Anzeige.schreibung("") == "")
    }
}
