import Foundation
import StrandAnalytics
import StrandCore
import WhoopStore

// Analysis migration required: no. Presentation of stored daily rows and workout starts through `WearCalendar`.

/// The Trends calendar's second view on Android (iOS `ForgeWearStrip` in `ForgeTrendsView.calendarSection`): every
/// day from the first stored one in the span through today as not worn, worn or worn and active, with the card's words.
enum CoreWearCalendar {
    struct Output: Encodable {
        /// One letter per day, oldest first: "n" not worn, "w" worn, "a" worn and active.
        let states: String
        let firstDay: String?
        let title: String
        let caption: String
        let summary: String
        let chargeLabel: String
        let wornLabel: String
        let viewLabel: String
        let legendNotWorn: String
        let legendWorn: String
        let legendActive: String
    }

    static func read(reader: StoreReader, span: Int, now: Date) async -> Output {
        let today = StoreReader.localDayKey(now)
        let from = HealthspanWindow.dayKey(today, plus: -(max(span, 1) - 1))
        let metrics = await CoreRead.dailyRows(from: from, to: today, reader: reader)
            .filter { $0.day >= from && $0.day <= today }.sorted { $0.day < $1.day }
        let nowTs = Int(now.timeIntervalSince1970)
        let workouts = await reader.rawWorkoutRows(from: nowTs - (span + 1) * 86_400, to: nowTs + 86_400,
                                                   dismissedDetectedSpans: [])
        let workoutDays = Set(workouts.map { StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))) })
        let days = metrics.first.map {
            WearCalendar.days(from: $0.day, through: max(today, metrics.last?.day ?? today), metrics: metrics,
                              workoutDays: workoutDays)
        } ?? []
        return output(days)
    }

    static func output(_ days: [WearCalendar.Day]) -> Output {
        let t = WearCalendar.tally(days)
        let caption = days.isEmpty || t.wornTotal == 0 ? String(localized: "No days worn yet")
            : String(localized: "\(t.wornTotal) of \(days.count) days worn · \(t.active) active")
        let summary = t.wornTotal > 0
            ? String(localized: "Wear calendar, \(t.wornTotal) of \(days.count) days worn, \(t.active) of them active")
            : String(localized: "Wear calendar, no days worn yet")
        let states = String(days.map { d -> Character in
            switch d.state { case .notWorn: return "n"; case .worn: return "w"; case .wornActive: return "a" }
        })
        return Output(states: states, firstDay: days.first?.day, title: String(localized: "Wear calendar"),
                      caption: caption, summary: summary, chargeLabel: String(localized: "Charge"),
                      wornLabel: String(localized: "Worn"), viewLabel: String(localized: "Calendar view"),
                      legendNotWorn: String(localized: "Not worn"), legendWorn: String(localized: "Worn"),
                      legendActive: String(localized: "Worn and active"))
    }
}
