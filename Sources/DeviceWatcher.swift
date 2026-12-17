import Foundation
import IOKit

/// Calls back whenever a multitouch device (Magic Mouse, trackpad) appears or
/// disappears, e.g. when a Bluetooth mouse reconnects after sleep or idling.
final class DeviceWatcher {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let onChange: (String) -> Void

    init(onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        port = IONotificationPortCreate(kIOMainPortDefault)
        CFRunLoopAddSource(CFRunLoopGetMain(),
                           IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)
        watch(kIOFirstMatchNotification, label: "connected")
        watch(kIOTerminatedNotification, label: "disconnected")
    }

    deinit {
        iterators.forEach { IOObjectRelease($0) }
        IONotificationPortDestroy(port)
    }

    private final class Context {
        let label: String
        weak var watcher: DeviceWatcher?
        init(label: String, watcher: DeviceWatcher) { self.label = label; self.watcher = watcher }
    }
    private var contexts: [Context] = []

    private func watch(_ type: String, label: String) {
        let context = Context(label: label, watcher: self)
        contexts.append(context)
        var iterator: io_iterator_t = 0
        let result = IOServiceAddMatchingNotification(
            port, type, IOServiceMatching("AppleMultitouchDevice"),
            { refcon, iterator in
                let context = Unmanaged<Context>.fromOpaque(refcon!).takeUnretainedValue()
                if DeviceWatcher.drain(iterator) > 0 { context.watcher?.onChange(context.label) }
            },
            Unmanaged.passUnretained(context).toOpaque(), &iterator)
        guard result == KERN_SUCCESS else {
            DebugLog.write("could not watch for multitouch devices: \(result)")
            return
        }
        // Arms the notification; devices already present are not news.
        _ = Self.drain(iterator)
        iterators.append(iterator)
    }

    @discardableResult
    private static func drain(_ iterator: io_iterator_t) -> Int {
        var count = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
            count += 1
        }
        return count
    }
}
