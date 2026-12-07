import Observation
import SwiftUI
import VantageKit

/// A game's coaching while its screen is open: the focus and the conversation with the coach,
/// kept across Overview and Coaching as the web keeps them across its tabs, and gone when the
/// game closes, as the web's chat on reload. The session guide runs locally. A configured simulator demo can also ask
/// ChatGPT through the Mac.
@MainActor @Observable
final class CoachConversation {
    struct Message: Identifiable, Equatable {
        enum Role { case player, coach }
        let id = UUID()
        let role: Role
        let text: String
        /// The insights and moments an answer comes from, by id.
        var evidence: [String] = []
        var author = "Session guide"
    }

    var focus: CoachingFocus = .consistency
    private(set) var messages: [Message] = []

    private(set) var awaitingCoach = false

    /// Asks the Mac's demo coach. Only an answer the Mac made with the ChatGPT plan is shown as
    /// ChatGPT's; any other reply or failure shows this iPhone's session guide, labelled as such.
    func askMacCoach(_ question: String, stats: GameStats, synthetic: Bool, report: CoachingReport,
                     client: DemoCoachClient, configuration: URLSessionConfiguration = .ephemeral) async {
        guard !awaitingCoach, let local = Coach.answer(question, report: report) else { return }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        awaitingCoach = true
        defer { awaitingCoach = false }
        messages.append(Message(role: .player, text: trimmed))
        if let reply = try? await client.ask(trimmed, stats: stats, focus: report.focus, synthetic: synthetic,
                                             configuration: configuration),
           reply.source == DemoCoachClient.planSource {
            messages.append(Message(role: .coach, text: reply.answer, evidence: reply.evidenceIds,
                                    author: DemoCoachClient.planAuthor))
        } else {
            messages.append(Message(role: .coach, text: local.answer, evidence: local.evidenceIds,
                                    author: "Session guide · ChatGPT unavailable"))
        }
    }

    /// Asks the coach about `report`. False, and nothing added, for a question it doesn't take
    /// (empty, too long, or with control characters).
    @discardableResult
    func ask(_ question: String, report: CoachingReport) -> Bool {
        guard let answer = Coach.answer(question, report: report) else { return false }
        messages.append(Message(role: .player, text: question.trimmingCharacters(in: .whitespacesAndNewlines)))
        messages.append(Message(role: .coach, text: answer.answer, evidence: answer.evidenceIds))
        return true
    }
}

/// Ask your coach, as the web's coach card: suggested questions, the conversation, and a field
/// for your own question. The offline guide is always available. Debug simulator builds can
/// also opt into the Mac’s ChatGPT coach. Answers link to their supporting insights and moments.
struct CoachChatCard: View {
    let report: CoachingReport
    let conversation: CoachConversation
    let stats: GameStats
    let synthetic: Bool
    let reveal: (String) -> Void

    private let demoClient = DemoCoachClient.configured
    @State private var useChatGPT = false
    @State private var question = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header
            if demoClient != nil {
                Toggle("Use ChatGPT for this demo", isOn: $useChatGPT)
                    .disabled(conversation.awaitingCoach)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("A focus for your next game.")
                    .font(Theme.Fonts.tileTitle)
                    .tracking(Theme.Fonts.tileTitleTracking)
                    .foregroundStyle(Theme.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Ask about the session, review a moment, or find a drill to work on.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: Theme.Spacing.s) {
                ForEach(report.suggestedQuestions, id: \.self) { suggestion in
                    Button { ask(suggestion, suggested: true) } label: {
                        HStack(spacing: Theme.Spacing.m) {
                            Text(suggestion)
                                .font(Theme.Fonts.fieldLabel)
                                .foregroundStyle(Theme.Colors.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(Theme.Fonts.footnote)
                                .foregroundStyle(Theme.Colors.inkSecondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, Theme.Spacing.m)
                        .frame(minHeight: Theme.Size.field)
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                                .strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline)
                        }
                        .contentShape(.rect(cornerRadius: Theme.Radius.control))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Asks the coach")
                }
            }
            if !conversation.messages.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    ForEach(conversation.messages) { message in
                        MessageView(message: message, report: report, reveal: reveal)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            if conversation.awaitingCoach {
                ProgressView("Asking ChatGPT…")
            }
            composer
                .disabled(conversation.awaitingCoach)
            Text(useChatGPT
                ? "Your Mac sends the question and a summary of the game to ChatGPT through Codex. Video stays on the device."
                : "Fixed session guide · no generated AI responses. Your questions stay on this iPhone.")
                .font(Theme.Fonts.footnote)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .id(CoachingAnchor.chatEnd)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "figure.pickleball")
                .font(Theme.Fonts.title)
                .foregroundStyle(Theme.Colors.surface)
                .frame(width: Theme.Size.avatar, height: Theme.Size.avatar)
                .background(Theme.Colors.ink, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Ask your coach")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                StatusNote(useChatGPT ? "ChatGPT plan · demo" : "Session guide · on this iPhone")
            }
        }
    }

    private var composer: some View {
        let canSend = !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
            TextField("Ask about your session…", text: $question, axis: .vertical)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.ink)
                .lineLimit(1...4)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit { ask(question, suggested: false) }
                .onChange(of: question) { _, text in
                    // Return sends rather than starting a new line, as the web's Enter does.
                    if text.hasSuffix("\n") {
                        // Without the new line, so return on an empty question leaves the field empty.
                        question = String(text.dropLast())
                        ask(question, suggested: false)
                    } else if text.unicodeScalars.count > Coach.maxQuestionLength {
                        question = String(String.UnicodeScalarView(text.unicodeScalars.prefix(Coach.maxQuestionLength)))
                    }
                }
                .padding(.vertical, Theme.Spacing.s)
                .accessibilityLabel("Ask about this session")
            Button { ask(question, suggested: false) } label: {
                Image(systemName: "arrow.up")
                    .font(Theme.Fonts.button)
                    .foregroundStyle(Theme.Colors.surface)
                    .frame(width: 36, height: 36)
                    .background(Theme.Colors.ink, in: .circle)
                    .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.4)
            .accessibilityLabel("Send question")
        }
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.xxs)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(Theme.Colors.background, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(typing ? Theme.Colors.inkTertiary : Theme.Colors.hairline, lineWidth: Theme.Size.hairline)
        }
    }

    private func ask(_ text: String, suggested: Bool) {
        guard !conversation.awaitingCoach else { return }
        if useChatGPT, let demoClient {
            guard Coach.answer(text, report: report) != nil else { return }
            Task { @MainActor in
                await conversation.askMacCoach(text, stats: stats, synthetic: synthetic, report: report, client: demoClient)
                reveal(CoachingAnchor.chatEnd)
            }
        } else {
            guard withAnimation(.snappy, { conversation.ask(text, report: report) }) else { return }
        }
        UsageReporter.shared.track("coach_question_asked", props: ["suggested": suggested ? "yes" : "no"])
        question = ""
        typing = false
        // After the answer lays out, bring the end of the conversation into view.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeOut(duration: 0.35)) { reveal(CoachingAnchor.chatEnd) }
        }
    }
}

/// One turn: your question on ink, or the coach's answer on the page colour with links to the
/// insights and moments it comes from.
private struct MessageView: View {
    let message: CoachConversation.Message
    let report: CoachingReport
    let reveal: (String) -> Void

    var body: some View {
        let mine = message.role == .player
        VStack(alignment: mine ? .trailing : .leading, spacing: Theme.Spacing.xs) {
            Text(mine ? "You" : message.author).monoLabel()
            Text(message.text)
                .font(Theme.Fonts.callout)
                .foregroundStyle(mine ? Theme.Colors.surface : Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s + Theme.Spacing.xxs)
                .background(mine ? Theme.Colors.ink : Theme.Colors.background,
                            in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
            if !mine, !links.isEmpty {
                FlowLayout(spacing: Theme.Spacing.xs) {
                    ForEach(links, id: \.anchor) { link in
                        Button { withAnimation { reveal(link.anchor) } } label: {
                            HStack(spacing: Theme.Spacing.xs) {
                                Text(link.title)
                                Image(systemName: "arrow.up").accessibilityHidden(true)
                            }
                            .font(Theme.Fonts.footnote)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .padding(.horizontal, Theme.Spacing.s)
                            .frame(minHeight: Theme.Size.minTouch)
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous)
                                    .strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows it above")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, Theme.Spacing.xl)
        .accessibilityElement(children: .contain)
    }

    /// The insights and moments the answer names, titled as on the screen.
    private var links: [(title: String, anchor: String)] {
        message.evidence.compactMap { id in
            if let insight = report.insights.first(where: { $0.id == id }) {
                return (insight.title, CoachingAnchor.insight(id))
            }
            if let moment = report.moment(id) { return (moment.title, CoachingAnchor.moment(id)) }
            return nil
        }
    }
}

#Preview {
    let conversation = CoachConversation()
    let report = Coach.report(for: .sample)
    ScrollView {
        CoachChatCard(report: report, conversation: conversation, stats: .sample, synthetic: true, reveal: { _ in })
            .padding(Theme.Spacing.l)
            .onAppear { conversation.ask("Which moment should I review?", report: report) }
    }
    .background(Theme.Colors.background)
}
