import Foundation

@MainActor
final class StatHealthSync {
    static let shared = StatHealthSync()

    private(set) var stand: StatHealthStand
    private var laeuft = false
    private let datei = StatHealthStand.standarddatei
    var melde: ((_ art: String, _ werte: [String: JSONWert], _ zeit: Date) -> Bool)?

    private init() { stand = StatHealthStand.laden(von: StatHealthStand.standarddatei) }

    func abgleichen(grund: StatHealthGrund, fragen: Bool) async {
        guard HealthStatistik.verfuegbar, !laeuft, stand.braucht(grund, jetzt: Date()) else { return }
        laeuft = true
        defer { laeuft = false }
        if await HealthStatistik.mussFragen() {
            guard fragen else { return }
            await HealthStatistik.anfragen()
        }

        let jetzt = Date()
        let seit = Calendar.current.date(byAdding: .day, value: -StatHealthStand.fensterTage, to: jetzt) ?? jetzt
        let ankerLauf = stand.ankerLauf, ankerGewicht = stand.ankerGewicht
        async let l = HealthStatistik.neueLaeufe(anker: ankerLauf, seit: seit)
        async let g = HealthStatistik.neueGewichte(anker: ankerGewicht, seit: seit)
        let (laeufe, gewichte) = await (l, g)
        guard let laeufe, let gewichte else { return }

        var s = stand
        s.uebernehmen(laeufe: laeufe.neu, geloescht: laeufe.geloescht, anker: laeufe.anker, seit: seit)
        s.uebernehmen(gewichte: gewichte.neu, geloescht: gewichte.geloescht, anker: gewichte.anker, seit: seit)
        s.aktualisiert = jetzt
        setzen(s)

        let offen = s.offeneDetails
        for von in stride(from: 0, to: offen.count, by: 10) {
            let d = await HealthStatistik.details(ids: Array(offen[von..<min(von + 10, offen.count)]))
            if d.isEmpty { break }
            s = stand
            s.uebernehmen(details: d)
            setzen(s)
        }
        s = stand
        for e in s.zuMelden {
            let zeit = s.laeufe[e.id]?.start ?? s.gewichte[e.id]?.start ?? jetzt
            guard melde?(e.art, e.werte, zeit) == true else { break }
            s.gemeldet.insert(e.id)
        }
        setzen(s)
        for id in s.offeneSpuren.prefix(30) {
            guard let w = await HealthStatistik.spur(id: id), let start = s.laeufe[id]?.start else { break }
            guard w.isEmpty || melde?("laufspur", w, start) == true else { break }
            s.spurGemeldet = (s.spurGemeldet ?? []).union([id])
            setzen(s)
        }
        await profilMelden(fragen: fragen)
        await alteLaeufeMelden()
    }

    private func profilMelden(fragen: Bool) async {
        if await HealthStatistik.profilErlaubnisFehlt() {
            guard fragen else { return }
            await HealthStatistik.profilErlaubnisFragen()
        }
        let p = await HealthStatistik.profil()
        let marke = "\(p.geboren ?? "")|\(p.cm ?? 0)"
        guard marke != "|0", marke != stand.profilGemeldet else { return }
        var w: [String: JSONWert] = [:]
        if let g = p.geboren { w["geboren"] = .text(g) }
        if let cm = p.cm { w["groesse_cm"] = .zahl(Double(cm)) }
        guard melde?("profil", w, Date()) == true else { return }
        var s = stand
        s.profilGemeldet = marke
        setzen(s)
    }

    private func alteLaeufeMelden() async {
        guard stand.alteGemeldet != true, let alte = await HealthStatistik.alteLaeufe(vor: StatHealthStand.ersteMeldung) else { return }
        for l in alte.sorted(by: { $0.start < $1.start }) {
            guard melde?("lauf", l.meldeWerte, l.start) == true else { return }
        }
        var s = stand
        s.alteGemeldet = true
        setzen(s)
    }

    private func setzen(_ neu: StatHealthStand) {
        guard neu != stand else { return }
        stand = neu
        neu.speichern(nach: datei)
    }
}
