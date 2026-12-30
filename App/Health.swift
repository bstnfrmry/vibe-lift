import Foundation
import HealthKit
import LiftCore

enum Health {
    static let store = HKHealthStore()
    static let types: Set<HKObjectType> = [.workoutType(), HKQuantityType(.bodyMass), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.distanceCycling), HKQuantityType(.runningPower), HKQuantityType(.cyclingPower), HKQuantityType(.activeEnergyBurned)]

    static func read(since day: Day) async throws -> (workouts: [Workout], weights: [Day: Double]) {
        guard HKHealthStore.isHealthDataAvailable() else { return ([], [:]) }
        // Asking again while the sheet is closing can hang, so only when there's something to ask.
        if try await store.statusForAuthorizationRequest(toShare: [], read: types) != .unnecessary { try await store.requestAuthorization(toShare: [], read: types) }
        let start = Calendar.current.startOfDay(for: day.date)
        let runs = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))], sortDescriptors: [SortDescriptor(\.startDate)])
        let workouts = try await runs.result(for: store).compactMap(workout)
        // Longer than the workouts, to have a line to draw.
        let from = Calendar.current.date(byAdding: .day, value: -120, to: start)!
        let mass = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
                                           sortDescriptors: [SortDescriptor(\.startDate)])
        var weights: [Day: Double] = [:]
        for s in try await mass.result(for: store) { weights[Day(s.startDate)] = (s.quantity.doubleValue(for: .gramUnit(with: .kilo)) * 100).rounded() / 100 }
        return (workouts, weights)
    }

    private static func workout(_ w: HKWorkout) -> Workout? {
        let run: Bool
        switch w.workoutActivityType { case .running: run = true; case .cycling: run = false; default: return nil }
        func stat(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, sum: Bool = false) -> Double? {
            let s = w.statistics(for: HKQuantityType(id))
            guard let v = (sum ? s?.sumQuantity() : s?.averageQuantity())?.doubleValue(for: unit), v > 0 else { return nil }
            return (v * 100).rounded() / 100
        }
        return Workout(id: w.uuid.uuidString, date: Day(w.startDate), kind: run ? .run : .ride, source: w.sourceRevision.source.name,
                       start: w.startDate, minutes: (w.duration / 0.6).rounded() / 100,
                       km: stat(run ? .distanceWalkingRunning : .distanceCycling, .meterUnit(with: .kilo), sum: true),
                       heartRate: stat(.heartRate, .count().unitDivided(by: .minute())), watts: stat(run ? .runningPower : .cyclingPower, .watt()),
                       climb: (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter()).rounded(),
                       kcal: stat(.activeEnergyBurned, .kilocalorie(), sum: true))
    }
}
