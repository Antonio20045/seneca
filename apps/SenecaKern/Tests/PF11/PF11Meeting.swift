import Foundation
import Testing
@testable import SenecaMeeting

@Suite("PF11 Meetings: Mac und iPhone lesen dieselbe Antwort des Servers gleich")
struct PF11Meeting {
    static let liste: [String: Any] = ["daten": [
        ["id": "a", "aufnahme": "20261201-104453", "titel": "KI-Workshop", "beginn": 1796118293000.0, "dauer_s": 1203.0, "sprecher": ["Du (Mikrofon, Antonio)", "Robert"], "stand": "vollstaendig",
         "worum": "Agenda", "entscheidungen": 5, "aufgaben": 4, "treffer": NSNull(), "seneca": ["auftrag_id": "x", "zustand": "erledigt", "satz": "2 To-dos angelegt"]],
        ["id": "b", "aufnahme": "20261130-090000", "titel": "Gestern", "beginn": 1796025600000.0, "dauer_s": 45.0, "sprecher": ["Du"], "stand": "ohne_zusammenfassung",
         "worum": "", "entscheidungen": 0, "aufgaben": 0, "treffer": "…Agenda…", "seneca": NSNull()],
    ]]

    @Test func listeNachTagen() throws {
        var k = Calendar(identifier: .gregorian); k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let l = try MeetingLogik.daten([MeetingKopf].self, aus: Self.liste)
        let tage = MeetingLogik.tage(l, jetzt: Date(timeIntervalSince1970: 1796122000), kalender: k)
        #expect(tage.map(\.titel) == ["Heute", "Gestern"])
        #expect(MeetingLogik.zeile(l[0], kalender: k) == "10:44 · 20 Min. · mit Robert")
        #expect(MeetingLogik.senecaSatz(l[0].seneca, stand: l[0].stand) == "Seneca: 2 To-dos angelegt")
        #expect(MeetingLogik.senecaSatz(nil, stand: "ohne_zusammenfassung") == "Zusammenfassung fehlt noch")
        #expect(MeetingLogik.punktZeile(MeetingPunkt(art: "auftrag", text: "Agenda ändern", wer: "Produkt", status: "fertig", satz: "Neue Agenda liegt bereit")) == "Agenda ändern · Produkt · fertig · Neue Agenda liegt bereit")
        #expect(MeetingLogik.senecaSatz(MeetingSeneca(auftrag_id: "x", zustand: "bereit"), stand: "vollstaendig") == "Seneca wertet aus …")
        #expect(MeetingLogik.dauer(45) == "45 Sek.")
    }

    @Test func langeBeitraegeWerdenAbsaetze() {
        let a = MeetingLogik.absaetze("Eins. Zwei. Drei. Vier. Fünf. Sechs.")
        #expect(a.count == 2)
        #expect(a[1] == "Fünf. Sechs.")
        #expect(MeetingLogik.uhr(327) == "05:27")
    }
}
