import IntentDesign
import SwiftUI

// The exercise how-to page (FEAT-2): muscles worked, a video slot, setup and the
// steps to perform it, plus the program's own cue. Opens as a sheet from the
// workout logger's help button and from the program's exercise list.
//
// Content lives in `ExerciseGuides.all`, keyed by exercise name. It starts empty:
// Jakob writes the text and records the videos. A missing part shows a quiet
// placeholder while `showEmptySlots` is on; switch it off before launch (App
// Store guideline 2.1 - no placeholder content) and empty parts simply hide.

/// What the how-to page knows about one exercise.
struct ExerciseGuide {
    /// Where the person sets up before the first rep (bench height, grip, stance).
    var setup: [String] = []
    /// How to perform one rep, in order.
    var steps: [String] = []
    /// A hosted video of the movement.
    var videoURL: URL? = nil
}

enum ExerciseGuides {
    /// Shows a placeholder for each missing part. Off at launch.
    static let showEmptySlots = true

    /// Written content, keyed by lowercased exercise name (as `ai-skills/i-exercise-arsenal.md` names it).
    /// Example of a filled entry:
    ///   "barbell back squat": ExerciseGuide(setup: ["Bar on your upper back", ...], steps: ["Brace", ...]),
    static let all: [String: ExerciseGuide] = [:]

    static func guide(for name: String) -> ExerciseGuide {
        all[name.lowercased()] ?? ExerciseGuide()
    }

    /// "Chest, Triceps" / "Quads & Glutes" → ["Chest", "Triceps"] / ["Quads", "Glutes"].
    static func muscles(_ muscle: String) -> [String] {
        muscle
            .replacingOccurrences(of: "&", with: ",")
            .replacingOccurrences(of: " and ", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// Which exercise the sheet is showing.
struct ExerciseHowToItem: Identifiable {
    let name: String
    let muscle: String
    let cue: String?
    var id: String { name }
}

struct ExerciseHowToSheet: View {
    let item: ExerciseHowToItem
    /// Debug screenshots pass a filled guide; the app reads `ExerciseGuides`.
    var guideOverride: ExerciseGuide? = nil
    private var guide: ExerciseGuide { guideOverride ?? ExerciseGuides.guide(for: item.name) }
    private var showEmpty: Bool { ExerciseGuides.showEmptySlots }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if guide.videoURL != nil || showEmpty { video }
                musclesSection
                if let cue = item.cue, !cue.isEmpty { cueSection(cue) }
                if !guide.setup.isEmpty || showEmpty {
                    listSection("Setup", items: guide.setup, numbered: false,
                                empty: "How to set up for this exercise.")
                }
                if !guide.steps.isEmpty || showEmpty {
                    listSection("How to do it", items: guide.steps, numbered: true,
                                empty: "Each step of one rep, in order.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(IntentRadius.hero)
        .presentationBackground(Color.intent.card)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.muscle).intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
            Text(item.name).font(.intent(28, .light)).tracking(-0.56).foregroundStyle(Color.intent.foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // A 16:9 slot. With a URL it becomes a link that opens the video; without one
    // it's an empty frame so the layout doesn't jump when videos arrive.
    @ViewBuilder private var video: some View {
        let frame = RoundedRectangle(cornerRadius: IntentRadius.xl, style: .continuous)
        let slot = ZStack {
            frame.fill(Color.black.opacity(0.35))
            VStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Color.intent.foreground.opacity(guide.videoURL == nil ? 0.35 : 0.9))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.intent.secondary))
                if guide.videoURL == nil {
                    Text("Video").intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(frame.strokeBorder(Color.intent.foreground.opacity(0.08), lineWidth: IntentMetrics.hairline))

        if let url = guide.videoURL {
            Link(destination: url) { slot }.accessibilityLabel("Play video of \(item.name)")
        } else {
            slot.accessibilityHidden(true)
        }
    }

    private var musclesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Muscles worked").intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
            HStack(alignment: .center, spacing: 16) {
                // Stand-in for a muscle map picture: the figure for strength work.
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Color.intent.foreground.opacity(0.8))
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(Color.intent.secondary))
                    .accessibilityHidden(true)
                FlowChips(labels: ExerciseGuides.muscles(item.muscle))
            }
        }
    }

    private func cueSection(_ cue: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Coach's cue").intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
            Text(cue).intentText(.body).foregroundStyle(Color.intent.foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func listSection(_ title: String, items: [String], numbered: Bool, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
            if items.isEmpty {
                Text(empty)
                    .intentText(.body)
                    .foregroundStyle(Color.intent.mutedForeground.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: IntentRadius.lg, style: .continuous)
                            .strokeBorder(Color.intent.foreground.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    )
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { i, line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(numbered ? "\(i + 1)" : "•")
                            .intentText(.body).foregroundStyle(Color.intent.mutedForeground)
                            .frame(width: 16, alignment: .leading)
                        Text(line).intentText(.body).foregroundStyle(Color.intent.foreground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// Small grey pills that wrap onto more lines when they don't fit.
private struct FlowChips: View {
    let labels: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .font(.intent(13, .regular))
                    .foregroundStyle(Color.intent.foreground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.intent.secondary))
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                let y = rows[rows.count - 1].y + rows[rows.count - 1].height + spacing
                rows.append(Row(y: y))
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// `-IntentScreen exercise-howto[-filled]`: the page full screen with sample
/// (invented) content, for the CI simulator.
struct ExerciseHowToDebug: View {
    let filled: Bool

    var body: some View {
        ExerciseHowToSheet(
            item: ExerciseHowToItem(name: "Barbell Back Squat", muscle: "Quads, Glutes & Hamstrings",
                                    cue: "Sit between your heels and drive the floor away."),
            guideOverride: filled
                ? ExerciseGuide(
                    setup: ["Bar on your upper back, just below the neck", "Feet shoulder-width, toes turned out slightly",
                            "Brace your core before you unrack"],
                    steps: ["Take a breath and hold it", "Bend hips and knees together, knees tracking over toes",
                            "Go down until your thighs are at least parallel", "Drive up through your whole foot, breathe out at the top"],
                    videoURL: URL(string: "https://example.com/squat"))
                : nil
        )
        .background(Color.intent.card.ignoresSafeArea())
    }
}
