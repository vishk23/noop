import Foundation
import StrandAnalytics

/// The fitness test with the strap, run inside the logger (Training Load plan §9.8, Q78; owner 2026-12-01:
/// nothing typed). Starting it starts a walking or running workout with its route; the test then reads itself:
///   - the one-mile walk ends when the route reaches 1,609 m, with the elapsed time and the pulse at that moment;
///   - the 12-minute run ends at twelve minutes, with the distance the route covered.
/// The result is stored (`FitnessFieldTests.record`) and the strap buzzes; the workout itself goes on until the
/// wearer ends it, as any other. Without a pulse at the end the walk test stores nothing and says why, and
/// nothing is stored while the safety layer pauses tests.
struct FitnessTestRun: Equatable {
    let kind: FitnessFieldTests.Kind
    let workoutID: UUID
    /// The VO₂max once the test is done.
    var result: Double?
    /// True when the test ended without what it needs (no pulse, no route).
    var failed = false
    var finished: Bool { result != nil || failed }
}

extension AppModel {
    /// The sport each test is recorded as.
    static func fitnessTestSport(_ kind: FitnessFieldTests.Kind) -> String {
        kind.sport
    }

    /// Starts the test: a route-recording workout of its sport, watched by `evaluateFitnessTest`.
    func startFitnessTest(_ kind: FitnessFieldTests.Kind) {
        guard activeWorkout == nil, kind != .race else { return }
        startWorkout(sport: Self.fitnessTestSport(kind), gpsEnabled: true)
        guard let workout = activeWorkout else { return }
        fitnessTest = FitnessTestRun(kind: kind, workoutID: workout.id)
        fitnessTestTimer?.invalidate()
        fitnessTestTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.evaluateFitnessTest(now: Date(), bpm: self.bpm)
            }
        }
    }

    /// The seconds the workout has been running, pauses left out.
    private func fitnessTestElapsed(_ workout: ActiveWorkout, now: Date) -> TimeInterval {
        let paused = workout.pausedDuration + (workout.pausedAt.map { now.timeIntervalSince($0) } ?? 0)
        return now.timeIntervalSince(workout.start) - paused
    }

    /// Called with every pulse reading during a workout: ends the test when its distance or time is reached.
    func evaluateFitnessTest(now: Date, bpm: Int?) {
        guard var test = fitnessTest, !test.finished, let workout = activeWorkout, workout.id == test.workoutID else {
            fitnessTestTimer?.invalidate(); fitnessTestTimer = nil
            return
        }
        let elapsed = fitnessTestElapsed(workout, now: now)
        switch FitnessFieldTests.progress(kind: test.kind, elapsedSeconds: elapsed, meters: gpsRecorder.distanceM,
                                          pulse: bpm.map(Double.init), weightKg: profile.weightKg, age: profile.age,
                                          male: fitnessTestMale) {
        case .metersLeft, .secondsLeft: return
        case .done(let v): test.result = v
        case .failed: test.failed = true
        }
        if let v = test.result {
            FitnessFieldTests.recordFinished(kind: test.kind, value: v, day: Repository.localDayKey(now))
        }
        fitnessTest = test
        fitnessTestTimer?.invalidate(); fitnessTestTimer = nil
        buzz(loops: 3)
    }

    /// The formula's sex: the profile's, or for a non-binary profile the sex its body formulas use.
    private var fitnessTestMale: Bool {
        profile.sex == "male" || (profile.sex != "female" && profile.bodyFormulaSex == "male")
    }
}
