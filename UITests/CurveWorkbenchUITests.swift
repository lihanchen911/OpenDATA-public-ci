import XCTest
import UIKit

final class CurveWorkbenchUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func dumpShot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let img = shot.image
        let targetW: CGFloat = 720
        let scale = targetW / max(img.size.width, 1)
        let newSize = CGSize(width: targetW, height: (img.size.height * scale).rounded())
        UIGraphicsBeginImageContextWithOptions(newSize, true, 1.0)
        img.draw(in: CGRect(origin: .zero, size: newSize))
        let scaled = UIGraphicsGetImageFromCurrentImageContext() ?? img
        UIGraphicsEndImageContext()
        let data = scaled.jpegData(compressionQuality: 0.65) ?? Data()
        let b64 = data.base64EncodedString()
        let chunkSize = 600
        var idx = 0
        var pos = b64.startIndex
        while pos < b64.endIndex {
            let end = b64.index(pos, offsetBy: chunkSize, limitedBy: b64.endIndex) ?? b64.endIndex
            let part = String(b64[pos..<end])
            NSLog("%@", "IMGCHUNK|\(name)|\(idx)|\(part)")
            idx += 1
            pos = end
        }
        NSLog("%@", "IMGEND|\(name)|\(idx)")
        NSLog("%@", "SHOT_SAVED \(name) appState=\(XCUIApplication().state.rawValue)")
    }

    private func tapFirst(_ elements: XCUIElementQuery, _ tag: String, wait: TimeInterval = 1.2) -> Bool {
        let el = elements.firstMatch
        if el.waitForExistence(timeout: 5) {
            // Scroll into view if not hittable by swiping up gently
            if !el.isHittable {
                let app = XCUIApplication()
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.6)
            }
            if el.isHittable {
                el.tap()
                Thread.sleep(forTimeInterval: wait)
                return true
            } else {
                NSLog("%@", "TAP_NOT_HITTABLE \(tag) frame=\(el.frame)")
            }
        } else {
            NSLog("%@", "TAP_MISSING \(tag)")
        }
        return false
    }

    func test01_PortraitCurveWorkbench() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestSkipOnboarding", "-uiTestEnableMock"]
        app.launch()
        Thread.sleep(forTimeInterval: 5.0)
        NSLog("%@", "LAUNCHED appState=\(app.state.rawValue)")
        dumpShot("t01_01_home_machine")

        _ = tapFirst(app.buttons.matching(NSPredicate(format: "identifier == 'homeCurveModeBtn' OR label CONTAINS '实时曲线图'")), "homeCurveModeBtn", wait: 2.5)
        dumpShot("t01_02_home_curves_portrait")

        _ = tapFirst(app.buttons.matching(NSPredicate(format: "label CONTAINS '预设 B'")), "preset B", wait: 1.8)
        dumpShot("t01_03_switched_preset_B")

        _ = tapFirst(app.buttons.matching(identifier: "curveSeriesToggleBtn"), "curveSeriesToggleBtn", wait: 2.0)
        dumpShot("t01_04_series_sheet")
        _ = tapFirst(app.buttons.matching(identifier: "完成"), "done series", wait: 1.5)

        _ = tapFirst(app.buttons.matching(identifier: "extractionToolsBtn"), "extractionToolsBtn", wait: 2.0)
        dumpShot("t01_05_tools_sheet")
        _ = tapFirst(app.buttons.matching(identifier: "完成"), "done tools", wait: 1.5)

        _ = tapFirst(app.buttons.matching(identifier: "doseTuneBtn"), "doseTuneBtn", wait: 2.0)
        dumpShot("t01_06_dose_sheet")
        _ = tapFirst(app.buttons.matching(identifier: "取消"), "cancel dose", wait: 1.5)

        // Start brew in mock mode
        _ = tapFirst(app.buttons.matching(identifier: "workbenchStartBtn"), "workbenchStartBtn", wait: 3.0)
        Thread.sleep(forTimeInterval: 7.0)
        dumpShot("t01_07_running_curves_portrait")
        _ = tapFirst(app.buttons.matching(identifier: "workbenchStopBtn"), "workbenchStopBtn", wait: 2.0)

        // Curves tab -> library & detail
        let navCurves = app.buttons.matching(NSPredicate(format: "identifier == 'nav_curves' OR label == '曲线'")).firstMatch
        if navCurves.waitForExistence(timeout: 5) {
            navCurves.tap()
            Thread.sleep(forTimeInterval: 2.5)
            dumpShot("t01_08_curve_library")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.5)
            dumpShot("t01_09_curve_library_scrolled")
            let target = app.staticTexts["中烘拿铁 · 精控闷蒸"].firstMatch
            if target.waitForExistence(timeout: 4) {
                target.tap()
                Thread.sleep(forTimeInterval: 2.5)
                dumpShot("t01_10_curve_detail_top")
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1.5)
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1.5)
                dumpShot("t01_11_curve_detail_target_chart")
            } else {
                NSLog("%@", "DETAIL target staticText not found")
            }
        } else {
            NSLog("%@", "NAV curves button not found")
        }
        NSLog("%@", "TEST01 DONE appState=\(app.state.rawValue)")
    }

    func test02_LandscapeCurveWorkbench() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestSkipOnboarding", "-uiTestEnableMock"]
        app.launch()
        Thread.sleep(forTimeInterval: 3.0)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 4.0)
        dumpShot("t02_01_landscape_machine_dash")

        _ = tapFirst(app.buttons.matching(NSPredicate(format: "identifier == 'homeCurveModeBtn' OR label CONTAINS '实时曲线图'")), "homeCurveModeBtn landscape", wait: 2.5)
        dumpShot("t02_02_landscape_curve_preview")

        _ = tapFirst(app.buttons.matching(identifier: "workbenchStartBtn"), "workbenchStartBtn landscape", wait: 3.0)
        Thread.sleep(forTimeInterval: 8.0)
        dumpShot("t02_03_landscape_running_curves")

        _ = tapFirst(app.buttons.matching(identifier: "curveSeriesToggleBtn"), "curveSeriesToggleBtn landscape", wait: 2.0)
        dumpShot("t02_04_landscape_series_sheet")
        _ = tapFirst(app.buttons.matching(identifier: "完成"), "done series landscape", wait: 1.5)

        _ = tapFirst(app.buttons.matching(identifier: "workbenchStopBtn"), "workbenchStopBtn landscape", wait: 2.0)
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2.0)
        NSLog("%@", "TEST02 DONE appState=\(app.state.rawValue)")
    }
}
