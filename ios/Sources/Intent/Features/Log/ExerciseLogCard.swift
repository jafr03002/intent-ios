import IntentCore
import IntentDesign
import SwiftUI

// components/workout/ExerciseCard.tsx + SetRow.tsx: a lift's card in the logger -
// header, the "stat band" set rows (big light boxless inputs split by hairlines),
// last session's note and this session's note.

struct ExerciseLogCard: View {
    let ex: DraftExercise
    let exIdx: Int
    let weightUnit: String
    let showTargets: Bool
    /// Independent mode hides the "how to" help: the program is the user's own.
    let showHelp: Bool
    /// AI mode's forward-looking targets (not Independent, not calibration, not a first-timer).
    let showProgressionTargets: Bool
    let calibration: Bool
    let prevSets: [LoggedSet]?
    let prevNote: LastNote?
    /// Suggested warm-ups, shown above set 1; they're never logged.
    var warmUps: [WarmUpSet] = []
    var focus: FocusState<LogFieldID?>.Binding
    let onUpdateSet: (Int, SetField, Double) -> Void
    let onToggleSet: (Int) -> Void
    let onUpdateNotes: (String) -> Void
    let onToggleNotes: () -> Void
    let onHelp: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ForEach(Array(warmUps.enumerated()), id: \.offset) { i, warmUp in
                LogWarmUpRow(index: i + 1,
                             text: WarmUpSets.label(warmUp, unit: weightUnit, isUnilateral: ex.isUnilateral),
                             dashedTop: i > 0)
            }
            ForEach(Array(ex.sets.enumerated()), id: \.element.setNumber) { setIdx, set in
                Group {
                    if calibration {
                        LogCalibrationSetRow(set: set, guide: LogScreenRules.calibrationGuide(ex)) { onToggleSet(setIdx) }
                    } else {
                        LogSetRow(
                            set: set, exIdx: exIdx, setIdx: setIdx, isUnilateral: ex.isUnilateral, weightUnit: weightUnit,
                            prevStr: SessionLogs.formatPrevSet(prevSets?[logAt: setIdx], weightUnit: weightUnit,
                                                               isUnilateral: ex.isUnilateral),
                            target: showProgressionTargets
                                ? TrainingTargets.targetFromPreviousSet(prevSets?[logAt: setIdx], name: ex.name,
                                                                        targetReps: ex.targetReps, weightUnit: weightUnit)
                                : nil,
                            focus: focus,
                            onChange: { field, value in onUpdateSet(setIdx, field, value) }
                        )
                    }
                }
                .id("set-\(exIdx)-\(setIdx)")
            }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.intent.card)
        .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            AdaptiveRow(spacing: 10) {
                Text(LogScreenRules.exerciseMeta(ex, showTargets: showTargets, calibration: calibration))
                    .intentText(.caps)
                    .foregroundStyle(Color.intent.mutedForeground)
                    // Two lines on the smallest iPhone, where the sets and reps would be cut.
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showHelp {
                    Button(action: onHelp) {
                        HStack(spacing: 5) {
                            Image(systemName: "questionmark.circle").font(.system(size: 11, weight: .light))
                            Text("How to").font(.intent(11.5))
                        }
                        .foregroundStyle(Color.intent.mutedForeground)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Capsule().fill(Color.intent.secondary))
                        .touchTarget(visible: 44, vertical: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("How to perform \(ex.name)")
                    .hugsText()
                }
            }
            Text(ex.name)
                .font(.intent(22, .light))
                .tracking(-0.015 * 22)
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(Color.intent.foreground)
                .oneLine()
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let prevNote {
                (Text(LogScreenRules.lastNotePrefix(prevNote)).foregroundStyle(Color.intent.mutedForeground)
                 + Text(prevNote.text).foregroundStyle(Color.intent.mutedForeground))
                    .font(.intent(11.5))
                    .lineSpacing(1)
                    .padding(.bottom, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onToggleNotes) {
                HStack(spacing: 6) {
                    Image(systemName: "text.bubble").font(.system(size: 12, weight: .light))
                    Text(LogScreenRules.notesButtonTitle(notes: ex.notes, hasPrevNote: prevNote != nil))
                        .font(.intent(12.5))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .light))
                        .rotationEffect(.degrees(ex.showNotes ? 180 : 0))
                }
                .foregroundStyle(ex.notes.isEmpty && !ex.showNotes ? Color.intent.mutedForeground : Color.intent.foreground)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(Capsule().fill(Color.intent.secondary))
                .touchTarget(visible: 44, vertical: 34)
            }
            .buttonStyle(.plain)
            if ex.showNotes {
                LogNotesField(text: ex.notes, placeholder: LogScreenRules.notesPlaceholder(calibration: calibration),
                              onChange: onUpdateNotes)
                    .padding(.top, 10)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .overlay(alignment: .top) { IntentDivider() }
        .animation(.easeOut(duration: 0.18), value: ex.showNotes)
    }
}

/// The note textarea: `bg-secondary rounded-[20px]`, a hairline once focused.
/// It grows to several lines as text wraps, but Return closes the keyboard rather
/// than starting a new line. A vertical-axis TextField never calls `onSubmit`
/// (Return just inserts "\n"), so the typed newline is caught in `onChange`.
struct LogNotesField: View {
    let text: String
    let placeholder: String
    var lines: ClosedRange<Int> = 2...6
    let onChange: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            field
            IntentCharacterCount(draft, max: FieldLimits.maxWorkoutNote).padding(.trailing, 10)
        }
    }

    private var field: some View {
        TextField("", text: $draft, prompt: Text(placeholder).foregroundStyle(Color.intent.mutedForeground.opacity(0.6)),
                  axis: .vertical)
            .lineLimit(lines)
            .font(.intent(13.5))
            .foregroundStyle(Color.intent.foreground)
            .inputRule($draft, .text(max: FieldLimits.maxWorkoutNote))
            .focused($focused)
            .submitLabel(.done)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.intent.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(focused ? Color.intent.foreground.opacity(0.35) : .clear, lineWidth: 1))
            .onAppear { draft = text }
            .onChange(of: draft) { old, new in
                // Return typed: a newline appeared. Drop it and put the keyboard away.
                // Usually it's the only change; when Return also accepted an
                // autocorrection the edit is bigger, so the newlines are taken out
                // instead (a note that already had some keeps them).
                if focused, newlines(in: new) > newlines(in: old) {
                    focused = false
                    if new.count == old.count + 1 {
                        draft = old
                        return
                    }
                    if newlines(in: old) == 0 {
                        draft = new.split(whereSeparator: \.isNewline)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                        return
                    }
                }
                if new != text { onChange(new) }
            }
            .onChange(of: text) { _, new in if new != draft { draft = new } }
    }

    private func newlines(in s: String) -> Int {
        s.reduce(0) { $0 + ($1.isNewline ? 1 : 0) }
    }
}

// MARK: - Set rows

/// A suggested warm-up above the working sets: a slim muted row, about a third of a
/// set row's height, with nothing to tick or type - it's a hint, not a logged set.
struct LogWarmUpRow: View {
    let index: Int
    let text: String
    /// Rows after the first are split by a dashed hairline, so they read as secondary.
    let dashedTop: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        AdaptiveRow(spacing: large ? 2 : 0) {
            Text("Warm-up \(index)")
                .font(.intent(10)).tracking(1).textCase(.uppercase)
                .oneLine()
                .frame(minWidth: 72, alignment: .leading)
            Text(text)
                .font(.intent(12).monospacedDigit())
                .oneLine()
                .padding(.leading, large ? 0 : 14)
                .frame(maxWidth: .infinity, maxHeight: large ? nil : .infinity, alignment: .leading)
                .overlay(alignment: .leading) { if !large { IntentDivider(.vertical) } }
        }
        .foregroundStyle(Color.intent.mutedForeground)
        .padding(.vertical, large ? 10 : 0)
        .frame(height: large ? nil : 32)
        .padding(.horizontal, 20)
        .overlay(alignment: .top) {
            if dashedTop {
                Line()
                    .stroke(Color.intent.border, style: StrokeStyle(lineWidth: IntentMetrics.hairline, dash: [3, 3]))
                    .frame(height: IntentMetrics.hairline)
            } else {
                IntentDivider()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Suggested warm-up \(index): \(text)")
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return p
        }
    }
}

/// The faint cyan wash from the left on a logged (or PR) set, and its rail.
private struct LoggedRowBackground: View {
    let completed: Bool
    let isPr: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if isPr || completed {
                LinearGradient(
                    stops: [.init(color: Color.intent.sessionsCyan.opacity(isPr ? 0.06 : 0.045), location: 0),
                            .init(color: .clear, location: isPr ? 0.7 : 0.55)],
                    startPoint: .leading, endPoint: .trailing)
            }
            // The logged-set rail: consecutive logged rows join into one line.
            Rectangle()
                .fill(Color.intent.sessionsCyan)
                .frame(width: 2)
                .padding(.top, -1)
                .scaleEffect(x: 1, y: completed ? 1 : 0, anchor: .top)
                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.45), value: completed)
        }
        .animation(.easeOut(duration: 0.3), value: completed)
        .allowsHitTesting(false)
    }
}

/// The 52pt leading column: the set number over a caps "Set".
private struct SetNumberColumn: View {
    let number: Int
    let completed: Bool
    var isPr = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text("\(number)")
                    .font(.intent(24, .light).monospacedDigit())
                    .foregroundStyle(completed ? Color.intent.foreground : Color.intent.mutedForeground)
                if isPr {
                    Image(systemName: "trophy")
                        .font(.system(size: 11, weight: .light))
                        .foregroundStyle(Color.intent.sessionsCyan)
                        .accessibilityLabel("personal record")
                        .transition(.scale)
                }
            }
            Text("Set").font(.intent(10)).tracking(1).textCase(.uppercase)
                .foregroundStyle(Color.intent.mutedForeground)
        }
        .frame(minWidth: 52, alignment: .leading)
        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: isPr)
    }
}

/// One set's stat band. Sets save implicitly as you type; no confirm step.
struct LogSetRow: View {
    let set: DraftSet
    let exIdx: Int
    let setIdx: Int
    let isUnilateral: Bool
    let weightUnit: String
    /// "Last time: 80 kg × 8"; nil hides it.
    let prevStr: String?
    /// AI mode's target; replaces the "last time" line when present.
    let target: SetTarget?
    var focus: FocusState<LogFieldID?>.Binding
    let onChange: (SetField, Double) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Three number columns don't fit once the digits outgrow them: one per line then.
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 0))
            layout {
                SetNumberColumn(number: set.setNumber, completed: set.completed, isPr: set.isNewPr)
                cell(weightUnit, field: .weight, value: set.weight, decimal: true)
                if isUnilateral {
                    cell("Reps L", field: .repsLeft, value: Double(set.repsLeft))
                    cell("Reps R", field: .repsRight, value: Double(set.repsRight))
                } else {
                    cell("Reps", field: .reps, value: Double(set.reps))
                }
            }
            hint
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(LoggedRowBackground(completed: set.completed, isPr: set.isNewPr))
        .overlay(alignment: .top) { IntentDivider() }
    }

    private func cell(_ label: String, field: SetField, value: Double, decimal: Bool = false) -> some View {
        let id = LogFieldID(exIdx: exIdx, setIdx: setIdx, field: field)
        return VStack(alignment: .leading, spacing: 1) {
            LogNumberField(value: value, decimal: decimal, id: id, focus: focus,
                           accessibilityLabel: accessibilityLabel(field)) { onChange(field, $0) }
            Text(label).font(.intent(10)).tracking(1).textCase(.uppercase)
                .foregroundStyle(Color.intent.mutedForeground)
                .oneLine()
        }
        .padding(.leading, stacked ? 0 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { if !stacked { IntentDivider(.vertical) } }
    }

    private var stacked: Bool { typeSize >= .xxxLarge }

    private func accessibilityLabel(_ field: SetField) -> String {
        switch field {
        case .weight: "Set \(set.setNumber) weight"
        case .reps: "Set \(set.setNumber) reps"
        case .repsLeft: "Set \(set.setNumber) reps, left"
        case .repsRight: "Set \(set.setNumber) reps, right"
        }
    }

    @ViewBuilder private var hint: some View {
        if let target {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(ProgressFlowRow(spacing: 10, lineSpacing: 6))
                : AnyLayout(HStackLayout(spacing: 6))
            layout {
                Text("Target").font(.intent(10.5)).tracking(0.84).textCase(.uppercase)
                    .foregroundStyle(Color.intent.mutedForeground)
                Text(LogScreenRules.targetText(target, weightUnit: weightUnit, isUnilateral: isUnilateral))
                    .font(.intent(10.5, .medium).monospacedDigit()).tracking(0.2)
                    .foregroundStyle(Color.intent.foreground)
                if set.isNewPr {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy").font(.system(size: 10, weight: .light))
                        Text("PR").font(.intent(10.5, .medium))
                    }
                    .foregroundStyle(Color.intent.sessionsCyan)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.intent.sessionsCyan.opacity(0.1)))
                } else {
                    Text(target.delta).font(.intent(10.5, .medium))
                        .foregroundStyle(Color.intent.foreground)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.intent.secondary))
                }
            }
            .oneLine()
            .padding(.top, 8)
            .accessibilityHint(prevStr.map { "Last time: \($0)" } ?? "")
        } else if let prevStr {
            (Text("LAST TIME  ").font(.intent(10.5)).tracking(0.84).foregroundStyle(Color.intent.mutedForeground)
             + Text(prevStr).font(.intent(10.5, .medium)).tracking(0.2).foregroundStyle(Color.intent.foreground))
                .oneLine()
                .padding(.top, 8)
        }
    }
}

/// A boxless number input: big light digits, a dim dash when empty, an underline
/// while focused. Keeps its own text so "82." survives typing; the model's value
/// wins whenever the two disagree (e.g. a clamp).
struct LogNumberField: View {
    let value: Double
    let decimal: Bool
    let id: LogFieldID
    var focus: FocusState<LogFieldID?>.Binding
    let accessibilityLabel: String
    let onChange: (Double) -> Void
    @State private var text = ""

    private func parse(_ s: String) -> Double {
        // `parseFloat(...) || 0` / `parseInt(...) || 0`; accept a decimal comma too.
        let normalized = s.replacingOccurrences(of: ",", with: ".")
        return decimal ? SetEditing.parseWeightInput(normalized) : SetEditing.parseRepsInput(normalized)
    }

    var body: some View {
        let focused = focus.wrappedValue == id
        TextField("", text: $text, prompt: Text("–").foregroundStyle(Color.intent.mutedForeground.opacity(0.4)))
            .font(.intent(26, .light).monospacedDigit())
            .tracking(-0.52)
            // "102.5" is a hair wider than its column on the smallest iPhone.
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.intent.foreground)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .focused(focus, equals: id)
            .padding(.bottom, 1)
            .overlay(alignment: .bottom) {
                Rectangle().fill(focused ? Color.intent.foreground.opacity(0.5) : .clear).frame(height: 1)
            }
            .accessibilityLabel(accessibilityLabel)
            // Load: digits and one point, 4 digits (2000 kg). Reps: 2 digits (99).
            .inputRule($text, decimal ? FieldLimits.loggedSetWeightRule : FieldLimits.loggedSetRepsRule)
            .onAppear { text = LogScreenRules.inputText(value) }
            .onChange(of: text) { _, new in
                let parsed = parse(new)
                if parsed != value { onChange(parsed) }
            }
            .onChange(of: value) { _, new in
                if parse(text) != new { text = LogScreenRules.inputText(new) }
            }
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// A calibration set: no numbers that week, just a tick. Same row, rail and number
/// as LogSetRow; the prescribed reps stay as a guide.
struct LogCalibrationSetRow: View {
    let set: DraftSet
    let guide: String
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SetNumberColumn(number: set.setNumber, completed: set.completed)
            (Text("GUIDE  ").font(.intent(10.5)).tracking(0.84).foregroundStyle(Color.intent.mutedForeground)
             + Text(guide).font(.intent(10.5, .medium)).tracking(0.2).foregroundStyle(Color.intent.foreground))
                .oneLine()
                .padding(.leading, 14)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .overlay(alignment: .leading) { IntentDivider(.vertical) }
            Button(action: onToggle) {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(set.completed ? Color.black : Color.clear)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(set.completed ? Color.white : Color.clear))
                    .overlay(Circle().strokeBorder(set.completed ? Color.white : Color.intent.mutedForeground.opacity(0.5),
                                                   lineWidth: 1.5))
                    .touchTarget(visible: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(set.setNumber) \(set.completed ? "done" : "not done")")
            .accessibilityAddTraits(set.completed ? .isSelected : [])
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(LoggedRowBackground(completed: set.completed, isPr: false))
        .overlay(alignment: .top) { IntentDivider() }
    }
}
