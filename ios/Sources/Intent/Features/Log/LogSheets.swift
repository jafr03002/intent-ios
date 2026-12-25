import IntentCore
import IntentDesign
import SwiftUI

// The logger's sheets and empty states: components/workout/ConfirmSheet.tsx,
// components/calibration/CalibrationFinishSheet.tsx and log.tsx's LogEmptyState.
// Native bottom sheets in Sessions chrome (bg-card, 30pt top radius, grabber).

extension View {
    func logSheetChrome(height: CGFloat) -> some View {
        sheetHeight(height)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(IntentRadius.hero)
            .presentationBackground(Color.intent.card)
            .preferredColorScheme(.dark)
    }
}

/// Two-button confirmation. Tapping outside (or dragging down) is the cancel button.
struct LogConfirmSheet: View {
    let title: String
    let message: String
    let cancelLabel: String
    let confirmLabel: String
    let destructive: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.intent(24, .light)).tracking(-0.24).foregroundStyle(Color.intent.foreground)
                Text(message).intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AdaptiveRow(spacing: 10) {
                Button(action: onCancel) {
                    Text(cancelLabel).font(.intent(14, .medium))
                        .frame(maxWidth: .infinity).pillLabel(minHeight: 48)
                        .foregroundStyle(Color.intent.foreground)
                        .background(Capsule().fill(Color.intent.secondary))
                }
                .buttonStyle(.plain)
                Button(action: onConfirm) {
                    Text(confirmLabel).font(.intent(14, .semibold))
                        .frame(maxWidth: .infinity).pillLabel(minHeight: 48)
                        .foregroundStyle(destructive ? Color.intent.destructiveForeground : Color.intent.primaryForeground)
                        .background(Capsule().fill(destructive ? Color.intent.destructive : Color.intent.primary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// "Nice work" + a free-form note when a session is finished, in every phase. The
/// Intent sun on top, a small cheering Genie beside the title; outside calibration
/// the session's new PRs are listed, one trophy row each. The note goes to
/// workout_logs.notes: in calibration, with the exercise notes, it's what the coach
/// reads at the review. Dragging the sheet down closes it without saving (the
/// session stays open); it can't be dragged away mid-save.
struct WorkoutFinishSheet: View {
    let saving: Bool
    let prs: [SessionPr]
    let footnote: String?
    let onFinish: (String?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var note = ""

    /// Fits the content: the base sheet, plus the PR block (capped - it scrolls
    /// past four rows), less the footnote line when there isn't one.
    static func height(prCount: Int, hasFootnote: Bool) -> CGFloat {
        let base: CGFloat = hasFootnote ? 520 : 500
        return prCount == 0 ? base : base + 16 + CGFloat(min(prCount, 4)) * prRowHeight
    }

    private static let prRowHeight: CGFloat = 48

    var body: some View {
        VStack(spacing: 0) {
            IntentSunMark(size: 40)
                .padding(.top, 28)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                GenieView(size: 22, mood: .cheer).accessibilityHidden(true)
                Text("Nice work").font(.intent(24, .light)).tracking(-0.24)
            }
            .padding(.top, 14)
            Text("Anything I should know about this session?")
                .intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                .multilineTextAlignment(.center).padding(.top, 6)
            if !prs.isEmpty {
                prList.padding(.top, 16)
            }
            LogNotesField(text: note,
                          placeholder: "The gym was busy, a machine was missing, it ran long...",
                          lines: 4...6) { note = InputRule.capUTF16($0, max: FieldLimits.maxWorkoutNote) }
                .padding(.top, 16)
            if let footnote {
                Text(footnote)
                    .font(.intent(11.5)).foregroundStyle(Color.intent.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
            Button {
                let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                onFinish(trimmed.isEmpty ? nil : trimmed)
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(.black) }
                    Text("Save and finish").font(.intent(14, .semibold))
                }
                .frame(maxWidth: .infinity).pillLabel(minHeight: 48)
                .foregroundStyle(Color.intent.primaryForeground)
                .background(Capsule().fill(Color.intent.primary.opacity(saving ? 0.6 : 1)))
            }
            .buttonStyle(.plain)
            .disabled(saving)
            .padding(.top, 16)
            Button { onFinish(nil) } label: {
                Text("Nothing to add").font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                    .frame(maxWidth: .infinity).frame(minHeight: 40)
                    .touchTarget(visible: 44, vertical: 40)
            }
            .buttonStyle(.plain)
            .disabled(saving)
            .padding(.top, 8)
        }
        .foregroundStyle(Color.intent.foreground)
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity, alignment: .top)
        .interactiveDismissDisabled(saving)
    }

    /// One row per new PR: teal trophy disc, exercise, the set in teal.
    private var prList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(prs.enumerated()), id: \.element.id) { index, pr in
                    HStack(spacing: 10) {
                        Image(systemName: "trophy")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color.intent.sessionsCyan)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.intent.sessionsCyan.opacity(0.12)))
                        AdaptiveRow(spacing: 0) {
                            Text(pr.name).font(.intent(13.5)).foregroundStyle(Color.intent.foreground).oneLine()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(pr.detail).font(.intent(13.5, .medium)).monospacedDigit()
                                .foregroundStyle(Color.intent.sessionsCyan).oneLine().hugsText()
                                .padding(.leading, typeSize.isAccessibilitySize ? 0 : 8)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(minHeight: Self.prRowHeight)
                    .overlay(alignment: .top) { if index > 0 { IntentDivider() } }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("New personal record: \(pr.name), \(pr.detail)")
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // At the accessibility sizes the rows grow, and the sheet itself scrolls instead.
        .frame(height: typeSize.isAccessibilitySize ? nil : CGFloat(min(prs.count, 4)) * Self.prRowHeight)
        .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
        .background(Color.intent.secondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The page when there's nothing to log: no program yet, or no session open.
struct LogEmptyState: View {
    let title: String
    let message: String
    let cta: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "dumbbell")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.intent.card))
                .padding(.bottom, 20)
            Text(title).font(.intent(28, .light)).tracking(-0.56).foregroundStyle(Color.intent.foreground)
                .multilineTextAlignment(.center)
            Text(message).intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.top, 10)
                .padding(.bottom, 28)
            Button(action: action) {
                Text(cta).intentText(.button)
                    .padding(.horizontal, 32)
                    .pillLabel(minHeight: IntentMetrics.controlHeight)
                    .foregroundStyle(Color.intent.primaryForeground)
                    .background(Capsule().fill(Color.intent.primary))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}

/// Stand-in for the web's /exercises/how-to page (not ported yet): the exercise
/// name and the program's cue.
struct LogHowToSheet: View {
    let name: String
    let muscle: String
    let cue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(muscle).intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
            Text(name).font(.intent(24, .light)).foregroundStyle(Color.intent.foreground)
            Text(cue ?? "A step-by-step guide for this exercise is coming soon.")
                .intentText(.body).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct LogHowToItem: Identifiable {
    let name: String
    let muscle: String
    let cue: String?
    var id: String { name }
}
