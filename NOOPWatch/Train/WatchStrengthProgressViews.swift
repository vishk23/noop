import SwiftUI
import Charts
import MuscleMap
import StrandDesign
import StrandTraining
import StrandWatchLink

// MARK: - Records and progress on the wrist
//
// From the training pack's progress summary, which the phone builds over a year of workouts: the muscles
// the last seven days trained on the body, and per exercise its records and a line of its session bests.

/// The week's muscles and every exercise with a history.
struct WatchStrengthProgressView: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let pack = link.trainingPack
        let progress = pack?.progress
        List {
            if let progress {
                Section {
                    WatchMuscleWeek(values: progress.muscleWeek)
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Last 7 days")
                }
                Section {
                    ForEach(ordered(progress, pack: pack)) { exercise in
                        NavigationLink {
                            WatchExerciseProgressView(exerciseId: exercise.exerciseId)
                        } label: {
                            row(exercise, pack: pack)
                        }
                    }
                } header: {
                    Text("Records")
                }
            } else {
                Text("Your records appear here once the iPhone has sent your workouts.")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("Progress"))
        .watchCanvas()
    }

    /// Most recently trained first.
    private func ordered(_ progress: WatchStrengthProgress, pack: WatchTrainingPack?) -> [WatchStrengthProgress.Exercise] {
        progress.exercises.sorted { ($0.points.last?.day ?? "") > ($1.points.last?.day ?? "") }
    }

    private func row(_ exercise: WatchStrengthProgress.Exercise, pack: WatchTrainingPack?) -> some View {
        let pounds = TrainingWeightDisplay.isPounds(pack?.settings.weightUnit ?? "kg")
        return HStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            WatchExerciseThumb(exerciseId: exercise.exerciseId)
            VStack(alignment: .leading, spacing: 0) {
                Text(WatchProgressFormat.title(exercise.exerciseId, pack: pack))
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .lineLimit(2)
                if let best = exercise.heaviest {
                    Text(verbatim: WatchProgressFormat.weight(best, pounds: pounds))
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.training)
                }
            }
        }
    }
}

/// The body front and back, each muscle lit by the working sets it got in the last seven days.
struct WatchMuscleWeek: View {
    let values: [String: Double]

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                figure(.front)
                figure(.back)
            }
            .frame(height: 110)
            if values.isEmpty {
                Text("No strength training this week")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Muscles trained in the last 7 days"))
    }

    private func figure(_ side: BodySide) -> some View {
        MuscleMap.BodyView(gender: .male, side: side, style: Self.style)
            .heatmap(TrainingMuscleMapIds.intensities(values), colorScale: Self.scale)
            .showSubGroups()
    }

    private static let scale = HeatmapColorScale(
        colors: [ForgeWatchPalette.tileRaised, ForgeWatchPalette.training.opacity(0.5), ForgeWatchPalette.training],
        interpolation: .easeInOut)

    private static let style = BodyViewStyle(
        defaultFillColor: ForgeWatchPalette.tileRaised,
        strokeColor: ForgeWatchPalette.canvas, strokeWidth: 0.5,
        selectionColor: ForgeWatchPalette.training,
        selectionStrokeColor: ForgeWatchPalette.primaryText, selectionStrokeWidth: 1,
        headColor: ForgeWatchPalette.tileRaised,
        hairColor: ForgeWatchPalette.tile)
}

/// One exercise: its records and the line of its session bests.
struct WatchExerciseProgressView: View {
    @Environment(WatchLink.self) private var link
    let exerciseId: String

    var body: some View {
        let pack = link.trainingPack
        let pounds = TrainingWeightDisplay.isPounds(pack?.settings.weightUnit ?? "kg")
        ScrollView {
            if let exercise = pack?.progress?.exercise(exerciseId) {
                VStack(alignment: .leading, spacing: ForgeWatchPalette.Metrics.spacing) {
                    chart(exercise, pounds: pounds)
                    if let r = exercise.heaviest {
                        record(String(localized: "Heaviest"), WatchProgressFormat.weight(r, pounds: pounds), day: r.day)
                    }
                    if let r = exercise.bestE1RM {
                        record(String(localized: "Estimated max"),
                               "\(WatchTrainFormat.weightValue(r.value, pounds: pounds)) \(WatchTrainFormat.weightUnit(pounds: pounds))",
                               day: r.day)
                    }
                    if let r = exercise.mostReps {
                        record(String(localized: "Most reps"), String(localized: "\(Int(r.value)) reps"), day: r.day)
                    }
                    if let r = exercise.mostVolume {
                        record(String(localized: "Best volume"),
                               "\(WatchTrainFormat.weightValue(r.value, pounds: pounds)) \(WatchTrainFormat.weightUnit(pounds: pounds))",
                               day: r.day)
                    }
                    Text("\(exercise.sessions) sessions")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.tertiaryText)
                }
                .scenePadding(.horizontal)
            } else {
                Text("No history yet")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
        }
        .navigationTitle(WatchProgressFormat.title(exerciseId, pack: pack))
        .watchCanvas()
    }

    /// The estimated max per session where the sets support one, else the top weight.
    @ViewBuilder
    private func chart(_ exercise: WatchStrengthProgress.Exercise, pounds: Bool) -> some View {
        let usesMax = exercise.points.contains { $0.bestE1RMKg != nil }
        let values: [(Int, Double)] = exercise.points.enumerated().compactMap { index, point in
            let kg = usesMax ? point.bestE1RMKg : point.topWeightKg
            return kg.map { (index, pounds ? $0 * 2.204_622_6 : $0) }
        }
        if values.count >= 2 {
            VStack(alignment: .leading, spacing: 2) {
                (usesMax ? Text("Estimated max") : Text("Top weight"))
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                Chart(values, id: \.0) { index, value in
                    LineMark(x: .value("Session", index), y: .value("Weight", value))
                        .foregroundStyle(ForgeWatchPalette.training)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Session", index), y: .value("Weight", value))
                        .foregroundStyle(ForgeWatchPalette.training)
                        .symbolSize(16)
                }
                .chartXAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(ForgeWatchPalette.tile)
                        AxisValueLabel().foregroundStyle(ForgeWatchPalette.tertiaryText)
                    }
                }
                .frame(height: 80)
            }
        }
    }

    private func record(_ title: String, _ value: String, day: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title)
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                Text(verbatim: value)
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 4)
            Text(verbatim: WatchProgressFormat.day(day))
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
        }
    }
}

enum WatchProgressFormat {
    static func title(_ exerciseId: String, pack: WatchTrainingPack?) -> String {
        let english = pack?.exercises.first { $0.id == exerciseId }?.title
            ?? BundledExerciseCatalog.exercises.first { $0.id == exerciseId }?.title ?? exerciseId
        return ExerciseTitles.title(id: exerciseId, english: english)
    }

    static func weight(_ record: WatchStrengthProgress.Record, pounds: Bool) -> String {
        let weight = "\(WatchTrainFormat.weightValue(record.value, pounds: pounds)) \(WatchTrainFormat.weightUnit(pounds: pounds))"
        return record.reps.map { "\(weight) × \($0)" } ?? weight
    }

    /// "12 Nov" from the pack's day key.
    static func day(_ key: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: key) else { return key }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}
