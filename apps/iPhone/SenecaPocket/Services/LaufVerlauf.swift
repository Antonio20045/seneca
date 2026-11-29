import CoreLocation
import Foundation
import HealthKit

struct MeinLauf: Identifiable, Equatable {
    var id: String
    var start: Date
    var meter: Double
    var s: Double
    var quelle: String
    var pace: Double? { meter > 50 ? s / meter * 1000 : nil }
}

struct LaufDetail {
    var orte: [CLLocation] = []
    var km: [Double] = []
    var puls: [[Double]] = []
    var aufstieg = 0.0
    var pulsMittel: Double? { puls.isEmpty ? nil : puls.reduce(0) { $0 + $1[1] } / Double(puls.count) }
    var pulsMax: Double? { puls.map { $0[1] }.max() }
}

enum LaufVerlaufRechnen {
    static func km(_ orte: [CLLocation]) -> [Double] {
        var summe = 0.0, zeiten: [Double] = [], letzteGrenze = orte.first?.timestamp
        for (a, b) in zip(orte, orte.dropFirst()) {
            let d = b.distance(from: a)
            while d > 0, Double(zeiten.count + 1) * 1000 <= summe + d, let von = letzteGrenze {
                let anteil = (Double(zeiten.count + 1) * 1000 - summe) / d
                let t = a.timestamp.addingTimeInterval(b.timestamp.timeIntervalSince(a.timestamp) * anteil)
                zeiten.append(t.timeIntervalSince(von))
                letzteGrenze = t
            }
            summe += d
        }
        return zeiten
    }

    static func form(_ orte: [CLLocation], punkte: Int = 48) -> [[Double]] {
        guard orte.count > 1 else { return [] }
        let schritt = max(1, orte.count / punkte)
        let p = stride(from: 0, to: orte.count, by: schritt).map { orte[$0].coordinate }
        let breit = cos((p.map(\.latitude).reduce(0, +) / Double(p.count)) * .pi / 180)
        let xs = p.map { $0.longitude * breit }, ys = p.map { -$0.latitude }
        let (x0, x1, y0, y1) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
        let g = max(x1 - x0, y1 - y0, 1e-9), dx = (100 - 94 * (x1 - x0) / g) / 2, dy = (100 - 94 * (y1 - y0) / g) / 2
        return zip(xs, ys).map { [dx + 94 * ($0 - x0) / g, dy + 94 * ($1 - y0) / g] }
    }

    static func ausduennen(_ werte: [[Double]], auf n: Int = 140) -> [[Double]] {
        guard werte.count > n else { return werte }
        return stride(from: 0, to: werte.count, by: werte.count / n + (werte.count % n == 0 ? 0 : 1)).map { werte[$0] }
    }
}

@MainActor
final class LaufVerlauf: ObservableObject {
    @Published private(set) var laeufe: [MeinLauf]?
    @Published private(set) var formen: [String: [[Double]]] = [:]
    @Published private(set) var fehlt = false
    private let store = HKHealthStore()
    private var workouts: [String: HKWorkout] = [:]

    func laden() async {
        guard HKHealthStore.isHealthDataAvailable() else { laeufe = []; fehlt = true; return }
        let lesen: Set<HKObjectType> = [.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning)]
        var schreiben: Set<HKSampleType> = []
        #if DEBUG
        if ProcessInfo.processInfo.environment["SENECA_DEMO_PROBELAEUFE"] == "1" {
            schreiben = [.workoutType(), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.heartRate), HKSeriesType.workoutRoute()]
        }
        #endif
        if schreiben.isEmpty { await HealthStatistik.anfragen() } else { try? await store.requestAuthorization(toShare: schreiben, read: lesen) }
        #if DEBUG
        if !schreiben.isEmpty { await LaufVerlaufProbe.anlegen(store) }
        #endif
        let d = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForWorkouts(with: .running))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 400)
        let ws = (try? await d.result(for: store)) ?? []
        workouts = Dictionary(ws.map { ($0.uuid.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        laeufe = ws.map { w in
            let m = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? w.totalDistance?.doubleValue(for: .meter()) ?? 0
            return MeinLauf(id: w.uuid.uuidString, start: w.startDate, meter: m, s: w.duration, quelle: w.sourceRevision.source.name)
        }
        fehlt = ws.isEmpty
    }

    func formLaden(_ id: String) async {
        guard formen[id] == nil, let w = workouts[id] else { return }
        formen[id] = LaufVerlaufRechnen.form(await orte(w))
    }

    func detail(_ id: String) async -> LaufDetail {
        guard let w = workouts[id] else { return LaufDetail() }
        var r = LaufDetail()
        r.orte = await orte(w)
        r.km = LaufVerlaufRechnen.km(r.orte)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: w.startDate, end: w.endDate))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 6000)
        r.puls = ((try? await d.result(for: store)) ?? []).map { [$0.startDate.timeIntervalSince(w.startDate), $0.quantity.doubleValue(for: bpm)] }
        r.aufstieg = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter()) ?? 0
        return r
    }

    private func orte(_ w: HKWorkout) async -> [CLLocation] {
        let d = HKSampleQueryDescriptor(predicates: [HKSamplePredicate.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: w))], sortDescriptors: [])
        var alle: [CLLocation] = []
        for case let route as HKWorkoutRoute in (try? await d.result(for: store)) ?? [] {
            do { for try await l in HKWorkoutRouteQueryDescriptor(route).results(for: store) { alle.append(l) } } catch { continue }
        }
        return alle.sorted { $0.timestamp < $1.timestamp }
    }
}
