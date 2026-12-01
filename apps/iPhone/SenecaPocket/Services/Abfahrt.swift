import Combine
import CoreLocation
import MapKit
import UserNotifications
import os

enum AbfahrtLogik {
    static let wort = ["fuss": "zu Fuß", "rad": "mit dem Rad", "bahn": "mit der Bahn", "auto": "mit dem Auto"]
    static let kennung = "seneca.los."
    static let radMeterJeMin = 250.0

    static func mittel(_ art: String) -> MKDirectionsTransportType {
        switch art { case "rad": .cycling; case "bahn": .transit; case "auto": .automobile; default: .walking }
    }

    static func los(_ w: SenecaStand.Weg, min: Int, pufferMin: Double) -> Date {
        HeuteTafelLogik.datum(w.ankunft ?? w.start - pufferMin * 60_000).addingTimeInterval(-Double(min) * 60)
    }

    static func mitteilung(_ w: SenecaStand.Weg, art: String, min: Int) -> (titel: String, text: String) {
        let wohin = w.weg_soll?.wohin ?? "bis \(w.ort.components(separatedBy: ",")[0])"
        return ("Jetzt los \(wort[art] ?? wort["fuss"]!)", "\(min) Min \(wohin) (an \(HeuteTafelLogik.uhr(w.ankunft ?? w.start)))")
    }

    static func neuMelden(alt: (min: Int, art: String)?, min: Int, art: String) -> Bool {
        guard let alt else { return true }
        return alt.art != art || abs(alt.min - min) >= 2
    }
}

@MainActor
final class Abfahrt: NSObject, CLLocationManagerDelegate {
    static let shared = Abfahrt()

    private let ort = CLLocationManager()
    private let log = Logger(subsystem: "de.antonio.senecapocket", category: "Abfahrt")
    private weak var store: SenecaStore?
    private var abo: AnyCancellable?
    private var ziele: [String: MKMapItem] = [:]
    private var gemeldet: [String: (min: Int, art: String)] = [:]
    private var zuletzt: (um: Date, lage: CLLocation, wege: [String])?
    private var rechnet = false
    private let planSchluessel = "seneca-pocket.abfahrt.plan"

    static var probe: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["SENECA_ABFAHRT_PROBE"] == "1"
        #else
        return false
        #endif
    }

    func starten(store: SenecaStore) {
        guard self.store == nil, !Sinne.stumm || Self.probe else { return }
        self.store = store
        ort.delegate = self
        ort.desiredAccuracy = kCLLocationAccuracyHundredMeters
        #if DEBUG
        if Self.probe { Task { await probeLaufen() } }
        #endif
        if ort.authorizationStatus == .authorizedAlways { ort.startMonitoringSignificantLocationChanges() }
        abo = store.$stand.compactMap { $0 }.sink { _ in Task { @MainActor in await Abfahrt.shared.rechnen() } }
    }

    func rechnen(neu: Bool = false) async {
        guard let s = store?.stand, !rechnet else { return }
        guard let hier = ort.location, -hier.timestamp.timeIntervalSinceNow < 600 else { ort.requestLocation(); return }
        let wege = (s.wege ?? []).filter { HeuteTafelLogik.datum($0.start) > Date() }
        let regel = { (n: String, w: Double) in s.regeln?[n] ?? w }
        if !neu, let z = zuletzt, z.wege == wege.map(\.uid), -z.um.timeIntervalSinceNow < regel("weg_neu_min", 5) * 60, z.lage.distance(from: hier) < 300 { return }
        rechnet = true
        defer { rechnet = false }
        zuletzt = (Date(), hier, wege.map(\.uid))
        var geplant: Set<String> = []
        for w in wege {
            guard let (min, m, art) = await weg(w, hier: hier, fussBis: regel("weg_zu_fuss_bis_min", 20), radBis: regel("weg_rad_bis_min", 30)) else { continue }
            if AbfahrtLogik.neuMelden(alt: gemeldet[w.uid], min: min, art: art) {
                gemeldet[w.uid] = (min, art)
                _ = store?.daten?.handeln("termin.weg", ziel: w.uid, wert: .objekt(["weg_min": .zahl(Double(min)), "entfernung_m": .zahl(m.rounded()), "art": .text(art)]))
            }
            let los = AbfahrtLogik.los(w, min: min, pufferMin: regel("ankunft_puffer_min", 3))
            await melden(w, art: art, min: min, um: los)
            geplant.insert(AbfahrtLogik.kennung + w.uid)
            log.notice("Abfahrt \(w.uid, privacy: .public): \(art, privacy: .public) \(min) Min, los \(HeuteTafelLogik.uhr(los.timeIntervalSince1970 * 1000), privacy: .public)")
        }
        let mitte = UNUserNotificationCenter.current()
        let alt = await mitte.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(AbfahrtLogik.kennung) && !geplant.contains($0) }
        mitte.removePendingNotificationRequests(withIdentifiers: alt)
    }

    private func weg(_ w: SenecaStand.Weg, hier: CLLocation, fussBis: Double, radBis: Double) async -> (Int, Double, String)? {
        guard let ziel = await ziel(w.ort, hier) else { return w.weg_soll.flatMap { s in s.min.map { (Int($0), 0, s.art) } } }
        if let s = w.weg_soll {
            if let e = await eta(ziel, s.art) { return (e.0, e.1, s.art) }
            if s.art == "rad", let f = await eta(ziel, "fuss") { return (Int((f.1 / AbfahrtLogik.radMeterJeMin).rounded(.up)), f.1, "rad") }
            return s.min.map { (Int($0), 0, s.art) }
        }
        guard let fuss = await eta(ziel, "fuss") else { return nil }
        if Double(fuss.0) <= fussBis { return (fuss.0, fuss.1, "fuss") }
        let rad = await eta(ziel, "rad") ?? (Int((fuss.1 / AbfahrtLogik.radMeterJeMin).rounded(.up)), fuss.1)
        if Double(rad.0) <= radBis { return (rad.0, rad.1, "rad") }
        if let bahn = await eta(ziel, "bahn") { return (bahn.0, bahn.1, "bahn") }
        return await eta(ziel, "auto").map { ($0.0, $0.1, "auto") }
    }

    private func ziel(_ text: String, _ hier: CLLocation) async -> MKMapItem? {
        if let z = ziele[text] { return z }
        let suche = MKLocalSearch.Request()
        suche.naturalLanguageQuery = text
        suche.region = MKCoordinateRegion(center: hier.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        let z = try? await MKLocalSearch(request: suche).start().mapItems.first
        ziele[text] = z
        return z
    }

    private func eta(_ ziel: MKMapItem, _ art: String) async -> (Int, Double)? {
        let r = MKDirections.Request()
        r.source = MKMapItem.forCurrentLocation()
        r.destination = ziel
        r.transportType = AbfahrtLogik.mittel(art)
        guard let e = try? await MKDirections(request: r).calculateETA() else { return nil }
        return (Int((e.expectedTravelTime / 60).rounded(.up)), e.distance)
    }

    private func melden(_ w: SenecaStand.Weg, art: String, min: Int, um los: Date) async {
        let mitte = UNUserNotificationCenter.current()
        let recht = await mitte.notificationSettings().authorizationStatus
        guard recht == .authorized || recht == .provisional else { return }
        let m = AbfahrtLogik.mitteilung(w, art: art, min: min), id = AbfahrtLogik.kennung + w.uid, schluessel = "\(id)@\(Int(w.start))"
        var plan = (UserDefaults.standard.dictionary(forKey: planSchluessel) as? [String: Double] ?? [:]).filter { $0.value > Date().timeIntervalSince1970 - 86_400 }
        if let alt = plan[schluessel], alt <= Date().timeIntervalSince1970 { return }
        guard los.timeIntervalSinceNow > -300 else { return }
        let inhalt = UNMutableNotificationContent()
        inhalt.title = m.titel
        inhalt.body = m.text
        inhalt.sound = .default
        let sofort = los.timeIntervalSinceNow < 1
        plan[schluessel] = sofort ? Date().timeIntervalSince1970 : los.timeIntervalSince1970
        UserDefaults.standard.set(plan, forKey: planSchluessel)
        _ = try? await mitte.add(UNNotificationRequest(identifier: id, content: inhalt, trigger: sofort ? nil : UNTimeIntervalNotificationTrigger(timeInterval: los.timeIntervalSinceNow, repeats: false)))
    }

    #if DEBUG
    private func probeLaufen() async {
        let mitte = UNUserNotificationCenter.current()
        _ = try? await mitte.requestAuthorization(options: [.provisional])
        let recht = await mitte.notificationSettings().authorizationStatus.rawValue
        log.notice("Probe Recht \(recht)")
        while true {
            for r in await mitte.pendingNotificationRequests() where r.identifier.hasPrefix(AbfahrtLogik.kennung) {
                log.notice("Probe geplant \((r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()?.formatted(date: .omitted, time: .standard) ?? "-", privacy: .public): \(r.content.title, privacy: .public) · \(r.content.body, privacy: .public)")
            }
            for n in await mitte.deliveredNotifications() where n.request.identifier.hasPrefix(AbfahrtLogik.kennung) {
                log.notice("Probe zugestellt \(n.date.formatted(date: .omitted, time: .standard), privacy: .public): \(n.request.content.title, privacy: .public) · \(n.request.content.body, privacy: .public)")
            }
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
    #endif

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in await Abfahrt.shared.rechnen() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let immer = manager.authorizationStatus == .authorizedAlways
        Task { @MainActor in
            if immer { Abfahrt.shared.ort.startMonitoringSignificantLocationChanges() }
            await Abfahrt.shared.rechnen(neu: true)
        }
    }
}
