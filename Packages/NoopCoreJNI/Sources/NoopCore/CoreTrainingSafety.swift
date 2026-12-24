import Foundation
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore

/// Android's doors to the safety record (`TrainingSafety`) and the walking and running plans (`LadderPlan`): every
/// change is made here and handed back as the JSON Android stores, so no rule of either lives in Kotlin. The iPhone
/// calls the same types directly.
enum CoreTrainingSafety {

    /// `safety.update`: applies one change to the stored record and returns the new record.
    /// `action`: "report" (`signs`: warning sign names), "clear", "lifeState" (`state`, `since`),
    /// "knownCondition" (`value`), "pulseMedication" (`value`, or absent to forget the answer).
    static func update(_ args: [String: Any], today: String) -> String {
        var s = TrainingSafety.Settings.decode(args["settings"] as? String)
        switch args["action"] as? String {
        case "report":
            let signs = (args["signs"] as? [String] ?? []).compactMap(TrainingSafety.WarningSign.init(rawValue:))
            s.report(signs, today: today)
        case "clear":
            s.clearWarnings()
        case "lifeState":
            let state = (args["state"] as? String).flatMap(TrainingSafety.LifeState.init(rawValue:)) ?? .none
            s.lifeState = state
            s.lifeStateSince = state == .none ? nil : (args["since"] as? String ?? today)
        case "knownCondition":
            s.knownCondition = args["value"] as? Bool
        case "pulseMedication":
            s.pulseMedication = args["value"] as? Bool
        default:
            break
        }
        return s.encoded()
    }

    struct LadderWire: Encodable {
        /// The plan as Android stores it.
        var plan: String
        var kind: String
        var tier: String
        var weekdays: [Int]
        var startedOn: String
        var step: Int
        var stepCount: Int
        var steps: [LadderStep]
        /// Each step's session in words (`TrainingFlagshipText.session`).
        var texts: [String]
        var name: String
        var stepText: String
        /// "Walking plan · Stage 2 of 12" (`TrainingFlagshipText.planLine`).
        var stageLine: String
        /// The race plan: whether it is one, its distance and day in words, and how it grows.
        var race: Bool = false
        var raceLine: String?
        var growsText: String = ""
        /// The plan's days from three days back to six ahead, with their session in words.
        var days: [DayWire]
    }

    struct DayWire: Encodable {
        var id: String, day: String, status: String, text: String
    }

    struct Texts: Encodable {
        var unwellTitle, unwellPrompt, unwellFooter, doctorNoteTitle, doctorNoteBody, clearWarnings: String
        var signs: [String: String]
        var pregnancyTitle, postpartumTitle, pregnancyWarningSigns, pregnancyHolds, clearanceNote: String
        var postpartumClearance, professionalNoteTitle, professionalNoteBody: String
        var pulseQuestionTitle, pulseQuestionBody: String
        var markDone, markPainful, markSkipped, undo, painNote: String
        var startWalkPlan, startRunPlan, endPlan, today, days, startAt, startPlan, cancel, save: String
        var healthAndSafety, pregnancy, notPregnant, pregnant, afterBirth, knownCondition, knownConditionCaption: String
        var pulseCaption, notAnswered, yes, no, tierBeginner, tierLeisure, walkPlanName, runPlanName: String
        var yesterdayTitle, sorenessQuestion, modeTitle, modeCaption, offerDetailed, showDetailed, keepSimple: String
        var efforts: [String: String], soreness: [String: String], modes: [String: String]
        /// The session rating each effort answer stands for (`YesterdayCheck.Effort.rpe`).
        var effortRpe: [String: Double]
        var goEasyOn, goEasyCaption, oneWeek, twoWeeks, untilRemoved, remove: String
        var parts: [String: String]
        var yourPlan, yourBody, walkPlanPitch, runPlanPitch, walkPlanIntro, runPlanIntro, planKind, daysCaption: String
        var otherAnswer, doneToday, skippedToday, noSessionThisWeek, comingDays, howItGrowsTitle, howItGrows: String
        var endPlanQuestion, endPlanDetail, unwellRowCaption, goEasyRowCaption, bodyPart, howLong: String
        var planSettings, done: String
        var tierAmbitious, raceDay, raceDistanceTitle, weeklyMinutesNow, raceIntro: String
        var distances: [String: String]
    }

    /// `training.texts`: the safety and plan words both apps show (`TrainingFlagshipText`).
    static func texts() -> Texts {
        typealias T = TrainingFlagshipText
        return Texts(unwellTitle: T.unwellTitle, unwellPrompt: T.unwellPrompt, unwellFooter: T.unwellFooter,
                     doctorNoteTitle: T.doctorNoteTitle,
                     doctorNoteBody: T.doctorNoteBody, clearWarnings: T.clearWarnings,
                     signs: Dictionary(uniqueKeysWithValues: TrainingSafety.WarningSign.allCases.map { ($0.rawValue, T.warningSign($0)) }),
                     pregnancyTitle: T.pregnancyTitle, postpartumTitle: T.postpartumTitle,
                     pregnancyWarningSigns: T.pregnancyWarningSigns, pregnancyHolds: T.pregnancyHolds,
                     clearanceNote: T.clearanceNote, postpartumClearance: T.postpartumClearance,
                     professionalNoteTitle: T.professionalNoteTitle, professionalNoteBody: T.professionalNoteBody,
                     pulseQuestionTitle: T.pulseQuestionTitle, pulseQuestionBody: T.pulseQuestionBody,
                     markDone: T.markDone, markPainful: T.markPainful, markSkipped: T.markSkipped, undo: T.undo,
                     painNote: T.painNote, startWalkPlan: T.startWalkPlan, startRunPlan: T.startRunPlan,
                     endPlan: T.endPlan, today: T.today, days: T.days, startAt: T.startAt, startPlan: T.startPlan,
                     cancel: T.cancel, save: T.save, healthAndSafety: T.healthAndSafety, pregnancy: T.pregnancy,
                     notPregnant: T.notPregnant, pregnant: T.pregnant, afterBirth: T.afterBirth,
                     knownCondition: T.knownCondition, knownConditionCaption: T.knownConditionCaption,
                     pulseCaption: T.pulseCaption, notAnswered: T.notAnswered, yes: T.yes, no: T.no,
                     tierBeginner: T.tierName(.beginner), tierLeisure: T.tierName(.leisure),
                     walkPlanName: T.planName(.walk), runPlanName: T.planName(.run),
                     yesterdayTitle: T.yesterdayTitle, sorenessQuestion: T.sorenessQuestion, modeTitle: T.modeTitle,
                     modeCaption: T.modeCaption, offerDetailed: T.offerDetailed, showDetailed: T.showDetailed,
                     keepSimple: T.keepSimple,
                     efforts: Dictionary(uniqueKeysWithValues: YesterdayCheck.Effort.allCases.map { ($0.rawValue, T.effort($0)) }),
                     soreness: Dictionary(uniqueKeysWithValues: YesterdayCheck.Soreness.allCases.map { ($0.rawValue, T.soreness($0)) }),
                     modes: Dictionary(uniqueKeysWithValues: TrainingDetailMode.allCases.map { ($0.rawValue, T.modeName($0)) }),
                     effortRpe: Dictionary(uniqueKeysWithValues: YesterdayCheck.Effort.allCases.map { ($0.rawValue, $0.rpe) }),
                     goEasyOn: T.goEasyOn, goEasyCaption: T.goEasyCaption, oneWeek: T.oneWeek, twoWeeks: T.twoWeeks,
                     untilRemoved: T.untilRemoved, remove: T.remove,
                     parts: Dictionary(uniqueKeysWithValues: BodyCare.Part.allCases.map { ($0.rawValue, T.part($0)) }),
                     yourPlan: T.yourPlan, yourBody: T.yourBody, walkPlanPitch: T.walkPlanPitch,
                     runPlanPitch: T.runPlanPitch, walkPlanIntro: T.walkPlanIntro, runPlanIntro: T.runPlanIntro,
                     planKind: T.planKind, daysCaption: T.daysCaption, otherAnswer: T.otherAnswer,
                     doneToday: T.doneToday, skippedToday: T.skippedToday, noSessionThisWeek: T.noSessionThisWeek,
                     comingDays: T.comingDays, howItGrowsTitle: T.howItGrowsTitle, howItGrows: T.howItGrows,
                     endPlanQuestion: T.endPlanQuestion, endPlanDetail: T.endPlanDetail,
                     unwellRowCaption: T.unwellRowCaption, goEasyRowCaption: T.goEasyRowCaption,
                     bodyPart: T.bodyPart, howLong: T.howLong,
                     planSettings: T.planSettings, done: TrainingGuidanceText.done, tierAmbitious: T.tierName(.ambitious),
                     raceDay: T.raceDay, raceDistanceTitle: T.raceDistanceTitle, weeklyMinutesNow: T.weeklyMinutesNow,
                     raceIntro: T.raceIntro,
                     distances: Dictionary(uniqueKeysWithValues: RunAnchor.RaceDistance.allCases.map {
                         ($0.rawValue, RunTimesText.distance($0))
                     }))
    }

    /// "Half marathon · 28 Feb" for a race plan.
    static func raceLine(_ plan: LadderPlan) -> String? {
        guard plan.tier == .ambitious, let raw = plan.raceDistance, let d = RunAnchor.RaceDistance(rawValue: raw),
              let day = plan.raceDay else { return nil }
        return "\(RunTimesText.distance(d)) · \(TrainingFlagshipText.shortDate(day))"
    }

    /// `ladder.make`: a new plan's stored JSON from its choices.
    static func make(_ args: [String: Any], today: String) -> String? {
        guard let kind = (args["kind"] as? String).flatMap(LadderPlan.Kind.init(rawValue:)) else { return nil }
        let tier = (args["tier"] as? String).flatMap(LadderPlan.Tier.init(rawValue:)) ?? .beginner
        let days = (args["weekdays"] as? [NSNumber] ?? []).compactMap { TrainingWeekday(rawValue: $0.intValue) }
        guard !days.isEmpty else { return nil }
        // A changed plan keeps its start and stage while its kind stays; a new kind starts over today, as on iOS.
        let existing = LadderPlan.decode(args["existing"] as? String)
        let keep = existing.flatMap { $0.tier == tier ? $0 : nil }
        let start = keep?.startStep ?? (existing == nil ? (args["startStep"] as? NSNumber)?.intValue ?? 0 : 0)
        let race = kind == .run && tier == .ambitious
        return LadderPlan(kind: kind, tier: tier, weekdays: days, startedOn: keep?.startedOn ?? args["startedOn"] as? String ?? today,
                          startStep: start, raceDay: race ? args["raceDay"] as? String : nil,
                          raceDistance: race ? args["raceDistance"] as? String : nil,
                          startMinutes: race ? (args["startMinutes"] as? NSNumber)?.intValue : nil).encoded()
    }

    /// `ladder.state`: the plan with its ladder and the step the wearer is on, read from the entries marked done.
    static func state(_ args: [String: Any], store: WhoopStore, today: String, holdProgression: Bool) async -> LadderWire? {
        guard let raw = args["plan"] as? String, let plan = LadderPlan.decode(raw) else { return nil }
        let done = (try? await store.plannedDays(from: plan.startedOn, to: today, source: plan.kind.source)) ?? []
        let step = LadderProgress.currentStep(plan: plan, done: done, today: today, holdProgression: holdProgression)
        let week = (try? await store.plannedDays(from: PlannedWeek.addDays(today, -3), to: PlannedWeek.addDays(today, 6),
                                                 source: plan.kind.source)) ?? []
        let days = week.compactMap { e in
            LadderProgress.step(of: e).map { DayWire(id: e.id, day: e.day, status: e.status.rawValue,
                                                     text: TrainingFlagshipText.session($0)) }
        }
        return LadderWire(plan: raw, kind: plan.kind.rawValue, tier: plan.tier.rawValue,
                          weekdays: plan.weekdays.map(\.rawValue), startedOn: plan.startedOn, step: step,
                          stepCount: plan.ladder.count, steps: plan.ladder,
                          texts: plan.ladder.map(TrainingFlagshipText.session),
                          name: TrainingFlagshipText.planName(plan.kind),
                          stepText: TrainingFlagshipText.planProgress(plan, step: step, today: today),
                          stageLine: TrainingFlagshipText.planLine(plan, step: step, today: today),
                          race: plan.tier == .ambitious, raceLine: raceLine(plan),
                          growsText: plan.tier == .ambitious ? TrainingFlagshipText.howItGrowsRace
                                                             : TrainingFlagshipText.howItGrows, days: days)
    }

    /// `ladder.answer`: the wearer's answer for one plan day (`LadderPlanSync.answer`): "done", "painful",
    /// "skipped" (with an optional `reason`) or "undo".
    static func answer(_ args: [String: Any], store: WhoopStore) async -> Bool {
        guard let id = args["id"] as? String,
              let answer = (args["answer"] as? String).flatMap(LadderPlanSync.Answer.init(rawValue:)) else { return false }
        return await LadderPlanSync.answer(store: store, id: id, answer, reason: args["reason"] as? String)
    }
}
