import XCTest
@testable import OpenDATACore

final class ScaleAndMCPTests: XCTestCase {
    func testTimemoreRoundTripAndWeightDecode() {
        let tare = TimemoreCodec.tareESP
        XCTAssertEqual(Array(tare.prefix(4)), [0xA5, 0x5A, 0x03, 0x0D])
        XCTAssertEqual(tare.count, 10) // 6 header + 2 payload + 2 CRC

        // weight = 28.4g -> 284 tenths = 0x0000011C; flow = 2.5 ml/s -> 25 -> 0x0019
        let frame = TimemoreCodec.command(opcode: 0x01, cmd: 0x01, payload: [0, 0, 1, 0x1C, 0, 25, 0, 12, 0])
        guard case .weight(let w, let flow, let timer, let over)? = TimemoreCodec.decode(frame) else {
            return XCTFail("expected weight message")
        }
        XCTAssertEqual(w, 28.4, accuracy: 0.001)
        XCTAssertEqual(flow, 2.5, accuracy: 0.001)
        XCTAssertEqual(timer, 12)
        XCTAssertFalse(over)

        var stream = TimemoreStream()
        let prefix = Data(frame.prefix(5))
        XCTAssertTrue(stream.push(prefix).isEmpty)
        let rest = Data(frame.dropFirst(5)) + Data(tare)
        let msgs = stream.push(rest)
        XCTAssertEqual(msgs.count, 1)

        // TIMEMORE BM-ESP (TES015) 实机抓包向量（来自 OpenHOYI 协议测试记录）
        XCTAssertEqual(TimemoreCodec.tareStandard.hexString.uppercased(), "A55A030D000064D1")
        guard case .weight(let wNeg, _, _, _)? = TimemoreCodec.decode(Data(hexString: "A55A01010009FFFFFFEF00000000009343")!) else {
            return XCTFail("real capture weight failed")
        }
        XCTAssertEqual(wNeg, -1.7, accuracy: 0.001)
        guard case .battery(let batt)? = TimemoreCodec.decode(Data(hexString: "A55A01050002035154DD")!) else {
            return XCTFail("real capture battery failed")
        }
        XCTAssertEqual(batt, 81)
        guard case .ack(let cmd, let ok)? = TimemoreCodec.decode(Data(hexString: "A55A030D0001010C64")!) else {
            return XCTFail("real capture tare ack failed")
        }
        XCTAssertEqual(cmd, 0x0D)
        XCTAssertTrue(ok)
    }

    func testBookooFixtureAndClassifier() {
        let sample = BookooCodec.decode(Data(hexString: "030B000000012D007A3A2D03424600C803010084")!)
        XCTAssertNotNil(sample)
        XCTAssertEqual(sample!.weightG, -312.9, accuracy: 0.001)
        XCTAssertEqual(sample!.flowMlS, -8.34, accuracy: 0.001)
        XCTAssertEqual(sample!.batteryPercent, 70)

        XCTAssertEqual(DirectScaleClassifier.classify(name: "BOOKOO-MINI", serviceUUIDs: [], manufacturerData: nil), .bookoo)
        XCTAssertEqual(DirectScaleClassifier.classify(name: "ESPRO-123", serviceUUIDs: [TimemoreCodec.serviceUUID], manufacturerData: Data([2, 3])), .timemoreESP)
    }

    func testMCPToolsNeverExposeDirectMachineActions() throws {
        let names = OpenDATAITools.specs.map { $0.name }
        XCTAssertFalse(names.contains("start_brew"))
        XCTAssertFalse(names.contains("stop_brew"))
        XCTAssertFalse(names.contains("set_temperature"))
        let propose = OpenDATAITools.specs.first { $0.name == "propose_profile" }!
        XCTAssertTrue(propose.requiresNativeConfirmation)

        let reqData = #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"get_machine_status","arguments":{}}}"#.data(using: .utf8)!
        let req = try MCPProtocolCodec.parse(reqData)
        XCTAssertEqual(req.id, .number(7))
        XCTAssertEqual(req.method, "tools/call")
        XCTAssertFalse(req.isNotification)
        let resp = MCPProtocolCodec.success(id: req.id!, result: .object(["ok": .bool(true)]))
        let parsed = try JSONValue.parse(resp)
        XCTAssertEqual(parsed["result"]?["ok"]?.boolValue, true)
    }
}
