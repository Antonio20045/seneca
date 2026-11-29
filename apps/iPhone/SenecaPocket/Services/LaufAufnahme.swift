import AVFoundation
import CoreLocation
import Foundation
import HealthKit
import os

struct LaufPlan: Codable, Equatable {
    var titel: String
    var km: Double?
    var pace: Double?

    static func aus(_ n: LaufDaten.Naechster?, jetzt: Date) -> LaufPlan? {
        guard let n, let d = n.datum else { return nil }
        var heute = d.hasPrefix(LaufRechnen.datum(jetzt, "yyyy-MM-dd"))
        #if DEBUG
        heute = heute || ProcessInfo.processInfo.environment["SENECA_DEMO"] == "1"
        #endif
        guard heute else { return nil }
        let text = [n.name, n.beschreibung].compactMap { $0 }.joined(separator: " ")
        let km = text.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*km/).flatMap { Double(String($0.1).replacingOccurrences(of: ",", with: ".")) }
        let pace = text.firstMatch(of: /(\d{1,2}):(\d{2})/).flatMap { m in Double(String(m.1)).flatMap { a in Double(String(m.2)).map { a * 60 + $0 } } }
        return LaufPlan(titel: n.name ?? n.beschreibung ?? "Lauf vom Trainer", km: km, pace: pace)
    }
}

struct LaufOrt: Codable, Equatable {
    var t: Date
    var la: Double
    var lo: Double
    var h: Double?
    var g: Double
    var m: Double
    var s: Int
}

struct LaufAbschnitt: Codable, Equatable {
    var von: Date
    var bis: Date?
}

struct LaufAufzeichnung: Codable, Equatable {
    var start: Date
    var plan: LaufPlan?
    var punkte: [LaufOrt] = []
    var abschnitte: [LaufAbschnitt]
    var meter = 0.0
    var aufstieg = 0.0
    var km: [Double] = []
    var puls: [[Double]] = []
    var pulsLive: [[Double]]?
    var pausiert: Date?
    var auto = false
    var gerettet = false
    var kg: Double?
    var ende: Date?
    var gespeichert: String?

    func aktiv(_ jetzt: Date) -> Double {
        abschnitte.reduce(0) { $0 + ($1.bis ?? ende ?? jetzt).timeIntervalSince($1.von) }
    }

    func paceJetzt(_ jetzt: Date) -> Double? {
        guard pausiert == nil, let b = punkte.last, jetzt.timeIntervalSince(b.t) < 15,
              let a = punkte.last(where: { $0.s == b.s && b.t.timeIntervalSince($0.t) >= 20 }), b.m - a.m > 20 else { return nil }
        return b.t.timeIntervalSince(a.t) / (b.m - a.m) * 1000
    }

    var kcal: Double { meter / 1000 * (kg ?? LaufAufnahme.standardGewicht) }

    var splits: [Double] { zip(km, [0] + km).map { $0 - $1 } }

    var pulsMittel: Double? { puls.isEmpty ? nil : puls.reduce(0) { $0 + $1[1] } / Double(puls.count) }

    var verlauf: [(m: Double, pace: Double?, hoehe: Double?)] {
        guard meter > 200 else { return [] }
        let schritt = max(50, meter / 120)
        var r: [(m: Double, pace: Double?, hoehe: Double?)] = [], letzter: LaufOrt?
        for p in punkte where p.m - (letzter?.m ?? -1e9) >= schritt {
            let pace = letzter.flatMap { l in l.s == p.s && p.m > l.m ? p.t.timeIntervalSince(l.t) / (p.m - l.m) * 1000 : nil }
            r.append((p.m, pace, p.h))
            letzter = p
        }
        return r
    }
}

@MainActor
final class LaufAufnahme: NSObject, ObservableObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = LaufAufnahme()
    enum Phase: Equatable { case aus, bereit, zaehlt(Int), laeuft, fertig }

    @Published private(set) var phase = Phase.aus
    @Published private(set) var lauf: LaufAufzeichnung?
    @Published private(set) var genauigkeit: Double?
    @Published private(set) var standortAus = false
    @Published private(set) var speicherStand: String?
    @Published var plan: LaufPlan?
    @Published var trainerGewaehlt = true
    @Published var autoPause = UserDefaults.standard.object(forKey: "lauf.autopause") as? Bool ?? true { didSet { UserDefaults.standard.set(autoPause, forKey: "lauf.autopause") } }
    @Published var ansagen = UserDefaults.standard.object(forKey: "lauf.ansagen") as? Bool ?? true { didSet { UserDefaults.standard.set(ansagen, forKey: "lauf.ansagen") } }
    private(set) var liste: [LaufDaten.Zeile] = []
    static let standardGewicht = 75.0
    private var gewicht = LaufAufnahme.standardGewicht

    private let ort = CLLocationManager()
    private let stimme = AVSpeechSynthesizer()
    private let health = HKHealthStore()
    private let log = Logger(subsystem: "de.antonio.senecapocket", category: "lauf")
    private var sitzung: CLBackgroundActivitySession?
    private var pulsAbfrage: HKAnchoredObjectQuery?
    private var ruhigSeit: Date?
    private var gesichert = Date.distantPast
    private var liveGesetzt = Date.distantPast
    private static let datei = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
        .map { $0.appendingPathComponent("LaufAufnahme.json") } ?? FileManager.default.temporaryDirectory.appendingPathComponent("LaufAufnahme.json")

    override private init() {
        super.init()
        ort.delegate = self
        stimme.delegate = self
        PulsGurt.shared.neu = { [weak self] bpm, t in self?.pulsLive(bpm, t) }
        ort.activityType = .fitness
        ort.desiredAccuracy = kCLLocationAccuracyBest
        ort.distanceFilter = kCLDistanceFilterNone
        ort.pausesLocationUpdatesAutomatically = false
        guard let d = try? Data(contentsOf: Self.datei), var l = try? JSONDecoder().decode(LaufAufzeichnung.self, from: d) else { return }
        if l.ende == nil {
            if l.pausiert == nil {
                let t = l.punkte.last?.t ?? l.start
                l.pausiert = t
                l.abschnitte[l.abschnitte.count - 1].bis = t
            }
            l.gerettet = true
            l.auto = false
            lauf = l
            phase = .laeuft
            ortStarten(hintergrund: true)
            PulsGurt.shared.starten()
            log.notice("LAUF gerettet: \(l.meter, privacy: .public) m")
        } else if l.gespeichert == nil {
            lauf = l
            phase = .fertig
            Task { await speichern() }
        }
    }

    func vorbereiten(plan: LaufPlan?, liste: [LaufDaten.Zeile]) {
        guard phase == .aus else { return }
        self.plan = plan
        self.liste = liste
        trainerGewaehlt = plan != nil
        phase = .bereit
        if ort.authorizationStatus == .notDetermined { ort.requestWhenInUseAuthorization() }
        standortAus = [.denied, .restricted].contains(ort.authorizationStatus)
        ortStarten(hintergrund: false)
        PulsGurt.shared.starten()
        Task {
            try? await health.requestAuthorization(toShare: [.workoutType(), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate), HKSeriesType.workoutRoute()],
                                                   read: [.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.bodyMass), HKSeriesType.workoutRoute()])
            gewicht = await gewichtLaden()
        }
    }

    private func gewichtLaden() async -> Double {
        guard HKHealthStore.isHealthDataAvailable() else { return Self.standardGewicht }
        return await withCheckedContinuation { c in
            let q = HKSampleQuery(sampleType: HKQuantityType(.bodyMass), predicate: nil, limit: 1,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, s, _ in
                let kg = (s?.first as? HKQuantitySample)?.quantity.doubleValue(for: .gramUnit(with: .kilo))
                c.resume(returning: kg.flatMap { (30...250).contains($0) ? $0 : nil } ?? Self.standardGewicht)
            }
            health.execute(q)
        }
    }

    func abbrechen() {
        guard phase == .bereit else { return }
        ort.stopUpdatingLocation()
        PulsGurt.shared.beenden()
        phase = .aus
    }

    func starten() {
        guard phase == .bereit else { return }
        Task {
            for n in [3, 2, 1] {
                phase = .zaehlt(n)
                Haptik.auswahl()
                try? await Task.sleep(for: .seconds(1))
            }
            let jetzt = Date()
            lauf = LaufAufzeichnung(start: jetzt, plan: trainerGewaehlt ? plan : nil, abschnitte: [.init(von: jetzt)], kg: gewicht)
            phase = .laeuft
            ortStarten(hintergrund: true)
            pulsStarten(ab: jetzt)
            sagen("Los geht's.")
            sichern()
        }
    }

    func pause(auto: Bool = false, um zeit: Date = Date()) {
        guard phase == .laeuft, var l = lauf, l.pausiert == nil else { return }
        l.pausiert = zeit
        l.auto = auto
        l.abschnitte[l.abschnitte.count - 1].bis = zeit
        lauf = l
        log.notice("LAUF pause auto=\(auto, privacy: .public) m=\(l.meter, privacy: .public)")
        if auto { sagen("Auto-Pause.") }
        sichern()
    }

    func fortsetzen() {
        guard phase == .laeuft, var l = lauf, l.pausiert != nil else { return }
        let war = l.auto
        l.pausiert = nil
        l.auto = false
        l.gerettet = false
        l.abschnitte.append(.init(von: Date()))
        lauf = l
        ruhigSeit = nil
        if sitzung == nil { ortStarten(hintergrund: true) }
        if pulsAbfrage == nil { pulsStarten(ab: l.start) }
        PulsGurt.shared.starten()
        log.notice("LAUF weiter m=\(l.meter, privacy: .public)")
        if war { sagen("Weiter.") }
        sichern()
    }

    func beenden() {
        guard phase == .laeuft, var l = lauf else { return }
        let jetzt = l.pausiert ?? Date()
        if l.abschnitte.last?.bis == nil { l.abschnitte[l.abschnitte.count - 1].bis = jetzt }
        l.ende = jetzt
        l.pausiert = nil
        lauf = l
        phase = .fertig
        ort.stopUpdatingLocation()
        ort.allowsBackgroundLocationUpdates = false
        sitzung?.invalidate()
        sitzung = nil
        pulsAbfrage.map(health.stop)
        pulsAbfrage = nil
        PulsGurt.shared.beenden()
        sagen("Lauf beendet. \(Self.km(l.meter)) in \(Self.sprechen(l.aktiv(jetzt))).")
        sichern()
        Task { await LiveAnzeige.shared.lauf(nil) }
        Task { await speichern() }
    }

    func schliessen() {
        guard phase == .fertig else { return }
        try? FileManager.default.removeItem(at: Self.datei)
        lauf = nil
        speicherStand = nil
        phase = .aus
    }

    private func ortStarten(hintergrund: Bool) {
        if hintergrund {
            ort.allowsBackgroundLocationUpdates = true
            ort.showsBackgroundLocationIndicator = true
            sitzung = sitzung ?? CLBackgroundActivitySession()
        }
        ort.startUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { standortAus = [.denied, .restricted].contains(manager.authorizationStatus) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { locations.forEach(neu) }
    }

    private func neu(_ o: CLLocation) {
        genauigkeit = o.horizontalAccuracy >= 0 ? o.horizontalAccuracy : nil
        guard phase == .laeuft, var l = lauf, o.horizontalAccuracy >= 0, o.horizontalAccuracy <= 30, abs(o.timestamp.timeIntervalSinceNow) < 10 else { return }
        let vorher = l.punkte.last
        let abschnitt = l.abschnitte.count
        let strecke = vorher.map { o.distance(from: CLLocation(latitude: $0.la, longitude: $0.lo)) } ?? 0
        let tempo = o.speed >= 0 ? o.speed : vorher.map { strecke / max(1, o.timestamp.timeIntervalSince($0.t)) } ?? 0
        if l.pausiert != nil {
            if l.auto, autoPause, tempo > 1.5 { fortsetzen() }
            return
        }
        let gleich = vorher?.s == abschnitt
        guard !gleich || o.timestamp > vorher!.t else { return }
        if gleich { l.meter += strecke }
        if gleich, let h = vorher?.h, o.verticalAccuracy >= 0, o.verticalAccuracy <= 15, o.altitude > h { l.aufstieg += o.altitude - h }
        l.punkte.append(LaufOrt(t: o.timestamp, la: o.coordinate.latitude, lo: o.coordinate.longitude, h: o.verticalAccuracy >= 0 ? o.altitude : nil, g: o.horizontalAccuracy, m: l.meter, s: abschnitt))
        let neueKm = Int(l.meter / 1000) > l.km.count
        if neueKm { l.km.append(l.aktiv(o.timestamp)) }
        lauf = l
        if neueKm { kmAnsage(l) }
        if autoPause, l.meter > 30 {
            if tempo < 0.6 {
                ruhigSeit = ruhigSeit ?? o.timestamp
                if let r = ruhigSeit, o.timestamp.timeIntervalSince(r) >= 6 { pause(auto: true, um: r) }
            } else { ruhigSeit = nil }
        }
        if Date().timeIntervalSince(gesichert) >= 10 { sichern() }
        if Date().timeIntervalSince(liveGesetzt) >= 15 { live() }
    }

    private func kmAnsage(_ l: LaufAufzeichnung) {
        guard let zeit = l.km.last else { return }
        let n = l.km.count
        let pace = zeit - (l.km.dropLast().last ?? 0)
        var satz = "\(n) Kilometer. Zeit \(Self.sprechen(zeit)). Pace \(Self.sprechen(pace))."
        if let p = l.plan?.pace {
            let d = Int((pace - p).rounded())
            satz += abs(d) < 5 ? " Genau im Ziel." : " Ziel \(LaufRechnen.pace(p)), \(abs(d)) Sekunden \(d < 0 ? "schneller" : "langsamer")."
        }
        if let z = l.plan?.km {
            if Double(n) >= z && Double(n - 1) < z { satz += " Ziel erreicht." } else if Double(n) < z { satz += " Noch \(Self.km((z - Double(n)) * 1000))." }
        }
        sagen(satz)
    }

    private func sagen(_ text: String) {
        log.notice("LAUF-ANSAGE: \(text, privacy: .public)")
        guard ansagen else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "de-DE")
        stimme.speak(u)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !stimme.isSpeaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    private func pulsStarten(ab start: Date) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let pred = HKQuery.predicateForSamples(withStart: start, end: nil)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let nehmen: @Sendable ([HKSample]?) -> Void = { proben in
            let werte = (proben as? [HKQuantitySample] ?? []).map { [$0.startDate.timeIntervalSince(start), $0.quantity.doubleValue(for: bpm)] }
            guard !werte.isEmpty else { return }
            Task { @MainActor in
                guard var l = LaufAufnahme.shared.lauf, l.ende == nil else { return }
                l.puls = (l.puls + werte).sorted { $0[0] < $1[0] }
                LaufAufnahme.shared.lauf = l
            }
        }
        let q = HKAnchoredObjectQuery(type: HKQuantityType(.heartRate), predicate: pred, anchor: nil, limit: HKObjectQueryNoLimit) { _, s, _, _, _ in nehmen(s) }
        q.updateHandler = { _, s, _, _, _ in nehmen(s) }
        health.execute(q)
        pulsAbfrage = q
    }

    private func pulsLive(_ bpm: Int, _ t: Date) {
        guard phase == .laeuft, var l = lauf, l.pausiert == nil, l.ende == nil else { return }
        let s = t.timeIntervalSince(l.start)
        guard s - (l.pulsLive?.last?[0] ?? -10) >= 3 else { return }
        l.pulsLive = (l.pulsLive ?? []) + [[s, Double(bpm)]]
        l.puls = (l.puls + [[s, Double(bpm)]]).sorted { $0[0] < $1[0] }
        lauf = l
    }

    func pulsJetzt(_ jetzt: Date) -> Double? {
        if let b = PulsGurt.shared.bpm, jetzt.timeIntervalSince(PulsGurt.shared.letzter) < 10 { return Double(b) }
        guard let l = lauf, let p = l.puls.last, jetzt.timeIntervalSince(l.start) - p[0] < 120 else { return nil }
        return p[1]
    }

    private func sichern() {
        gesichert = Date()
        guard let l = lauf, let d = try? JSONEncoder().encode(l) else { return }
        try? d.write(to: Self.datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func live() {
        liveGesetzt = Date()
        guard let l = lauf, phase == .laeuft else { return }
        let jetzt = Date()
        let schnitt = l.meter > 50 ? l.aktiv(jetzt) / l.meter * 1000 : nil
        let z = SenecaLive.ContentState(art: "lauf", titel: "\(LaufRechnen.zahl(l.meter / 1000, 2)) km · \(LaufRechnen.dauer(l.aktiv(jetzt)))",
                                        unter: l.pausiert != nil ? "Pausiert" : "Pace \(LaufRechnen.pace(l.paceJetzt(jetzt))) · Ø \(LaufRechnen.pace(schnitt)) /km",
                                        insel: "\(LaufRechnen.zahl(l.meter / 1000, 1)) km", kopf: "LAUFEN")
        Task { await LiveAnzeige.shared.lauf(z) }
    }

    private func speichern() async {
        guard var l = lauf, let ende = l.ende, l.gespeichert == nil else { return }
        guard l.meter >= 50 else { speicherStand = "Zu kurz zum Speichern."; return }
        speicherStand = "Speichert …"
        do {
            let k = HKWorkoutConfiguration()
            k.activityType = .running
            k.locationType = .outdoor
            let b = HKWorkoutBuilder(healthStore: health, configuration: k, device: .local())
            try await b.beginCollection(at: l.start)
            var proben: [HKSample] = []
            for i in l.abschnitte.indices {
                let pkt = l.punkte.filter { $0.s == i + 1 }
                var von = pkt.first
                for p in pkt.dropFirst() where p.m - von!.m >= 50 || p == pkt.last {
                    proben.append(HKQuantitySample(type: HKQuantityType(.distanceWalkingRunning), quantity: HKQuantity(unit: .meter(), doubleValue: p.m - von!.m), start: von!.t, end: max(p.t, von!.t)))
                    von = p
                }
            }
            let bpm = HKUnit.count().unitDivided(by: .minute())
            if health.authorizationStatus(for: HKQuantityType(.heartRate)) == .sharingAuthorized {
                proben += (l.pulsLive ?? []).map { HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: bpm, doubleValue: $0[1]), start: l.start.addingTimeInterval($0[0]), end: l.start.addingTimeInterval($0[0])) }
            }
            if l.kcal >= 1, let e = l.ende { proben.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: l.kcal.rounded()), start: l.start, end: e)) }
            if !proben.isEmpty { try await b.addSamples(proben) }
            let pausen = zip(l.abschnitte, l.abschnitte.dropFirst()).flatMap { a, b in
                [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: a.bis ?? b.von, duration: 0), metadata: nil),
                 HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: b.von, duration: 0), metadata: nil)]
            }
            if !pausen.isEmpty { try await b.addWorkoutEvents(pausen) }
            try await b.addMetadata([HKMetadataKeyIndoorWorkout: false, HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: l.aufstieg.rounded())])
            try await b.endCollection(at: ende)
            guard let w = try await b.finishWorkout() else { throw CocoaError(.fileWriteUnknown) }
            let r = HKWorkoutRouteBuilder(healthStore: health, device: .local())
            let orte = l.punkte.map { CLLocation(coordinate: .init(latitude: $0.la, longitude: $0.lo), altitude: $0.h ?? 0, horizontalAccuracy: $0.g, verticalAccuracy: $0.h == nil ? -1 : 10, timestamp: $0.t) }
            if !orte.isEmpty { try await r.insertRouteData(orte) }
            _ = try await r.finishRoute(with: w, metadata: nil)
            l.gespeichert = w.uuid.uuidString
            lauf = l
            sichern()
            log.notice("LAUF gespeichert \(w.uuid.uuidString, privacy: .public) m=\(l.meter, privacy: .public) orte=\(orte.count, privacy: .public)")
            speicherStand = "In Apple Health gespeichert"
            await StatHealthSync.shared.abgleichen(grund: .sofort, fragen: false)
            let gemeldet = StatHealthSync.shared.stand.gemeldet.contains(w.uuid.uuidString)
            log.notice("LAUF an Seneca gemeldet=\(gemeldet, privacy: .public)")
            speicherStand = gemeldet ? "In Apple Health gespeichert · an Seneca geschickt" : "In Apple Health gespeichert · geht beim nächsten Abgleich an Seneca"
        } catch {
            log.error("LAUF speichern fehlgeschlagen: \(error.localizedDescription, privacy: .public)")
            speicherStand = "Nicht in Apple Health gespeichert (\(error.localizedDescription)). Der Lauf bleibt auf dem iPhone, Seneca versucht es beim nächsten Öffnen."
        }
    }

    static func km(_ meter: Double) -> String {
        meter < 1000 ? "\(Int(meter.rounded())) Meter" : "\(LaufRechnen.zahl(meter / 1000, 2)) Kilometer"
    }

    static func sprechen(_ s: Double) -> String {
        let r = Int(s.rounded())
        let h = r / 3600, m = r / 60 % 60, sek = r % 60
        return [h > 0 ? "\(h) \(h == 1 ? "Stunde" : "Stunden")" : nil, "\(m) \(m == 1 ? "Minute" : "Minuten")", sek > 0 ? "\(sek)" : nil].compactMap { $0 }.joined(separator: " ")
    }
}
