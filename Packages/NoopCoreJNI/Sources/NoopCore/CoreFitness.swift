import Foundation
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore

/// Android's doors to the running times and the fitness test (Training Load plan Q35, Q36, Q40, Q78): the same
/// anchor, predictions, paces and test rule the iPhone shows, with every word from `RunTimesText` and
/// `FitnessTestText`. Android formats only its distance unit.
public enum CoreFitness {

    /// Takes the stored test list (`FitnessFieldTests.settingsKey`) from the host's arguments into the core's own
    /// settings, so `MeasuredVO2` reads the tests Android keeps.
    static func sync(_ args: [String: Any]) {
        if let raw = args[FitnessFieldTests.settingsKey] as? String {
            UserDefaults.standard.set(raw, forKey: FitnessFieldTests.settingsKey)
        }
        if let raw = args[SelfTests.settingsKey] as? String {
            UserDefaults.standard.set(raw, forKey: SelfTests.settingsKey)
        }
    }

    public struct Prediction: Encodable {
        var distance: String, name: String, time: String, range: String, note: String?
    }

    public struct Pace: Encodable {
        var zone: String, name: String
        /// Seconds per kilometre, fastest and slowest.
        var fastSecPerKm: Double, slowSecPerKm: Double
        /// The range in words per unit ("6:45 to 8:03 /km"), so the host only picks its unit.
        var rangeKm: String, rangeMi: String
    }

    public struct RunTimes: Encodable {
        var title: String, source: String
        var predictions: [Prediction]
        var agedNote: String?
        var pacesTitle: String, pacesCaption: String
        var paces: [Pace]
    }

    public struct TestRow: Encodable {
        var title: String, subtitle: String
    }

    /// "Your running times" from the Cardio sessions and the measured VO₂max, as `CardioView.forgeRunTimes`.
    static func runTimes(reader: StoreReader, sessions: [CardioSessionMetrics], manualVO2: (day: String, value: Double)?,
                         today: String, now: Int) async -> RunTimes? {
        let runs = RunAnchor.performances(sessions.map {
            (day: $0.day, sport: $0.sport, meters: $0.distanceM, seconds: $0.durationS)
        })
        let readings = await CoreTrainingLoad.vo2maxReadings(reader: reader, now: now)
        let measured = MeasuredVO2.resolve(manual: manualVO2,
                                           appleHealth: readings.apple.map { (day: $0.day, value: $0.value) },
                                           healthConnect: readings.healthConnect.map { (day: $0.day, value: $0.value) },
                                           strapTests: FitnessFieldTests.stored(), through: today)
        guard let anchor = RunAnchor.resolve(performances: runs, measured: measured.map { ($0.day, $0.value) },
                                             today: today) else { return nil }
        return RunTimes(
            title: String(localized: "Your running times"), source: RunTimesText.source(anchor),
            predictions: RunAnchor.predictions(anchor).map {
                Prediction(distance: $0.distance.rawValue, name: RunTimesText.distance($0.distance),
                           time: RunTimesText.time($0.seconds), range: RunTimesText.range($0),
                           note: $0.needsLongRuns ? RunTimesText.marathonNote : nil)
            },
            agedNote: anchor.aged ? RunTimesText.agedNote : nil,
            pacesTitle: RunTimesText.pacesTitle, pacesCaption: RunTimesText.pacesCaption,
            paces: RunAnchor.Zone.allCases.map { z in
                let p = RunAnchor.pace(z, vdot: anchor.vdot)
                let mile = 1.609344
                return Pace(zone: z.rawValue, name: RunTimesText.zone(z), fastSecPerKm: p.lowerBound,
                            slowSecPerKm: p.upperBound,
                            rangeKm: RunTimesText.paceRange(fast: RunTimesText.time(p.lowerBound),
                                                            slow: RunTimesText.time(p.upperBound) + " /km"),
                            rangeMi: RunTimesText.paceRange(fast: RunTimesText.time(p.lowerBound * mile),
                                                            slow: RunTimesText.time(p.upperBound * mile) + " /mi"))
            })
    }

    /// The fitness test row: the last valid test, or the offer.
    static func testRow(today: String) -> TestRow {
        let current = FitnessFieldTests.current(FitnessFieldTests.stored(), on: today)
        return TestRow(title: FitnessTestText.title, subtitle: current.map(FitnessTestText.last) ?? FitnessTestText.offer)
    }

    struct Progress: Encodable {
        /// "going", "done" or "failed".
        var state: String
        var vo2max: Double?
        /// The banner's line.
        var line: String
    }

    /// `fitness.progress`: the test rule (`FitnessFieldTests.progress`) for one tick of an Android workout:
    /// `kind`, `elapsedSeconds`, `meters`, `pulse` (optional), `weightKg`, `age`, `male`.
    static func progress(_ args: [String: Any]) -> Progress {
        func d(_ k: String) -> Double { (args[k] as? NSNumber)?.doubleValue ?? 0 }
        let kind = (args["kind"] as? String).flatMap(FitnessFieldTests.Kind.init(rawValue:)) ?? .walkMile
        let p = FitnessFieldTests.progress(kind: kind, elapsedSeconds: d("elapsedSeconds"), meters: d("meters"),
                                           pulse: (args["pulse"] as? NSNumber)?.doubleValue, weightKg: d("weightKg"),
                                           age: Int(d("age")), male: args["male"] as? Bool ?? false)
        switch p {
        case .metersLeft(let m):
            return Progress(state: "going", vo2max: nil, line: FitnessTestText.metersLeft(Int(m.rounded())))
        case .secondsLeft(let s):
            return Progress(state: "going", vo2max: nil, line: FitnessTestText.timeLeft(RunTimesText.time(s)))
        case .done(let v):
            return Progress(state: "done", vo2max: v, line: FitnessTestText.finished(kind, v))
        case .failed:
            return Progress(state: "failed", vo2max: nil,
                            line: kind == .walkMile ? FitnessTestText.noPulse : FitnessTestText.noRoute)
        }
    }

    /// `fitness.record`: stores a result (`kind`, `vo2max`) and returns the list as Android keeps it.
    static func record(_ args: [String: Any], today: String) -> String {
        guard let kind = (args["kind"] as? String).flatMap(FitnessFieldTests.Kind.init(rawValue:)),
              let v = (args["vo2max"] as? NSNumber)?.doubleValue, v > 0 else {
            return FitnessFieldTests.encode(FitnessFieldTests.stored())
        }
        FitnessFieldTests.recordFinished(kind: kind, value: v, day: args["day"] as? String ?? today)
        return FitnessFieldTests.encode(FitnessFieldTests.stored())
    }

    // MARK: Self tests (Q30, Q74)

    struct SelfRow: Encodable { var kind: String, name: String, how: String, value: String?, line: String, offer: Bool, logger: Bool }
    struct SelfWire: Encodable { var title: String, note: String, warning: String, start: String, enter: String, save: String, finishWorkoutFirst: String, rows: [SelfRow] }

    /// `fitness.selfTests`: the three tests with the last result and how it compares, the same as the iPhone shows.
    static func selfTests(age: Int?, today: String) -> SelfWire {
        let results = SelfTests.stored()
        return SelfWire(title: SelfTestText.title, note: SelfTestText.note, warning: SelfTestText.warning,
                        start: SelfTestText.start, enter: SelfTestText.enter, save: SelfTestText.save,
                        finishWorkoutFirst: SelfTestText.finishWorkoutFirst,
                        rows: SelfTests.Kind.allCases.map { k in
                            let last = SelfTests.latest(k, in: results)
                            return SelfRow(kind: k.rawValue, name: SelfTestText.name(k, age: age), how: SelfTestText.how(k, age: age),
                                           value: last.map { SelfTestText.value(k, $0.result.value) },
                                           line: last.map { SelfTestText.direction($0.direction) } ?? SelfTestText.notYet,
                                           offer: SelfTests.shouldOffer(k, in: results, on: today), logger: k == .sixMinuteWalk)
                        })
    }

    /// `fitness.selfRecord`: stores a counted or walked result and returns the list as Android keeps it.
    static func selfRecord(_ args: [String: Any], today: String) -> String {
        if let kind = (args["kind"] as? String).flatMap(SelfTests.Kind.init(rawValue:)),
           let v = (args["value"] as? NSNumber)?.doubleValue, v > 0 {
            SelfTests.record(.init(kind: kind, day: args["day"] as? String ?? today, value: v))
        }
        return SelfTests.encode(SelfTests.stored())
    }

    struct Texts: Encodable {
        var title, walkName, runName, walkHow, runHow, strapNeeded, start, warning, paused: String
    }

    static func texts() -> Texts {
        typealias T = FitnessTestText
        return Texts(title: T.title, walkName: T.walkName, runName: T.runName, walkHow: T.walkHow, runHow: T.runHow,
                     strapNeeded: T.strapNeeded, start: T.start, warning: T.warning, paused: T.paused)
    }

    // MARK: Your fitness (Q74)

    public struct ProfileRow: Encodable { var dimension: String, name: String, direction: String, text: String, shortText: String }
    public struct ProfileWire: Encodable {
        var title: String, headline: String, headlineDirection: String?, comparedWith: String, rows: [ProfileRow]
    }

    /// `fitness.profile`: the iPhone's `ForgeFitnessProfileCard` from the same readings, for Android.
    static func profile(reader: StoreReader, manualVO2: (day: String, value: Double)?, today: String,
                        now: Int) async -> ProfileWire {
        let store = reader.store
        let readings = await CoreTrainingLoad.vo2maxReadings(reader: reader, now: now)
        let apple = readings.apple.map { (day: $0.day, value: $0.value) }
        let hc = readings.healthConnect.map { (day: $0.day, value: $0.value) }
        let tests = FitnessFieldTests.stored()
        let measured = MeasuredVO2.resolve(manual: manualVO2, appleHealth: apple, healthConnect: hc, strapTests: tests,
                                           through: today)
        let vo2 = MeasuredVO2.line(for: measured, appleHealth: apple, strapTests: tests, healthConnect: hc, through: today)
            .map { (day: $0.day, value: $0.value) }
        let from = WeeklyDigestEngine.addDays(today, -90)
        let steps = await MetricResolver.resolvedSteps(store: store, actualWhoopSource: reader.activeDeviceId,
                                                       from: from, to: today).points.map { (day: $0.day, value: $0.value) }
        let t = now
        let fusion = await TrainingSessionResolver.read(reader: reader, from: t - 90 * 86_400, to: t + 86_400,
                                                        dismissedDetectedSpans: [])
        let history = await StrengthHistoryReader.read(store: store, days: 90, now: t) { fusion }
        let ids = Set(history.workouts.flatMap { $0.exercises.compactMap(\.templateId) })
        let offset = TimeZone.current.secondsFromGMT()
        let lifts = ids.map { StrengthSession.exerciseHistory(templateId: $0, workouts: history.workouts,
                                                              templates: history.templates, tzOffsetSeconds: offset) }
        let p = FitnessProfile.profile([FitnessProfile.endurance(vo2, today: today),
                                        FitnessProfile.strength(lifts, today: today),
                                        FitnessProfile.movement(steps, today: today)])
        return ProfileWire(title: FitnessProfileText.title, headline: FitnessProfileText.headline(p),
                           headlineDirection: FitnessProfileText.headlineDirection(p).rawValue, comparedWith: FitnessProfileText.comparedWith,
                           rows: p.changes.map { ProfileRow(dimension: $0.dimension.rawValue,
                                                            name: FitnessProfileText.name($0.dimension),
                                                            direction: $0.direction.rawValue,
                                                            text: FitnessProfileText.direction($0.direction),
                                                            shortText: FitnessProfileText.shortDirection($0.direction)) })
    }

    // MARK: What works for you (Q50 to Q52)

    public struct WhatWorksRow: Encodable {
        var id: String, factor: String, outcome: String, stage: String, stageText: String, detail: String
        /// The scale's numbers (shrunk difference and its range) once there is a finding; the count otherwise.
        var difference: Double?, low: Double?, high: Double?, counted: Int, needed: Int
    }
    public struct WhatWorksWire: Encodable {
        var title: String, intro: String, worseEnd: String, betterEnd: String, compactCount: Int, showAll: String, showFewer: String
        var rows: [WhatWorksRow]
    }

    /// The rows of "What works for you" from the findings, the same on both platforms.
    static func whatWorksWire(_ findings: [WhatWorks.Finding]) -> WhatWorksWire {
        let rows: [WhatWorksRow] = WhatWorksFeed.displayOrder(findings).compactMap { f in
            guard let id = WhatWorksFeed.PairId(rawValue: f.id) else { return nil }
            return WhatWorksRow(id: f.id, factor: WhatWorksText.factor(id), outcome: WhatWorksText.outcome(id),
                                stage: f.stage.rawValue, stageText: WhatWorksText.stage(f.stage), detail: WhatWorksText.detail(f),
                                difference: f.difference, low: f.low, high: f.high,
                                counted: min(f.sessionsWith, f.sessionsWithout), needed: WhatWorks.minimumPerSide)
        }
        return WhatWorksWire(title: WhatWorksText.title, intro: WhatWorksText.intro, worseEnd: WhatWorksText.worseEnd,
                             betterEnd: WhatWorksText.betterEnd, compactCount: WhatWorksText.compactCount,
                             showAll: WhatWorksText.showAll(rows.count), showFewer: WhatWorksText.showFewer, rows: rows)
    }

    /// `fitness.whatWorks`: the iPhone's `ForgeWhatWorksCard` from the same inputs, for Android: a year of days, the
    /// journal's yes-answers and the lift histories.
    static func whatWorks(reader: StoreReader, today: String, now: Int) async -> WhatWorksWire {
        let from = WeeklyDigestEngine.addDays(today, -365)
        let merged = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: today),
                                            computed: await reader.unionComputedDailyMetrics(from: from, to: today))
        let days = merged.map { WhatWorksFeed.Day(day: $0.day, recovery: $0.recovery, sleepMinutes: $0.totalSleepMin) }
        let journal = await JournalAnswers.read(reader: reader, from: from, to: today)
            .filter(\.answeredYes).map { (day: $0.day, question: $0.question, notes: $0.notes) }
        let fusion = await TrainingSessionResolver.read(reader: reader, from: now - 365 * 86_400, to: now + 86_400,
                                                        dismissedDetectedSpans: [])
        let history = await StrengthHistoryReader.read(store: reader.store, days: 365, now: now) { fusion }
        let ids = Set(history.workouts.flatMap { $0.exercises.compactMap(\.templateId) })
        let offset = TimeZone.current.secondsFromGMT()
        let lifts = ids.map { StrengthSession.exerciseHistory(templateId: $0, workouts: history.workouts,
                                                              templates: history.templates, tzOffsetSeconds: offset) }
        let cardio = CardioSession.sessions(fusion.sessions.filter { $0.kind != .strength }.map(\.row),
                                                   tzOffsetSeconds: offset)
        let food = FoodCarbIntake.intakes((try? await reader.store.foodLogEntries(from: from, to: today)) ?? [])
        return whatWorksWire(WhatWorksFeed.findings(days: days, journal: journal, lifts: lifts, cardio: cardio,
                                                         carbs: food, tzOffsetSeconds: offset, today: today))
    }

    // MARK: Strength and running in one week (Q73)

    /// `training.hybridWeek`: the iPhone's week-plan hint for Android: each heavy leg day too close before a key
    /// run of this week, in words (`HybridWeekText`). `firstWeekday` 1 starts the week on Sunday.
    static func hybridWeek(store: WhoopStore, today: String, firstWeekday: Int) async -> [String] {
        let weekStart: TrainingWeekStart = firstWeekday == 1 ? .sunday : .monday
        let first = PlannedWeek.weekStart(containing: today, weekStart: weekStart)
        let last = PlannedWeek.addDays(first, 6)
        let programs = (try? await store.trainingPrograms()) ?? []
        guard let active = programs.first(where: \.isActive) else { return [] }
        let routines = Dictionary(((try? await store.trainingRoutines(programId: active.id)) ?? []).map { ($0.id, $0) },
                                  uniquingKeysWith: { a, _ in a })
        let byDay = active.schedule.mapValues { ids in ids.compactMap { routines[$0] } }
        let exercises = Dictionary(((try? await store.trainingExercises()) ?? []).map { ($0.id, $0) },
                                   uniquingKeysWith: { a, _ in a })
        let runs = ((try? await store.plannedDays(from: first, to: last, source: .runPlan)) ?? [])
            .filter { $0.status == .planned || $0.status == .moved }
        return HybridWeek.conflicts(HybridWeek.planned(routines: byDay, exercises: exercises, runs: runs))
            .map(HybridWeekText.conflict)
    }
}
