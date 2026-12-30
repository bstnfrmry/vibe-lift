import LiftCore
import SwiftUI

struct CardioView: View {
    let session: Session
    @EnvironmentObject private var store: Store
    @State private var correcting = false
    private var log: SessionLog { store.log(session) }
    private var plan: String {
        [session.km.map { Format.number($0) + " km" }, session.minutes.map(Format.time), session.watts.map { Format.number($0, digits: 0) + " W" }].compactMap { $0 }.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title).font(.title2.weight(.semibold))
                    if !plan.isEmpty { Text(plan).font(.subheadline).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer()
                Image(systemName: session.kind.icon).font(.title2).foregroundStyle(Color.lift).symbolEffect(.bounce, value: store.isDone(session)).accessibilityHidden(true)
                SessionMenu(session: session)
            }
            if let w = log.workout { Numbers(workout: w) } else if log.done { reported } else {
                Button { withAnimation(.snappy) { store.change(session) { $0.done = true; $0.km = session.km; $0.minutes = session.minutes } } } label: {
                    Label("Done as planned", systemImage: "checkmark").font(.headline).frame(maxWidth: .infinity).frame(height: 58)
                }
                .buttonStyle(.plain).glassEffect(.regular.tint(Color.liftDeep.opacity(0.8)).interactive(), in: .capsule)
            }
            if let n = session.note { Text(n).font(.subheadline).foregroundStyle(.white.opacity(0.8)) }
            NoteField(text: log.note ?? "") { t in store.change(session) { $0.note = t.isEmpty ? nil : t } }
        }
        .padding(20).card(bright: true)
        .sensoryFeedback(.success, trigger: log.done) { $1 }
    }

    @ViewBuilder private var reported: some View {
        HStack(spacing: 12) {
            if session.km != nil { stepper("km", log.km ?? 0, by: 0.5) { v in store.change(session) { $0.km = v } } }
            if session.minutes != nil { stepper("min", log.minutes ?? 0, by: 5) { v in store.change(session) { $0.minutes = v } } }
        }
        HStack {
            Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(Color.lift)
            Spacer()
            Button("Undo") { withAnimation(.snappy) { store.change(session) { $0.done = false; $0.km = nil; $0.minutes = nil } } }.foregroundStyle(.secondary)
        }.font(.subheadline.weight(.medium))
    }
    private func stepper(_ unit: String, _ value: Double, by: Double, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Button { set(max(0, value - by)) } label: { Image(systemName: "minus").frame(width: 48, height: 56).contentShape(.rect) }.accessibilityLabel("Less")
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text(Format.number(value)).font(.title2.weight(.bold)).monospacedDigit().contentTransition(.numericText(value: value))
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { set(value + by) } label: { Image(systemName: "plus").frame(width: 48, height: 56).contentShape(.rect) }.accessibilityLabel("More")
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).background(.white.opacity(0.06), in: .capsule)
        .animation(.snappy(duration: 0.2), value: value).sensoryFeedback(.selection, trigger: value)
    }
}

/// What Apple Health recorded. It counts up the first time you see it.
struct Numbers: View {
    let workout: Workout
    @State private var shown = false

    var body: some View {
        let w = workout, pace = w.kind == .run ? w.km.map { Format.pace(km: $0, minutes: w.minutes) + " /km" } : nil
        let facts: [(String, String)] = [
            w.km != nil ? ("Time", Format.time(w.minutes)) : nil, pace.map { ("Pace", $0) }, w.heartRate.map { ("Heart rate", Format.number($0, digits: 0)) },
            w.watts.map { ("Power", Format.number($0, digits: 0) + " W") }, w.climb.map { ("Climb", Format.number($0, digits: 0) + " m") }, w.kcal.map { ("Energy", Format.number($0, digits: 0) + " kcal") },
        ].compactMap { $0 }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(shown ? (w.km ?? w.minutes) : 0, digits: w.km == nil ? 0 : 2)).font(.system(size: 60, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(value: shown ? 1 : 0)).foregroundStyle(LinearGradient(colors: [.white, Color.lift], startPoint: .top, endPoint: .bottom))
                Text(w.km == nil ? "min" : "km").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 16) {
                ForEach(facts, id: \.0) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.1).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        Text(f.0).font(.caption).foregroundStyle(.white.opacity(0.5))
                    }.accessibilityElement(children: .combine)
                }
            }
            Text("From \(w.source)").font(.caption).foregroundStyle(.white.opacity(0.4))
        }
        .onAppear { withAnimation(.smooth(duration: 0.9).delay(0.15)) { shown = true } }
    }
}

struct ExtraView: View {
    let log: SessionLog
    var body: some View {
        if let w = log.workout {
            VStack(alignment: .leading, spacing: 16) {
                HStack { Text(log.title).font(.title3.weight(.semibold)); Spacer(); Text("Not in the plan").font(.caption).foregroundStyle(.secondary) }
                Numbers(workout: w)
            }.padding(20).card()
        }
    }
}
