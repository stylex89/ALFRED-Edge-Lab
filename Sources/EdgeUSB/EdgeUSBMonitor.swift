import Foundation
import IOKit.hid

/// Call from the main thread. Both callbacks are delivered in order on main.
/// Stopping is silent and invalidates queued callbacks, even after a restart.
public final class EdgeUSBMonitor {
    public var onState: ((USBState) -> Void)?
    public var onSample: ((USBSample) -> Void)?
    private let queue = DispatchQueue(label: "lab.alfred.edge.usb", qos: .userInitiated)
    private var session: HIDSession?
    private var generation = UUID()

    public init() {}

    public func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard session == nil else { return }
        let current = generation
        let delivery = USBDelivery()
        let next = HIDSession(queue: queue) { [weak self] event in
            guard delivery.enqueue(event) else { return }
            DispatchQueue.main.async { [weak self] in
                for event in delivery.drain(now: ProcessInfo.processInfo.systemUptime) {
                    guard let self, self.generation == current else { return }
                    switch event {
                    case let .state(state): self.onState?(state)
                    case let .sample(sample): self.onSample?(sample)
                    }
                }
            }
        }
        session = next
        queue.async { next.begin() }
        onState?(.searching)
    }

    public func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        generation = UUID()
        if let old = session { queue.async { old.end() } }
        session = nil
    }

    deinit {
        if let old = session { queue.async { old.end() } }
    }
}

/// All IOKit work, including the synchronous firmware read, runs on one
/// dedicated serial queue. The discovery manager never opens devices itself.
private final class HIDSession {
    private let queue: DispatchQueue
    private let stream: USBStream
    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice] = []
    private var selection = USBSelection()
    private var activeMatch: IOHIDDevice?
    private var reader: HIDReader?
    private var watchdog: DispatchSourceTimer?
    private var ended = false

    init(queue: DispatchQueue, emit: @escaping (USBEvent) -> Void) {
        self.queue = queue
        stream = USBStream(emit: emit)
    }

    func begin() {
        let manager = IOHIDManagerCreate(nil, IOHIDManagerOptions.independentDevices.rawValue)
        self.manager = manager
        let matching = [
            kIOHIDVendorIDKey: EdgeDevice.sony,
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_GamePad
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { pointer, result, _, device in
            guard let pointer, result == kIOReturnSuccess else { return }
            Unmanaged<HIDSession>.fromOpaque(pointer).takeUnretainedValue().add(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { pointer, _, _, device in
            guard let pointer else { return }
            Unmanaged<HIDSession>.fromOpaque(pointer).takeUnretainedValue().remove(device)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, queue)
        // Retain the C callback context until IOKit confirms callbacks are drained.
        IOHIDManagerSetCancelHandler(manager) { [self] in self.manager = nil }
        let status = IOHIDManagerOpen(manager, 0)
        IOHIDManagerActivate(manager)
        guard status == kIOReturnSuccess else {
            stream.detach(.unavailable(Self.error(status)))
            end()
            return
        }
    }

    func end() {
        guard !ended else { return }
        ended = true
        releaseReader()
        devices.removeAll()
        if let manager {
            IOHIDManagerClose(manager, 0)
            IOHIDManagerCancel(manager)
        }
    }

    private func add(_ device: IOHIDDevice) {
        guard !ended, !devices.contains(where: { $0 === device }) else { return }
        devices.append(device)
        select()
    }

    private func remove(_ device: IOHIDDevice) {
        guard !ended else { return }
        devices.removeAll { $0 === device }
        select()
    }

    private func releaseReader() {
        watchdog?.cancel()
        watchdog = nil
        reader?.cancel()
        reader = nil
        activeMatch = nil
    }

    private static func kind(_ device: IOHIDDevice) -> EdgeDevice {
        EdgeDevice(
            vendor: IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int,
            product: IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
            isGamepad: IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_GamePad)),
            transport: IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String
        )
    }

    private func select() {
        let device: IOHIDDevice
        switch selection.choose(devices.map(Self.kind)) {
        case .wait(let state):
            releaseReader()
            stream.detach(state)
            return
        case let .use(index, freshHandle):
            let matched = devices[index]
            // A disappearing service may already have lost its properties
            // before the removal callback arrives. Never reuse a reader for
            // another match, even if the eligible count stayed at one.
            guard activeMatch !== matched else { return }
            if reader != nil {
                releaseReader()
                stream.detach()
            }
            if freshHandle {
                let service = IOHIDDeviceGetService(matched)
                guard service != 0, let fresh = IOHIDDeviceCreate(nil, service), fresh !== matched,
                      Self.kind(fresh) == .usb else {
                    stream.detach(.unavailable("Edge konnte nicht neu geöffnet werden. „Erneut suchen“ wählen."))
                    return
                }
                device = fresh
            } else {
                device = matched
            }
            let status = IOHIDDeviceOpen(device, 0)
            guard status == kIOReturnSuccess else {
                stream.detach(.unavailable(Self.error(status)))
                return
            }
            activeMatch = matched
        }
        let next = HIDReader(device: device, stream: stream)
        reader = next
        next.begin(queue: queue)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            self?.stream.checkIdle(now: ProcessInfo.processInfo.systemUptime)
        }
        watchdog = timer
        timer.resume()
    }

    private static func error(_ status: IOReturn) -> String {
        switch status {
        case kIOReturnNotPermitted, kIOReturnNotPrivileged:
            return "macOS verweigert den USB-Zugriff. Berechtigungen prüfen."
        case kIOReturnExclusiveAccess:
            return "Controller belegt. Andere Controller-Apps schließen und erneut verbinden."
        default:
            return String(format: "USB-Zugriff fehlgeschlagen (0x%08X). Erneut verbinden.", UInt32(bitPattern: status))
        }
    }
}

private final class HIDReader {
    private(set) var device: IOHIDDevice?
    private let stream: USBStream
    // Leave room for unexpected longer frames so truncation at the end of
    // the buffer cannot make an oversized report look like a valid USB one.
    private static let capacity = 128
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: HIDReader.capacity)

    init(device: IOHIDDevice, stream: USBStream) {
        self.device = device
        self.stream = stream
    }

    func begin(queue: DispatchQueue) {
        guard let device else { return }
        let firmware = Self.readFirmware(device)
        stream.attach(ObjectIdentifier(self), firmware: firmware, now: ProcessInfo.processInfo.systemUptime)
        IOHIDDeviceSetDispatchQueue(device, queue)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, Self.capacity, {
            pointer, result, _, type, id, bytes, count in
            guard let pointer else { return }
            let reader = Unmanaged<HIDReader>.fromOpaque(pointer).takeUnretainedValue()
            let source = ObjectIdentifier(reader)
            guard result == kIOReturnSuccess, type == kIOHIDReportTypeInput, count == USBReports.size else {
                reader.stream.receive(nil, from: source)
                return
            }
            let sample = USBReports.sample(
                UnsafeBufferPointer(start: bytes, count: count), id: id, time: ProcessInfo.processInfo.systemUptime
            )
            reader.stream.receive(sample, from: source)
        }, Unmanaged.passUnretained(self).toOpaque())
        // Device, callback context and report buffer live through cancellation.
        IOHIDDeviceSetCancelHandler(device) { [self] in self.device = nil }
        IOHIDDeviceActivate(device)
    }

    private static func readFirmware(_ device: IOHIDDevice) -> String? {
        var bytes = [UInt8](repeating: 0, count: USBReports.size)
        var length = bytes.count
        let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, USBReports.firmwareID, &bytes, &length)
        guard result == kIOReturnSuccess, length == bytes.count else { return nil }
        return USBReports.firmware(bytes)
    }

    func cancel() {
        guard let device else { return }
        IOHIDDeviceClose(device, 0)
        IOHIDDeviceCancel(device)
    }

    deinit { buffer.deallocate() }
}
