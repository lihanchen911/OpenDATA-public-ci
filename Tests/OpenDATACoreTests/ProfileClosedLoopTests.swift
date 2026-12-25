import XCTest
@testable import OpenDATACore

final class ProfileClosedLoopTests: XCTestCase {
    func testLegacyAndPackedEncoding() throws {
        let p = BrewProfile(name: "Testy", brewTempC: 93, finishKind: .volume, finishValue: 68, stages: [
            BrewStage(label: "Preinfuse", duration: 7, priority: .pressure, pressure: 6.1, waitAfter: 8),
            BrewStage(label: "Flow", duration: 20, priority: .flow, flow: 1.7, waitAfter: 1),
            BrewStage(label: "Tail", duration: 4, priority: .pressure, pressure: 1.1, waitAfter: 5)
        ])
        XCTAssertEqual(ProfileCompiler.format(forFirmware: 18705), .legacy)
        XCTAssertEqual(ProfileCompiler.format(forFirmware: 18706), .packed)
        XCTAssertEqual(ProfileCompiler.format(forFirmware: nil), .legacy)

        let legacy = try ProfileCompiler.buildPlan(profile: p, format: .legacy)
        XCTAssertEqual(legacy.base, 2048)
        XCTAssertEqual(legacy.writes.first!.values, [1, 1, 1, 1, 68, 0, 0])
        XCTAssertEqual(legacy.writes[1].address, 2056)
        XCTAssertEqual(legacy.writes[1].values, [7, 61, 0, 8, 0, 0])
        XCTAssertEqual(legacy.writes[2].address, 2065)
        XCTAssertEqual(legacy.writes[2].values, [20, 0, 17, 1, 0, 1])
        XCTAssertEqual(legacy.writes.last!.address, 87)
        XCTAssertEqual(legacy.writes.last!.values, [2])
        XCTAssertFalse(legacy.writes.contains { $0.address == 150 }) // 上传不带启停动作

        let packed = try ProfileCompiler.buildPlan(profile: p, format: .packed)
        XCTAssertEqual(packed.writes.first!.values.count, 8)
        XCTAssertEqual(packed.writes.first!.values[0], 1 | 4 | 16 | 256)
        XCTAssertEqual(packed.writes[1].values[0], 61) // pressure 6.1*10 low byte
        XCTAssertEqual(packed.writes[1].values[3], 7)
        XCTAssertEqual(packed.writes[2].values[0], 17 << 8)
        XCTAssertEqual(packed.writes[2].values[1], 2) // isFlow bit1 = 2，非末段 last=0
        // 最后一段强制 wait=0 和结束标志
        XCTAssertEqual(packed.writes[3].values[1], 1)
        XCTAssertEqual(packed.writes[3].values[4], 0)
        XCTAssertEqual(packed.writes.last!.address, 87)
    }

    func testShareCodecAndSanitizer() throws {
        let p = BrewProfile.presets[1]
        let data = try ProfileShareCodec.encode(p)
        let decoded = try ProfileShareCodec.decode(data)
        XCTAssertEqual(decoded.id, p.id)
        XCTAssertEqual(decoded.stages.count, p.stages.count)

        let dangerous = BrewProfile(name: "Bad", brewTempC: 110, finishKind: .weight, finishValue: 300,
                                    stages: [BrewStage(label: "高压", duration: 99, priority: .pressure, pressure: 30, waitAfter: 99)])
        let clean = ProfileSanitizer.sanitize(dangerous, maxPressure: 10.5).profile
        XCTAssertEqual(clean.brewTempC, 96)
        XCTAssertLessThanOrEqual(clean.stages[0].pressure, 10.5)
        XCTAssertLessThanOrEqual(clean.stages[0].duration, 60)
        XCTAssertEqual(clean.stages.last!.waitAfter, 0)
        XCTAssertLessThanOrEqual(clean.finishValue, 120)
    }

    func testInitialProfilesDifferAndLoopRespondsToTaste() {
        let lightWashed = ClosedLoopTuner.initial(input: BeanProfileInput(beanName: "耶加", roastLevel: .light, process: .washed)).profile
        let dark = ClosedLoopTuner.initial(input: BeanProfileInput(beanName: "曼特宁", roastLevel: .dark, process: .natural)).profile
        let anaerobic = ClosedLoopTuner.initial(input: BeanProfileInput(beanName: "厌氧瑰夏", roastLevel: .lightMedium, process: .anaerobic)).profile
        XCTAssertNotEqual(lightWashed.brewTempC, dark.brewTempC)
        XCTAssertNotEqual(lightWashed.stages.map { $0.priority }, dark.stages.map { $0.priority })
        XCTAssertLessThan(anaerobic.stages[0].pressure, lightWashed.stages[0].pressure)

        let input = BeanProfileInput(beanName: "测试", roastLevel: .light, process: .washed, doseG: 18, targetYieldG: 36)
        let shot = ShotRecord(startedAt: Date().addingTimeInterval(-18), endedAt: Date(), profileId: lightWashed.id,
                              profileName: lightWashed.name, profileSnapshot: lightWashed, beanName: "测试",
                              doseG: 18, targetYieldG: 36, measuredYieldG: 42, durationS: 17,
                              peakPressure: 8, avgPressure: 7, peakFlow: 4, samples: [])
        let sourFast = ClosedLoopTuner.next(current: lightWashed, lastShot: shot, input: input,
                                            feedback: TasteFeedback(tags: ["偏酸", "流速过快"]), historyCount: 1)
        XCTAssertNotEqual(sourFast.changeSummary, "本杯已进入甜区，保持曲线作为基准（未做无意义改动）")
        XCTAssertTrue(ProfileCompiler.validationErrors(sourFast.profile, maxPressure: 10.5).isEmpty)

        let balancedShot = ShotRecord(startedAt: Date().addingTimeInterval(-30), endedAt: Date(), profileId: lightWashed.id,
                                      profileName: lightWashed.name, profileSnapshot: lightWashed, beanName: "测试",
                                      doseG: 18, targetYieldG: 36, measuredYieldG: 36, durationS: 30,
                                      peakPressure: 8, avgPressure: 7, peakFlow: 3, samples: [])
        let good = ClosedLoopTuner.next(current: lightWashed, lastShot: balancedShot, input: input,
                                        feedback: TasteFeedback(tags: ["均衡好喝"]), historyCount: 2)
        XCTAssertEqual(good.profile.stages.map { $0.pressure }, lightWashed.stages.map { $0.pressure })
    }

    func testSafetyGateBlocksUnsafeStates() {
        var s = SafetySnapshot(isConnected: true, isReady: true, status: .idle, errorCode: 0,
                               brewTempC: 93.2, targetBrewTempC: 93, brewBoilerEnabled: true, pressureBar: 0.1,
                               telemetryAgeS: 0.2, hasFreshScale: true, scaleAgeS: 0.3, scaleWeightG: 0.1,
                               profileUploaded: true, readbackVerified: true)
        XCTAssertTrue(SafetyGate.canStart(SafetyGate.evaluate(snapshot: s, profile: BrewProfile.presets[0], autonomy: .l2SemiAuto)))

        s.errorCode = 1
        XCTAssertFalse(SafetyGate.canStart(SafetyGate.evaluate(snapshot: s, profile: BrewProfile.presets[0], autonomy: .l2SemiAuto)))
        s.errorCode = 0
        s.status = .profile
        XCTAssertFalse(SafetyGate.canStart(SafetyGate.evaluate(snapshot: s, profile: BrewProfile.presets[0], autonomy: .l2SemiAuto)))
        s.status = .idle
        s.hasFreshScale = false
        XCTAssertFalse(SafetyGate.canStart(SafetyGate.evaluate(snapshot: s, profile: BrewProfile.presets[0], autonomy: .l2SemiAuto)))
    }
}
