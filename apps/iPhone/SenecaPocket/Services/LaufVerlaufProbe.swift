#if DEBUG
import CoreLocation
import HealthKit

enum LaufVerlaufProbe {
    static func anlegen(_ store: HKHealthStore) async {
        let d = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForWorkouts(with: .running))], sortDescriptors: [], limit: 1)
        guard ((try? await d.result(for: store)) ?? []).isEmpty else { return }
        for (tage, km, minuten, radius) in [(2.0, 5.2, 29.0, 0.012), (5.0, 3.4, 20.0, 0.008), (9.0, 8.1, 47.0, 0.018)] {
            let start = Date().addingTimeInterval(-tage * 86400 - 3600), ende = start.addingTimeInterval(minuten * 60)
            let k = HKWorkoutConfiguration()
            k.activityType = .running
            let b = HKWorkoutBuilder(healthStore: store, configuration: k, device: .local())
            let bpm = HKUnit.count().unitDivided(by: .minute())
            let orte = (0...120).map { i -> CLLocation in
                let a = Double(i) / 120 * 2 * .pi
                return CLLocation(coordinate: .init(latitude: 51.2277 + radius * sin(a) * 0.8, longitude: 6.7735 + radius * 1.4 * sin(2 * a)), altitude: 40, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: start.addingTimeInterval(minuten * 60 * Double(i) / 120))
            }
            var proben: [HKSample] = [HKQuantitySample(type: HKQuantityType(.distanceWalkingRunning), quantity: HKQuantity(unit: .meter(), doubleValue: km * 1000), start: start, end: ende)]
            proben += (0..<Int(minuten * 6)).map { i in
                let t = start.addingTimeInterval(Double(i) * 10)
                return HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: bpm, doubleValue: 128 + 30 * Double(i) / (minuten * 6) + 6 * sin(Double(i) / 9)), start: t, end: t)
            }
            do {
                try await b.beginCollection(at: start)
                try await b.addSamples(proben)
                try await b.endCollection(at: ende)
                guard let w = try await b.finishWorkout() else { continue }
                let r = HKWorkoutRouteBuilder(healthStore: store, device: .local())
                try await r.insertRouteData(orte)
                _ = try await r.finishRoute(with: w, metadata: nil)
            } catch { continue }
        }
    }
}
#endif
