import Foundation
import SemanticMemory
import StrandCore
import WhoopStore

enum CoachSemanticRetrievalMode: String {
    case semantic
    case keywordFallback
    case unavailable
}

struct CoachSemanticRetrieval {
    let context: String
    let mode: CoachSemanticRetrievalMode
}

/// The coach's long-term memory index (Android parity plan, Coach extraction). Apple answers it with
/// `CoachSemanticMemory` and its bundled embedding model; a host without that model (the Android test build)
/// uses `NoCoachMemoryIndex`, and the coach then answers without recalled context. Each target that links the
/// coach defines `coachMemoryIndex()`, the shared index the stores report changes to.
@MainActor
protocol CoachMemoryIndex: AnyObject {
    func allowedScopes(for consent: ToolConsent) -> Set<SemanticConsentScope>
    func prewarm(conversations: [CoachConversation], journalEntries: [JournalEntry],
                 allowedScopes: Set<SemanticConsentScope>) async
    func performMaintenance(conversations: [CoachConversation], journalEntries: [JournalEntry],
                            allowedScopes: Set<SemanticConsentScope>, limit: Int?,
                            context: IndexingConditions.Context) async
    /// Marks the app as in front and returns the mark; `appBecameActive(generation:)` does nothing once the app left
    /// again after that mark (Android's lifecycle reports arrive on threads and can overtake each other).
    func markForeground() -> Int
    func appBecameActive(generation: Int?)
    func appWentToBackground() async
    func reconcile(conversations: [CoachConversation], journalEntries: [JournalEntry],
                   allowedScopes: Set<SemanticConsentScope>) async
    func startManualIndexing()
    func unload() async
    func conversationsChanged(_ conversations: [CoachConversation]) async
    func memoryFactsChanged(_ facts: [CoachMemory.MemoryFact]) async
    func retrieve(question: String, conversations: [CoachConversation], journalEntries: [JournalEntry],
                  allowedScopes: Set<SemanticConsentScope>) async -> CoachSemanticRetrieval
    /// The memory model's vector for a question, for `CoachRouteClassifier`: the one `retrieve` just computed for
    /// the same question, or a fresh one while the model is loaded. Nil without a model, and never a reason to load
    /// one.
    func routeVector(for question: String) async -> [Float]?
    /// The nightly run's days in words (`DayPicture`), for the memory to keep.
    func dayPicturesChanged(_ pictures: [DayPicture.Picture]) async
}

/// No memory index: nothing is indexed and nothing is recalled.
@MainActor
final class NoCoachMemoryIndex: CoachMemoryIndex {
    func allowedScopes(for consent: ToolConsent) -> Set<SemanticConsentScope> { [] }
    func prewarm(conversations: [CoachConversation], journalEntries: [JournalEntry],
                 allowedScopes: Set<SemanticConsentScope>) async {}
    func performMaintenance(conversations: [CoachConversation], journalEntries: [JournalEntry],
                            allowedScopes: Set<SemanticConsentScope>, limit: Int?,
                            context: IndexingConditions.Context) async {}
    func markForeground() -> Int { 0 }
    func appBecameActive(generation: Int?) {}
    func appWentToBackground() async {}
    func reconcile(conversations: [CoachConversation], journalEntries: [JournalEntry],
                   allowedScopes: Set<SemanticConsentScope>) async {}
    func startManualIndexing() {}
    func unload() async {}
    func conversationsChanged(_ conversations: [CoachConversation]) async {}
    func memoryFactsChanged(_ facts: [CoachMemory.MemoryFact]) async {}
    func retrieve(question: String, conversations: [CoachConversation], journalEntries: [JournalEntry],
                  allowedScopes: Set<SemanticConsentScope>) async -> CoachSemanticRetrieval {
        CoachSemanticRetrieval(context: "", mode: .unavailable)
    }
    func routeVector(for question: String) async -> [Float]? { nil }
    func dayPicturesChanged(_ pictures: [DayPicture.Picture]) async {}
}
