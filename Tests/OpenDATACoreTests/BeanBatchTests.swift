import XCTest
@testable import OpenDATACore

final class BeanBatchTests: XCTestCase {
    func testRestDaysAndStatus() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let roast = now.addingTimeInterval(-3 * 86400 - 3600)
        let b = BeanBatch(name: "耶加雪菲", roastDate: roast, restTargetDays: 7, remainingGrams: 200)
        XCTAssertEqual(b.restDays(now: now), 3)
        XCTAssertEqual(b.restStatusText(now: now), "养豆第 3 天")
        let later = now.addingTimeInterval(6 * 86400)
        XCTAssertEqual(b.restStatusText(now: later), "赏味第 3 天")
    }

    func testConsumingClampsAtZero() {
        var b = BeanBatch(name: "拼配", remainingGrams: 40, doseGrams: 18)
        b = b.consuming(18)
        XCTAssertEqual(b.remainingGrams, 22, accuracy: 0.001)
        b = b.consuming(50)
        XCTAssertEqual(b.remainingGrams, 0)
    }

    func testLedgerAndCodableRoundtrip() throws {
        let b = BeanBatch(name: "瑰夏", roaster: "测试烘焙", origin: "巴拿马", process: "水洗", remainingGrams: 100, price: 128)
        let data = try JSONEncoder().encode(b)
        let back = try JSONDecoder().decode(BeanBatch.self, from: data)
        XCTAssertEqual(back, b)
        let entry = BeanLedgerEntry(batchId: b.id, batchName: b.name, kind: "CONSUME", deltaGrams: -18, note: "手冲")
        let eData = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(BeanLedgerEntry.self, from: eData).deltaGrams, -18)
    }
}
