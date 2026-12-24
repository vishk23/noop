#if DEBUG
import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - WatchTodayDemo — believable phone state for simulator screenshots
//
// The simulator has no paired phone, so nothing would ever sync. `seedIfNeeded` writes a full demo
// bundle into the App Group exactly where `WatchLink` keeps the phone's last bundle, so the app and the
// complications start from it as if the phone had sent it. It only runs in the simulator: a debug build
// on a real wrist must never show invented scores. Compiled out of release builds.
enum WatchTodayDemo {
    static func seedIfNeeded() {
        #if targetEnvironment(simulator)
        guard let defaults = UserDefaults(suiteName: WatchScoreSnapshot.appGroupId),
              defaults.data(forKey: WatchLink.bundleKey) == nil
                || ProcessInfo.processInfo.environment["NOOP_DEMO_SCREEN"] != nil else { return }
        let bundle = demoBundle()
        guard let data = try? WatchLinkCoder.encode(WatchEnvelope(kind: WatchStateBundle.kind, payload: bundle))
        else { return }
        defaults.set(data, forKey: WatchLink.bundleKey)
        if let snap = bundle.scoreSnapshot.flatMap({ try? JSONDecoder().decode(WatchScoreSnapshot.self, from: $0) }) {
            snap.save()
        }
        #endif
    }

    /// The screen for a `NOOP_DEMO_SCREEN` key, or nil when the key is not a Today screen.
    static func view(for key: String) -> AnyView? {
        let detail: TodayDetail
        switch key {
        case "today": return AnyView(wrap(WatchTodayView()))
        // The stack as a ring tap leaves it: Today with Rest pushed through the path.
        case "ringtap":
            return AnyView(NavigationStack(path: .constant([TodayDetail.rest])) {
                WatchTodayView().navigationDestination(for: TodayDetail.self, destination: TodayDetailView.init)
            }
                .environment(WatchLink.shared)
                .environment(WatchLiveHR()))
        case "charge": detail = .charge
        case "effort": detail = .effort
        case "sleep": detail = .rest
        case "stress": detail = .stress
        case "heartrate": detail = .heartRate
        case "water": detail = .water
        case "goals": detail = .goals
        case "trend": detail = .trend
        default: return nil
        }
        return AnyView(wrap(TodayDetailView(detail: detail)))
    }

    private static func wrap<V: View>(_ view: V) -> some View {
        NavigationStack { view.navigationDestination(for: TodayDetail.self, destination: TodayDetailView.init) }
            .environment(WatchLink.shared)
            .environment(WatchLiveHR())
    }

    // MARK: The demo bundle

    /// A complete phone state for today: scores, fitness series, goals, traces, last night, water,
    /// caffeine, journal, statuses, profile with five zones and a next session. Other areas' demos reuse it.
    static func demoBundle(now: Date = Date()) -> WatchStateBundle {
        typealias B = WatchStateBundle
        typealias F = FitnessWidgetSnapshot
        let cal = Calendar.current
        let today = WatchWrite.dayKey(for: now)
        let startOfDay = cal.startOfDay(for: now)
        let dayKeys: [String] = (0..<14).reversed().map { back in
            WatchWrite.dayKey(for: cal.date(byAdding: .day, value: -back, to: now) ?? now)
        }
        let letters = (0..<14).reversed().map { back in
            (cal.date(byAdding: .day, value: -back, to: now) ?? now).formatted(.dateTime.weekday(.narrow))
        }
        // A smooth, repeatable wave so the demo looks like a real fortnight.
        func wave(_ i: Int, base: Double, amp: Double, phase: Double = 0) -> Double {
            (base + amp * sin(Double(i) * 0.9 + phase)).rounded()
        }

        let snapshot = WatchScoreSnapshot(
            charge: 74, chargeCalibrating: false,
            effort: 46, effortCalibrating: false,
            rest: 82, restCalibrating: false,
            hr: 58, sleepSummary: "7h 24m · 91%", asOf: now.addingTimeInterval(-20 * 60), scoreDay: today,
            goals: [WatchScoreSnapshot.Goal(name: "Runs", symbol: "figure.run", progress: "2/3", headline: "1 to go",
                                            stateWord: "On track", fraction: 2.0 / 3.0)])

        let charge = (0..<14).map { Optional(wave($0, base: 62, amp: 16)) }
        let effort = (0..<14).map { Optional(wave($0, base: 48, amp: 18, phase: 1)) }
        let fitness = FitnessWidgetSnapshot(
            days: dayKeys, dayLetters: letters, charge: charge, effort: effort,
            effortTexts: effort.map { v in v.map { String(format: "%.1f", $0 * 0.21) } },
            hrv: (0..<14).map { Optional(wave($0, base: 58, amp: 7, phase: 2)) },
            rhr: (0..<14).map { Optional(wave($0, base: 55, amp: 3, phase: 0.5)) },
            sleepHours: (0..<14).map { Optional(7 + sin(Double($0)) * 0.6) },
            steps: (0..<14).map { Optional(Int(wave($0, base: 8_500, amp: 2_500))) },
            hrvUsual: F.Usual(low: 50, high: 64), rhrUsual: F.Usual(low: 52, high: 58),
            sleep: F.Sleep(day: today, totalMin: 444, needMin: 480, deepMin: 92, remMin: 104, lightMin: 248,
                         efficiency: 0.91),
            stepsGoal: 10_000,
            weight: F.Weight(unit: "kg",
                          readings: (0..<10).map { i in
                              F.Weight.Reading(day: dayKeys[min(13, i + 4)], value: 79.2 - Double(i) * 0.09 + sin(Double(i)) * 0.15)
                          },
                          change: -0.8),
            workouts: F.Workouts(count: 3, minutes: 145, trainedDays: [true, false, true, false, true, false, false],
                            weekLetters: ["M", "T", "W", "T", "F", "S", "S"], todayIndex: 4,
                            lastName: "Run", lastSymbol: "figure.run", lastDay: dayKeys[12], lastMinutes: 42),
            activeDays: [],
            vitals: [
                F.Vital(id: "spo2", name: "Blood oxygen", symbol: "drop.fill", value: 96, text: "96 %",
                      usual: F.Usual(low: 95, high: 99)),
                F.Vital(id: "resp", name: "Respiratory rate", symbol: "lungs.fill", value: 14.6, text: "14.6 rpm",
                      usual: F.Usual(low: 13.8, high: 15.2)),
                F.Vital(id: "skinTemp", name: "Skin temperature", symbol: "thermometer.medium", value: 0.6,
                      text: "+0.6 °C", usual: F.Usual(low: -0.3, high: 0.4)),
            ],
            updated: now)

        var goals = GoalWidgetSnapshot.placeholder
        goals.daily = [
            GoalWidgetSnapshot.Daily(id: "steps", name: "Steps", symbol: "figure.walk", colorKey: "", value: "7,328",
                  target: "of 10,000 steps", fraction: 0.73, done: false),
            GoalWidgetSnapshot.Daily(id: "sleep", name: "Sleep", symbol: "bed.double.fill", colorKey: "", value: "7h 24m",
                  target: "of 7h", fraction: 1, done: true),
        ]
        goals.dailyTotal = 2
        goals.dailyDone = 1

        // Today's traces, every 15 minutes from midnight to now; a gap while the strap was charging.
        let elapsedSlots = max(2, Int(now.timeIntervalSince(startOfDay) / 900))
        let stress: [Double?] = (0..<elapsedSlots).map { i -> Double? in
            if i < 28 { return nil }
            if (40..<44).contains(i) { return nil }
            return max(0, min(3, 0.9 + 0.7 * sin(Double(i) * 0.25) + (i % 7 == 0 ? 0.6 : 0)))
        }
        let hr: [Double?] = (0..<elapsedSlots).map { i -> Double? in
            if i < 26 { return 52 + 4 * sin(Double(i) * 0.5) }
            return 68 + 14 * sin(Double(i) * 0.3) + (i % 11 == 0 ? 30 : 0)
        }

        // Last night: about 7 h 24 min from 23:10, cycling through the stages.
        let bedtime = startOfDay.addingTimeInterval(-50 * 60)
        let pattern: [(String, Double)] = [
            ("awake", 8), ("light", 30), ("deep", 42), ("light", 25), ("rem", 20), ("light", 35), ("deep", 30),
            ("rem", 28), ("awake", 4), ("light", 45), ("deep", 20), ("rem", 30), ("light", 50), ("rem", 26),
            ("light", 40), ("awake", 6), ("light", 15),
        ]
        var segments: [WatchStateBundle.SleepSegment] = []
        var cursor = bedtime
        for (stage, minutes) in pattern {
            let end = cursor.addingTimeInterval(minutes * 60)
            segments.append(B.SleepSegment(stage: stage, start: cursor, end: end))
            cursor = end
        }

        let encoder = JSONEncoder()
        var bundle = WatchStateBundle(
            day: today,
            generatedAt: now.addingTimeInterval(-20 * 60),
            scoreSnapshot: try? encoder.encode(snapshot),
            fitness: try? encoder.encode(fitness),
            goals: try? encoder.encode(goals),
            stressTrace: B.Trace(start: startOfDay, step: 900, values: stress).thinned(),
            hrTrace: B.Trace(start: startOfDay, step: 900, values: hr).thinned(),
            trend: (7..<14).map { i in
                B.TrendDay(day: dayKeys[i], charge: charge[i], effort: effort[i], rest: wave(i, base: 78, amp: 10, phase: 3))
            },
            chargeDrivers: [
                B.ChargeDriver(id: "hrv", name: "HRV", valueText: "62 ms", direction: 1),
                B.ChargeDriver(id: "rhr", name: "Resting HR", valueText: "54 bpm", direction: 1),
                B.ChargeDriver(id: "sleep", name: "Sleep", valueText: "7h 24m", direction: 0),
                B.ChargeDriver(id: "effort", name: "Yesterday's Effort", valueText: "14.2", direction: -1),
            ],
            sleepNight: B.SleepNight(bedtime: bedtime, wake: cursor, segments: segments, debtMin: 36),
            hydration: B.Hydration(day: today, totalMl: 1_250, goalMl: 2_500, presetsMl: [250, 330, 500]),
            caffeine: B.Caffeine(day: today, totalMg: 158, activeMg: 96,
                            cutoff: startOfDay.addingTimeInterval(14 * 3600),
                            drinks: [
                                B.CaffeineDrink(id: "espresso", name: "Espresso", mg: 63, symbol: "cup.and.saucer.fill"),
                                B.CaffeineDrink(id: "coffee", name: "Coffee", mg: 95, symbol: "mug.fill"),
                                B.CaffeineDrink(id: "tea", name: "Black tea", mg: 47, symbol: "leaf.fill"),
                                B.CaffeineDrink(id: "cola", name: "Cola", mg: 34, symbol: "takeoutbag.and.cup.and.straw.fill"),
                            ]),
            mood: 4,
            activityStatusId: nil,
            momentum: B.Momentum(score: 68, headline: "Three good nights in a row", streakDays: 5),
            energy: B.Energy(activeKcal: 420, totalKcal: 2_150, intakeKcal: 1_600),
            nextSession: B.NextSession(title: "Upper body", symbol: "dumbbell.fill", at: now.addingTimeInterval(2 * 3600),
                               routineId: nil, sportKey: "strength"),
            cycle: B.Cycle(dayOfCycle: 12, phase: "Follicular"),
            strap: B.Strap(batteryPercent: 64, connected: true,
                         nextAlarm: cal.date(byAdding: .day, value: 1, to: startOfDay)?.addingTimeInterval(6.75 * 3600)),
            journal: [
                B.JournalQuestion(id: "alcohol", text: "Alcohol yesterday?", style: "yesNo", answeredYes: nil, value: nil),
                B.JournalQuestion(id: "late_meal", text: "Late meal?", style: "yesNo", answeredYes: false, value: nil),
                B.JournalQuestion(id: "outside", text: "Hours outside", style: "numeric", answeredYes: nil, value: nil),
            ],
            statusOptions: [
                B.StatusOption(id: "sick", name: "Sick", symbol: "facemask.fill"),
                B.StatusOption(id: "travel", name: "Travelling", symbol: "airplane"),
                B.StatusOption(id: "restday", name: "Rest day", symbol: "bed.double.fill"),
            ],
            profile: B.Profile(hrMax: 188, restingHr: 54, zones: [
                B.Zone(index: 1, lowerBpm: 94, upperBpm: 113),
                B.Zone(index: 2, lowerBpm: 113, upperBpm: 132),
                B.Zone(index: 3, lowerBpm: 132, upperBpm: 150),
                B.Zone(index: 4, lowerBpm: 150, upperBpm: 169),
                B.Zone(index: 5, lowerBpm: 169, upperBpm: 188),
            ], weightUnit: "kg", latestWeightKg: 78.4),
            appliedWriteIds: [])
        bundle.workoutSettings = WatchWorkoutSettings(sportIds: WatchCardioSport.builtIn.map(\.id))
        return bundle
    }
}
#endif
