import AppKit
import CoreGraphics

enum SystemActions {
    static func perform(_ action: GestureAction) {
        DebugLog.write("action: \(action), accessibility trusted: \(AXIsProcessTrusted())")
        switch action {
        case .missionControl:
            CoreDockSendNotification("com.apple.expose.awake" as CFString, 0)
        case .appExpose:
            CoreDockSendNotification("com.apple.expose.front.awake" as CFString, 0)
        case .nextSpace:
            postControlArrow(124) // right arrow: "Move right a space"
        case .previousSpace:
            postControlArrow(123) // left arrow: "Move left a space"
        }
    }

    /// Sends ⌃→ / ⌃←, the default shortcuts for switching spaces. Arrow keys
    /// carry the Fn and keypad flags when pressed for real, and the Dock only
    /// honours the shortcut when they are present.
    private static func postControlArrow(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        let flags: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: keyDown)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}

/// Swallows scroll events while a two-finger gesture is under way so the
/// window under the pointer does not scroll along with it.
final class ScrollSuppressor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let shouldSuppress: () -> Bool

    init(shouldSuppress: @escaping () -> Bool) {
        self.shouldSuppress = shouldSuppress
    }

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<ScrollSuppressor>.fromOpaque(refcon!).takeUnretainedValue()
                switch type {
                case .tapDisabledByTimeout, .tapDisabledByUserInput:
                    if let tap = me.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                case .scrollWheel where me.shouldSuppress():
                    return nil
                default:
                    break
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon)
        else { return false }

        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }
}

/// Feeds a finger-following swipe to the Dock as trackpad-style dock-swipe
/// events. Runs on its own serial queue so events keep their order.
///
/// When the fingers lift, this decides whether the gesture finishes or snaps
/// back, instead of leaving it to the Dock:
/// - The last moments before lift-off are ignored: fingers roll backwards as
///   they leave the surface, which would otherwise read as pulling back.
/// - Past the point of no return the gesture always finishes, however slowly
///   it was made. Before it, only a forward flick finishes it.
/// - Clearly moving backwards at lift-off cancels.
final class DockSwipePoster {
    private let queue = DispatchQueue(label: "mouseunleashed.dockswipe", qos: .userInteractive)
    private var motion: UInt32 = UInt32(MUDockSwipeMotionHorizontal)
    private var offset = 0.0
    private var peak = 0.0
    private var history: [(time: TimeInterval, offset: Double)] = []
    private var generation = 0
    private var changes = 0
    private var startTime: TimeInterval = 0

    /// Fraction of a full swipe after which letting go always finishes it.
    static let pointOfNoReturn = 0.4
    /// Movement this close to lift-off is treated as lift-off noise.
    private static let liftOffWindow: TimeInterval = 0.08
    /// Window used to measure speed at the end, before the lift-off noise.
    private static let speedWindow: TimeInterval = 0.1
    /// Speeds, in full swipes per second.
    private static let flickSpeed = 2.0
    private static let pullBackSpeed = 0.8
    /// The Dock's exit speed is about 1.6× full-swipes-per-second; it reliably
    /// completes from 6 upwards.
    private static let exitSpeedPerSpeed = 1.6
    private static let minimumExitSpeed = 6.0

    func handle(_ output: GestureOutput) {
        let now = ProcessInfo.processInfo.systemUptime
        queue.async { [self] in
            switch output {
            case .swipeBegan(let axis, let delta):
                DebugLog.write("swipe began: \(axis), delta \(delta), accessibility trusted: \(AXIsProcessTrusted())")
                generation += 1
                changes = 0
                motion = UInt32(axis == .horizontal ? MUDockSwipeMotionHorizontal : MUDockSwipeMotionVertical)
                offset = delta
                peak = delta
                history = [(now - 0.001, 0), (now, delta)]
                startTime = now
                post(UInt32(MUPhaseBegan))
            case .swipeChanged(let delta):
                offset += delta
                if abs(offset) > abs(peak) { peak = offset }
                changes += 1
                history.append((now, offset))
                history.removeAll { now - $0.time > 0.5 }
                post(UInt32(MUPhaseChanged))
            case .swipeEnded:
                finish(at: now)
            case .action:
                break
            }
        }
    }

    private func finish(at now: TimeInterval) {
        // Where the fingers were just before lift-off, and how fast they moved
        // then. A quick flick is too short to trim; use its average speed.
        let duration = now - startTime
        let settled: Double, speed: Double
        if duration < 0.25 {
            settled = offset
            speed = offset / max(duration, 0.016)
        } else {
            settled = value(at: now - Self.liftOffWindow)
            let earlier = value(at: now - Self.liftOffWindow - Self.speedWindow)
            speed = (settled - earlier) / Self.speedWindow
        }
        let direction: Double = settled >= 0 ? 1 : -1
        let forwardSpeed = speed * direction

        let pastPoint = abs(settled) >= Self.pointOfNoReturn
        let flicked = forwardSpeed >= Self.flickSpeed
        let pullingBack = forwardSpeed <= -Self.pullBackSpeed
        let complete = (pastPoint && !pullingBack) || (flicked && abs(settled) > 0.05)

        DebugLog.write(String(format: "swipe ended after %d updates: peak %.2f, at lift %.2f, settled %.2f, " +
                              "speed %.2f/s -> %@", changes, peak, offset, settled, speed,
                              complete ? "complete" : "cancel"))

        if settled != offset {
            offset = settled
            post(UInt32(MUPhaseChanged))
        }

        let phase = UInt32(complete ? MUPhaseEnded : MUPhaseCancelled)
        let exitSpeed = complete
            ? direction * max(abs(speed) * Self.exitSpeedPerSpeed, Self.minimumExitSpeed)
            : 0
        post(phase, exitSpeed: exitSpeed)

        // The Dock sometimes misses an end event under load and the
        // transition sticks; repeat it, unless a new swipe has begun.
        let ended = generation
        for delay in [0.2, 0.5] {
            queue.asyncAfter(deadline: .now() + delay) { [self] in
                if generation == ended { post(phase, exitSpeed: exitSpeed) }
            }
        }
    }

    /// Progress as it was at a moment in the recent past.
    private func value(at time: TimeInterval) -> Double {
        history.last { $0.time <= time }?.offset ?? history.first?.offset ?? offset
    }

    private func post(_ phase: UInt32, exitSpeed: Double? = nil) {
        if !MUPostDockSwipe(motion, phase, offset, exitSpeed != nil, exitSpeed ?? 0) {
            DebugLog.write("could not post dock swipe event (private API missing)")
        }
    }
}
