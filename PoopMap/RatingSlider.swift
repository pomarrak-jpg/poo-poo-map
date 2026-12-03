import SwiftUI
import CoreHaptics

extension Rating {
    /// Red (F) → orange → yellow → green → teal → blue (S+).
    var color: Color {
        switch self {
        case .f: Color(red: 0.93, green: 0.22, blue: 0.20)
        case .d: Color(red: 0.98, green: 0.50, blue: 0.13)
        case .c: Color(red: 0.98, green: 0.80, blue: 0.15)
        case .b: Color(red: 0.45, green: 0.80, blue: 0.25)
        case .a: Color(red: 0.12, green: 0.70, blue: 0.55)
        case .sPlus: Color(red: 0.15, green: 0.45, blue: 0.98)
        }
    }

    var vibe: String {
        switch self {
        case .f: "Disaster 😵"
        case .d: "Rough 😬"
        case .c: "Mid 😐"
        case .b: "Solid 👍"
        case .a: "Great 😌"
        case .sPlus: "LEGENDARY 👑"
        }
    }

    static var gradient: LinearGradient {
        LinearGradient(colors: Rating.allCases.map(\.color), startPoint: .leading, endPoint: .trailing)
    }
}

/// Small colored tier badge, e.g. a blue "S+".
struct RatingBadge: View {
    let rating: Rating

    var body: some View {
        Text(rating.rawValue)
            .font(.system(.caption, design: .rounded).weight(.heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(rating.color, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Drag along the tier line to rate a poop. Ticks on every tier, goes wild on S+.
struct RatingSlider: View {
    @Binding var rating: Rating?

    @State private var dragging = false
    @State private var celebrate = false
    @State private var haptics = Haptics()

    private let tiers = Rating.allCases

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                if let rating {
                    Text(rating.rawValue)
                        .font(.system(size: rating == .sPlus ? 54 : 40, weight: .black, design: .rounded))
                        .foregroundStyle(rating.color)
                        .scaleEffect(celebrate ? 1.5 : 1)
                        .rotationEffect(.degrees(celebrate ? -8 : 0))
                        .shadow(color: rating == .sPlus ? rating.color.opacity(0.8) : .clear, radius: celebrate ? 20 : 6)
                    Text(rating.vibe)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .offset(y: 38)
                } else {
                    Text("Drag to rate")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }

                if celebrate {
                    SparkleBurst()
                }
            }
            .frame(height: 90)
            .animation(.spring(response: 0.3, dampingFraction: 0.4), value: celebrate)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: rating)

            GeometryReader { geo in
                let width = geo.size.width
                let step = width / CGFloat(tiers.count - 1)
                let knobX = rating.map { CGFloat($0.index) * step } ?? width / 2

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Rating.gradient)
                        .frame(height: 14)

                    // Tier ticks + labels
                    ForEach(tiers) { tier in
                        Text(tier.rawValue)
                            .font(.system(.caption2, design: .rounded).weight(.bold))
                            .foregroundStyle(rating == tier ? tier.color : .secondary)
                            .position(x: CGFloat(tier.index) * step, y: 32)
                    }

                    Circle()
                        .fill(.white)
                        .overlay(Circle().stroke(rating?.color ?? .gray, lineWidth: 4))
                        .frame(width: dragging ? 34 : 28, height: dragging ? 34 : 28)
                        .shadow(radius: 3)
                        .position(x: knobX, y: 7)
                        .opacity(rating == nil ? 0.5 : 1)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragging = true
                            let index = Int((value.location.x / step).rounded())
                            let tier = tiers[min(max(index, 0), tiers.count - 1)]
                            if tier != rating { select(tier) }
                        }
                        .onEnded { _ in dragging = false }
                )
                .animation(.interactiveSpring, value: rating)
            }
            .frame(height: 44)
            .padding(.horizontal, 14)
        }
        .onAppear { haptics.prepare() }
    }

    private func select(_ tier: Rating) {
        rating = tier
        haptics.tick(strength: 0.4 + 0.12 * Double(tier.index))
        if tier == .sPlus {
            haptics.goCrazy()
            celebrate = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { celebrate = false }
        }
    }
}

/// Emoji confetti that pops out from the middle.
private struct SparkleBurst: View {
    @State private var go = false
    private let bits = ["✨", "👑", "💩", "⭐️", "💎", "🔥", "✨", "💫"]

    var body: some View {
        ZStack {
            ForEach(bits.indices, id: \.self) { i in
                let angle = Double(i) / Double(bits.count) * 2 * .pi
                Text(bits[i])
                    .font(.title2)
                    .offset(x: go ? cos(angle) * 90 : 0, y: go ? sin(angle) * 60 : 0)
                    .opacity(go ? 0 : 1)
                    .scaleEffect(go ? 1.4 : 0.3)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) { go = true }
        }
        .allowsHitTesting(false)
    }
}

/// Taps for each tier, and a big rumble pattern for S+.
final class Haptics {
    private var engine: CHHapticEngine?
    private let fallback = UIImpactFeedbackGenerator(style: .heavy)
    private let selection = UISelectionFeedbackGenerator()

    func prepare() {
        selection.prepare()
        fallback.prepare()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    func tick(strength: Double) {
        let generator = UIImpactFeedbackGenerator(style: strength > 0.8 ? .heavy : .medium)
        generator.impactOccurred(intensity: strength)
    }

    /// A fast drum roll that builds into a long rumble.
    func goCrazy() {
        guard let engine else {
            for i in 0..<8 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.06) { self.fallback.impactOccurred() }
            }
            return
        }
        var events: [CHHapticEvent] = []
        for i in 0..<12 {
            let t = Double(i) * 0.045
            events.append(CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(0.5 + Double(i) * 0.04)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 1),
                ],
                relativeTime: t
            ))
        }
        events.append(CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3),
            ],
            relativeTime: 0.55,
            duration: 0.45
        ))
        guard let pattern = try? CHHapticPattern(events: events, parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return }
        try? engine.start()
        try? player.start(atTime: CHHapticTimeImmediate)
    }
}
