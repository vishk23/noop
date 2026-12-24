import XCTest
@testable import Strand

/// #2430: the personal daytime-stress lens reaches Stress detail and both Apple Today layouts.
///
/// The baseline math has package tests; this pins the app-target wiring that can otherwise compile
/// while silently omitting the preference at one call site.
final class StressPersonalBaselineSurfaceTests: XCTestCase {
    private func source(_ path: String, file: StaticString = #filePath) throws -> String {
        let testFile = URL(fileURLWithPath: "\(file)")
        let root = testFile.deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testDetailAndTodayUseTheSameSelectedMode() throws {
        let detail = try source("Strand/Screens/StressView.swift")
        let producer = try source("Strand/Data/StressDayCurve.swift")
        let today = try source("Strand/Screens/TodayView.swift")
        let liquidToday = try source("Strand/Liquid/LiquidTodayView.swift")

        XCTAssertNotNil(detail.range(
            of: #"DaytimeStressMode\.selected\([\s\S]*?personalBaseline:\s*PuffinExperiment\.stressPersonalBaselineEnabled"#,
            options: .regularExpression
        ))
        XCTAssertNotNil(detail.range(
            of: #"DaytimeStress\.analyze\([\s\S]*?mode:\s*mode,"#,
            options: .regularExpression
        ))
        // The producer's reads and lens live in the shared `DaytimeStressDay` (also the Android core's), and the
        // producer scores with the mode it selected for the requested lens.
        let shared = try source("Strand/Data/DaytimeStressMode.swift")
        XCTAssertTrue(shared.contains("let mode = await DaytimeStressMode.selected("))
        XCTAssertTrue(shared.contains("personalBaseline: personalBaseline)"))
        XCTAssertTrue(producer.contains("DaytimeStressDay.inputs(source: repo, now: now, calendar: calendar,"))
        XCTAssertTrue(producer.contains("tzOffsetSeconds: inputs.tzOffsetSeconds, mode: inputs.mode,"))
        for body in [today, liquidToday] {
            XCTAssertTrue(body.contains(
                "personalBaseline: PuffinExperiment.stressPersonalBaselineEnabled"
            ))
        }
        // A slot per lens, not one slot that compares the lens: comparing made the two surfaces evict
        // each other on every alternation, so the fingerprint gate never held with the toggle on.
        XCTAssertTrue(producer.contains("memos[personalBaseline]"))
    }

    /// 2026-12 stress audit: the widget and the coach stayed day-relative while the screen used the personal
    /// lens, so two readouts of one hour could disagree. Every surface now reads the wearer's lens.
    func testWidgetAndCoachReadTheWearersLens() throws {
        let producer = try source("Strand/Data/StressDayCurve.swift")
        XCTAssertTrue(producer.contains("personalBaseline: Bool = PuffinExperiment.stressPersonalBaselineEnabled"))
        let widget = try source("StrandiOS/Widgets/WidgetPublish.swift")
        XCTAssertTrue(widget.contains("StressDayCurve.today(repo: model.repo)"))
        XCTAssertFalse(widget.contains("personalBaseline: false"))
        let coachHost = try source("Strand/AI/CoachDataReading+Repository.swift")
        XCTAssertTrue(coachHost.contains("StressDayCurve.today(repo: self)"))
        let coach = try source("Strand/AI/AICoach.swift")
        XCTAssertTrue(coach.contains("await repo.daytimeStressToday()"))
        XCTAssertFalse(coach.contains("DaytimeStress.analyze("), "the coach must not score a stress of its own")
    }
}
