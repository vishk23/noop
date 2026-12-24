import SwiftUI
import StrandDesign
import StrandWatchLink
import StrandUtterance

// MARK: - WatchLogView — page 2: quick entries and voice
//
// A large microphone on top (dictation through `TextFieldLink`), the phone's readings of earlier spoken
// sentences as confirm cards, and a grid of round buttons like Apple's own apps: Water, Caffeine, Mood,
// Status, Journal, Weight. Every entry goes through the link. A spoken sentence is read on the watch by
// the same offline reader the phone uses; what it understood is shown on a confirm card and stored only
// after the wearer says yes. A sentence it cannot read goes to the phone as it was said, and the phone's
// reading comes back here as a card to confirm, never as a stored entry.
struct WatchLogView: View {
    @Environment(WatchLink.self) private var link
    @State private var reading: WatchVoiceReading?
    @State private var notice: String?

    private struct Tile: Identifiable {
        enum Kind { case water, caffeine, mood, status, journal, weight }
        let kind: Kind
        var id: Kind { kind }
        var title: String {
            switch kind {
            case .water: return String(localized: "Water")
            case .caffeine: return String(localized: "Caffeine")
            case .mood: return String(localized: "Mood")
            case .status: return String(localized: "Status")
            case .journal: return String(localized: "Journal")
            case .weight: return String(localized: "Weight")
            }
        }
        var symbol: String {
            switch kind {
            case .water: return "drop.fill"
            case .caffeine: return "cup.and.saucer.fill"
            case .mood: return "face.smiling"
            case .status: return "figure.walk"
            case .journal: return "book.closed.fill"
            case .weight: return "scalemass.fill"
            }
        }
        var color: Color {
            switch kind {
            case .water: return ForgeWatchPalette.hydration
            case .caffeine: return ForgeWatchPalette.caffeine
            case .mood: return ForgeWatchPalette.mood
            case .status: return ForgeWatchPalette.training
            case .journal: return ForgeWatchPalette.journal
            case .weight: return ForgeWatchPalette.weight
            }
        }
    }

    private let tiles: [Tile] = [.init(kind: .water), .init(kind: .caffeine), .init(kind: .mood),
                                 .init(kind: .status), .init(kind: .journal), .init(kind: .weight)]

    var body: some View {
        ScrollView {
            VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
                microphone
                if let notice {
                    Text(notice)
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                ForEach(link.utteranceProposals, id: \.utteranceId) { proposal in
                    proposalCard(proposal)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                          spacing: 10) {
                    ForEach(tiles) { tile in
                        NavigationLink {
                            destination(tile.kind)
                        } label: {
                            WatchLogRoundButton(title: tile.title, symbol: tile.symbol, color: tile.color)
                        }
                        .buttonStyle(.plain)
                    }
                }
                WatchLinkStatusLine()
            }
            .scenePadding(.horizontal)
        }
        .navigationTitle("Log")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .sheet(item: $reading) { r in
            WatchVoiceConfirmView(reading: r) { saved in
                reading = nil
                notice = saved ? String(localized: "Saved.") : nil
            }
            .environment(link)
        }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            notice = nil
        }
    }

    // MARK: Voice

    private var microphone: some View {
        TextFieldLink(prompt: Text("What did you have?")) {
            Image(systemName: "mic.fill")
                .font(ForgeWatchPalette.Font.large)
                .foregroundStyle(ForgeWatchPalette.canvas)
                .frame(width: 56, height: 56)
                .background(ForgeWatchPalette.primaryText, in: Circle())
                .accessibilityLabel(Text("Speak an entry"))
        } onSubmit: { text in
            handle(spoken: text)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func handle(spoken text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let kinds = WatchVoice.kinds(of: WatchVoice.parse(trimmed, bundle: link.bundle))
        if kinds.isEmpty {
            // Not understood here: the phone reads it and answers with a card to confirm.
            if link.log(.rawUtterance(text: trimmed, locale: WatchVoice.locale), source: "voice") != nil {
                StrandHaptic.light.play()
                notice = String(localized: "Your iPhone will read this and ask you to confirm.")
            }
        } else {
            reading = WatchVoiceReading(text: trimmed, kinds: kinds)
        }
    }

    private func proposalCard(_ proposal: WatchAck.UtteranceProposal) -> some View {
        let first = proposal.proposals.first?.kind
        return WatchConfirmCard(
            title: proposal.proposals.map { WatchLogText.describe($0.kind, bundle: link.bundle) }
                .joined(separator: "\n"),
            detail: String(localized: "Read by your iPhone. Save?"),
            symbol: first.map(WatchLogText.symbol) ?? "waveform",
            color: first.map(WatchLogText.color) ?? ForgeWatchPalette.secondaryText,
            confirmTitle: String(localized: "Save"),
            cancelTitle: String(localized: "Discard"),
            onConfirm: {
                link.confirm(proposal, writes: proposal.proposals)
                StrandHaptic.success.play()
            },
            onCancel: { link.dismiss(proposal) })
            .padding(ForgeWatchPalette.Metrics.tilePadding)
            .background(ForgeWatchPalette.tile,
                        in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }

    @ViewBuilder
    private func destination(_ kind: Tile.Kind) -> some View {
        switch kind {
        case .water: WatchWaterLogPage()
        case .caffeine: WatchCaffeineLogPage()
        case .mood: WatchMoodLogPage()
        case .status: WatchStatusLogPage()
        case .journal: WatchJournalLogPage()
        case .weight: WatchWeightLogPage()
        }
    }
}

/// A round button with its label below, as in Apple's watch apps.
struct WatchLogRoundButton: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(ForgeWatchPalette.Font.value)
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(color.opacity(0.18), in: Circle())
            Text(title)
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .allowsTightening(true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// What the watch understood of a spoken sentence; nothing is stored until the wearer says Save.
struct WatchVoiceConfirmView: View {
    let reading: WatchVoiceReading
    /// Called with true when the entries were saved, false when discarded.
    let onDone: (Bool) -> Void
    @Environment(WatchLink.self) private var link

    var body: some View {
        ScrollView {
            WatchConfirmCard(
                title: reading.kinds.map { WatchLogText.describe($0, bundle: link.bundle) }.joined(separator: "\n"),
                detail: String(localized: "You said “\(reading.text)”"),
                symbol: reading.kinds.first.map(WatchLogText.symbol) ?? "waveform",
                color: reading.kinds.first.map(WatchLogText.color) ?? ForgeWatchPalette.secondaryText,
                confirmTitle: String(localized: "Save"),
                cancelTitle: String(localized: "Discard"),
                onConfirm: {
                    let stored = reading.kinds.map { link.log($0, source: "voice") != nil }
                    (stored.allSatisfy { $0 } ? StrandHaptic.success : StrandHaptic.warning).play()
                    onDone(true)
                },
                onCancel: { onDone(false) })
                .scenePadding(.horizontal)
        }
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
    }
}

// MARK: - WatchBreathePage — page 4: Breathe, with Intervals as a sub-page

struct WatchBreathePage: View {
    var body: some View {
        WatchBreatheView()
            .navigationTitle("Breathe")
            .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        WatchIntervalView()
                    } label: {
                        Label("Intervals", systemImage: "timer")
                    }
                }
            }
    }
}

#if DEBUG
// MARK: - Demo screens (NOOP_DEMO_SCREEN)

enum WatchLogDemo {
    static func view(for key: String) -> AnyView? {
        let link = WatchLink.shared
        func wrap<V: View>(_ v: V) -> AnyView {
            AnyView(NavigationStack { v }.environment(link))
        }
        switch key {
        case "log": return wrap(WatchLogView())
        case "water": return wrap(WatchWaterLogPage())
        case "caffeine": return wrap(WatchCaffeineLogPage())
        case "mood": return wrap(WatchMoodLogPage())
        case "voiceconfirm":
            let text = sampleSentence(bundle: link.bundle)
            var kinds = WatchVoice.kinds(of: WatchVoice.parse(text, bundle: link.bundle))
            if kinds.isEmpty { kinds = [.hydration(ml: 500), .mood(value: 4)] }
            return wrap(WatchVoiceConfirmView(reading: WatchVoiceReading(text: text, kinds: kinds)) { _ in })
        case "breathe": return wrap(WatchBreathePage())
        case "intervals": return wrap(WatchIntervalView())
        default: return nil
        }
    }

    /// A sentence the demo bundle's drinks can answer.
    private static func sampleSentence(bundle: WatchStateBundle?) -> String {
        let drink = bundle?.caffeine?.drinks.first?.name
        let german = Locale.current.identifier.lowercased().hasPrefix("de")
        if german { return "500 ml Wasser und ein \(drink ?? "Espresso")" }
        return "500 ml of water and a \(drink ?? "espresso")"
    }
}
#endif
