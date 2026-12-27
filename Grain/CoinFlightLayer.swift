//
//  CoinFlightLayer.swift
//  Grain
//

import SwiftUI

/// Overflow coins in the air: each one leaves the keepsake's poof in the jar and flies into the sidebar's coin
/// counter. The store adds the coin at once (and saves it); the counter holds it back (`pendingAmount`) until
/// the coin lands, so the number ticks up on arrival.
@Observable
final class CoinFlights {
    struct Flight: Identifiable, Equatable {
        let id = UUID()
        let amount: Int
        /// The poof's world position in the jar scene.
        let origin: SIMD3<Float>
    }

    struct Landing: Equatable {
        let id = UUID()
        let amount: Int
    }

    private(set) var flights: [Flight] = []
    /// Coins already in `GoalStore.coins` that haven't landed yet.
    private(set) var pendingAmount = 0
    /// The latest arrival, for the counter's pulse and "+1".
    private(set) var lastLanding: Landing?
    /// Where coins land: the counter's frame (or the collapsed sidebar button's), in global coordinates.
    var target: CGRect?

    static let popDuration: TimeInterval = 0.15
    static let flightDuration: TimeInterval = 0.45
    /// A coin that never got to fly (window hidden, layer gone) lands anyway after this long.
    static let landingDeadline: Duration = .seconds(2.5)

    /// Called the moment the coin is awarded, before the poof, so the counter doesn't jump ahead.
    func expect(_ amount: Int) { pendingAmount += amount }

    /// Called at the poof: the coin leaves from `origin`.
    func launch(_ amount: Int, from origin: SIMD3<Float>) {
        let flight = Flight(amount: amount, origin: origin)
        flights.append(flight)
        Task { [weak self] in
            try? await Task.sleep(for: Self.landingDeadline)
            self?.land(flight)
        }
    }

    func land(_ flight: Flight) {
        guard let index = flights.firstIndex(of: flight) else { return }
        flights.remove(at: index)
        pendingAmount = max(0, pendingAmount - flight.amount)
        lastLanding = Landing(amount: flight.amount)
        SoundManager.shared.playCoin()
    }
}

/// Matte warm-brass coin: a flat disc with a slightly darker rim ring, no shine.
struct CoinGlyph: View {
    var size: CGFloat = 16

    static let brass = Color(red: 0.70, green: 0.53, blue: 0.27)
    static let rim = Color(red: 0.55, green: 0.40, blue: 0.19)

    var body: some View {
        Circle()
            .fill(Self.brass)
            .overlay { Circle().inset(by: size * 0.2).strokeBorder(Self.rim.opacity(0.55), lineWidth: max(1, size * 0.08)) }
            .overlay { Circle().strokeBorder(Self.rim.opacity(0.45), lineWidth: 0.75) }
            .frame(width: size, height: size)
    }
}

/// Window-wide, click-through layer that draws the coins in flight.
struct CoinFlightLayer: View {
    let flights: CoinFlights
    let jar: JarSceneController

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            ZStack(alignment: .topLeading) {
                ForEach(flights.flights) { flight in
                    // Projected once, at launch: the coin leaves the poof where it was on screen.
                    let start = jar.screenPoint(of: flight.origin, in: proxy.size)
                        ?? CGPoint(x: proxy.size.width / 2, y: proxy.size.height * 0.55)
                    let end = flights.target.map { CGPoint(x: $0.midX - frame.minX, y: $0.midY - frame.minY) }
                        ?? CGPoint(x: 40, y: 30)
                    FlyingCoin(start: start, end: end) { flights.land(flight) }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// One coin: a short upward pop out of the smoke, then an eased arc into the counter, shrinking a touch as it
/// arrives. Calls `onLand` when it gets there.
private struct FlyingCoin: View {
    let start: CGPoint
    let end: CGPoint
    let onLand: () -> Void
    @State private var pop: CGFloat = 0
    @State private var travel: CGFloat = 0

    var body: some View {
        CoinGlyph(size: 18)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            .scaleEffect(0.55 + 0.45 * pop - 0.2 * travel)
            .modifier(ArcPosition(pop: pop, travel: travel, start: start, end: end))
            .task {
                withAnimation(.easeOut(duration: CoinFlights.popDuration)) { pop = 1 }
                try? await Task.sleep(for: .seconds(CoinFlights.popDuration))
                withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: CoinFlights.flightDuration)) { travel = 1 }
                try? await Task.sleep(for: .seconds(CoinFlights.flightDuration))
                onLand()
            }
    }
}

/// Places the coin along its path: `pop` lifts it from the poof, then `travel` follows a quadratic curve that
/// bows upward between the lifted start and the counter.
private struct ArcPosition: ViewModifier, Animatable {
    var pop: CGFloat
    var travel: CGFloat
    let start: CGPoint
    let end: CGPoint

    static let popLift: CGFloat = 22

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(pop, travel) }
        set { pop = newValue.first; travel = newValue.second }
    }

    func body(content: Content) -> some View {
        let from = CGPoint(x: start.x, y: start.y - Self.popLift * pop)
        let control = CGPoint(x: (from.x + end.x) / 2, y: min(from.y, end.y) - 90)
        let t = travel, u = 1 - travel
        let x = u * u * from.x + 2 * u * t * control.x + t * t * end.x
        let y = u * u * from.y + 2 * u * t * control.y + t * t * end.y
        return content.position(x: x, y: y)
    }
}
