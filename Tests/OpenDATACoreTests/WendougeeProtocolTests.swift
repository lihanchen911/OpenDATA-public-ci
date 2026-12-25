import XCTest
@testable import OpenDATACore

final class WendougeeProtocolTests: XCTestCase {
    private func regResponse(_ words: [Int]) -> Data {
        var body: [UInt8] = [1, 3, UInt8(words.count * 2)]
        for w in words { body.append(UInt8((w >> 8) & 0xFF)); body.append(UInt8(w & 0xFF)) }
        return ModbusCodec.appendCRC(body)
    }

    private func coilResponse(_ bytes: [UInt8]) -> Data {
        ModbusCodec.appendCRC([1, 1, UInt8(bytes.count)] + bytes)
    }

    func testKnownModbusVectors() throws {
        XCTAssertEqual(try ModbusCodec.readHolding(address: 0, count: 37).hexString, "0103000000258411")
        XCTAssertEqual(try ModbusCodec.readHolding(address: 1404, count: 20).hexString, "0103057c001484d1")
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 150, on: true).hexString, "01050096ff006c16")
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 150, on: false).hexString, "0105009600002de6")
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 154, on: true).hexString, "0105009aff00ac15")
        XCTAssertTrue(ModbusCodec.verifyCRC(Data(hexString: "0105009d00005c24")!))
    }

    func testTelemetryAndConfigDecode() throws {
        var w = Array(repeating: 0, count: 22)
        w[1] = 148      // 1405 = 14.8s (0.1s 单位)
        w[2] = 1        // 1406 缺水报警
        w[4] = 1255     // 1408 蒸汽温
        w[5] = 935      // 1409 冲泡温
        w[6] = 86       // 1410 压力 8.6bar
        w[7] = 46       // 1411 水量
        w[8] = 0        // 1412
        w[11] = 284     // 1415 28.4g
        w[13] = 15      // 1417
        w[18] = 3       // 1422 原始 3 ml/s
        w[19] = 32      // 1423 3.2g/s
        let t = try ModbusCodec.parseTelemetry(regResponse(w))
        XCTAssertEqual(t.elapsedSeconds, 14.8, accuracy: 0.001)
        XCTAssertEqual(t.brewTempC, 93.5, accuracy: 0.001)
        XCTAssertEqual(t.steamTempC, 125.5, accuracy: 0.001)
        XCTAssertEqual(t.pressureBar, 8.6, accuracy: 0.001)
        XCTAssertEqual(t.weightG, 28.4, accuracy: 0.001)
        XCTAssertEqual(t.flowMlS, 3, accuracy: 0.001)
        XCTAssertEqual(t.weightRateG, 3.2, accuracy: 0.001)
        XCTAssertTrue(t.isWaterAlarm)

        var c = Array(repeating: 0, count: 37)
        c[0] = 50; c[1] = 50; c[2] = 3
        c[6] = 0; c[7] = 0
        c[8] = 125; c[9] = 92
        c[17] = 100; c[19] = 90; c[22] = 1
        let cfg = try ModbusCodec.parseConfig(regResponse(c), waterAlarmEnabled: false)
        XCTAssertEqual(cfg.brewTempTarget, 92)
        XCTAssertEqual(cfg.steamTempTarget, 125)
        XCTAssertTrue(cfg.brewBoilerEnabled)
        XCTAssertFalse(cfg.waterAlarmEnabled)
        XCTAssertEqual(cfg.manualBrewTimeS, 10, accuracy: 0.001)
        XCTAssertEqual(cfg.manualBrewPressureBar, 9.0, accuracy: 0.001)
    }

    func testStatusPriorityAndStreamResync() throws {
        XCTAssertEqual(try ModbusCodec.parseRunStatus(coilResponse([0x10])), .manual)
        XCTAssertEqual(try ModbusCodec.parseRunStatus(coilResponse([0x11])), .profile)
        XCTAssertEqual(try ModbusCodec.parseRunStatus(coilResponse([0xFF, 0x08])), .freeVariable)
        XCTAssertEqual(try ModbusCodec.parseRunStatus(coilResponse([0xC0])), .waterFlow)
        XCTAssertEqual(try ModbusCodec.parseRunStatus(coilResponse([0x00])), .idle)

        var w = Array(repeating: 0, count: 20)
        w[5] = 935
        w[10] = 0xFF // make inner bytes potentially contain FF55 when combined
        w[11] = 0x55
        let frame = regResponse(w)
        var stream = ModbusStreamReassembler()
        let noiseAndPart: Data = Data([0x99, 0x88]) + Data(frame.prefix(7))
        XCTAssertTrue(stream.push(noiseAndPart).isEmpty)
        let rest = Data(frame.dropFirst(7)) + coilResponse([0])
        let frames = stream.push(rest)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(try ModbusCodec.parseRegisters(frames[0])[5], 935)
    }

    func testFF55FramesAndScaleGrinderEvents() throws {
        XCTAssertEqual(FF55Codec.setLanguage.hexString, "ff55ffff070001015c")
        XCTAssertEqual(FF55Codec.scaleSearchQuery.hexString, "ff55ffff9a0000ed")
        XCTAssertEqual(FF55Codec.scaleScan.hexString, "ff55ffff82000101d7")
        XCTAssertEqual(FF55Codec.scaleStatusRequest.hexString, "ff55ffff8b000100df")
        XCTAssertEqual(FF55Codec.scaleListRequest.hexString, "ff55ffff8c000100e0")

        var stream = ControlFrameStream()
        let s = FF55Codec.build(cmd: 0x81, payload: Array("BOOKOO MINI".utf8))
        let g = FF55Codec.build(cmd: 0x81, payload: Array("BGM_01".utf8))
        let half = s.count - 3
        XCTAssertTrue(stream.push(Data(s.prefix(half))).isEmpty)
        let events = stream.push(Data(s.dropFirst(half)) + g)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(FF55Codec.parseEvent(events[0]), .scaleFound("BOOKOO MINI"))
        XCTAssertEqual(FF55Codec.parseEvent(events[1]), .grinderFound("BGM_01"))
    }
}
