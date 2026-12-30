import Charts
import LiftCore
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    private var names: [(name: String, past: [Past])] {
        var names: [String: String] = [:]
        for l in store.saved.logs.values { for e in l.exercises where !e.reps.isEmpty { names[History.key(e.name)] = e.name } }
        return names.values.map { ($0, store.history($0)) }.sorted { ($0.past.last!.date, $1.name) > ($1.past.last!.date, $0.name) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    WeightCard()
                    ForEach(names, id: \.name) { item in
                        NavigationLink { ExerciseHistory(name: item.name) } label: {
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.headline)
                                    Text(summary(item.past.last!)).font(.subheadline).foregroundStyle(.white.opacity(0.5))
                                }
                                Spacer()
                                Chart(item.past.suffix(12)) { LineMark(x: .value("Day", $0.date.date), y: .value("Weight", $0.log.load)).interpolationMethod(.monotone).foregroundStyle(Color.lift) }
                                    .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false)).frame(width: 80, height: 34).accessibilityHidden(true)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }.padding(.horizontal, 18).padding(.vertical, 14).card().contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.padding(18)
            }
            .navigationTitle("History")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
    private func summary(_ p: Past) -> String { Format.load(p.log.load, bodyweight: p.log.bodyweight) + "  ·  " + Format.reps(p.log.reps) }
}

private struct WeightCard: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        let points = store.saved.weights.map { (day: Day($0.key), kg: $0.value) }.sorted { $0.day < $1.day }.suffix(90)
        if let now = points.last {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Weight").font(.headline)
                    Spacer()
                    Text(Format.number(now.kg, digits: 1) + " kg").font(.title2.weight(.bold)).monospacedDigit()
                }
                Chart {
                    ForEach(points, id: \.day) { p in PointMark(x: .value("Day", p.day.date), y: .value("kg", p.kg)).symbolSize(10).foregroundStyle(.white.opacity(0.25)) }
                    ForEach(points, id: \.day) { p in
                        // The average of the seven days before, which is what matters.
                        let near = points.filter { $0.day <= p.day && $0.day > p.day.adding(-7) }.map(\.kg)
                        LineMark(x: .value("Day", p.day.date), y: .value("Average", near.reduce(0, +) / Double(near.count))).interpolationMethod(.monotone).foregroundStyle(Color.lift).lineStyle(.init(lineWidth: 2.5, lineCap: .round))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false)).frame(height: 130)
                Text("Line: 7-day average").font(.caption).foregroundStyle(.white.opacity(0.4))
            }.padding(18).card()
        }
    }
}

struct ExerciseHistory: View {
    let name: String
    @EnvironmentObject private var store: Store

    var body: some View {
        let past = store.history(name)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if past.count > 1 {
                    Chart(past) { p in
                        AreaMark(x: .value("Day", p.date.date), yStart: .value("Bottom", past.map(\.log.load).min()! - 5), yEnd: .value("Weight", p.log.load)).interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [.lift.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Day", p.date.date), y: .value("Weight", p.log.load)).interpolationMethod(.monotone).foregroundStyle(Color.lift).lineStyle(.init(lineWidth: 3, lineCap: .round))
                        PointMark(x: .value("Day", p.date.date), y: .value("Weight", p.log.load)).symbolSize(28).foregroundStyle(.white)
                    }
                    .chartYScale(domain: (past.map(\.log.load).min()! - 5)...(past.map(\.log.load).max()! + 5)).chartYAxisLabel("kg").frame(height: 220).padding(18).card(bright: true)
                }
                ForEach(past.reversed()) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(p.date.date.formatted(.dateTime.day().month().year())).foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            Text(Format.load(p.log.load, bodyweight: p.log.bodyweight)).fontWeight(.semibold)
                            Text(Format.reps(p.log.reps)).fontWeight(.semibold).foregroundStyle(Color.lift).frame(minWidth: 72, alignment: .trailing)
                        }.font(.subheadline).monospacedDigit()
                        if let n = p.log.note { Text(n).font(.footnote).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 6).padding(.vertical, 5).accessibilityElement(children: .combine)
                }
                if past.isEmpty { Text("Nothing yet").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 80) }
            }.padding(18)
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                if let p = store.problem { Section { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.lift) } }
                Section {
                    LabeledContent("Mac", value: store.demo ? "Example" : Mac.saved()?.url.host()?.components(separatedBy: ".").first ?? "Not set up")
                    LabeledContent("Last sync") { if let d = store.saved.lastSync { Text(d, format: .dateTime.day().month().hour().minute()) } else { Text("Never") } }
                    LabeledContent("Waiting to be sent", value: "\(store.saved.unsent.count)")
                    Button(store.syncing ? "Syncing…" : "Sync now") { Task { await store.sync(); await store.readHealth() } }.disabled(store.syncing)
                } header: { Text("Sync") }
                Section {
                    Button("Open the Health app") { openURL(URL(string: "x-apple-health://")!) }
                } header: { Text("Apple Health") }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
}
