import Foundation

// MARK: - Planning intake, without inventing a second calorie model
//
// `EnergyEngine`'s third rule is that sources are CHOSEN per day and never summed: two devices on one
// wrist measure the same body, and adding them invents a person who burned twice. A planner that
// derived its own burn from heart rate or steps would be exactly that second computation. So nothing
// here computes a burn. This file does three things instead:
//
//   1. Evaluates PAL conventions on top of a basal rate — a PREDICTION from a published formula,
//      which is a different question from what was measured, not a competing answer to it.
//   2. Summarises measured burn that already exists, with its provenance, and refuses to call a
//      mostly-modelled average "measured".
//   3. Puts the three available answers side by side and reports the spread.
//
// ON NOT WEIGHTING. It is tempting to average days with per-source weights. That would require
// inventing the weights, and an invented number that looks like evidence is worse than an honest
// filter. So the measured figure is a plain mean over days that MEET A STATED CRITERION, and the days
// that did not meet it are counted and shown rather than folded in at a discount.

/// A physical-activity-level multiplier applied to a basal rate.
///
/// These steps are CONVENTIONS, not measurements — the values are the ones the literature and every
/// calorie calculator quote, and a person does not actually come with a PAL of exactly 1.55. Every
/// surface showing them says so, the same treatment the Strength screen gives its stimulus anchors.
public enum ActivityLevel: String, Codable, Equatable, Sendable, CaseIterable {
    case sedentary
    case light
    case moderate
    case high
    case veryHigh

    /// The conventional multiplier.
    public var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .high: return 1.725
        case .veryHigh: return 1.9
        }
    }
}

/// How much of a burn average actually rests on measurement.
public enum MeasuredBurnQuality: String, Equatable, Sendable {
    /// Most days carry a measured source. The figure may be called measured.
    case measured
    /// A real mix. The figure is reported with its composition and not labelled measured.
    case mixed
    /// Mostly modelled — a formula calculation with extra steps, and named as one.
    case mostlyModelled
}

/// One day of burn as `EnergyEngine` produced it.
public struct BurnDay: Equatable, Sendable {
    public let day: String
    public let totalKcal: Double
    public let source: EnergySource
    /// Fraction of the day backed by data, as `EnergyEngine` reports it.
    ///
    /// Nil means the figure does not EXIST for this day, not that the day was poorly covered — an
    /// `appleSplit` day on a platform without the reference stream leaves it nil, and `EnergyCoverage`
    /// is explicit that such a day must not be marked down for a platform gap it did not create.
    /// Treating nil as zero excluded every one of those days from the measured mean while still
    /// counting them in the composition, which read as "0 of 30 days were measured" beside a list
    /// saying all 30 came from Apple.
    public let coverage: Double?
    /// The everyday share inside `totalKcal` (`DailyEnergySummary.everydayBurnedSoFar`), when the day has one.
    public let everydayKcal: Double?
    /// What 24 hours at rest cost this body (`estimatedBMR24h`), nil when unknown.
    public let restingKcal: Double?

    public init(day: String, totalKcal: Double, source: EnergySource, coverage: Double?,
                everydayKcal: Double? = nil, restingKcal: Double? = nil) {
        self.day = day
        self.totalKcal = totalKcal
        self.source = source
        self.coverage = coverage
        self.everydayKcal = everydayKcal
        self.restingKcal = restingKcal
    }

    /// Whether this day's burn rests on a measurement rather than on a model. `mixed` is deliberately
    /// excluded: it means part of the day was modelled, and the point of the label is to be strict.
    public var isMeasured: Bool {
        source == .appleSplit || source == .strapWornTime
    }
}

/// A burn average with the provenance needed to say what it is.
public struct MeasuredBurn: Equatable, Sendable {
    /// Mean over days that met the criterion. Nil when none did.
    public let measuredMeanKcal: Double?
    /// Mean over every day supplied, for comparison. Always present when any day was supplied.
    public let allDaysMeanKcal: Double?
    public let measuredDays: Int
    public let totalDays: Int
    public let composition: [EnergySource: Int]
    public let quality: MeasuredBurnQuality
    /// The everyday share's mean over the days `measuredMeanKcal` (else `allDaysMeanKcal`) is the mean of, a day
    /// without one counting as zero. Nil when neither mean exists.
    public var everydayMeanKcal: Double? = nil
}

/// Three answers to one question, and how far apart they are.
///
/// Nobody can say how accurately a wearable measures, so the honest output is a corridor with named
/// sources rather than a single figure presented as the truth.
public struct EnergyCorridor: Equatable, Sendable {
    /// What a published formula predicts.
    public let formulaKcal: Double?
    /// What the wearable measured.
    public let measuredKcal: Double?
    /// What intake and weight change imply — the only figure that does not inherit the strap's
    /// conversion error, which makes it the check value rather than a third opinion.
    public let balanceKcal: Double?

    /// Every figure that exists, ascending.
    public var present: [Double] {
        [formulaKcal, measuredKcal, balanceKcal].compactMap { $0 }.sorted()
    }

    /// Distance between the highest and lowest available figure. Nil below two figures — a spread of
    /// one number is not a spread.
    public var spreadKcal: Double? {
        let values = present
        guard values.count >= 2, let low = values.first, let high = values.last else { return nil }
        return high - low
    }

    public init(formulaKcal: Double?, measuredKcal: Double?, balanceKcal: Double?) {
        self.formulaKcal = formulaKcal
        self.measuredKcal = measuredKcal
        self.balanceKcal = balanceKcal
    }
}

/// Turns existing measurements into planning figures. Owns no calorie model.
public enum EnergyPlanning {

    /// The Wishnofsky convention: 7 700 kcal per kilogram of body mass. Named as a convention because
    /// that is what it is — a 1958 approximation that is demonstrably optimistic over longer horizons,
    /// since it ignores the metabolic adaptation that accompanies sustained loss.
    public static let wishnofskyKcalPerKg = 7_700.0

    /// What a kilogram of body mass can credibly cost.
    ///
    /// Adipose tissue runs about 7 700 kcal/kg — the convention — and a real window mixes in some lean
    /// tissue and some water, which pulls the figure either side of it. But not far: a result of 2 300
    /// kcal/kg does not mean this person's fat is cheap, it means the window's weight change was mostly
    /// WATER, and dividing a deficit by a water swing measures nothing. An implausibly HIGH figure is
    /// the same failure from the other end — a barely-moved weight in the denominator.
    ///
    /// The first version of this band ran from 2 000, which let exactly that artefact through and
    /// printed it beside the convention as though it were the wearer's own metabolism.
    public static let plausibleKcalPerKg: ClosedRange<Double> = 4_000...15_000

    /// The share of days that must be measured before an average may be called measured.
    public static let measuredDayFraction = 0.70

    /// The share below which an average is named mostly modelled.
    public static let modelledDayFraction = 0.30

    /// Least coverage a day needs to count toward the measured mean. A day that was barely recorded
    /// is not evidence of what that day cost.
    public static let minimumDayCoverage = 0.5

    /// A whole day costs at least what lying still for it does. A total clearly under that is a day recorded in
    /// part, and averaging it in once told a wearer to eat the 1,200 kcal floor.
    public static let minimumRestingFraction = 0.9

    /// What a published formula predicts for a whole day: basal rate times a PAL convention.
    public static func formulaTdee(basalKcal: Double, activity: ActivityLevel) -> Double? {
        guard basalKcal > 0, basalKcal.isFinite else { return nil }
        return basalKcal * activity.factor
    }

    /// Summarises measured burn over `days`, refusing the "measured" label when it is not earned.
    public static func measuredBurn(days: [BurnDay]) -> MeasuredBurn {
        let usable = days.filter { day in
            day.totalKcal > 0 && day.totalKcal.isFinite
                && (day.restingKcal.map { day.totalKcal >= $0 * minimumRestingFraction } ?? true)
        }
        var composition: [EnergySource: Int] = [:]
        for day in usable { composition[day.source, default: 0] += 1 }

        // A day qualifies unless its coverage is KNOWN to be poor. Absence of a coverage figure is not
        // evidence of poor coverage.
        let measured = usable.filter { day in
            day.isMeasured && (day.coverage.map { $0 >= minimumDayCoverage } ?? true)
        }
        let measuredMean = measured.isEmpty
            ? nil : measured.reduce(0) { $0 + $1.totalKcal } / Double(measured.count)
        let allMean = usable.isEmpty
            ? nil : usable.reduce(0) { $0 + $1.totalKcal } / Double(usable.count)

        let fraction = usable.isEmpty ? 0 : Double(measured.count) / Double(usable.count)
        let quality: MeasuredBurnQuality
        if fraction >= measuredDayFraction {
            quality = .measured
        } else if fraction <= modelledDayFraction {
            quality = .mostlyModelled
        } else {
            quality = .mixed
        }

        let everydayBasis = measured.isEmpty ? usable : measured
        let everydayMean = everydayBasis.isEmpty
            ? nil : everydayBasis.reduce(0) { $0 + max(0, $1.everydayKcal ?? 0) } / Double(everydayBasis.count)
        return MeasuredBurn(measuredMeanKcal: measuredMean, allDaysMeanKcal: allMean,
                            measuredDays: measured.count, totalDays: usable.count,
                            composition: composition, quality: quality, everydayMeanKcal: everydayMean)
    }

    /// The daily deficit or surplus implied by a target rate of weight change, under the Wishnofsky
    /// convention. Positive means a surplus.
    public static func dailyEnergyDelta(targetKgPerWeek: Double,
                                        kcalPerKg: Double = wishnofskyKcalPerKg) -> Double? {
        guard targetKgPerWeek.isFinite, kcalPerKg > 0, kcalPerKg.isFinite else { return nil }
        return targetKgPerWeek * kcalPerKg / 7
    }

    /// The rate a given daily delta implies, in kg per week — the inverse of `dailyEnergyDelta`.
    public static func weeklyRate(dailyDeltaKcal: Double,
                                  kcalPerKg: Double = wishnofskyKcalPerKg) -> Double? {
        guard dailyDeltaKcal.isFinite, kcalPerKg > 0, kcalPerKg.isFinite else { return nil }
        return dailyDeltaKcal * 7 / kcalPerKg
    }

    /// The wearer's OWN observed kcal per kilogram, from what they ate, what they burned and what
    /// their weight actually did. Shown beside the 7 700 convention once enough data exists.
    ///
    /// Nil unless the weight moved enough to divide by: near zero change, the quotient explodes and
    /// would report a confident absurdity. `minimumWeightChangeKg` is what the window must show.
    public static func observedKcalPerKg(intakeKcal: Double, burnKcal: Double, weightChangeKg: Double,
                                         minimumWeightChangeKg: Double = 0.5) -> Double? {
        guard intakeKcal.isFinite, burnKcal.isFinite, weightChangeKg.isFinite,
              abs(weightChangeKg) >= minimumWeightChangeKg else { return nil }
        let value = (intakeKcal - burnKcal) / weightChangeKg
        guard value.isFinite, plausibleKcalPerKg.contains(value) else { return nil }
        return value
    }

    // MARK: - Today's balance

    /// Where a day is heading: eaten against what it is on course to cost.
    ///
    /// Asked for as "u enter ur daily consumed calories and then the app tells u if ur in a deficit,
    /// maintenance or gaining". The planning page could already answer it over a fortnight of intake
    /// and weigh-ins; it could not answer it for today, which is when someone who just logged lunch
    /// wants to know.
    public struct DailyBalance: Equatable, Sendable {
        public enum Verdict: Equatable, Sendable {
            case deficit
            case maintenance
            case surplus
            /// The forecast still allows both directions. Saying "deficit" now and "surplus" by
            /// evening is worse than saying nothing yet.
            case tooEarly
        }

        public let intakeKcal: Double
        /// What the day is on course to burn — a FORECAST, not what has been burned so far. Against
        /// burn-so-far, every afternoon reads as a deficit.
        public let projectedBurnKcal: Double
        /// Everything the day costs. The forecast already carries digestion inside its everyday share
        /// (`Digestion`, `DailyEnergySummary.digestionBurnedSoFar`), so nothing is added to it here: a second
        /// digestion term on top counted the food's cost twice and overstated every deficit by about a tenth.
        public var expenditureKcal: Double { projectedBurnKcal }
        /// Negative is a deficit. Intake minus everything the day costs.
        public let balanceKcal: Double
        /// The same balance across the forecast's own range, when it has one. Wider burn means a
        /// more negative balance, so the bounds are the burn bounds swapped.
        public let range: ClosedRange<Double>?
        /// Half-width of the band that counts as holding steady.
        public let maintenanceBandKcal: Double
        public let verdict: Verdict
    }

    /// How far from the day's cost still counts as maintenance. A fraction rather than a fixed
    /// number of calories: ±100 kcal means something different at 2,000 than at 4,000, and this
    /// sits in the same order as the model uncertainty the card already prints.
    public static let maintenanceBandFraction = 0.05

    /// Today's balance, or nil without both an intake figure and a burn forecast.
    ///
    /// Nil rather than a verdict from one half: "you are in a deficit" computed against a burn
    /// nobody projected would be a sentence with no second number in it.
    public static func dailyBalance(intakeKcal: Double?,
                                    projectedBurnKcal: Double?,
                                    projectedBurnRange: ClosedRange<Double>? = nil,
                                    maintenanceFraction: Double = maintenanceBandFraction)
        -> DailyBalance? {
        guard let intakeKcal, intakeKcal.isFinite, intakeKcal >= 0,
              let projectedBurnKcal, projectedBurnKcal.isFinite, projectedBurnKcal > 0
        else { return nil }
        let expenditure = projectedBurnKcal
        let balance = intakeKcal - expenditure
        let band = max(0, expenditure * maintenanceFraction)

        // A higher burn is a more negative balance, so the forecast's lower bound produces the
        // balance's UPPER one.
        let range: ClosedRange<Double>? = projectedBurnRange.map {
            let low = intakeKcal - $0.upperBound
            let high = intakeKcal - $0.lowerBound
            return min(low, high)...max(low, high)
        }

        // Too early only while the forecast still reaches BOTH directions, past the band on each side. Against
        // zero instead, a range from -2 to +1,270 read as undecided while one from +3 to +1,275 read as a
        // surplus: five kilocalories of intake flipped the card, though both lower ends sit inside the band.
        let verdict: DailyBalance.Verdict
        if let range, range.lowerBound < -band, range.upperBound > band {
            verdict = .tooEarly
        } else if balance < -band {
            verdict = .deficit
        } else if balance > band {
            verdict = .surplus
        } else {
            verdict = .maintenance
        }

        return DailyBalance(intakeKcal: intakeKcal, projectedBurnKcal: projectedBurnKcal,
                            balanceKcal: balance, range: range,
                            maintenanceBandKcal: band, verdict: verdict)
    }
}
