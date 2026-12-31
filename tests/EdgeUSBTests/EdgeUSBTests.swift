import Foundation
import XCTest
@testable import EdgeUSB

/// In-memory fixtures only. No HID service discovery, calls or physical devices.
final class EdgeUSBTests: XCTestCase {
    private func frame() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 64)
        bytes[0...6] = [1, 0, 127, 128, 255, 13, 51]
        return bytes
    }

    private func parse(_ bytes: [UInt8], id: UInt32 = 1, time: Double = 10) -> USBSample? {
        bytes.withUnsafeBufferPointer { USBReports.sample($0, id: id, time: time) }
    }

    func testOnlyUSBEdgeGamepadIsEligible() {
        func classify(_ vendor: Int?, _ product: Int?, _ transport: String?, gamepad: Bool = true) -> EdgeDevice {
            EdgeDevice(vendor: vendor, product: product, isGamepad: gamepad, transport: transport)
        }
        XCTAssertEqual(classify(0x054C, 0x0DF2, "USB"), .usb)
        XCTAssertEqual(classify(0x054C, 0x0CE6, "USB"), .otherModel)
        XCTAssertEqual(classify(nil, 0x0DF2, "USB"), .otherModel)
        XCTAssertEqual(classify(0x054C, nil, "USB"), .otherModel)
        XCTAssertEqual(classify(0x054C, 0x0DF2, "Bluetooth"), .otherTransport)
        XCTAssertEqual(classify(0x054C, 0x0DF2, nil), .otherTransport)
        XCTAssertEqual(classify(0x054C, 0x0DF2, "USB", gamepad: false), .otherModel)
    }

    func testReportIncludesIDAndFourSeparateAxisBytes() {
        XCTAssertEqual(parse(frame()), USBSample(time: 10, lx: 0, ly: 127, rx: 128, ry: 255))
    }

    func testRejectsWrongReportIDsTruncationPaddingAndBadTimes() {
        let bytes = frame()
        for length in 0..<64 { XCTAssertNil(parse(Array(bytes.prefix(length)))) }
        XCTAssertNil(parse(bytes + [0]))
        XCTAssertNil(parse(bytes, id: 0x31))
        var bluetooth = bytes
        bluetooth[0] = 0x31
        XCTAssertNil(parse(bluetooth))
        XCTAssertNil(parse(bytes, time: .nan))
        XCTAssertNil(parse(bytes, time: .infinity))
        XCTAssertNil(parse(bytes, time: -1))
    }

    func testFirmwareAndUpdateAreDistinctLittleEndianFields() {
        var info = [UInt8](repeating: 0, count: 64)
        info[0] = 0x20
        XCTAssertNil(USBReports.firmware(info))
        info[28...31] = [0xEF, 0xCD, 0xAB, 0x89]
        XCTAssertEqual(USBReports.firmware(info), "0x89ABCDEF")
        info[44...45] = [0x17, 0x02]
        XCTAssertEqual(USBReports.firmware(info), "0x89ABCDEF · Update 0x0217")
        XCTAssertNil(USBReports.firmware(Array(info.dropLast())))
        info[0] = 1
        XCTAssertNil(USBReports.firmware(info))
    }

    func testDisconnectDropsLateFramesAndNeverReusesOldMetadata() throws {
        let old = NSObject(), new = NSObject()
        let first = ObjectIdentifier(old), second = ObjectIdentifier(new)
        var events: [USBEvent] = []
        let stream = USBStream { events.append($0) }
        let a = try XCTUnwrap(parse(frame())), b = try XCTUnwrap(parse(frame(), time: 12))
        stream.attach(first, firmware: "SYNTHETIC", now: 9.9)
        XCTAssertTrue(events.isEmpty)
        stream.receive(a, from: first)
        stream.detach()
        stream.receive(a, from: first)
        stream.attach(second, firmware: nil, now: 11.9)
        stream.receive(a, from: first)
        stream.receive(b, from: second)
        stream.receive(nil, from: first)
        XCTAssertEqual(events, [
            .state(.connected(firmware: "SYNTHETIC")), .sample(a), .state(.searching),
            .state(.connected(firmware: nil)), .sample(b)
        ])
        withExtendedLifetime((old, new)) {}
    }

    func testMalformedAndIdleSuspendCaptureUntilRealPacketsResume() throws {
        let source = NSObject(), id = ObjectIdentifier(source)
        var events: [USBEvent] = []
        let stream = USBStream { events.append($0) }
        let a = try XCTUnwrap(parse(frame())), b = try XCTUnwrap(parse(frame(), time: 11.1))
        stream.attach(id, firmware: nil, now: 9.9)
        stream.receive(a, from: id)
        stream.checkIdle(now: 10.99)
        XCTAssertEqual(events, [.state(.connected(firmware: nil)), .sample(a)])
        stream.checkIdle(now: 11)
        stream.checkIdle(now: 11.01)
        XCTAssertEqual(events.count, 3)
        guard case .state(.unavailable) = events.last else { return XCTFail("Missing idle state") }
        stream.receive(b, from: id)
        stream.receive(nil, from: id)
        XCTAssertEqual(Array(events[3..<5]), [.state(.connected(firmware: nil)), .sample(b)])
        guard case .state(.unavailable) = events.last else { return XCTFail("Missing malformed state") }
        withExtendedLifetime(source) {}
    }

    func testGapBeforeWatchdogTickAndBackwardsTimeAbortCapture() throws {
        let source = NSObject(), id = ObjectIdentifier(source)
        var events: [USBEvent] = []
        let stream = USBStream { events.append($0) }
        stream.attach(id, firmware: nil, now: 9.9)
        stream.receive(parse(frame()), from: id)
        stream.receive(parse(frame(), time: 11.2), from: id)
        XCTAssertEqual(events.count, 5)
        guard case .state(.unavailable) = events[2] else { return XCTFail("Missed interruption") }
        stream.receive(parse(frame(), time: 11.1), from: id)
        guard case .state(.unavailable) = events.last else { return XCTFail("Invalid time accepted") }
        withExtendedLifetime(source) {}
    }

    func testMultipleEdgesRequireFreshReaderAfterAmbiguity() {
        var selection = USBSelection()
        XCTAssertEqual(selection.choose([.otherModel, .usb]), .use(index: 1, freshHandle: false))
        guard case .wait(.unavailable) = selection.choose([.usb, .otherTransport, .usb]) else {
            return XCTFail("Multiple USB Edges cannot share a capture")
        }
        XCTAssertEqual(selection.choose([.otherTransport, .usb]), .use(index: 1, freshHandle: true))
        XCTAssertEqual(selection.choose([]), .wait(.searching))
        XCTAssertEqual(selection.choose([.usb]), .use(index: 0, freshHandle: false))
    }

    func testRepeatedAndStaleReportsStayRejectedUntilNewInput() throws {
        let id = ObjectIdentifier(self)
        var events: [USBEvent] = []
        let stream = USBStream { events.append($0) }
        stream.attach(id, firmware: nil, now: 9.9)
        stream.receive(parse(frame(), time: 10), from: id)
        stream.receive(parse(frame(), time: 10), from: id)
        guard case .state(.unavailable) = events.last else { return XCTFail("Duplicate time accepted") }
        stream.receive(parse(frame(), time: 9.8), from: id)
        stream.checkIdle(now: 11)
        stream.receive(parse(frame(), time: 10), from: id)
        let fresh = try XCTUnwrap(parse(frame(), time: 11.1))
        stream.receive(fresh, from: id)
        let samples = events.compactMap { event -> Double? in
            if case let .sample(value) = event { return value.time }
            return nil
        }
        XCTAssertEqual(samples, [10, 11.1])
        XCTAssertEqual(Array(events.suffix(2)), [.state(.connected(firmware: nil)), .sample(fresh)])
    }

    func testDeliveryCoalescesWakeupsAndDropsOldReaderOnUnplug() throws {
        let delivery = USBDelivery()
        let connected = USBEvent.state(.connected(firmware: "new"))
        let sample = USBEvent.sample(try XCTUnwrap(parse(frame())))
        XCTAssertTrue(delivery.enqueue(.state(.connected(firmware: "old"))))
        XCTAssertFalse(delivery.enqueue(sample))
        XCTAssertFalse(delivery.enqueue(.state(.searching)))
        XCTAssertFalse(delivery.enqueue(connected))
        XCTAssertFalse(delivery.enqueue(sample))
        XCTAssertEqual(delivery.drain(now: 10.1), [.state(.searching), connected, sample])
        XCTAssertTrue(delivery.enqueue(sample))
        XCTAssertEqual(delivery.drain(now: 10.1), [sample])
    }

    func testDeliveryRejectsStaleBatchAndRestoresOnFreshReport() throws {
        let delivery = USBDelivery()
        let connected = USBEvent.state(.connected(firmware: "test"))
        XCTAssertTrue(delivery.enqueue(connected))
        XCTAssertFalse(delivery.enqueue(.sample(try XCTUnwrap(parse(frame())))))
        let batch = delivery.drain(now: 10.3)
        XCTAssertEqual(batch.count, 1)
        guard case .state(.unavailable) = batch.first else { return XCTFail("Stale batch replayed") }
        let fresh = USBEvent.sample(try XCTUnwrap(parse(frame(), time: 10.31)))
        XCTAssertTrue(delivery.enqueue(fresh))
        XCTAssertEqual(delivery.drain(now: 10.32), [connected, fresh])
    }

    func testBacklogBoundInvalidatesCaptureBeforeResuming() throws {
        let delivery = USBDelivery()
        let connected = USBEvent.state(.connected(firmware: nil))
        XCTAssertTrue(delivery.enqueue(connected))
        for i in 1...300 {
            XCTAssertFalse(delivery.enqueue(.sample(try XCTUnwrap(parse(frame(), time: Double(i) / 1000)))))
        }
        let batch = delivery.drain(now: 0.3)
        XCTAssertLessThanOrEqual(batch.count, 256)
        guard batch.count >= 3, case .state(.unavailable) = batch.first else { return XCTFail("Silent data loss") }
        XCTAssertEqual(batch[1], connected)
        XCTAssertEqual(batch.last, .sample(try XCTUnwrap(parse(frame(), time: 0.3))))
    }
}
