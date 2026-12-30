import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct VibeLiftLive: WidgetBundle {
    var body: some Widget { LiftActivityWidget() }
}

struct LiftActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiftActivity.self) { c in
            LockScreen(session: c.attributes.session, s: c.state)
                .activityBackgroundTint(Color(red: 0.07, green: 0.03, blue: 0.04).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.state.exercise).font(.headline).lineLimit(1)
                        Text(c.state.target).font(.caption).foregroundStyle(.secondary)
                    }.padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(c.state.load).font(.headline).foregroundStyle(Color.lift).lineLimit(1)
                        Text("Set \(c.state.set + 1) of \(c.state.sets)").font(.caption).foregroundStyle(.secondary)
                    }.padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) { Controls(session: c.attributes.session, s: c.state).padding(.top, 6) }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Color.lift)
            } compactTrailing: {
                Text("\(c.state.set + 1)/\(c.state.sets)").monospacedDigit().foregroundStyle(Color.lift)
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Color.lift)
            }
            .keylineTint(.lift)
        }
    }
}

private struct LockScreen: View {
    let session: String, s: LiftActivity.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.exercise).font(.title3.weight(.semibold)).lineLimit(1)
                    Text(s.target + (s.last.map { "  ·  last \($0)" } ?? "")).font(.footnote).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 6) {
                    Text(s.load).font(.title3.weight(.semibold)).foregroundStyle(Color.lift).lineLimit(1).contentTransition(.numericText())
                    HStack(spacing: 4) {
                        ForEach(0..<s.sets, id: \.self) { i in
                            Capsule().fill(i < s.set ? Color.lift : .white.opacity(i == s.set ? 0.55 : 0.18)).frame(width: 14, height: 4)
                        }
                    }
                }
            }
            Controls(session: session, s: s)
        }
        .padding(16)
        .foregroundStyle(.white)
        .fontDesign(.rounded)
    }
}

private struct Controls: View {
    let session: String, s: LiftActivity.ContentState

    var body: some View {
        HStack(spacing: 10) {
            step("minus", -1, "One rep less")
            Button(intent: ConfirmSet(session: session, exercise: s.exerciseID, set: s.set, reps: s.reps)) {
                Label { Text("\(s.reps)").contentTransition(.numericText()) } icon: { Image(systemName: "checkmark") }
                    .font(.title3.weight(.bold)).monospacedDigit()
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .background(LinearGradient(colors: [.lift, .liftDeep], startPoint: .topLeading, endPoint: .bottomTrailing), in: .capsule)
            }
            .accessibilityLabel("Confirm \(s.reps) reps")
            step("plus", 1, "One rep more")
        }
        .buttonStyle(.plain)
        .fontDesign(.rounded)
    }
    private func step(_ icon: String, _ by: Int, _ label: String) -> some View {
        Button(intent: StepReps(session: session, exercise: s.exerciseID, set: s.set, reps: max(0, s.reps + by))) {
            Image(systemName: icon).font(.headline).frame(width: 62, height: 46).background(.white.opacity(0.12), in: .capsule)
        }
        .accessibilityLabel(label)
    }
}
