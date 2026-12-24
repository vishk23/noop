import Foundation
import StrandTraining
import WhoopStore

/// The plan book: what was proposed, what you agreed to, and what actually happened.
///
/// Since the one plan (Training Load plan §9.7, Q76) the proposals live in the store's `plannedDay` table as
/// entries of source `.coach`, beside the run and walk plans, so `PlannedWeek`, Today and the diet plan read one
/// plan. This store is a thin adapter over those rows: `attach(_:)` imports `coach-plans.json` by proposal id
/// (idempotent, so the upgrade and every restore of an older backup that brings the file back land the same
/// rows once), then reads the rows back, and every change writes through to them. The JSON file stays as a
/// mirror for the synchronous first read at launch and for backups read by builds before the table.
/// What a plan change sets off outside the store: on Apple the reminder notification and the semantic memory
/// (`PlanReminder.swift`). Each target that links the store defines `coachPlanEffects()`, so the store itself
/// names no notification or memory type (Android parity plan, Coach extraction).
@MainActor
protocol CoachPlanEffects {
    func scheduleReminder(for proposal: PlanProposal)
    func cancelReminder(for id: UUID)
    func proposalsSaved(_ proposals: [PlanProposal])
}

@MainActor
final class CoachPlanStore: ObservableObject {

    static let shared = CoachPlanStore()
    private let effects: any CoachPlanEffects = coachPlanEffects()

    /// Newest first. Capped — this is a working plan, not an archive.
    @Published private(set) var proposals: [PlanProposal] = [] { didSet { save() } }
    /// Transient reconciliation questions, rebuilt from the current workouts. They are not another
    /// source of truth: proposal decisions and rejected workout keys are the persisted state.
    @Published private(set) var reconciliationResolutions: [PlanReconciliationResolution] = []

    // A few thousand compact JSON rows are still small, while 200 recommendations can represent only
    // months for an active user and would make the "all available" habit window silently forget years.
    static let maxProposals = 5_000
    /// After this many consecutive declines, the coach is told to stop softening and re-offer real work.
    /// Without a floor, a few "not today"s would train it into permanent wet-lettuce mode — the filter
    /// bubble, applied to training.
    nonisolated static let declineStreakFloor = 3

    /// The legacy file and its mirror, `coach-plans.json` in Application Support.
    static var defaultFileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("coach-plans.json")
    }

    private let fileURL: URL
    /// The store the proposals live in, once attached. Before that the mirror file answers.
    private var table: WhoopStore?
    /// The proposals as last written to the table, by id, so a change writes only what moved.
    private var persisted: [UUID: PlanProposal] = [:]
    /// The write-through chain: each table write waits for the one before, so rows land in the order the
    /// changes were made.
    private var pendingWrite: Task<Void, Never>?

    /// `fileURL` defaults to `coach-plans.json` in Application Support; tests pass their own.
    init(loading: Bool = true, fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        guard loading else { return }
        proposals = Self.readFile(self.fileURL)
        changedBeforeAttach = false
        unattachedIds = Set(proposals.map(\.id))
    }

    private static func readFile(_ url: URL) -> [PlanProposal] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([PlanProposal].self, from: data) else { return [] }
        return decoded
    }

    // MARK: - The table

    /// Makes `store` the home of the plan book. Imports every proposal of the mirror file whose id the table does
    /// not hold yet (the upgrade, and a restored older backup that brought `coach-plans.json` back), never
    /// overwriting a stored row, then reads the coach rows back as the plan book. Safe to call on every launch:
    /// only the missing ids are converted and written, so an attach with nothing new writes nothing.
    ///
    /// A change made while this waits on the store (the table is not set until the end) is not lost: the loop
    /// writes the in-memory state again and reads the rows once more, until a read finishes with no change
    /// pending, so the plan book that comes out holds the change.
    func attach(_ store: WhoopStore) async {
        await pendingWrite?.value
        let now = Date()
        let file = Self.readFile(fileURL)
        var imported = false
        var rows: [PlannedDay] = []
        repeat {
            if changedBeforeAttach {
                // Changes made before the table was reachable are the newest state of those proposals.
                changedBeforeAttach = false
                let current = Set(proposals.map(\.id))
                let removed = removedBeforeAttach.subtracting(current)
                removedBeforeAttach = []
                if !removed.isEmpty { try? await store.deletePlannedDays(ids: removed.map(\.uuidString)) }
                try? await store.upsertPlannedDays(proposals.map { $0.plannedDay(now: now) })
            }
            rows = (try? await store.plannedDays(source: .coach)) ?? []
            if !imported {
                imported = true
                let held = Set(rows.map(\.id))
                var seen = Set<UUID>()
                let missing = (file + proposals).filter { !held.contains($0.id.uuidString) && seen.insert($0.id).inserted }
                if !missing.isEmpty {
                    _ = try? await store.insertMissingPlannedDays(missing.map { $0.plannedDay(now: now) })
                    rows = (try? await store.plannedDays(source: .coach)) ?? []
                }
            }
        } while changedBeforeAttach
        let loaded = Self.ordered(rows.compactMap(PlanProposal.init(plannedDay:)))
        table = store
        persisted = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        unattachedIds = []
        proposals = loaded
    }

    /// Waits until every change made so far is in the table.
    func flush() async {
        await pendingWrite?.value
    }

    /// Newest first, the order the list kept when it was a file: by creation, then by id so it is stable.
    static func ordered(_ proposals: [PlanProposal]) -> [PlanProposal] {
        proposals.sorted {
            $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString > $1.id.uuidString
        }
    }

    /// True once a change was made before `attach(_:)`, which then writes the in-memory proposals over the rows.
    private var changedBeforeAttach = false
    /// Before `attach(_:)`: the ids the plan book held after the last change, and the ids removed since launch,
    /// which `attach(_:)` deletes from the table so a removal made before it is not brought back by the old row.
    private var unattachedIds: Set<UUID> = []
    private var removedBeforeAttach: Set<UUID> = []

    private func writeThrough() {
        guard let table else {
            changedBeforeAttach = true
            let ids = Set(proposals.map(\.id))
            removedBeforeAttach.formUnion(unattachedIds.subtracting(ids))
            unattachedIds = ids
            return
        }
        let current = Dictionary(proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date()
        let changed = proposals.filter { persisted[$0.id] != $0 }.map { $0.plannedDay(now: now) }
        let removed = persisted.keys.filter { current[$0] == nil }.map(\.uuidString)
        persisted = current
        guard !changed.isEmpty || !removed.isEmpty else { return }
        let previous = pendingWrite
        pendingWrite = Task {
            await previous?.value
            try? await table.upsertPlannedDays(changed)
            try? await table.deletePlannedDays(ids: removed)
        }
    }

    // MARK: - Reads

    /// Everything for a given day, newest first.
    func proposals(forDay day: String) -> [PlanProposal] {
        proposals.filter { $0.day == day }
    }

    /// The still-undecided proposals — what the UI must ask the user about.
    var pending: [PlanProposal] { proposals.filter { $0.status == .proposed } }

    /// Sessions the user actually committed to, on or after `day`.
    func commitments(fromDay day: String) -> [PlanProposal] {
        proposals.filter { $0.status.isCommitment && $0.day >= day }
    }

    /// How many of the most recent DECIDED proposals in a row were declined. Drives the filter-bubble
    /// floor: a run of declines means the coach should ask what's actually wrong, not just keep
    /// shrinking the session until something sticks.
    var declineStreak: Int {
        var streak = 0
        for p in proposals.filter({ $0.status.isDecided }).sorted(by: { ($0.decidedAt ?? $0.createdAt) > ($1.decidedAt ?? $1.createdAt) }) {
            if p.status == .declined { streak += 1 } else { break }
        }
        return streak
    }

    /// The most recent caution-triggering skip (pain / illness) within `days`, if any. A soft gate: the
    /// coach must not propose an escalation on the back of one.
    func recentCautionSkip(withinDays days: Int = 7, now: Date = Date()) -> PlanProposal? {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 3600)
        return proposals
            .filter { $0.status == .skipped && ($0.skipReason?.triggersCaution ?? false) }
            .filter { ($0.decidedAt ?? $0.createdAt) >= cutoff }
            .max { ($0.decidedAt ?? $0.createdAt) < ($1.decidedAt ?? $1.createdAt) }
    }

    // MARK: - Writes

    /// Record a coach suggestion. It lands as `.proposed` and stays there — this is the ONLY entry point
    /// the model can reach, and it deliberately cannot set any other status.
    ///
    /// Deduped on `(day, sport)`: a re-proposal of the SAME session on the SAME day replaces the pending
    /// row IN PLACE (keeping its id + createdAt, so the card doesn't flicker and a mid-flight tap can't
    /// hit a dead row) rather than stacking a second card. Scoped to `.proposed` ONLY, and that scoping
    /// is load-bearing: a decided proposal is the user's answer, and re-proposing must never reach it —
    /// it must not silently rewrite an accepted commitment, nor erase a decline (`declineStreak` depends
    /// on the decline surviving). Deduping on `(day, sport)` and not `day` alone keeps a legitimate
    /// AM-ride + PM-mobility on one day as two separate proposals.
    @discardableResult
    func propose(_ proposal: PlanProposal) -> Bool {
        var p = proposal
        p.status = .proposed
        p.source = .coachProposed
        let key = Self.dedupKey(day: p.day, sport: p.sport)

        // Don't re-pitch what the user already has (#P7 9.8 / 10.5): if a same-(day, sport) COMMITMENT
        // already exists — whether the coach proposed it and the user accepted, or the user planned it
        // themselves as their own routine — the coach must not surface it again as a fresh idea. Drop the
        // proposal rather than stack a duplicate card next to a session the user already said yes to.
        if proposals.contains(where: {
            $0.status.isCommitment && Self.dedupKey(day: $0.day, sport: $0.sport) == key
        }) {
            return false
        }

        if let idx = proposals.firstIndex(where: {
            $0.status == .proposed && Self.dedupKey(day: $0.day, sport: $0.sport) == key
        }) {
            let existing = proposals[idx]
            proposals[idx] = PlanProposal(
                id: existing.id, day: p.day, time: p.time, sport: p.sport,
                // Carried over with the name: dropping it here would send a re-proposed session back
                // to matching on its name, which from 2026-11-23 is in the wearer's language.
                sportFamily: p.sportFamily, intent: p.intent,
                targetEffort: p.targetEffort, zone: p.zone, durationMin: p.durationMin,
                rationale: p.rationale, status: .proposed,
                source: .coachProposed,
                goalIds: p.goalIds.isEmpty ? existing.goalIds : p.goalIds,
                createdAt: existing.createdAt,
                rejectedWorkoutKeys: existing.rejectedWorkoutKeys)
            return true
        }
        proposals.insert(p, at: 0)
        trim()
        return true
    }

    /// The `(day, sport)` identity two proposals share when one supersedes the other. Pure + static so
    /// the dedup rule can be pinned directly; sport is trimmed and case-folded so "  Zone 2 RIDE " and
    /// "Zone 2 ride" collapse.
    static func dedupKey(day: String, sport: String) -> String {
        day + "|" + sport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The user said yes. Only ever called from a UI action.
    func accept(_ id: UUID, at time: Date? = nil) {
        update(id) { p in
            p.status = .accepted
            p.decidedAt = Date()
            if let time { p.time = time }
        }
    }

    func decline(_ id: UUID) {
        update(id) { p in
            p.status = .declined
            p.decidedAt = Date()
        }
    }

    /// The user accepted the slot but changed the activity — the swap the user asked for. Keeps what it
    /// replaced so the consequence can be explained and the Journey page can show the real story.
    func swap(_ id: UUID, toSport sport: String, intent: PlanProposal.Intent? = nil, at time: Date? = nil) {
        update(id) { p in
            if p.swappedFrom == nil { p.swappedFrom = p.sport }
            p.sport = sport
            if let intent { p.intent = intent }
            if let time { p.time = time }
            p.status = .modifiedByUser
            p.source = .userSwapped
            p.decidedAt = Date()
        }
    }

    /// The user set or changed only the time of day. Status, source and the swap history stay as they
    /// were: recording a time change as a swap made the Journey page report a sport change that never
    /// happened.
    func setTime(_ id: UUID, at time: Date?) {
        update(id) { $0.time = time }
    }

    /// The user MOVED a committed session to another day (and optionally a new time). It stays a
    /// commitment; adherence reads this as a move, not a miss. `rescheduledFrom` keeps the original day
    /// (captured once, so moving twice still points back to where it started).
    func reschedule(_ id: UUID, toDay newDay: String, at time: Date? = nil) {
        update(id) { p in
            if p.rescheduledFrom == nil { p.rescheduledFrom = p.day }
            p.day = newDay
            p.time = time
            p.status = .rescheduled
            p.decidedAt = Date()
        }
    }

    func complete(_ id: UUID, evidence: PlanProposal.CompletionEvidence? = nil) {
        update(id) { p in
            p.status = .completed
            p.decidedAt = Date()
            p.completionEvidence = evidence
        }
        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    /// The user confirmed that a candidate workout fulfilled this commitment.
    ///
    /// One recorded workout fulfils at most one commitment, the rule the automatic matcher already
    /// applies. A workout offered to two plans used to stay on the second plan's question after the
    /// first confirmation, and confirming it there counted the same session twice toward a goal.
    func confirmWorkout(_ workout: PlanWorkoutReference, for id: UUID, now: Date = Date()) {
        guard !proposals.contains(where: {
            $0.id != id && $0.completionEvidence?.workoutKey == workout.workoutKey
        }) else { return }
        complete(id, evidence: workout.completionEvidence(method: .confirmed, matchedAt: now))
        reconciliationResolutions = reconciliationResolutions.compactMap { resolution in
            guard resolution.kind == .candidates,
                  resolution.candidates.contains(where: { $0.workoutKey == workout.workoutKey })
            else { return resolution }
            let remaining = resolution.candidates.filter { $0.workoutKey != workout.workoutKey }
            return remaining.isEmpty ? nil
                : PlanReconciliationResolution(proposalId: resolution.proposalId, kind: .candidates,
                                               candidates: remaining)
        }
    }

    /// Remember a rejected candidate and remove it from the current question immediately.
    func rejectWorkout(_ workoutKey: String, for id: UUID) {
        update(id) { proposal in
            guard !proposal.rejectedWorkoutKeys.contains(workoutKey) else { return }
            proposal.rejectedWorkoutKeys.append(workoutKey)
            if proposal.rejectedWorkoutKeys.count > 20 {
                proposal.rejectedWorkoutKeys.removeFirst(proposal.rejectedWorkoutKeys.count - 20)
            }
        }
        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    func setReconciliationResolutions(_ resolutions: [PlanReconciliationResolution]) {
        reconciliationResolutions = resolutions
    }

    /// Assign or clear which goal a session serves. General sessions deliberately use nil.
    func linkGoal(_ goalId: UUID?, to proposalId: UUID) {
        update(proposalId) { $0.goalId = goalId }
    }

    /// Assign the confirmed set of goals this one session supports. Order follows the user's selection;
    /// duplicates are collapsed so one activity can never count twice for the same goal.
    func linkGoals(_ goalIds: [UUID], to proposalId: UUID) {
        var seen = Set<UUID>()
        let unique = goalIds.filter { seen.insert($0).inserted }
        update(proposalId) { $0.goalIds = unique }
    }

    func recordEffect(_ id: UUID, feedback: PlanProposal.EffectFeedback, note: String? = nil) {
        update(id) { proposal in
            guard proposal.status == .completed else { return }
            proposal.effectFeedback = feedback
            let clean = note?.trimmingCharacters(in: .whitespacesAndNewlines)
            proposal.feedbackNote = clean?.isEmpty == false ? clean : nil
        }
    }

    /// Mark a session as not-done WITH its reason. The reason is the point: it's what stops adherence
    /// from being a scoreboard of failures.
    func skip(_ id: UUID, reason: PlanProposal.SkipReason) {
        update(id) { p in
            p.status = .skipped
            p.skipReason = reason
            p.decidedAt = Date()
        }
    }

    func pause(_ id: UUID) {
        update(id) { p in
            p.status = .paused
            p.decidedAt = Date()
        }
    }

    /// Undo a set time without deciding anything else about the session — the counterpart to
    /// `PlanTimeSheet`'s "Set" that was missing. Also cancels any reminder scheduled for it, via `update`.
    func clearTime(_ id: UUID) {
        update(id) { p in p.time = nil }
    }

    /// A session the USER planned themselves, already accepted (they don't need to approve their own idea).
    /// `goalId` links it to the goal it serves when the user logged it from that goal's journey.
    func addUserSession(day: String, time: Date?, sport: String, intent: PlanProposal.Intent,
                        goalId: UUID? = nil, goalIds: [UUID]? = nil) {
        var p = PlanProposal(day: day, time: time, sport: sport, intent: intent,
                             status: .accepted, source: .userCreated, goalId: goalId,
                             goalIds: goalIds)
        p.decidedAt = Date()
        proposals.insert(p, at: 0)
        trim()
        effects.scheduleReminder(for: p)
    }

    /// Sessions the user actually COMPLETED for a given goal, from `since` onward.
    ///
    /// Only sessions explicitly linked to THIS goal count. General/unlinked sessions deliberately do not:
    /// with several goals active at once, date-only attribution would credit the same workout to each one.
    func completedSessions(forGoal goalId: UUID, since dayKey: String) -> [PlanProposal] {
        proposals.filter { p in
            guard p.status == .completed else { return false }
            return p.serves(goalId) && p.day >= dayKey
        }
    }

    func remove(_ id: UUID) {
        effects.cancelReminder(for: id)
        proposals.removeAll { $0.id == id }
    }

    func clearAll() {
        for p in proposals { effects.cancelReminder(for: p.id) }
        proposals = []
    }

    /// Every status-changing entry point above goes through this one choke point, so rescheduling the
    /// reminder from the CURRENT state after each mutation is enough to keep it truthful — there is no
    /// second cancellation path to forget when a commitment is swapped, skipped, or its time cleared.
    private func update(_ id: UUID, _ mutate: (inout PlanProposal) -> Void) {
        guard let idx = proposals.firstIndex(where: { $0.id == id }) else { return }
        mutate(&proposals[idx])
        effects.scheduleReminder(for: proposals[idx])
        // Any explicit user/store mutation invalidates the transient question built from the previous
        // snapshot. The next coordinator pass may create a fresh one for the new day/sport/time.
        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    private func trim() {
        if proposals.count > Self.maxProposals {
            proposals = Array(proposals.prefix(Self.maxProposals))
        }
    }

    private func save() {
        writeThrough()
        if let data = try? JSONEncoder().encode(proposals) {
            try? data.write(to: fileURL, options: .atomic)
        }
        effects.proposalsSaved(proposals)
    }
}

// MARK: - A proposal as a planned day

extension PlanProposal {
    /// The proposal as a `plannedDay` row of source `.coach`. The shared columns carry what every planner names
    /// (day, intent, family, status, evidence, skip reason); `detail` carries the whole proposal, so the round trip
    /// through the table loses nothing (goal links, rationale, feedback, rejected candidates).
    func plannedDay(now: Date = Date()) -> PlannedDay {
        let status: PlannedDay.Status
        switch self.status {
        case .proposed: status = .proposed
        case .accepted, .modifiedByUser: status = .planned
        case .completed: status = .done
        case .skipped, .paused: status = .skipped
        case .rescheduled: status = .moved
        case .declined: status = .declined
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let evidence = completionEvidence.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        let detail = (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) }
        return PlannedDay(id: id.uuidString, day: day, source: .coach,
                          intent: PlannedDay.Intent(rawValue: intent.rawValue) ?? .easy,
                          family: sportFamily.flatMap { PlannedDay.Family(rawValue: $0.rawValue) }
                              ?? Self.inferredFamily(sport: sport),
                          title: sport, durationMin: durationMin, zone: zone, status: status,
                          movedFrom: rescheduledFrom, completionEvidence: evidence,
                          skipReason: self.status == .paused ? "paused" : skipReason?.rawValue, detail: detail,
                          createdAt: Int(createdAt.timeIntervalSince1970),
                          updatedAt: Int((decidedAt ?? now).timeIntervalSince1970))
    }

    /// The proposal a coach row holds: its `detail`, else (a row another surface wrote without one) the shared
    /// columns. Nil for a row of another source or an id that is not a proposal id.
    init?(plannedDay row: PlannedDay) {
        guard row.source == .coach, let id = UUID(uuidString: row.id) else { return nil }
        if let detail = row.detail?.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(PlanProposal.self, from: detail), decoded.id == id {
            self = decoded
            return
        }
        let status: Status
        switch row.status {
        case .proposed: status = .proposed
        case .planned: status = .accepted
        case .done: status = .completed
        case .skipped: status = row.skipReason == "paused" ? .paused : .skipped
        case .moved: status = .rescheduled
        case .declined: status = .declined
        }
        self.init(id: id, day: row.day, sport: row.title,
                  sportFamily: row.family.flatMap { SportFamily(rawValue: $0.rawValue) },
                  intent: Intent(rawValue: row.intent.rawValue) ?? .easy, zone: row.zone, durationMin: row.durationMin,
                  status: status, source: .userCreated, rescheduledFrom: row.movedFrom,
                  skipReason: row.skipReason.flatMap(SkipReason.init(rawValue:)),
                  createdAt: Date(timeIntervalSince1970: TimeInterval(row.createdAt)),
                  decidedAt: row.status == .proposed ? nil : Date(timeIntervalSince1970: TimeInterval(row.updatedAt)))
    }

    /// A family for a proposal stored before the coach named one: its `sport` was written in English then, so the
    /// words are the honest guess. Strength words in the languages the coach wrote in are kept from the diet plan's
    /// old matcher, which this replaces.
    static func inferredFamily(sport: String) -> PlannedDay.Family? {
        let s = sport.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { s.contains($0) } }
        if has(["strength", "weight", "lift", "gym", "squat", "deadlift", "bench", "hypertrophy", "push", "pull",
                "legs", "upper", "lower", "full body", "kraft", "hantel", "muskel", "fuerza", "musculation", "forza",
                "siłow", "força", "силов", "力量", "重量"]) { return .strength }
        if has(["run", "jog", "lauf"]) { return .running }
        if has(["walk", "geh", "spazier"]) { return .walking }
        if has(["hike", "wander"]) { return .hiking }
        if has(["ride", "cycl", "bike", "radfahr", "fahrrad"]) { return .cycling }
        if has(["swim", "schwimm"]) { return .swimming }
        if has(["row", "rudern"]) { return .rowing }
        if has(["yoga", "mobility", "stretch", "dehn"]) { return .mobility }
        if has(["hiit", "interval", "crossfit"]) { return .hiit }
        return nil
    }
}
