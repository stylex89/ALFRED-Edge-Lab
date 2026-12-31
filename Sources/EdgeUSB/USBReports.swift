import Foundation

public enum USBState: Equatable, Sendable {
    case searching
    case unavailable(String)
    case connected(firmware: String?)
}

/// Raw axis bytes and monotonic host time in seconds, before any normalization.
public struct USBSample: Equatable, Sendable {
    public let time: Double
    public let lx, ly, rx, ry: UInt8
}

enum EdgeDevice: Equatable {
    case usb, otherTransport, otherModel

    static let sony = 0x054C
    static let product = 0x0DF2

    init(vendor: Int?, product: Int?, isGamepad: Bool, transport: String?) {
        guard vendor == Self.sony, product == Self.product, isGamepad else {
            self = .otherModel
            return
        }
        self = transport == "USB" ? .usb : .otherTransport
    }
}

/// A reader is valid only while exactly one USB Edge is present. If a reader
/// was cancelled during an ambiguous selection its dispatch queue can't be
/// activated again. Use a fresh handle for the remaining device in that case.
struct USBSelection {
    enum Decision: Equatable {
        case wait(USBState)
        case use(index: Int, freshHandle: Bool)
    }

    private var wasAmbiguous = false

    mutating func choose(_ devices: [EdgeDevice]) -> Decision {
        let matches = devices.indices.filter { devices[$0] == .usb }
        guard let index = matches.first else {
            wasAmbiguous = false
            if devices.contains(.otherTransport) {
                return .wait(.unavailable("Edge ohne USB-Verbindung. Bitte ein Datenkabel anschließen."))
            }
            if !devices.isEmpty {
                return .wait(.unavailable("Anderes Sony-Gamepad erkannt. DualSense Edge benötigt."))
            }
            return .wait(.searching)
        }
        guard matches.count == 1 else {
            wasAmbiguous = true
            return .wait(.unavailable("Mehrere DualSense Edge erkannt. Nur einen Edge per USB angeschlossen lassen."))
        }
        return .use(index: index, freshHandle: wasAmbiguous)
    }
}

enum USBReports {
    static let size = 64
    static let firmwareID = 0x20

    // In a numbered macOS HID report byte 0 contains the ID. WebHID's input
    // DataView, in contrast, starts at the payload. See docs/USB.md.
    static func sample(_ bytes: UnsafeBufferPointer<UInt8>, id: UInt32, time: Double) -> USBSample? {
        guard id == 1, bytes.count == size, bytes[0] == 1, time.isFinite, time >= 0 else { return nil }
        return USBSample(time: time, lx: bytes[1], ly: bytes[2], rx: bytes[3], ry: bytes[4])
    }

    static func firmware(_ bytes: [UInt8]) -> String? {
        guard bytes.count == size, bytes[0] == firmwareID else { return nil }
        let version = UInt32(bytes[28]) | (UInt32(bytes[29]) << 8)
            | (UInt32(bytes[30]) << 16) | (UInt32(bytes[31]) << 24)
        let update = UInt16(bytes[44]) | (UInt16(bytes[45]) << 8)
        guard version != 0, version != .max else { return nil }
        let label = String(format: "0x%08X", version)
        guard update != 0, update != .max else { return label }
        return label + String(format: " · Update 0x%04X", UInt32(update))
    }
}

enum USBEvent: Equatable, Sendable {
    case state(USBState)
    case sample(USBSample)
}

/// At most one outstanding main-queue delivery. Never replay a stale backlog
/// as live input. A drop must invalidate any in-progress capture, then the
/// next valid sample can restore the connection without restarting IOKit.
final class USBDelivery {
    private let lock = NSLock()
    private var pending: [USBEvent] = []
    private var state: USBState = .searching
    private var restoreConnection = false
    private static let overload = USBEvent.state(.unavailable(
        "USB-Daten kamen zu spät. Bitte die Messung wiederholen."
    ))

    /// True only when the caller must schedule a drain.
    func enqueue(_ event: USBEvent) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let schedule = pending.isEmpty
        switch event {
        case let .state(value):
            state = value
            restoreConnection = false
            if case .connected = value { break }
            // Unplug, ambiguity or a transport error supersedes queued frames.
            pending.removeAll(keepingCapacity: true)
        case .sample:
            guard case .connected = state else { return false }
            if pending.count >= 256 {
                pending = [Self.overload]
                restoreConnection = true
            }
            if restoreConnection {
                pending.append(.state(state))
                restoreConnection = false
            }
        }
        pending.append(event)
        return schedule
    }

    func drain(now: Double) -> [USBEvent] {
        lock.lock()
        defer { lock.unlock() }
        let batch = pending
        pending = []
        for case let .sample(first) in batch {
            if now - first.time > 0.2 {
                restoreConnection = true
                return [Self.overload]
            }
            break
        }
        return batch
    }
}

/// Only the active reader may produce samples. In particular a queued callback
/// from the previous reader cannot join two recordings after a reconnect.
final class USBStream {
    private let emit: (USBEvent) -> Void
    private var reader: ObjectIdentifier?
    private var firmware: String?
    private var lastTime: Double?
    private var state: USBState = .searching

    init(emit: @escaping (USBEvent) -> Void) {
        self.emit = emit
    }

    private func change(_ next: USBState) {
        guard state != next else { return }
        state = next
        emit(.state(next))
    }

    func attach(_ source: ObjectIdentifier, firmware: String?, now: Double) {
        reader = source
        self.firmware = firmware
        lastTime = now
        change(.searching)
    }

    func detach(_ next: USBState = .searching) {
        reader = nil
        firmware = nil
        lastTime = nil
        change(next)
    }

    func checkIdle(now: Double) {
        guard let lastTime, now - lastTime >= 1 else { return }
        change(.unavailable("Keine USB-Daten. Kabel prüfen oder „Erneut suchen“ wählen."))
    }

    func receive(_ sample: USBSample?, from source: ObjectIdentifier) {
        guard source == reader else { return }
        // Keep the high-water mark across malformed input and idle periods.
        // Only a new reader may reset its monotonic clock.
        guard let sample, sample.time.isFinite, sample.time >= 0,
              lastTime.map({ sample.time > $0 }) ?? true else {
            change(.unavailable("Ungültiges USB-Paket. Messung bitte wiederholen."))
            return
        }
        checkIdle(now: sample.time)
        lastTime = sample.time
        change(.connected(firmware: firmware))
        emit(.sample(sample))
    }
}
