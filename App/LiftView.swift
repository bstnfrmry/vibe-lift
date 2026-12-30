import LiftCore
import SwiftUI

struct LiftView: View {
    let session: Session
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title).font(.title2.weight(.semibold))
                    if let n = session.note { Text(n).font(.subheadline).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer()
                if session.date.monday == store.today.monday, !store.isDone(session) {
                    let on = store.active == session.id, here = session.date == store.today
                    Button { on ? store.stop() : store.start(session) } label: {
                        Label(on ? "On lock screen" : here ? "Start" : "Do it today", systemImage: on ? "lock.iphone" : "play.fill").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 40)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain).foregroundStyle(on ? Color.lift : .white).glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityHint(on ? "Removes the session from the lock screen" : "Puts the session on the lock screen")
                }
                SessionMenu(session: session)
            }
            .padding(.horizontal, 6)
            let current = store.current(session)
            ForEach(session.exercises ?? []) { e in
                ExerciseCard(session: session, exercise: e, open: current?.id == e.id).id(session.id + "/" + e.id)
            }
            NoteField(text: store.log(session).note ?? "") { t in store.change(session) { $0.note = t.isEmpty ? nil : t } }
                .padding(.horizontal, 18).padding(.vertical, 14).card()
        }
        .animation(.snappy(duration: 0.4), value: store.current(session)?.id)
    }
}

struct ExerciseCard: View {
    let session: Session, exercise: Exercise, open: Bool
    @EnvironmentObject private var store: Store
    @State private var loading = false
    @State private var showing = false
    @State private var ripples = 0
    @State private var ripple = CGPoint.zero
    @State private var width = 340.0

    private var log: ExerciseLog { store.exerciseLog(session, exercise) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if open { full } else { row }
        }
        .padding(.horizontal, 18).padding(.vertical, open ? 20 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(bright: open)
        .contentShape(.rect(cornerRadius: 28))
        .onTapGesture { if !open { withAnimation(.snappy) { store.open(session, exercise); if log.isComplete { store.pick(session, exercise, set: max(0, log.sets.count - 1)) } } } }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onChange(of: log.sets) { was, now in
            // From the middle of the set that changed.
            guard let i = now.indices.last(where: { !was.indices.contains($0) || was[$0] != now[$0] }) else { return }
            ripple = CGPoint(x: 18 + (width - 36) * (Double(i) + 0.5) / Double(now.count), y: 120)
            ripples += 1
        }
        .contextMenu { menu }
        .sheet(isPresented: $loading) { LoadSheet(session: session, exercise: exercise).environmentObject(store).presentationDetents([.height(330)]).fontDesign(.rounded) }
        .sheet(isPresented: $showing) { NavigationStack { ExerciseHistory(name: exercise.name) }.environmentObject(store).fontDesign(.rounded) }
    }

    private var row: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).font(.headline).strikethrough(log.skipped == true)
                Text(Format.load(log.load, bodyweight: exercise.bodyweight) + "  ·  " + exercise.target).font(.subheadline).foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 8)
            if log.skipped == true { Text("Skipped").font(.subheadline).foregroundStyle(.secondary) } else {
                HStack(spacing: 6) {
                    ForEach(Array(log.sets.enumerated()), id: \.offset) { i, r in
                        if i > 0, r != nil, log.sets[i - 1] != nil { Text("/").font(.subheadline).foregroundStyle(.white.opacity(0.3)) }
                        if let r { Text("\(r)").font(.headline).monospacedDigit().foregroundStyle(Color.lift) } else { Circle().fill(.white.opacity(0.18)).frame(width: 7, height: 7).frame(minWidth: 20) }
                    }
                }
            }
        }
        .opacity(log.isComplete ? 0.75 : 1)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var full: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.name).font(.title3.weight(.semibold))
                Text(exercise.target + (exercise.failure == true ? "  ·  to failure" : "")).font(.subheadline).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Menu { menu } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 32, alignment: .trailing).contentShape(.rect) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("More for \(exercise.name)")
        }
        // Only this part ripples: shaders can't draw text fields and menus.
        VStack(alignment: .leading, spacing: 18) {
            Button { loading = true } label: {
                Text(Format.load(log.load, bodyweight: exercise.bodyweight)).font(.system(size: 50, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    .foregroundStyle(LinearGradient(colors: [.white, .lift], startPoint: .top, endPoint: .bottom)).contentTransition(.numericText(value: log.load))
            }
            .buttonStyle(.plain).accessibilityHint("Changes the weight")
            .padding(.vertical, -6)
            HStack(spacing: 12) {
                let next = store.next(session, exercise)
                ForEach(Array(log.sets.enumerated()), id: \.offset) { i, r in
                    Button { store.pick(session, exercise, set: i) } label: { SetPill(reps: r, offer: next?.set == i ? next?.reps : nil) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Set \(i + 1), \(r.map { "\($0) reps" } ?? "to do")")
                        .contextMenu { if r != nil { Button("Clear this set", systemImage: "eraser") { withAnimation { store.clear(session, exercise, set: i) } } } }
                }
            }
        }
        .padding(18)
        .modifier(Ripple(trigger: ripples, origin: ripple))
        .padding(-18)
        if let last = store.last(exercise, before: session.date) {
            Button { showing = true } label: {
                IconRow(icon: "clock.arrow.circlepath") {
                    Text("Last  " + Format.load(last.log.load, bodyweight: exercise.bodyweight) + "  ·  " + Format.reps(last.log.reps)).foregroundStyle(.white.opacity(0.6))
                }.contentShape(.rect)
            }.buttonStyle(.plain)
        }
        if let n = exercise.note { Text(n).font(.subheadline).foregroundStyle(.white.opacity(0.8)) }
        NoteField(text: log.note ?? "") { store.setNote(session, exercise, $0) }
    }

    @ViewBuilder private var menu: some View {
        Button("History", systemImage: "chart.xyaxis.line") { showing = true }
        Button("Change weight", systemImage: "scalemass") { loading = true }
        Button("Add a set", systemImage: "plus") { withAnimation { store.addSet(session, exercise) } }
        if log.skipped == true { Button("Don't skip", systemImage: "arrow.uturn.backward") { withAnimation { store.skip(session, exercise, false) } } } else {
            Button("Skip", systemImage: "forward.end") { withAnimation { store.skip(session, exercise, true) } }
        }
        if store.isOwn(session, exercise) { Button("Remove", systemImage: "trash", role: .destructive) { withAnimation { store.remove(session, exercise) } } }
    }
}

struct SetPill: View {
    let reps: Int?, offer: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            if reps != nil { RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [.lift, .liftDeep], startPoint: .topLeading, endPoint: .bottomTrailing)).transition(.scale(scale: 0.3).combined(with: .opacity)) } else { RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.06)) }
            if offer != nil {
                RoundedRectangle(cornerRadius: 20).strokeBorder(reps == nil ? Color.lift : .white, lineWidth: 2)
                    .phaseAnimator(still ? [1.0] : [0.35, 1.0]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 1.1) }
            }
            if let n = offer ?? reps {
                Text("\(n)").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(reps == nil ? 0.6 : 1)).contentTransition(.numericText(value: Double(n)))
            }
        }
        .frame(height: 66).frame(maxWidth: .infinity)
        .shadow(color: reps == nil ? .clear : .liftDeep.opacity(0.35), radius: 10, y: 4)
        .animation(.bouncy(duration: 0.45, extraBounce: 0.15), value: reps)
        .animation(.snappy(duration: 0.2), value: offer)
    }
}

/// Always under the thumb: the next set, already filled in.
struct ConfirmBar: View {
    let session: Session, exercise: Exercise, next: Store.Next
    @EnvironmentObject private var store: Store

    var body: some View {
        let log = store.exerciseLog(session, exercise)
        VStack(spacing: 10) {
            HStack {
                Text("\(exercise.name)  ·  set \(next.set + 1) of \(log.sets.count)").font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                Spacer()
            }.padding(.horizontal, 10)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    step("minus", -1, "One rep less")
                    Button { withAnimation(.snappy) { store.confirm(session, exercise) } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark").font(.title3.weight(.bold)).symbolEffect(.bounce, value: store.beats)
                            Text("\(next.reps)").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: Double(next.reps)))
                        }.frame(maxWidth: .infinity).frame(height: 62).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).glassEffect(.regular.tint(.liftDeep.opacity(0.85)).interactive(), in: .capsule)
                    .accessibilityLabel("Confirm \(next.reps) reps").accessibilityIdentifier("confirm")
                    step("plus", 1, "One rep more")
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 6)
        .background { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.94), location: 0.22), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).padding(.top, -26).ignoresSafeArea() }
        .animation(.snappy(duration: 0.2), value: next)
        .sensoryFeedback(.impact(weight: .heavy), trigger: store.beats)
        .sensoryFeedback(.selection, trigger: next.reps)
    }
    private func step(_ icon: String, _ by: Int, _ label: String) -> some View {
        Button { store.step(session, exercise, by: by) } label: { Image(systemName: icon).font(.title3.weight(.semibold)).frame(width: 74, height: 62).contentShape(.capsule) }
            .buttonStyle(.plain).buttonRepeatBehavior(.enabled).glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel(label)
    }
}

struct LoadSheet: View {
    let session: Session, exercise: Exercise
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var load = 0.0
    @AppStorage("step") private var step = 2.5

    var body: some View {
        VStack(spacing: 22) {
            Text(exercise.name).font(.headline).foregroundStyle(.secondary)
            HStack {
                button("minus", -step)
                TextField("Weight", value: $load, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad).multilineTextAlignment(.center)
                    .font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: load))
                button("plus", step)
            }
            Text(exercise.bodyweight == true ? "kg on top of bodyweight" : "kg").font(.subheadline).foregroundStyle(.secondary).padding(.top, -18)
            Picker("Step", selection: $step) { ForEach([0.5, 1, 1.25, 2.5, 5], id: \.self) { Text(Format.number($0)).tag($0) } }.pickerStyle(.segmented)
            Button { store.setLoad(session, exercise, load); dismiss() } label: { Text("Done").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8) }
                .buttonStyle(.glassProminent).tint(.liftDeep)
        }
        .padding(24)
        .onAppear { load = store.exerciseLog(session, exercise).load }
        .sensoryFeedback(.selection, trigger: load)
    }
    private func button(_ icon: String, _ by: Double) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { load = exercise.bodyweight == true ? load + by : max(0, load + by) } } label: { Image(systemName: icon).font(.title2.weight(.semibold)).frame(width: 64, height: 64) }
            .buttonStyle(.plain).buttonRepeatBehavior(.enabled).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(by < 0 ? "Less" : "More")
    }
}
