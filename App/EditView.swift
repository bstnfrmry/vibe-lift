import LiftCore
import SwiftUI

/// The small changes you make to a session yourself.
struct SessionMenu: View {
    enum Sheet: String, Identifiable { case add, order; var id: String { rawValue } }
    let session: Session
    @EnvironmentObject private var store: Store
    @State private var sheet: Sheet?

    var body: some View {
        Menu {
            if session.kind == .lift {
                Button("Add an exercise", systemImage: "plus") { sheet = .add }
                Button("Reorder", systemImage: "arrow.up.arrow.down") { sheet = .order }
            }
            // A recorded run or ride already knows its day.
            if store.log(session).workout == nil {
                Menu("Move to another day", systemImage: "calendar") {
                    ForEach(0..<7, id: \.self) { i in
                        let d = session.date.monday.adding(i)
                        if d != session.date { Button(d.date.formatted(.dateTime.weekday(.wide))) { store.move(session, to: d) } }
                    }
                }
            }
        } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 36, height: 40, alignment: .trailing).contentShape(.rect) }
            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Change \(session.title)")
            .sheet(item: $sheet) { s in
                Group { switch s { case .add: AddExercise(session: session); case .order: Reorder(session: session) } }
                    .environmentObject(store).fontDesign(.rounded)
            }
    }
}

private struct Reorder: View {
    let session: Session
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var all: [Exercise] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(all) { Text($0.name) }
                    .onMove { from, to in all.move(fromOffsets: from, toOffset: to); store.reorder(session, all.map(\.id)) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { all = session.exercises ?? [] }
    }
}

private struct AddExercise: View {
    let session: Session
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var load = 0.0
    @State private var bodyweight = false
    @State private var sets = 3
    @State private var reps = 10
    @FocusState private var typing: Bool

    /// What you've done before and isn't in this session, latest first.
    private var known: [ExerciseLog] {
        let here = Set((session.exercises ?? []).map { History.key($0.name) })
        var seen: [String: (day: Day, log: ExerciseLog)] = [:]
        for l in store.saved.logs.values {
            for e in l.exercises where !e.reps.isEmpty {
                let k = History.key(e.name)
                if !here.contains(k), seen[k].map({ $0.day < l.date }) ?? true { seen[k] = (l.date, e) }
            }
        }
        return seen.values.sorted { ($0.day, $1.log.name) > ($1.day, $0.log.name) }.map(\.log)
    }

    var body: some View {
        let typed = History.key(name), found = known.filter { typed.isEmpty || (History.key($0.name).contains(typed) && $0.name != name) }.prefix(5)
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).focused($typing).autocorrectionDisabled()
                    ForEach(Array(found)) { e in
                        Button { use(e) } label: {
                            HStack { Text(e.name); Spacer(); Text(Format.load(e.load, bodyweight: e.bodyweight) + "  ·  " + Format.reps(e.reps)).foregroundStyle(.secondary) }.font(.subheadline).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }
                Section {
                    LabeledContent(bodyweight ? "Added weight, kg" : "Weight, kg") { TextField("Weight", value: $load, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    Toggle("Bodyweight", isOn: $bodyweight)
                    Stepper("Sets: \(sets)", value: $sets, in: 1...20)
                    Stepper("Reps: \(reps)", value: $reps, in: 1...99)
                }.monospacedDigit()
            }
            .navigationTitle("Add an exercise").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { add() }.disabled(typed.isEmpty) }
            }
        }
        .onAppear { typing = true }
    }
    private func use(_ e: ExerciseLog) {
        name = e.name; load = e.load; bodyweight = e.bodyweight == true; sets = e.reps.count; reps = max(1, e.reps.max() ?? reps)
        typing = false
    }
    private func add() {
        // The history goes by the name, so it's written the way it was before.
        let clean = known.first { History.key($0.name) == History.key(name) }?.name ?? name.trimmingCharacters(in: .whitespaces)
        let e = Exercise(id: "own-" + UUID().uuidString.prefix(8).lowercased(), name: clean, load: bodyweight ? load : max(0, load), bodyweight: bodyweight ? true : nil, sets: sets, low: reps, high: reps)
        withAnimation(.snappy) { store.add(session, e) }
        dismiss()
    }
}
