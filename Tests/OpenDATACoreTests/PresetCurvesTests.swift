import XCTest
@testable import OpenDATACore

final class PresetCurvesTests: XCTestCase {
    func testAllPresetCurvesCompileForBothFormats() throws {
        let presets = BrewProfile.presets
        XCTAssertGreaterThanOrEqual(presets.count, 20, "Should bundle rich official/classic curve library")

        var ids = Set<UUID>()
        for p in presets {
            XCTAssertTrue(ids.insert(p.id).inserted, "Duplicate preset id: \(p.name)")
            let issues = ProfileCompiler.validationErrors(p)
            XCTAssertTrue(issues.isEmpty, "\(p.name) validation failed: \(issues)")

            let legacy = try ProfileCompiler.buildPlan(profile: p, isBinding: false, format: .legacy)
            XCTAssertEqual(legacy.writes.last?.values, [2], "real_mode must be 2 for \(p.name)")
            let packed = try ProfileCompiler.buildPlan(profile: p, isBinding: false, format: .packed)
            XCTAssertEqual(packed.writes.last?.values, [2], "packed real_mode must be 2 for \(p.name)")

            // Also verify binding slot compilation used by physical button binding
            let binding = try ProfileCompiler.buildPlan(profile: p, isBinding: true, format: .packed)
            XCTAssertNotNil(binding.bindExtraWrite)
        }
    }

    func testDefaultManualButtonMatchesOfficialFactory() {
        let cfg = MachineConfig()
        XCTAssertEqual(cfg.manualBrewTimeS, 4, "Official DATA manual states M button default is 4s / 9bar")
        XCTAssertEqual(cfg.manualBrewPressureBar, 9)
    }
}
