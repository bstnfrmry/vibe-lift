#if targetEnvironment(simulator)
import HealthKit

/// Something to read in the simulator: a 10 km run, a false start and a weight, all today.
enum TestData {
    static func add() async {
        let store = Health.store, run = HKWorkoutConfiguration()
        run.activityType = .running
        let km = HKQuantityType(.distanceWalkingRunning), heart = HKQuantityType(.heartRate), mass = HKQuantityType(.bodyMass)
        do {
            try await store.requestAuthorization(toShare: [.workoutType(), km, heart, mass], read: Health.types)
            let noon = Calendar.current.startOfDay(for: .now)
            for (start, minutes, distance) in [(60.0, 1.0, 0.1), (120, 50, 10.04)] {
                let from = noon.addingTimeInterval(start), to = from.addingTimeInterval(minutes * 60)
                let b = HKWorkoutBuilder(healthStore: store, configuration: run, device: .local())
                try await b.beginCollection(at: from)
                try await b.addSamples([HKQuantitySample(type: km, quantity: .init(unit: .meterUnit(with: .kilo), doubleValue: distance), start: from, end: to),
                                        HKQuantitySample(type: heart, quantity: .init(unit: .count().unitDivided(by: .minute()), doubleValue: 141), start: from, end: to)])
                try await b.endCollection(at: to)
                _ = try await b.finishWorkout()
            }
            try await store.save(HKQuantitySample(type: mass, quantity: .init(unit: .gramUnit(with: .kilo), doubleValue: 71.4), start: noon, end: noon))
        } catch { NSLog("test data: \(error)") }
    }
}
#endif
