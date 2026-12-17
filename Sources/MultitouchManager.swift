import Foundation

/// Listens to the raw touch surface of every connected Magic Mouse through the
/// private MultitouchSupport framework. Trackpads are left alone.
final class MultitouchManager {
    static let shared = MultitouchManager()

    let engine = GestureEngine()
    private(set) var mouseCount = 0

    private var deviceList: CFMutableArray?
    private var devices: [MTDeviceRef] = []
    private var deviceIDs: Set<UInt64> = []

    // Magic Mouse (2009), Magic Mouse 2 and later report these families.
    private static let mouseFamilies: Set<Int32> = [112, 113, 114, 115]

    private static let callback: MTContactCallbackFunction = { _, touches, count, _, _ in
        var contacts: [Contact] = []
        if let touches, count > 0 {
            for i in 0..<Int(count) {
                let t = touches[i]
                // 4 = make touch, 5 = touching. Hover/lift states are ignored.
                guard t.state == 4 || t.state == 5 else { continue }
                contacts.append(Contact(
                    id: t.identifier,
                    position: SIMD2(t.normalized.position.x, t.normalized.position.y)))
            }
        }
        MultitouchManager.shared.engine.process(contacts)
        return 0
    }

    func start() {
        stop()
        guard let list = MTDeviceCreateList()?.takeRetainedValue() else {
            DebugLog.write("MultitouchSupport returned no device list")
            return
        }
        deviceList = list
        for device in Self.mice(in: list, log: true) {
            MTRegisterContactFrameCallback(device, Self.callback)
            MTDeviceStart(device, 0)
            devices.append(device)
        }
        mouseCount = devices.count
        deviceIDs = Set(devices.map(Self.deviceID))
        DebugLog.write("listening to \(mouseCount) Magic Mouse device(s)")
    }

    func stop() {
        for device in devices {
            MTUnregisterContactFrameCallback(device, Self.callback)
            MTDeviceStop(device)
        }
        devices = []
        deviceIDs = []
        deviceList = nil
        mouseCount = 0
        engine.process([])
    }

    /// Why the listener should be restarted, or nil if it is fine: the set of
    /// connected mice changed (a Bluetooth reconnect replaces the device even
    /// when the count stays the same), or a device we listen to has stopped.
    func restartReason() -> String? {
        if let stopped = devices.first(where: { !MTDeviceIsRunning($0) }) {
            return "device \(Self.deviceID(stopped)) stopped running"
        }
        guard let list = MTDeviceCreateList()?.takeRetainedValue() else {
            return mouseCount != 0 ? "device list unavailable" : nil
        }
        let current = Set(Self.mice(in: list).map(Self.deviceID))
        return current != deviceIDs ? "mice changed from \(deviceIDs.sorted()) to \(current.sorted())" : nil
    }

    private static func deviceID(_ device: MTDeviceRef) -> UInt64 {
        var id: UInt64 = 0
        _ = MTDeviceGetDeviceID(device, &id)
        return id
    }

    private static func mice(in list: CFArray, log: Bool = false) -> [MTDeviceRef] {
        (0..<CFArrayGetCount(list)).compactMap { i -> MTDeviceRef? in
            guard let raw = CFArrayGetValueAtIndex(list, i) else { return nil }
            let device = UnsafeMutableRawPointer(mutating: raw)
            return isMagicMouse(device, log: log) ? device : nil
        }
    }

    private static func isMagicMouse(_ device: MTDeviceRef, log: Bool) -> Bool {
        var family: Int32 = 0
        _ = MTDeviceGetFamilyID(device, &family)
        if log { DebugLog.write("device family \(family), built-in \(MTDeviceIsBuiltIn(device))") }
        if MTDeviceIsBuiltIn(device) { return false }
        if mouseFamilies.contains(family) { return true }
        // Unknown family: a Magic Mouse surface is taller than it is wide,
        // a trackpad is wider than it is tall.
        var width: Int32 = 0, height: Int32 = 0
        _ = MTDeviceGetSensorSurfaceDimensions(device, &width, &height)
        let looksLikeMouse = width > 0 && height > width
        if log { DebugLog.write("unknown family \(family), surface \(width)x\(height) -> \(looksLikeMouse ? "mouse" : "ignored")") }
        return looksLikeMouse
    }
}
