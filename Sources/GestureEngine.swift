import Foundation
import os

enum GestureAction: CustomStringConvertible {
    case missionControl   // two fingers up
    case appExpose        // two fingers down
    case nextSpace        // two fingers left  (like a trackpad: content moves left, you go right)
    case previousSpace    // two fingers right

    var description: String {
        switch self {
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .nextSpace: return "Next space"
        case .previousSpace: return "Previous space"
        }
    }
}

enum SwipeAxis { case horizontal, vertical }

/// What the engine asks the rest of the app to do.
enum GestureOutput {
    /// Instant mode: one finished action per swipe.
    case action(GestureAction)
    /// Finger-following mode: a swipe that tracks the fingers. Deltas are in
    /// Dock progress units: + is fingers right / up, after any user reversal.
    case swipeBegan(SwipeAxis, delta: Double)
    case swipeChanged(delta: Double)
    case swipeEnded
}

struct GestureSettings: Sendable {
    var enabled = true
    var followFingers = true
    /// Distance both fingers must travel, as a fraction of the mouse surface.
    var threshold: Float = 0.085
    var invertHorizontal = false
    var invertVertical = false

    /// Finger-following: a swipe of four thresholds is one full space or a
    /// fully open Mission Control, so higher sensitivity also means less travel.
    var progressGain: Double { 1.0 / Double(4 * threshold) }
}

struct Contact {
    let id: Int32
    let position: SIMD2<Float>
}

/// Turns raw contact frames from the Magic Mouse into gestures.
///
/// Rules:
/// - Only exactly two contacts can start a gesture, and both must move the
///   same way (a resting finger next to a scrolling finger is never a gesture).
/// - One gesture per touch: after it ends, nothing else starts until every
///   finger lifts.
/// - While two fingers move together, and briefly after they lift, scroll
///   events are swallowed so the page underneath does not scroll as well.
///
/// Frames arrive on a private framework thread; the scroll filter reads from
/// the main thread. All state sits behind one lock.
final class GestureEngine: @unchecked Sendable {
    private struct State {
        var starts: [Int32: SIMD2<Float>] = [:]
        var latched = false
        var movingTogether = false
        var suppressUntil: TimeInterval = 0
        var settings = GestureSettings()
        /// Finger-following swipe in progress.
        var axis: SwipeAxis?
        var lastAlongAxis: Float = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private static let moveFloor: Float = 0.02
    private static let afterLiftSuppression: TimeInterval = 0.45
    private static let dominance: Float = 1.5
    /// Finger-following swipes pick an axis after this much shared travel.
    private static let axisLock: Float = 0.025

    var onOutput: ((GestureOutput) -> Void)?

    func apply(_ settings: GestureSettings) {
        let output: GestureOutput? = state.withLock { s in
            s.settings = settings
            return Self.finishSwipe(&s, now: ProcessInfo.processInfo.systemUptime)
        }
        if let output { onOutput?(output) }
    }

    var shouldSuppressScroll: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        return state.withLock { s in
            s.settings.enabled && (s.latched || s.movingTogether || s.axis != nil || now < s.suppressUntil)
        }
    }

    func process(_ contacts: [Contact]) {
        let now = ProcessInfo.processInfo.systemUptime
        let output: GestureOutput? = state.withLock { s in
            guard s.settings.enabled else {
                let end = Self.finishSwipe(&s, now: now)
                s.starts = [:]; s.latched = false; s.movingTogether = false
                return end
            }

            if contacts.isEmpty {
                let end = Self.finishSwipe(&s, now: now)
                if s.latched || s.movingTogether { s.suppressUntil = now + Self.afterLiftSuppression }
                s.starts = [:]; s.latched = false; s.movingTogether = false
                return end
            }

            // A finished gesture holds until every finger is off the mouse.
            if s.latched { return nil }

            guard contacts.count == 2 else {
                // A finger lifted or a third one landed: a following swipe ends here.
                if s.axis != nil { return Self.finishSwipe(&s, now: now) }
                if s.movingTogether { s.suppressUntil = now + Self.afterLiftSuppression }
                s.starts = [:]; s.movingTogether = false
                return nil
            }

            let ids = Set(contacts.map(\.id))
            if Set(s.starts.keys) != ids {
                if s.axis != nil { return Self.finishSwipe(&s, now: now) }
                s.starts = Dictionary(uniqueKeysWithValues: contacts.map { ($0.id, $0.position) })
                s.movingTogether = false
                return nil
            }

            let d1 = contacts[0].position - s.starts[contacts[0].id]!
            let d2 = contacts[1].position - s.starts[contacts[1].id]!

            if s.settings.followFingers {
                return Self.follow(&s, d1, d2)
            }

            let bothMoving = length(d1) > Self.moveFloor && length(d2) > Self.moveFloor
            if bothMoving && dot(d1, d2) > 0 { s.movingTogether = true }

            guard let (axis, value) = Self.dominantAxis(d1, d2, minimum: s.settings.threshold) else { return nil }
            s.latched = true
            switch axis {
            case .horizontal:
                var fingersLeft = value < 0
                if s.settings.invertHorizontal { fingersLeft.toggle() }
                return .action(fingersLeft ? .nextSpace : .previousSpace)
            case .vertical:
                // Surface y grows away from the user, so +y is a swipe "up".
                var fingersUp = value > 0
                if s.settings.invertVertical { fingersUp.toggle() }
                return .action(fingersUp ? .missionControl : .appExpose)
            }
        }

        if let output { onOutput?(output) }
    }

    /// Finger-following: wait for the fingers to commit to an axis, then report
    /// every movement along it until the gesture ends.
    private static func follow(_ s: inout State, _ d1: SIMD2<Float>, _ d2: SIMD2<Float>) -> GestureOutput? {
        let gain = s.settings.progressGain

        guard let axis = s.axis else {
            guard let (axis, _) = dominantAxis(d1, d2, minimum: axisLock) else { return nil }
            s.axis = axis
            s.movingTogether = true
            let along = Self.along(axis, d1, d2)
            s.lastAlongAxis = along
            return .swipeBegan(axis, delta: Double(along) * gain * sign(axis, s.settings))
        }

        let along = Self.along(axis, d1, d2)
        let step = along - s.lastAlongAxis
        guard step != 0 else { return nil }
        s.lastAlongAxis = along
        return .swipeChanged(delta: Double(step) * gain * sign(axis, s.settings))
    }

    /// Ends a finger-following swipe, if one is running. Latches so the
    /// remaining fingers cannot start another one.
    private static func finishSwipe(_ s: inout State, now: TimeInterval) -> GestureOutput? {
        guard s.axis != nil else { return nil }
        s.axis = nil
        s.latched = true
        s.movingTogether = false
        s.suppressUntil = now + afterLiftSuppression
        return .swipeEnded
    }

    /// Average travel of the two fingers along an axis.
    private static func along(_ axis: SwipeAxis, _ d1: SIMD2<Float>, _ d2: SIMD2<Float>) -> Float {
        axis == .horizontal ? (d1.x + d2.x) / 2 : (d1.y + d2.y) / 2
    }

    private static func sign(_ axis: SwipeAxis, _ settings: GestureSettings) -> Double {
        let inverted = axis == .horizontal ? settings.invertHorizontal : settings.invertVertical
        return inverted ? -1 : 1
    }

    /// The axis both fingers travelled at least `minimum` along together,
    /// clearly more than along the other axis, with the shared travel.
    private static func dominantAxis(_ d1: SIMD2<Float>, _ d2: SIMD2<Float>,
                                     minimum: Float) -> (SwipeAxis, Float)? {
        let dx = shared(d1.x, d2.x)
        let dy = shared(d1.y, d2.y)
        if abs(dx) >= minimum && abs(dx) > abs(dy) * dominance { return (.horizontal, dx) }
        if abs(dy) >= minimum && abs(dy) > abs(dx) * dominance { return (.vertical, dy) }
        return nil
    }

    /// The distance both fingers travelled together along one axis; zero if
    /// they went opposite ways.
    private static func shared(_ a: Float, _ b: Float) -> Float {
        guard (a > 0) == (b > 0) else { return 0 }
        return a > 0 ? min(a, b) : max(a, b)
    }

    private func length(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }
    private func dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { (a * b).sum() }
}
