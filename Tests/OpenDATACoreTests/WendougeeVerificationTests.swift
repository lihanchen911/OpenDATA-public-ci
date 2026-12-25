import XCTest
@testable import OpenDATACore

/// Cross-checked against GeeFlow (DATA-S is its tested physical machine) hardcoded wire vectors
/// and wendougee-data-ha's locally observed DATA-S pilot commands.
final class WendougeeVerificationTests: XCTestCase {
    private func hex(_ s: String) -> Data { Data(hexString: s)! }

    func testGeeFlowHardcodedHexVectorsMatchOurBuilders() throws {
        // GeeFlow WendougeeCommands.kt verbatim hex constants
        XCTAssertEqual(try ModbusCodec.readHolding(address: 0, count: 37), hex("0103000000258411")) // CMD_READ_CONFIG_LONG
        XCTAssertEqual(FF55Codec.setLanguage, hex("ff55ffff070001015c"))                            // CMD_SET_LANGUAGE
        XCTAssertEqual(FF55Codec.scaleSearchQuery, hex("ff55ffff9a0000ed"))                         // CMD_SCALE_SEARCH_QUERY
        XCTAssertEqual(try ModbusCodec.readHolding(address: 1404, count: 20), hex("0103057c001484d1")) // CMD_POLLING_LONG (20 words)
        // DATA-S locally verified 22-word request in wendougee-data-ha docs/protocol.md
        XCTAssertEqual(try ModbusCodec.readHolding(address: 1404, count: 22), hex("0103057c00160510"))
        XCTAssertEqual(try ModbusCodec.readCoils(address: 182, count: 24), hex("010100b60018dde6")) // CMD_POLLING_SHORT

        XCTAssertEqual(try ModbusCodec.writeCoil(address: 154, on: true), hex("0105009aff00ac15"))  // CMD_MANUAL_ON
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 154, on: false), hex("0105009a0000ede5")) // CMD_MANUAL_OFF
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 157, on: true), hex("0105009dff001dd4"))  // CMD_FREE_VAR_ON
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 157, on: false), hex("0105009d00005c24")) // CMD_FREE_VAR_OFF
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 150, on: true), hex("01050096ff006c16"))  // CMD_SHORT_PRESS_ON
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 150, on: false), hex("0105009600002de6")) // CMD_SHORT_PRESS_OFF
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 155, on: true), hex("0105009bff00fdd5"))  // CMD_CLEANING_ON
        XCTAssertEqual(try ModbusCodec.writeCoil(address: 155, on: false), hex("0105009b0000bc25")) // CMD_CLEANING_OFF

        XCTAssertEqual(FF55Codec.scaleScan, hex("ff55ffff82000101d7"))
        XCTAssertEqual(FF55Codec.scaleListRequest, hex("ff55ffff8c000100e0"))
        XCTAssertEqual(FF55Codec.scaleStatusRequest, hex("ff55ffff8b000100df"))
    }

    func testHADataSPilotHeaderAndStageEncoding() throws {
        // HA ControlSession: 1-stage 9 bar / 28 s / 65 mL pilot on DATA-S active bank 2048, mode reg 87 = 2
        let profile = BrewProfile(
            name: "Pilot", roastTag: "浅烘", brewTempC: 92, finishKind: .volume, finishValue: 65,
            stages: [BrewStage(label: "主萃", duration: 28, priority: .pressure, pressure: 9.0, flow: 0, waitAfter: 0)]
        )
        let plan = try ProfileCompiler.buildPlan(profile: profile, isBinding: false, format: .legacy)
        XCTAssertEqual(plan.base, 2048)
        XCTAssertEqual(plan.writes[0].address, 2048)
        XCTAssertEqual(plan.writes[0].values, [1, 1, 1, 1, 65, 0, 0]) // exact HA PILOT_HEADER
        XCTAssertEqual(plan.writes[1].address, 2056)                    // base + 8
        XCTAssertEqual(plan.writes[1].values, [28, 90, 0, 0, 1, 0])     // exact HA PILOT_STAGE
        let lastWrite = plan.writes.last!
        XCTAssertEqual(lastWrite.address, 87)
        XCTAssertEqual(lastWrite.values, [2])
        XCTAssertTrue(lastWrite.usesSingleFunction)
        // Verify Modbus FC10 framing for pilot header: length & byte count & CRC round-trip
        let frame = try plan.writes[0].frameData()
        XCTAssertEqual(frame[1], 0x10)
        XCTAssertEqual(frame[2..<6], Data([0x08, 0x00, 0x00, 0x07]))
        XCTAssertTrue(ModbusCodec.verifyCRC(frame))
    }

    func testPackedProfileThresholdAndWordsMatchGeeFlow() throws {
        XCTAssertEqual(ProfileCompiler.format(forFirmware: nil), .legacy)
        XCTAssertEqual(ProfileCompiler.format(forFirmware: 18705), .legacy)
        XCTAssertEqual(ProfileCompiler.format(forFirmware: 18706), .packed) // DATA_S_PACKED_PROFILE_MIN_FIRMWARE

        let p = BrewProfile(
            name: "双段", brewTempC: 93, finishKind: .weight, finishValue: 36,
            stages: [
                BrewStage(label: "浸润", duration: 7, priority: .pressure, pressure: 6.1, waitAfter: 8),
                BrewStage(label: "萃取", duration: 20, priority: .flow, pressure: 0, flow: 1.7, waitAfter: 5),
            ]
        )
        let packed = try ProfileCompiler.buildPlan(profile: p, isBinding: true, format: .packed)
        XCTAssertEqual(packed.base, 2560)
        // Packed header: (0 for weight) | 4 | 16 | 256 = 276, target mL=0, weight=36, zeros -> 8 words
        XCTAssertEqual(packed.writes[0].values, [276, 0, 36, 0, 0, 0, 0, 0])
        // Stage 0 @ base+8 = 2568: p10=61, f10=0 -> word0=61; flags word1=0; w3=7; w4=8 (non-last wait)
        XCTAssertEqual(packed.writes[1].address, 2568)
        XCTAssertEqual(packed.writes[1].values, [61, 0, 0, 7, 8, 0, 0, 0, 0])
        // Stage 1 @ base+17 = 2577: flow 17*? flow 1.7 -> f10=17 -> word0 = 17<<8 = 4352; last+flow flags = 1|2=3; duration 20; last wait 0
        XCTAssertEqual(packed.writes[2].address, 2577)
        XCTAssertEqual(packed.writes[2].values, [17 << 8, 3, 0, 20, 0, 0, 0, 0, 0])
        // Mode 88 = 2, bind extra register 30 = [1] via FC10
        let modeW = packed.writes.last!
        XCTAssertEqual(modeW.address, 88)
        XCTAssertEqual(modeW.values, [2])
        let bind = try XCTUnwrap(packed.bindExtraWrite)
        XCTAssertEqual(bind.address, 30)
        XCTAssertEqual(bind.values, [1])
        XCTAssertFalse(bind.usesSingleFunction)
    }

    func testFirmwareReadRegisterAndErrorCodes() {
        XCTAssertEqual(WDG.firmwareRegister, 0x05A1) // 1441 GeeFlow FIRMWARE_VERSION
        XCTAssertEqual(WDG.regFreeVarTargetBase, 0x058B) // 1419
        XCTAssertEqual(WDG.regFreeVarPrepare, 0x000F) // 15
        XCTAssertEqual(WDG.regFreeVarMode, 0x05B3)   // 1459
        XCTAssertEqual(WDG.waterAlarmRegister, 0x018C) // 396
        var t = MachineTelemetry()
        XCTAssertFalse(t.isWaterAlarm)
        t.errorCode = 1; XCTAssertTrue(t.isWaterAlarm); XCTAssertTrue(t.hasAlarm)
        t.errorCode = 8; XCTAssertTrue(t.isWaterAlarm)
        t.errorCode = 6; XCTAssertFalse(t.isWaterAlarm); XCTAssertTrue(t.hasAlarm) // NTC2 sensor fault is not water alarm
    }

    func testByteByByteModbusFragmentationStillDecodes() throws {
        var words = Array(repeating: 0, count: 22)
        words[5] = 946 // 94.6C brew boiler from HA real DATA-S idle observation
        words[4] = 272 // 27.2C steam boiler
        var body: [UInt8] = [1, 3, UInt8(words.count * 2)]
        for w in words { body.append(UInt8((w >> 8) & 0xFF)); body.append(UInt8(w & 0xFF)) }
        let full = ModbusCodec.appendCRC(body)
        var stream = ModbusStreamReassembler()
        var collected: [Data] = []
        for i in 0..<full.count {
            collected += stream.push(Data([full[i]]))
        }
        XCTAssertEqual(collected.count, 1)
        let decoded = try ModbusCodec.parseTelemetry(collected[0])
        XCTAssertEqual(decoded.brewTempC, 94.6, accuracy: 0.001)
        XCTAssertEqual(decoded.steamTempC, 27.2, accuracy: 0.001)
    }
}
