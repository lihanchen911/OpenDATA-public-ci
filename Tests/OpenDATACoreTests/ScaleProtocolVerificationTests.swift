import XCTest
@testable import OpenDATACore

final class ScaleProtocolVerificationTests: XCTestCase {

    func testCanonicalBLEUUIDShortAndLongForms() {
        XCTAssertEqual(canonicalBLEUUID("FF12"), BookooCodec.writeUUID)
        XCTAssertEqual(canonicalBLEUUID("ff11"), BookooCodec.notifyUUID)
        XCTAssertEqual(canonicalBLEUUID("0FFE"), BookooCodec.serviceUUID)
        XCTAssertEqual(canonicalBLEUUID("0x0FFE"), "0x0ffe") // 非纯 16 进制短码保持原样小写
        XCTAssertEqual(canonicalBLEUUID("0000FF12-0000-1000-8000-00805F9B34FB"), BookooCodec.writeUUID)
        XCTAssertEqual(canonicalBLEUUID("fff0"), TimemoreCodec.serviceUUID)
    }

    func testClassifierMatchesShortCBUUIDStrings() {
        // CoreBluetooth 对 16 位服务 UUID 的 uuidString 返回 "0FFE"/"FFF0"
        XCTAssertEqual(DirectScaleClassifier.classify(name: "BOOKOO_SC 294761", serviceUUIDs: ["0FFE"], manufacturerData: nil), .bookoo)
        XCTAssertEqual(DirectScaleClassifier.classify(name: "OON_SCALE", serviceUUIDs: ["0ffe"], manufacturerData: nil), .bookoo)
        XCTAssertEqual(DirectScaleClassifier.classify(name: "TES015-1234", serviceUUIDs: ["FFF0"], manufacturerData: Data([0x01, 0x03])), .timemoreESP)
        XCTAssertNil(DirectScaleClassifier.classify(name: "MiBand", serviceUUIDs: ["180D"], manufacturerData: nil))
    }

    func testBookooDecodeOpenHOYIVerifiedVector() throws {
        // 来自 OpenHOYI protocol-core 测试真机 BOOKOO 20 字节帧
        let data = try XCTUnwrap(Data(hexString: "030B000000012D007A3A2D03424600C803010084"))
        let sample = try XCTUnwrap(BookooCodec.decode(data))
        XCTAssertEqual(sample.weightG, -312.9, accuracy: 0.0001)
        XCTAssertEqual(sample.flowMlS, -8.34, accuracy: 0.0001)
        XCTAssertEqual(sample.batteryPercent, 70)

        // 正重量帧
        var positiveBytes: [UInt8] = [0x03, 0x0B, 0, 0, 0, 0, 43, 0x00, 0x01, 0x2C, 43, 0x00, 0x64, 0x55, 0, 0, 0, 0, 0, 0]
        let xor: UInt8 = positiveBytes.dropLast().reduce(0, { $0 ^ $1 })
        positiveBytes[19] = xor
        let s2 = try XCTUnwrap(BookooCodec.decode(Data(positiveBytes)))
        XCTAssertEqual(s2.weightG, 3.00, accuracy: 0.0001) // 0x012C = 300 -> 3.00g
        XCTAssertEqual(s2.flowMlS, 1.00, accuracy: 0.0001) // 0x0064 = 100 -> 1.00 ml/s
        XCTAssertEqual(s2.batteryPercent, 85)

        // 校验和错误 / 非 ASCII 符号 / 长度错误必须拒绝
        var badXor = positiveBytes
        badXor[19] ^= 0xFF
        XCTAssertNil(BookooCodec.decode(Data(badXor)))

        var badSign = positiveBytes
        badSign[6] = 1
        let xor2: UInt8 = badSign.dropLast().reduce(0, { $0 ^ $1 })
        badSign[19] = xor2
        XCTAssertNil(BookooCodec.decode(Data(badSign)))

        XCTAssertNil(BookooCodec.decode(Data(positiveBytes.prefix(10))))
    }

    func testBookooInitializationScheduleAndTare() {
        XCTAssertEqual(BookooCodec.initializationIntervals, [500, 500, 1000])
        let frames = BookooCodec.initialization.map { $0.data.map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(frames, ["030a02000308", "030a0300141e", "030a08010000"])
        for item in BookooCodec.initialization {
            XCTAssertEqual(item.data.reduce(0, { $0 ^ $1 }), 0, "初始化帧自身必须满足 XOR 校验")
        }
        XCTAssertEqual(BookooCodec.tare.map { String(format: "%02x", $0) }.joined(), "030a01000008")
    }
}
