import Foundation

/// The tour on Today (owner 2026-11-28, onboarding round 7): four things to do once, by hand, rather than slides to
/// read. A step is done when the wearer has done it, wherever they did it from. The words are the help topics' own
/// (`HelpTopic`), so the tour says what the guide says. Shared with the Android core (`tour.*`).
///
/// Analysis migration required: no. Presentation only.
enum HelpTour {
    /// The steps in order: hold a tile, the bell, the plus, the coach.
    static let steps: [HelpTopic] = [.editTiles, .bell, .logEntry, .coach]

    static let activeKey = "help.tour.active"
    static let doneKey = "help.tour.done"

    /// Starts (or restarts) the tour: from the end of the onboarding, or from the guide page.
    static func start(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: activeKey)
        defaults.set("", forKey: doneKey)
    }

    static func skip(defaults: UserDefaults = .standard) { defaults.set(false, forKey: activeKey) }

    static func isActive(defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: activeKey) }

    /// The step to show now, or nil when the tour is off or finished. Without a coach the coach step is left out.
    static func current(coachAvailable: Bool, defaults: UserDefaults = .standard) -> HelpTopic? {
        guard isActive(defaults: defaults) else { return nil }
        let done = doneSet(defaults)
        return steps(coachAvailable: coachAvailable).first { !done.contains($0) }
    }

    static func steps(coachAvailable: Bool) -> [HelpTopic] {
        coachAvailable ? steps : steps.filter { $0 != .coach }
    }

    /// Records that the wearer did `topic`. Ends the tour once every step is done; a step done while the tour is
    /// off is ignored, so the tour never starts by itself.
    static func mark(_ topic: HelpTopic, coachAvailable: Bool = true, defaults: UserDefaults = .standard) {
        guard isActive(defaults: defaults), steps.contains(topic) else { return }
        var done = doneSet(defaults)
        done.insert(topic)
        defaults.set(done.map(\.rawValue).sorted().joined(separator: ","), forKey: doneKey)
        if steps(coachAvailable: coachAvailable).allSatisfy(done.contains) { skip(defaults: defaults) }
    }

    /// "Step 2 of 4" for the card.
    static func progress(of topic: HelpTopic, coachAvailable: Bool) -> String {
        let list = steps(coachAvailable: coachAvailable)
        let index = (list.firstIndex(of: topic) ?? 0) + 1
        return String(localized: "Step \(index) of \(list.count)")
    }

    private static func doneSet(_ defaults: UserDefaults) -> Set<HelpTopic> {
        Set((defaults.string(forKey: doneKey) ?? "").split(separator: ",").compactMap { HelpTopic(rawValue: String($0)) })
    }
}

/// First-time tips with a brake (onboarding round 7): never the same one twice, never while the tour runs, and all of
/// them can be switched off. Since 2026-12-12 they go to the inbox (`inboxTip`), not onto Today.
enum HelpTips {
    static let offKey = "help.tips.off"
    static let seenKey = "help.tips.seen"
    /// When the tips were first asked for on this device; the window below counts from it.
    static let startedKey = "help.tips.startedAt"
    /// A tip a day comes only in the first days of use (owner, 2026-12-04); after that one "Did you know?" a week
    /// (owner, 2026-12-12), in the inbox.
    static let windowDays = 14

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool { !defaults.bool(forKey: offKey) }
    static func setEnabled(_ on: Bool, defaults: UserDefaults = .standard) { defaults.set(!on, forKey: offKey) }

    /// Whether the first `windowDays` of use are still running. The start is written the first time it is asked.
    static func withinWindow(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let started = defaults.object(forKey: startedKey) as? Double
        guard let started else {
            defaults.set(now.timeIntervalSince1970, forKey: startedKey)
            return true
        }
        return now.timeIntervalSince1970 - started < Double(windowDays) * 86_400
    }

    /// The wearer put the tip away: it never comes back.
    static func dismiss(_ topic: HelpTopic, defaults: UserDefaults = .standard) {
        var seen = seenSet(defaults)
        seen.insert(topic)
        defaults.set(seen.map(\.rawValue).sorted().joined(separator: ","), forKey: seenKey)
    }

    // MARK: Tips in the inbox (2026-12-12)

    /// The day the last tip went to the inbox, and the week of the last "Did you know?".
    static let inboxDayKey = "help.tips.inboxDay"
    static let didYouKnowWeekKey = "help.tips.didYouKnowWeek"
    /// A "Did you know?" comes at most once a week, after the first days' tips.
    static let didYouKnowGapDays = 7

    /// What goes to the inbox today, if anything: in the first `windowDays` of use one tip a day, after that one
    /// "Did you know?" a week, each about a topic the wearer has not met yet, never the tour's own topics, never the
    /// same twice. Writes its own marks, so a second call on the same day answers nil. Off with the tips switch.
    static func inboxTip(now: Date = Date(), dayKey: String, defaults: UserDefaults = .standard)
        -> (topic: HelpTopic, kind: AppMessageKind)? {
        guard isEnabled(defaults: defaults), !HelpTour.isActive(defaults: defaults) else { return nil }
        let seen = seenSet(defaults)
        let candidates = HelpTopic.allCases.filter { !seen.contains($0) && !HelpTour.steps.contains($0) && $0.target != nil }
        guard let topic = candidates.first else { return nil }
        if withinWindow(now: now, defaults: defaults) {
            guard defaults.string(forKey: inboxDayKey) != dayKey else { return nil }
            defaults.set(dayKey, forKey: inboxDayKey)
            dismiss(topic, defaults: defaults)
            return (topic, .helpTip)
        }
        let last = defaults.double(forKey: didYouKnowWeekKey)
        guard last == 0 || now.timeIntervalSince1970 - last >= Double(didYouKnowGapDays) * 86_400 else { return nil }
        defaults.set(now.timeIntervalSince1970, forKey: didYouKnowWeekKey)
        dismiss(topic, defaults: defaults)
        return (topic, .didYouKnow)
    }

    /// The topic a tip message is about (`help-tip:<topic>` or `did-you-know:<topic>`), nil for other messages.
    static func topic(ofMessage message: AppMessage) -> HelpTopic? {
        guard message.kind == .helpTip || message.kind == .didYouKnow,
              let raw = message.id.split(separator: ":").last else { return nil }
        return HelpTopic(rawValue: String(raw))
    }

    /// The message a tip becomes: its kind, id and words (the topic's own title and text).
    static func message(for topic: HelpTopic, kind: AppMessageKind) -> (id: String, title: String, body: String) {
        let title = kind == .didYouKnow ? String(localized: "Did you know? \(topic.title)") : topic.title
        return ("\(kind.rawValue):\(topic.rawValue)", title, topic.body)
    }

    private static func seenSet(_ defaults: UserDefaults) -> Set<HelpTopic> {
        Set((defaults.string(forKey: seenKey) ?? "").split(separator: ",").compactMap { HelpTopic(rawValue: String($0)) })
    }
}
