import XCTest
@testable import OpenDATACore

final class Moto80ProtocolTests: XCTestCase {

    // 1. 官方示例广播名匹配（Custom Service UUID 不在广播里，只按名称匹配）
    func testDeviceNameMatching() {
        XCTAssertTrue(Moto80Protocol.isMotto80Name("BOOKOO MT80 1A2B3C4D"))
        XCTAssertTrue(Moto80Protocol.isMotto80Name("bookoo mt80 aabbccdd"))
        XCTAssertTrue(Moto80Protocol.isMotto80Name("MT80-TEST"))
        XCTAssertFalse(Moto80Protocol.isMotto80Name("BOOKOO_SC"))
        XCTAssertFalse(Moto80Protocol.isMotto80Name("BOOKOO"))
        XCTAssertFalse(Moto80Protocol.isMotto80Name("BGM_Pro"))
        XCTAssertFalse(Moto80Protocol.isMotto80Name(""))
    }

    // 2. 官方 UUID
    func testOfficialUUIDs() {
        XCTAssertEqual(Moto80Protocol.serviceUUID, "4d543830-0001-4b80-8f00-424f4f4b4f4f")
        XCTAssertEqual(Moto80Protocol.rxUUID, "4d543830-0002-4b80-8f00-424f4f4b4f4f")
        XCTAssertEqual(Moto80Protocol.txUUID, "4d543830-0003-4b80-8f00-424f4f4b4f4f")
        XCTAssertEqual(canonicalBLEUUID(Moto80Protocol.serviceUUID), "4d543830-0001-4b80-8f00-424f4f4b4f4f")
    }

    // 3. 握手 JSON 与官方文档逐字节一致
    func testHandshakePayloadExact() {
        let data = Moto80Protocol.handshakeData()
        let str = String(data: data, encoding: .utf8)
        XCTAssertEqual(str, "{\"request\":{\"appHello\":{\"op\":\"handshake\"}}}")
    }

    // 4. 官方文档默认 20 字节包分片：8 字节头小端 + 12 字节 payload，sequence 组内一致且跨消息递增
    func testFragmentEncodingHeaderAndOffsets() throws {
        let payload = Data("1234567890123456789012345".utf8) // 25 字节 -> 3 片（12, 12, 1）
        let frames = try Moto80Protocol.fragment(payload, sequence: 0x1234, packetLength: 20)
        XCTAssertEqual(frames.count, 3)
        XCTAssertEqual(frames[0].count, 20)
        XCTAssertEqual(frames[2].count, 9)
        let b0 = [UInt8](frames[0])
        XCTAssertEqual(Array(b0[0..<8]), [0xA5, 0x01, 0x34, 0x12, 0x19, 0x00, 0x00, 0x00])
        let b1 = [UInt8](frames[1])
        XCTAssertEqual(Array(b1[0..<8]), [0xA5, 0x01, 0x34, 0x12, 0x19, 0x00, 12, 0x00])
        let b2 = [UInt8](frames[2])
        XCTAssertEqual(Array(b2[0..<8]), [0xA5, 0x01, 0x34, 0x12, 0x19, 0x00, 24, 0x00])
    }

    // 5. 正常分片重组（中文多字节 UTF-8 被切在字符中间也必须正确拼回）
    func testReassemblyRoundTripWithChineseJSON() throws {
        let json = "{\"response\":{\"geneSetting\":{\"result\":\"success\",\"data\":{\"bladeGap\":420,\"name\":\"意式深烘\"}}}}"
        let original = Data(json.utf8)
        let frames = try Moto80Protocol.fragment(original, sequence: 7, packetLength: 20)
        XCTAssertEqual(frames.count, 8) // 95 UTF-8 字节 / 每片 12 字节 = 8 片
        var r = Moto80Reassembler()
        var result: Data? = nil
        for f in frames {
            let got = try r.feed(f)
            if let got { result = got }
        }
        XCTAssertEqual(result, original)
    }

    // 6. 重组边界：乱序/seq 不匹配报错并重置；2 秒超时后新片需重新从 offset=0 开始；非法 magic 拒绝
    func testReassemblyErrorsAndTimeout() throws {
        let payload = Data("abcdefghijklmnopqrstuvwx".utf8) // 24 bytes -> 2 frames of 20B
        let frames = try Moto80Protocol.fragment(payload, sequence: 3, packetLength: 20)
        var r = Moto80Reassembler()
        _ = try r.feed(frames[0])
        // 非 offset 0 但 seq 不符 -> 抛错
        var badSeq = [UInt8](frames[1])
        badSeq[2] = 99
        XCTAssertThrowsError(try r.feed(Data(badSeq)))

        // 重新喂第一片，间隔超过 2 秒再喂第二片 -> 超时重置，第二片视为孤立的非零 offset 片而抛错
        var r2 = Moto80Reassembler()
        let t0 = Date(timeIntervalSince1970: 1000)
        _ = try r2.feed(frames[0], now: t0)
        XCTAssertThrowsError(try r2.feed(frames[1], now: t0.addingTimeInterval(2.5)))

        // 新 offset=0 片替换未完成消息（不抛错）
        var r3 = Moto80Reassembler()
        _ = try r3.feed(frames[0], now: t0)
        let single = try Moto80Protocol.fragment(Data("hi".utf8), sequence: 9, packetLength: 20)
        let got = try r3.feed(single[0], now: t0.addingTimeInterval(0.1))
        XCTAssertEqual(got, Data("hi".utf8))

        // 过短帧与错误 magic
        XCTAssertThrowsError(try r3.feed(Data([0xA5, 0x01, 0, 0, 0, 0, 0, 0])))
        var badMagic = [UInt8](single[0])
        badMagic[0] = 0x5A
        XCTAssertThrowsError(try r3.feed(Data(badMagic)))
    }

    // 7. 单次广播同包同时含 baseInfo 与 periodInfo 时必须同时解析出两者（官方示例字段）
    func testCombinedBaseInfoAndPeriodInfoInOneEnvelope() throws {
        let json = """
        {"broadcast":{
            "baseInfo":{"releaseVer":102190820,"snCode":"SN0000000MT12355","wifiName":"BK-WIFI"},
            "periodInfo":{"feedingRpm":65,"bladeGap":500,"grindRpm":700,"humidity":25,"devState":"HighSpeedClean","netState":"CONNECTED","totalGrinds":120,"cupDetect":true,"autoStop":true,"fastClean":true,"brightness":5,"standbySec":60,"selectPreset":-1}
        }}
        """
        let msg = Moto80Protocol.parseMessage(Data(json.utf8))
        XCTAssertNotNil(msg)
        XCTAssertEqual(msg?.baseInfo?.firmwareText, "1.2.19.0820")
        XCTAssertEqual(msg?.baseInfo?.snCode, "SN0000000MT12355")
        XCTAssertEqual(msg?.baseInfo?.wifiName, "BK-WIFI")
        XCTAssertTrue(msg?.baseInfo?.meetsMinimumFirmware ?? false)
        XCTAssertEqual(msg?.periodInfo?.bladeGap, 500)
        XCTAssertEqual(msg?.periodInfo?.grindRpm, 700)
        XCTAssertEqual(msg?.periodInfo?.feedingRpm, 65)
        XCTAssertEqual(msg?.periodInfo?.humidity, 25)
        XCTAssertEqual(msg?.periodInfo?.devState, "HighSpeedClean")
        XCTAssertEqual(msg?.periodInfo?.selectPreset, -1)
        XCTAssertEqual(Moto80Protocol.stateLabel("HighSpeedClean"), "高速清粉中")
        XCTAssertEqual(Moto80Protocol.stateLabel("HIGHSPEEDCLEAN"), "高速清粉中")
        XCTAssertEqual(Moto80Protocol.stateLabel("BootGuide"), "开机引导中")
        XCTAssertEqual(Moto80Protocol.stateLabel("ADJUSTMENTPURGE"), "调磨清粉中")
        // 未知非空枚举不能导致整条解析失败
        XCTAssertEqual(Moto80Protocol.stateLabel("FUTURE_STATE"), "FUTURE_STATE")
    }

    // 8. 固件版本格式化与最低版本判断（官方两个示例）
    func testFirmwareVersionFormatting() {
        XCTAssertEqual(Moto80Protocol.formatFirmware(102040416), "1.2.4.0416")
        XCTAssertEqual(Moto80Protocol.formatFirmware(102190820), "1.2.19.0820")
        XCTAssertEqual(Moto80Protocol.formatFirmware(103111020), "1.3.11.1020")
        XCTAssertTrue(Moto80BaseInfo(releaseVer: 102190820, snCode: "", wifiName: nil).meetsMinimumFirmware)
        XCTAssertFalse(Moto80BaseInfo(releaseVer: 102040416, snCode: "", wifiName: nil).meetsMinimumFirmware)
    }

    // 9. geneSetting 请求构造与范围校验（RPM 500–1500、下豆 10–65、预设 -1...9，拒绝布尔当整数/越界值）
    func testGeneSettingValidationAndSerialization() {
        XCTAssertEqual(String(data: Moto80Protocol.geneSettingGetAll(), encoding: .utf8),
                       "{\"request\":{\"geneSetting\":{\"op\":\"get\",\"selector\":{\"type\":\"all\"}}}}")
        XCTAssertNotNil(Moto80Protocol.geneSettingSet(["grindRpm": 1200, "feedingRpm": 55]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["grindRpm": 499]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["grindRpm": 1501]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["feedingRpm": 66]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["selectPreset": 10]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["cupDetect": 1]))
        XCTAssertNotNil(Moto80Protocol.geneSettingSet(["selectPreset": -1, "autoStop": false]))
        XCTAssertNil(Moto80Protocol.geneSettingSet([:]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["unknownKey": 1]))
    }

    // 10. 预设增改删请求、字段长度（32 UTF-8 字节、过滤 emoji）、uid 与总次数只读约束
    func testPresetRequestsAndFieldLimits() {
        let uid = "5f2c8a0b9d6e4f31a7c2b8d4e1f6a903"
        let add = Moto80Protocol.grindPresetAdd(uid: uid, index: 2, name: "意式 ☕️ 双份", bladeGap: 180, feedingRpm: 62, grindRpm: 1100)
        XCTAssertNotNil(add)
        if let add {
            let s = String(data: add, encoding: .utf8) ?? ""
            XCTAssertFalse(s.contains("☕️"))
            let obj = try? JSONSerialization.jsonObject(with: add) as? [String: Any]
            let req = (obj?["request"] as? [String: Any])?["grindPreset"] as? [String: Any]
            let data = req?["data"] as? [String: Any]
            XCTAssertEqual(data?["uid"] as? String, uid)
            XCTAssertEqual(Moto80Protocol.intValue(data?["index"]), 2)
            XCTAssertNil(data?["totalGrinds"])
        }
        // 中文 11 个字（33 字节）会被截断到 <= 32 字节且不破字符
        let longChinese = String(repeating: "磨", count: 20)
        let clean = Moto80Protocol.sanitizePresetName(longChinese)
        XCTAssertEqual(clean.utf8.count, 30) // 每汉字 3 字节，放满 10 字为 30 字节，第 11 字 33>32 即停且不破字符
        XCTAssertLessThanOrEqual(clean.utf8.count, 32)
        XCTAssertNil(Moto80Protocol.grindPresetAdd(uid: "short", index: 0, name: "A", bladeGap: 100, feedingRpm: 50, grindRpm: 800))
        XCTAssertNil(Moto80Protocol.grindPresetUpdate(uid: uid))
        XCTAssertNil(Moto80Protocol.grindPresetUpdate(uid: uid, grindRpm: 1600))
        XCTAssertNotNil(Moto80Protocol.grindPresetDelete(uid: uid))
    }

    // 11. 官方 UID FNV-1a 测试向量与冲突规避
    func testOfficialUIDTestVectorAndCollision() {
        let uid = Moto80Protocol.presetUID(deviceID: "AA:BB:CC:DD:EE:FF", timestampMs: 1788336000000, seed: 3)
        XCTAssertEqual(uid, "ae8f0ec693f96e37140fc424ab5df303")
        XCTAssertEqual(uid.utf8.count, 32)
        // 无 MAC 回退全 0 也能生成 32 位小写 hex；与已有 uid 冲突时换 seed 不重复
        let fallback = Moto80Protocol.presetUID(deviceID: "no-mac", timestampMs: 100, seed: 0)
        XCTAssertEqual(fallback.count, 32)
        let next = Moto80Protocol.presetUID(deviceID: "AA:BB:CC:DD:EE:FF", timestampMs: 1788336000000, seed: 3, existingUIDs: [uid])
        XCTAssertEqual(next.count, 32)
        XCTAssertNotEqual(next, uid)
    }

    // 12. response 解析（成功/失败、data 解码预设与 geneSetting 部分字段合并、错误字段）
    func testResponseParsingAndPresetModels() {
        let successJSON = """
        {"response":{"grindPreset":{"result":"success","data":[
          {"uid":"7a1e4c9d2b6f45c8a0d3e7f9b2c4d615","name":"手冲","note":"","bladeGap":520,"feedingRpm":48,"grindRpm":720,"totalGrinds":14,"index":1},
          {"uid":"5f2c8a0b9d6e4f31a7c2b8d4e1f6a903","name":"意式","note":"","bladeGap":350,"feedingRpm":55,"grindRpm":600,"totalGrinds":27,"index":0}
        ]}}}
        """
        let msg = Moto80Protocol.parseMessage(Data(successJSON.utf8))
        XCTAssertEqual(msg?.response?.module, "grindPreset")
        XCTAssertEqual(msg?.response?.isSuccess, true)
        let presets = msg?.response?.presets() ?? []
        XCTAssertEqual(presets.count, 2)
        XCTAssertEqual(presets.first?.index, 0)
        XCTAssertEqual(presets.first?.name, "意式")
        XCTAssertEqual(presets.last?.bladeGap, 520)

        let failJSON = """
        {"response":{"grindPreset":{"result":"fail","error":{"code":"CONFLICT","message":"preset count exceeded","field":"data.index"}}}}
        """
        let failMsg = Moto80Protocol.parseMessage(Data(failJSON.utf8))
        XCTAssertEqual(failMsg?.response?.isSuccess, false)
        XCTAssertEqual(failMsg?.response?.errorCode, "CONFLICT")
        XCTAssertEqual(failMsg?.response?.errorField, "data.index")
        XCTAssertNil(failMsg?.response?.presets())

        // set 响应只回显部分字段时合并进缓存，不覆盖未返回的字段
        let setJSON = """
        {"response":{"geneSetting":{"result":"success","data":{"grindRpm":900}}}}
        """
        var base = Moto80GeneSettings()
        base.grindRpm = 700
        base.feedingRpm = 50
        let merged = Moto80Protocol.parseMessage(Data(setJSON.utf8))?.response?.settings(merging: base)
        XCTAssertEqual(merged?.grindRpm, 900)
        XCTAssertEqual(merged?.feedingRpm, 50)

        // 同一 envelope 同时带 broadcast 与 response 时两者都要解析出来
        let bothJSON = """
        {"broadcast":{"periodInfo":{"bladeGap":410,"grindRpm":850,"feedingRpm":50,"devState":"GRINDING"}},
         "response":{"geneSetting":{"result":"success","data":{"grindRpm":850}}}}
        """
        let both = Moto80Protocol.parseMessage(Data(bothJSON.utf8))
        XCTAssertEqual(both?.periodInfo?.devState, "GRINDING")
        XCTAssertNotNil(both?.response)
        XCTAssertTrue(Moto80Protocol.isBusyState(both?.periodInfo?.devState ?? ""))
    }

    // 13. 研磨区间解析（lo/hi 自动排序容错）
    func testGrindSectionParsing() {
        let json = """
        {"response":{"grindSection":{"result":"success","data":[{"name":"意式","range":[120,220]},{"name":"手冲","range":[480,400]}]}}}
        """
        let sections = Moto80Protocol.parseMessage(Data(json.utf8))?.response?.sections() ?? []
        XCTAssertEqual(sections.count, 2)
        XCTAssertEqual(sections[0].lower, 120)
        XCTAssertEqual(sections[0].upper, 220)
        XCTAssertEqual(sections[1].lower, 400)
        XCTAssertEqual(sections[1].upper, 480)
    }

    // 14. 数值 0/1 与布尔的严格区分（防 Darwin NSNumber 桥接把 index=0/1 判为 Bool 而丢弃预设）
    func testNumericZeroOneVersusBoolean() {
        XCTAssertEqual(Moto80Protocol.intValue(NSNumber(value: 0)), 0)
        XCTAssertEqual(Moto80Protocol.intValue(NSNumber(value: 1)), 1)
        XCTAssertEqual(Moto80Protocol.intValue(0), 0)
        XCTAssertEqual(Moto80Protocol.intValue(1), 1)
        XCTAssertNil(Moto80Protocol.intValue(NSNumber(value: true)))
        XCTAssertNil(Moto80Protocol.intValue(true))
        XCTAssertNil(Moto80Protocol.boolValue(NSNumber(value: 0)))
        XCTAssertNil(Moto80Protocol.boolValue(NSNumber(value: 1)))
        XCTAssertEqual(Moto80Protocol.boolValue(NSNumber(value: true)), true)
        XCTAssertEqual(Moto80Protocol.boolValue(NSNumber(value: false)), false)
        XCTAssertNil(Moto80Protocol.geneSettingSet(["selectPreset": true]))
        XCTAssertNotNil(Moto80Protocol.geneSettingSet(["selectPreset": 1]))
        XCTAssertNil(Moto80Protocol.geneSettingSet(["cupDetect": 0]))
        XCTAssertNotNil(Moto80Protocol.geneSettingSet(["cupDetect": true]))
    }

    // 15. 回收站请求 JSON 构造与参数边界（官方 §10.6 / §10.7）
    func testGrindPresetTombstoneRequests() throws {
        let getData = Moto80Protocol.grindPresetGetTombstones()
        let getObj = try JSONSerialization.jsonObject(with: getData) as! [String: Any]
        let getBody = ((getObj["request"] as! [String: Any])["grindPreset"] as! [String: Any])
        XCTAssertEqual(getBody["op"] as? String, "get")
        XCTAssertEqual((getBody["selector"] as! [String: Any])["type"] as? String, "tombstones")

        let uid = "3c8d5a9e1b7246f0a4d9c7e2b1f6358a"
        let withIdx = try XCTUnwrap(Moto80Protocol.grindPresetRestore(uid: uid, index: 0))
        let obj = try JSONSerialization.jsonObject(with: withIdx) as! [String: Any]
        let body = ((obj["request"] as! [String: Any])["grindPreset"] as! [String: Any])
        XCTAssertEqual(body["op"] as? String, "restore")
        let sel = body["selector"] as! [String: Any]
        XCTAssertEqual(sel["type"] as? String, "uid")
        XCTAssertEqual(sel["value"] as? String, uid)
        let dataDict = body["data"] as! [String: Any]
        XCTAssertEqual(Moto80Protocol.intValue(dataDict["index"]), 0)
        XCTAssertNil(Moto80Protocol.boolValue(dataDict["index"]))

        // 省略 index 时不携带 data，由设备恢复到列表末尾
        let noIdx = try XCTUnwrap(Moto80Protocol.grindPresetRestore(uid: uid))
        let noObj = try JSONSerialization.jsonObject(with: noIdx) as! [String: Any]
        let noBody = ((noObj["request"] as! [String: Any])["grindPreset"] as! [String: Any])
        XCTAssertNil(noBody["data"])

        // 非法 UID 或越界 index 拒绝构造
        XCTAssertNil(Moto80Protocol.grindPresetRestore(uid: "short", index: 0))
        XCTAssertNil(Moto80Protocol.grindPresetRestore(uid: uid, index: -1))
        XCTAssertNil(Moto80Protocol.grindPresetRestore(uid: uid, index: 10))
        XCTAssertNotNil(Moto80Protocol.grindPresetRestore(uid: uid, index: 9))
    }

    // 16. 回收站响应解析、排序与数值/布尔严格区分（deletedSeq 0/1 不被误判为 Bool）
    func testTombstoneParsingAndOrdering() throws {
        let arr: [Any] = [
            ["uid": "000000000000000000000000000000b1", "lastName": "浅烘", "deletedSeq": NSNumber(value: 1), "deletedUtcTime": NSNumber(value: 1719830400), "hasStatSlot": NSNumber(value: true)] as [String: Any],
            ["uid": "000000000000000000000000000000a0", "lastName": "意式", "deletedSeq": NSNumber(value: 0), "deletedUtcTime": 0, "hasStatSlot": NSNumber(value: false)] as [String: Any],
            ["uid": "000000000000000000000000000000c5", "lastName": "深烘", "deletedSeq": NSNumber(value: 12)] as [String: Any],
            ["lastName": "缺UID条目"] as [String: Any]
        ]
        let resp = Moto80Response(module: "grindPreset", isSuccess: true, data: arr, errorCode: nil, errorMessage: nil, errorField: nil)
        let list = try XCTUnwrap(resp.tombstones())
        XCTAssertEqual(list.count, 3)
        // 按 deletedSeq 降序：12, 1, 0
        XCTAssertEqual(list[0].deletedSeq, 12)
        XCTAssertEqual(list[0].lastName, "深烘")
        XCTAssertTrue(list[0].hasStatSlot)
        XCTAssertEqual(list[1].deletedSeq, 1)
        XCTAssertEqual(list[1].uid, "000000000000000000000000000000b1")
        XCTAssertEqual(list[2].deletedSeq, 0)
        XCTAssertEqual(list[2].deletedUtcTime, 0)
        XCTAssertFalse(list[2].hasStatSlot)

        let failResp = Moto80Response(module: "grindPreset", isSuccess: false, data: nil, errorCode: "INVALID_PARAM", errorMessage: nil, errorField: nil)
        XCTAssertNil(failResp.tombstones())
    }
}
