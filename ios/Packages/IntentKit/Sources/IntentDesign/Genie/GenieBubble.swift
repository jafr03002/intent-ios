#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// Genie speaking: the mascot beside a Sessions speech bubble (`bg-card`, thin
/// Inter), with an optional single action.
///
/// The bubble springs in from Genie's side and the text is "said" a few letters
/// at a time (layout is reserved up front, so nothing reflows while it types).
/// Tapping the bubble finishes the sentence. VoiceOver always reads the whole
/// text. Reduce Motion shows everything at once.
public struct GenieBubble: View {
    private let text: String
    private let mood: GenieMood
    private let genieSize: CGFloat
    private let actionTitle: String?
    private let action: (() -> Void)?
    private let onGenieTap: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var revealed = 0

    /// - Parameters:
    ///   - text: what the coach says.
    ///   - mood: Genie's expression while saying it.
    ///   - genieSize: Genie's width.
    ///   - actionTitle: the label of the one optional button under the text.
    ///   - action: runs when that button is tapped.
    ///   - onGenieTap: runs when Genie himself is tapped (he waves either way).
    public init(
        _ text: String,
        mood: GenieMood = .idle,
        genieSize: CGFloat = 44,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        onGenieTap: (() -> Void)? = nil
    ) {
        self.text = text
        self.mood = mood
        self.genieSize = genieSize
        self.actionTitle = actionTitle
        self.action = action
        self.onGenieTap = onGenieTap
    }

    private var isDone: Bool { revealed >= text.count }

    public var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            GenieView(size: genieSize, mood: mood, onTap: onGenieTap)
                .padding(.bottom, 4)

            bubble
                .scaleEffect(appeared || reduceMotion ? 1 : 0.86, anchor: .bottomLeading)
                .offset(y: appeared || reduceMotion ? 0 : 8)
                .opacity(appeared ? 1 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: text) { await speak() }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(spokenText)
                .intentText(.body)
                .foregroundStyle(Color.intent.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(text)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .intentText(.button)
                        .lineLimit(1)
                        .foregroundStyle(Color.intent.primaryForeground)
                        .padding(.horizontal, 18)
                        .frame(height: 36)
                        .background(Capsule().fill(Color.intent.primary))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .opacity(isDone ? 1 : 0)
                .allowsHitTesting(isDone)
                .accessibilityHidden(!isDone)
            }
        }
        .padding(.horizontal, IntentSpacing.rowInset - 2)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            // The corner nearest Genie is tucked in, like a speech tail.
            UnevenRoundedRectangle(
                topLeadingRadius: IntentRadius.notice,
                bottomLeadingRadius: 6,
                bottomTrailingRadius: IntentRadius.notice,
                topTrailingRadius: IntentRadius.notice,
                style: .continuous
            )
            .fill(Color.intent.card)
        )
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .contain)
    }

    /// The full text with the unsaid tail drawn clear, so wrapping never changes.
    private var spokenText: AttributedString {
        var attributed = AttributedString(text)
        let count = attributed.characters.count
        let shown = min(max(revealed, 0), count)
        if shown < count {
            let cut = attributed.characters.index(attributed.startIndex, offsetBy: shown)
            attributed[cut..<attributed.endIndex].foregroundColor = Color.clear
        }
        return attributed
    }

    private func finish() {
        guard !isDone else { return }
        withAnimation(.easeOut(duration: 0.2)) { revealed = text.count }
    }

    private func speak() async {
        if reduceMotion {
            appeared = true
            revealed = text.count
            return
        }
        revealed = 0
        if !appeared {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { appeared = true }
            try? await Task.sleep(for: .milliseconds(220))
        }
        let characters = Array(text)
        // Every letter but the last; the last one lands with the action button's fade.
        for (index, character) in characters.enumerated().dropLast() {
            if Task.isCancelled || isDone { return }
            revealed = index + 1
            // A beat after punctuation, like someone talking.
            let pause: Int = switch character {
            case ".", "!", "?": 260
            case ",", ";", ":", "\u{2014}": 140
            default: 24
            }
            try? await Task.sleep(for: .milliseconds(pause))
        }
        withAnimation(.easeOut(duration: 0.25)) { revealed = text.count }
    }
}

#Preview("Genie bubble") {
    VStack(spacing: 28) {
        GenieBubble("Hey, I'm Genie. I'll build your program and adjust it every week as you train.")
        GenieBubble(
            "Your first week is calibration. Log what you lift and I'll learn your starting point.",
            mood: .cheer,
            actionTitle: "Let's go",
            action: {}
        )
        GenieBubble("Rest day. Recovery is training too.", mood: .sleep, genieSize: 32)
    }
    .padding(IntentSpacing.gutter)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.intent.background)
}
#endif
