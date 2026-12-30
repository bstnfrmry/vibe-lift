import LiftCore
import SwiftUI

extension Session.Kind {
    var icon: String {
        switch self {
        case .lift: "dumbbell.fill"
        case .run: "figure.run"
        case .ride: "figure.outdoor.cycle"
        case .rest: "moon.fill"
        case .other: "sparkle"
        }
    }
}

/// A slow aurora at the top of the screen. It grows as the session fills up.
struct Aurora: View {
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: still || phase != .active)) { c in
            let t = still ? 0 : c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
            let a = Float(sin(t * 0.31)) * 0.16, b = Float(cos(t * 0.23)) * 0.13, g = Float(sin(t * 0.17)) * 0.1
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5 + a, 0], [1, 0], [0, 0.42 + b], [0.5 + b, 0.36 + a], [1, 0.5 + g], [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                Color.liftDeep.opacity(0.75), Color.lift.opacity(0.5), Color.liftDeep.opacity(0.35),
                Color.liftDeep.opacity(0.22), Color.liftDeep.opacity(0.42), Color.lift.opacity(0.2),
                .black, .black, .black,
            ])
        }
        .opacity(0.4 + 0.15 * progress)
        .frame(height: 380 + 120 * progress)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.black)
        .animation(.smooth(duration: 1.2), value: progress)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct Ripple: ViewModifier {
    let trigger: Int, origin: CGPoint
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.4, trigger: still ? 0 : trigger) { view, time in
            view.layerEffect(ShaderLibrary.ripple(.float2(origin), .float(time)), maxSampleOffset: CGSize(width: 12, height: 12), isEnabled: time > 0 && time < 1.4)
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(1.4, duration: 1.4)
        }
    }
}

/// Sparks that fly off once, when the session is finished.
struct Sparks: View {
    let start: Date

    var body: some View {
        TimelineView(.animation) { c in
            let t = c.date.timeIntervalSince(start)
            Canvas { g, size in
                guard t < 1.8 else { return }
                g.blendMode = .plusLighter
                for i in 0..<70 {
                    let r = Double((i * 7919) % 997) / 997, q = Double((i * 104_729) % 991) / 991
                    let angle = r * 2 * .pi, far = (60 + 230 * q) * (1 - pow(1 - min(t / 1.5, 1), 3))
                    let p = CGPoint(x: size.width / 2 + cos(angle) * far, y: size.height / 2 + sin(angle) * far + 60 * t * t)
                    let d = (2 + 4 * q) * max(0, 1 - t / 1.8)
                    g.fill(Path(ellipseIn: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2)), with: .color((i % 3 == 0 ? .white : Color.lift).opacity(max(0, 1 - t / 1.7))))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Card: ViewModifier {
    var bright = false
    func body(content: Content) -> some View {
        content
            .background(.white.opacity(bright ? 0.075 : 0.035), in: .rect(cornerRadius: 28))
            .overlay {
                RoundedRectangle(cornerRadius: 28).strokeBorder(
                    LinearGradient(colors: bright ? [Color.lift.opacity(0.7), .white.opacity(0.08), Color.lift.opacity(0.12)] : [.white.opacity(0.07), .white.opacity(0.03)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
    }
}
extension View { func card(bright: Bool = false) -> some View { modifier(Card(bright: bright)) } }

/// A note that saves itself when you leave it. The keyboard has the microphone.
struct NoteField: View {
    let text: String, save: (String) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        IconRow(icon: "text.bubble") {
            TextField("Add a note", text: $draft, axis: .vertical).focused($typing).lineLimit(1...8)
        }
        .onAppear { draft = text }
        .onChange(of: text) { if !typing { draft = text } }
        .onChange(of: draft) { if typing, draft != text { save(draft) } }
        .toolbar {
            if typing { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false } } }
        }
    }
}

/// Small text behind an icon. The same everywhere, so that rows under each other line up.
struct IconRow<Content: View>: View {
    let icon: String
    @ViewBuilder let content: Content
    var body: some View {
        // A text field that grows has no usable baseline, so the icon sits in a line of text of its own.
        HStack(alignment: .top, spacing: 8) {
            Text(" ").frame(width: 20).overlay { Image(systemName: icon) }.foregroundStyle(.white.opacity(0.5)).accessibilityHidden(true)
            content
        }.font(.subheadline)
    }
}
