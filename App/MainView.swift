import LiftCore
import SwiftUI

/// One day at a time, with the week above it.
struct MainView: View {
    enum Sheet: String, Identifiable { case history, settings, week; var id: String { rawValue } }
    @EnvironmentObject private var store: Store
    @State private var day: Day?
    @State private var sheet: Sheet?
    @State private var forward = true
    @State private var finished: Date?
    @State private var top = 60.0
    @State private var scrolled = false
    @State private var strip = CGRect.zero

    private var shown: Day { day ?? store.today }
    private var week: Week? { store.week(of: shown) }
    /// Every Monday from the first plan to the last, with at least a week on both sides of today.
    private var weeks: [Day] {
        let now = store.today.monday, all = store.weeks.map(\.monday)
        let first = min(all.min() ?? now, now.adding(-7)), last = max(all.max() ?? now, now.adding(7))
        return Array(sequence(first: first) { $0 < last ? $0.adding(7) : nil })
    }
    private var sessions: [Session] { week?.sessions(on: shown) ?? [] }
    private var main: Session? {
        // With two lifts on a day: the one you touched, the one on the lock screen, then the one that isn't done.
        let lifts = sessions.filter { $0.kind == .lift }, open = lifts.filter { !store.isDone($0) }
        return open.first { $0.id == store.front } ?? open.first { $0.id == store.active } ?? open.first ?? lifts.first ?? sessions.first
    }

    var body: some View {
        ZStack {
            Aurora(progress: main.map { $0.kind == .rest ? 0 : store.progress($0) } ?? 0)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        header
                        WeekStrip(weeks: weeks, shown: shown) { go($0) }
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { strip = $0 }
                        content.id(shown).transition(.asymmetric(insertion: .push(from: forward ? .trailing : .leading), removal: .opacity))
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 6 } action: { scrolled = $1 }
                // Fades out under the clock.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .init(x: 0, y: 0.55), endPoint: .bottom).frame(height: top)
                        Color.black
                    }.ignoresSafeArea()
                }
                // Follows the next exercise of the same session. Another day starts at the top.
                .onChange(of: opened) { was, id in if let id, let was, was.split(separator: "/").first == id.split(separator: "/").first { withAnimation(.smooth) { scroll.scrollTo(id, anchor: .center) } } }
            }
            // Glass ignores the fade, so it gets a veil.
            Rectangle().fill(.ultraThinMaterial).overlay(.black.opacity(0.35)).frame(height: top + 14)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea().opacity(scrolled ? 1 : 0).animation(.smooth(duration: 0.2), value: scrolled).allowsHitTesting(false)
            GeometryReader { g in Color.clear.onChange(of: g.safeAreaInsets.top, initial: true) { top = $1 } }.allowsHitTesting(false)
            if let finished { Sparks(start: finished) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .simultaneousGesture(DragGesture(minimumDistance: 40, coordinateSpace: .global).onEnded { g in
            // The week strip has its own swipe.
            guard !strip.contains(g.startLocation) else { return }
            guard abs(g.translation.width) > 80, abs(g.translation.width) > abs(g.translation.height) * 2 else { return }
            go(shown.adding(g.translation.width < 0 ? 1 : -1))
        })
        .onChange(of: main.map(store.isDone) ?? false) { was, now in
            guard now, !was, main?.kind != .rest, day == lastDay else { lastDay = day; return }
            finished = .now
        }
        .onChange(of: shown) { lastDay = day; finished = nil }
        .onChange(of: store.jump) { if let to = store.jump { store.jump = nil; go(to) } }
        .sensoryFeedback(.success, trigger: finished) { $1 != nil }
        .sensoryFeedback(.selection, trigger: shown)
        .sheet(item: $sheet) { s in
            Group { switch s { case .history: HistoryView(); case .settings: SettingsView(); case .week: if let week { WeekNote(week: week).presentationDetents([.medium, .large]) } } }
                .environmentObject(store).fontDesign(.rounded)
        }
    }
    @State private var lastDay: Day?

    private var opened: String? {
        guard let s = main, s.kind == .lift, let e = store.current(s) else { return nil }
        return s.id + "/" + e.id
    }
    private func go(_ to: Day) {
        guard weeks.contains(to.monday) else { return }
        forward = to > shown
        withAnimation(.snappy(duration: 0.35)) { day = to == store.today ? nil : to }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                let about = [week?.title, shown.date.formatted(.dateTime.day().month(.wide))].compactMap { $0 }.joined(separator: "  ·  ")
                if let note = week?.note, !note.isEmpty {
                    Button { sheet = .week } label: {
                        HStack(spacing: 6) { Text(about); Image(systemName: "info.circle") }.padding(.vertical, 12).contentShape(.rect)
                    }
                    .buttonStyle(.plain).padding(.vertical, -12).accessibilityHint("Shows the note for this week")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.6))
                } else {
                    Text(about).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.6))
                }
                Text(shown.date.formatted(.dateTime.weekday(.wide))).font(.system(size: 42, weight: .bold, design: .rounded))
                    .contentTransition(.numericText()).accessibilityAddTraits(.isHeader)
            }
            // Wednesday next to three buttons is a tight fit.
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if day != nil { round("arrow.uturn.backward", "Back to today") { go(store.today) } }
                    round("chart.xyaxis.line", "History") { sheet = .history }
                    round("gearshape", "Settings") { sheet = .settings }
                        .overlay(alignment: .topTrailing) { if store.problem != nil { Circle().fill(Color.lift).frame(width: 9, height: 9).offset(x: -3, y: 3) } }
                }
            }
        }
        .padding(.top, 8)
    }
    private func round(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(label)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(sessions) { s in
                switch s.kind {
                case .lift: LiftView(session: s)
                case .rest: RestView(session: s)
                default: CardioView(session: s)
                }
            }
            ForEach(store.extras(on: shown)) { ExtraView(log: $0) }
            if week == nil {
                ContentUnavailableView {
                    Label("No plan for this week", systemImage: "calendar")
                } description: {
                    if Mac.saved() == nil, !store.demo { Text("Not connected to your Mac") }
                }.padding(.top, 60)
            } else if sessions.isEmpty {
                Text("Nothing planned").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 60)
            }
        }
    }

    /// A finished lift gets the bar back while you correct a set.
    private var barred: Session? {
        let lifts = sessions.filter { $0.kind == .lift && store.current($0) != nil }
        return lifts.first { $0.id == store.front } ?? lifts.first { $0.id == main?.id } ?? lifts.first
    }
    @ViewBuilder private var bar: some View {
        if let s = barred, let e = store.current(s), let n = store.next(s, e) {
            ConfirmBar(session: s, exercise: e, next: n).transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// A page per week: swipe it to change week. The day of the week stays.
struct WeekStrip: View {
    let weeks: [Day], shown: Day, go: (Day) -> Void
    @EnvironmentObject private var store: Store
    @Namespace private var space
    @State private var page: Day?
    @State private var swiping = false

    init(weeks: [Day], shown: Day, go: @escaping (Day) -> Void) {
        self.weeks = weeks; self.shown = shown; self.go = go
        _page = State(initialValue: shown.monday)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(weeks, id: \.self) { monday in
                    days(monday).padding(4).containerRelativeFrame(.horizontal)
                }
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $page)
        .frame(height: 80)
        .clipShape(.rect(cornerRadius: 32))
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .onScrollPhaseChange { _, now in
            if now == .interacting { swiping = true }
            if now == .idle || now == .animating { follow(); swiping = false }
        }
        // Only a swipe changes the day. Scrolling here because the day changed doesn't.
        .onChange(of: page) { follow() }
        .onChange(of: shown.monday) { _, now in if page != now { withAnimation(.snappy(duration: 0.35)) { page = now } } }
    }

    private func follow() {
        guard swiping, let page, page != shown.monday, let i = (0..<7).first(where: { shown.monday.adding($0) == shown }) else { return }
        go(page.adding(i))
    }
    private func days(_ monday: Day) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = monday.adding(i), all = store.week(of: d)?.sessions(on: d) ?? []
                Button { go(d) } label: {
                    VStack(spacing: 7) {
                        Text(d.date.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(d == store.today ? .white : .white.opacity(0.45))
                        dot(all)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if d == shown { Capsule().fill(.white.opacity(0.1)).matchedGeometryEffect(id: monday, in: space) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((monday == shown.monday ? "" : d.date.formatted(.dateTime.day().month(.wide)) + ", ") + "\(d.date.formatted(.dateTime.weekday(.wide))), \(all.isEmpty ? "nothing planned" : all.map(\.title).joined(separator: ", "))")
                .accessibilityAddTraits(d == shown ? .isSelected : [])
                .accessibilityHidden(monday != shown.monday)
            }
        }
        .animation(.bouncy(duration: 0.4), value: shown)
    }
    /// An icon per activity, each with its own part of the ring.
    @ViewBuilder private func dot(_ all: [Session]) -> some View {
        let active = all.filter { $0.kind != .rest }, several = active.count > 1, full = !active.isEmpty && active.allSatisfy { store.progress($0) >= 1 }
        ZStack {
            if all.isEmpty { Circle().fill(.white.opacity(0.2)).frame(width: 4, height: 4) }
            else if active.isEmpty { icon(.rest, 12).foregroundStyle(.white.opacity(0.3)) }
            ForEach(Array(active.enumerated()), id: \.element.id) { i, s in
                let share = 1 / Double(active.count), gap = several ? 0.05 : 0, length = share - gap * 2, progress = min(1, store.progress(s))
                // Two split the ring on the diagonal: the first one is at the top left.
                let start = several ? 135 + 360 * share * Double(i) : -90, middle = (start + 180 * share) * .pi / 180
                Circle().trim(from: gap, to: gap + length).stroke(.white.opacity(0.12), style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(start))
                if progress > 0 { Circle().trim(from: gap, to: gap + length * progress).stroke(Color.lift, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(start)) }
                icon(s.kind, several ? 9 : 12).foregroundStyle(progress >= 1 ? Color.lift : .white.opacity(0.65))
                    .offset(x: several ? cos(middle) * 7 : 0, y: several ? sin(middle) * 7 : 0)
            }
        }
        .frame(width: 32, height: 32)
        .shadow(color: full ? Color.lift.opacity(0.3) : .clear, radius: 6)
        .animation(.smooth, value: active.map(store.progress))
    }
    private func icon(_ kind: Session.Kind, _ size: Double) -> some View { Image(systemName: kind.icon).font(.system(size: size, weight: .bold)) }
}

/// What matters this week, in full.
struct WeekNote: View {
    let week: Week
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(week.note ?? "").font(.body).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 8)
            }
            .navigationTitle(week.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
}

struct RestView: View {
    let session: Session
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        VStack(spacing: 26) {
            Circle().fill(RadialGradient(colors: [Color.lift.opacity(0.5), Color.liftDeep.opacity(0.3), .clear], center: .center, startRadius: 4, endRadius: 95))
                .frame(width: 190, height: 190)
                .phaseAnimator(still ? [1.0] : [0.82, 1.0]) { v, x in v.scaleEffect(x).opacity(x) } animation: { _ in .easeInOut(duration: 4) }
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(session.title).font(.title2.weight(.semibold))
                if let n = session.note { Text(n).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30)
    }
}
