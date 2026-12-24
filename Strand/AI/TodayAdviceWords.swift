import Foundation

/// The coach's words under today's advice (owner 2026-11-28): the morning note, written to explain the advice the app
/// already decided, shown in the Today card in place of the fixed reason (`TrainingGuidanceText.reason`). Kept with
/// the advice it was written for (`TrainingGuidanceText.adviceKey`): when the advice changes in the day, the card goes
/// back to the fixed reason rather than show words about advice that no longer holds. Shared with the Android core.
///
/// Analysis migration required: no. Presentation of a coach message.
enum TodayAdviceWords {
    static let key = "noop.today.adviceWords"

    struct Stored: Codable, Equatable {
        var day: String
        var adviceKey: String
        /// The transcript message the words are, so the card can open it in the chat and the timeline does not
        /// show it a second time.
        var messageId: String
        var text: String
    }

    static func store(text: String, messageId: String, adviceKey: String, day: String,
                      defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(Stored(day: day, adviceKey: adviceKey, messageId: messageId, text: text)) {
            defaults.set(data, forKey: key)
        }
    }

    /// The words for `adviceKey` on `day`, or nil when there are none or they belong to other advice.
    static func load(day: String, adviceKey: String, defaults: UserDefaults = .standard) -> Stored? {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.day == day, stored.adviceKey == adviceKey else { return nil }
        return stored
    }
}
