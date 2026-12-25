import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

// The check-in form kit (lib/sessionsForm.ts), shared by the weekly check-in and
// the first check-in.

struct CheckinCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.intent.card))
                .touchTarget(visible: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close check-in")
    }
}

/// The check-in couldn't open: what happened, "Try again", and the way out.
struct CheckinLoadFailure: View {
    let failure: IntentFailure
    let close: () -> Void
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CheckinCloseButton(action: close)
                Spacer()
            }
            .padding(.top, 16)
            ScrollView {
                LoadFailureView(failure: failure, retry: retry)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, IntentSpacing.gutter)
        .reloadsWhenBackOnline(retry)
    }
}

extension IntentFailure {
    /// Under the send button: what went wrong, and that the answers are safe.
    var checkinLine: String {
        switch kind {
        case .offline: "You're offline. Your answers are saved on this phone, so you can send them when you have a connection."
        case .slow: "I didn't get an answer in time. Your answers are saved on this phone. Try again in a moment."
        case .server: "Something went wrong on my side. Your answers are saved on this phone. Try again in a moment."
        case .signedOut: "You've been signed out. Your answers are saved on this phone, and they'll be here when you sign in again."
        case .limit: serverMessage ?? "Try again later. Your answers are saved on this phone."
        }
    }
}

/// A question screen: thin title, optional muted hint, then the input.
struct CheckinQuestion<Content: View>: View {
    let title: String
    let hint: String?
    let content: Content

    init(_ title: String, hint: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.hint = hint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .intentText(.screenTitle)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            if let hint {
                Text(hint)
                    .intentText(.lede)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            content.padding(.top, 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Five circles, each carrying its own meaning - filled white once picked.
struct CheckinScale: View {
    @Binding var value: Int
    let labels: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Five labels side by side stop fitting at the accessibility sizes: a list then.
        let large = typeSize.isAccessibilitySize
        let options = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        let option = large ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        options {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                let n = i + 1
                let selected = value == n
                Button { value = n } label: {
                    option {
                        Circle()
                            .fill(selected ? Color.white : Color.intent.card)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: large ? 48 : 60)
                            .overlay {
                                Text("\(n)")
                                    .font(.intent(24, .light))
                                    .gridTextSize()
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? Color.black : Color.intent.mutedForeground)
                            }
                        Text(label)
                            .font(.intent(11))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(selected ? Color.intent.foreground : Color.intent.mutedForeground)
                    }
                    .frame(maxWidth: .infinity, alignment: large ? .leading : .center)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(n) - \(label)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: value)
    }
}

/// `optionCardClass`: grey at rest, white with black text once picked.
struct CheckinChoiceCard: View {
    let title: String
    let isSelected: Bool
    let font: Font
    let centered: Bool
    let horizontalPadding: CGFloat
    let action: () -> Void

    init(_ title: String, isSelected: Bool, font: Font, centered: Bool = false,
         horizontalPadding: CGFloat = IntentSpacing.rowInset, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.font = font
        self.centered = centered
        self.horizontalPadding = horizontalPadding
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(font)
                .multilineTextAlignment(centered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, IntentSpacing.optionVertical)
                .foregroundStyle(isSelected ? Color.black : Color.intent.foreground)
                .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                    .fill(isSelected ? Color.white : Color.intent.card))
                .contentShape(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The free-text answer: a four-line `rounded-3xl bg-card` box.
struct CheckinTextArea: View {
    @Binding var text: String
    let placeholder: String
    /// The first check-in follows onboarding's fields: a cyan ring and caret while
    /// typing (the coach listening). The weekly check-in keeps its white ring.
    var cyanFocus = false
    var lines = 4
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField("", text: $text,
                      prompt: Text(placeholder).foregroundStyle(Color.intent.mutedForeground.opacity(0.6)),
                      axis: .vertical)
                .font(.intent(16))
                .lineLimit(lines, reservesSpace: true)
                .inputRule($text, .text(max: FieldLimits.maxCheckinText))
                .focused($focused)
                .tint(cyanFocus ? Color.intent.sessionsCyan : Color.intent.foreground)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
                .overlay {
                    RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                        .strokeBorder(ringColor, lineWidth: cyanFocus ? 1.5 : 1)
                }
            IntentCharacterCount(text, max: FieldLimits.maxCheckinText).padding(.trailing, 12)
        }
    }

    private var ringColor: Color {
        guard focused else { return .clear }
        return cyanFocus ? Color.intent.sessionsCyan.opacity(0.75) : Color.intent.foreground.opacity(0.4)
    }
}

/// Yes / No side by side: two centred choice cards.
struct CheckinYesNo: View {
    @Binding var value: Bool?

    var body: some View {
        HStack(spacing: IntentSpacing.stack) {
            ForEach([true, false], id: \.self) { option in
                CheckinChoiceCard(option ? "Yes" : "No", isSelected: value == option,
                                  font: .intent(15, .medium), centered: true, horizontalPadding: 8) {
                    withAnimation(.easeOut(duration: 0.2)) { value = option }
                }
            }
        }
    }
}

/// A stepped slider in onboarding's day-slider look: 4pt `accent` track, 28pt
/// white thumb, snapping to `step`.
struct CheckinStepSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let label: String

    var body: some View {
        GeometryReader { geo in
            let thumb: CGFloat = 28
            let span = CGFloat(max(range.upperBound - range.lowerBound, 1))
            let fraction = CGFloat(value - range.lowerBound) / span
            ZStack(alignment: .leading) {
                Capsule().fill(Color.intent.accent).frame(height: 4)
                Circle().fill(Color.white).frame(width: thumb, height: thumb)
                    .offset(x: fraction * (geo.size.width - thumb))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = min(max((g.location.x - thumb / 2) / (geo.size.width - thumb), 0), 1)
                let raw = Double(range.lowerBound) + Double(f * span)
                let snapped = Int((raw / Double(step)).rounded()) * step
                let next = min(max(snapped, range.lowerBound), range.upperBound)
                if next != value { value = next }
            })
        }
        // 44pt to touch, in the 28pt the thumb takes.
        .frame(height: 44).padding(.vertical, -8)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
    }
}
