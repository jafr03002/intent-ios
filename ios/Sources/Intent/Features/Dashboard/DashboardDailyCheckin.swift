import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// "Daily tracking": today's weight and steps, each a label with a short hairline
/// under the number on the right. No card and no Save button: a field saves on its
/// own when it loses focus (or on return), and the screen shows a small
/// "✓ Weight saved" pill at the top (`onSaved`). With Apple Health connected the
/// steps row is left out, since steps come from Health. Calories live on the
/// Nutrition page.
struct DashboardDailyCheckin: View {
    let model: DashboardModel
    let client: IntentAPIClient
    /// Shows the confirmation pill at the top of the screen.
    var onSaved: (String) -> Void = { _ in }

    /// Set once Apple Health supplies steps. Nothing writes it yet: the HealthKit
    /// import is a separate piece of work.
    @AppStorage("appleHealthConnected") private var healthConnected = false

    private enum Field: Hashable { case weight, steps }

    @State private var weight = ""
    @State private var steps = ""
    /// What the server has, so leaving a field unchanged doesn't save again.
    @State private var savedWeight = ""
    @State private var savedSteps = ""
    @State private var saveFailed = false
    @State private var prefilled = false
    @FocusState private var focus: Field?

    private var todayEntry: IntentSchemas.DailyLogWeekEntry? { model.todayEntry }
    /// No program yet: daily targets don't exist, so tracking is locked.
    private var locked: Bool { model.program == nil }
    private var weightUnit: String { model.profile?.weightUnit ?? "kg" }

    private var weightError: String? { FieldLimits.rangeError(weight, FieldLimits.weight) }
    private var stepsError: String? { healthConnected ? nil : FieldLimits.rangeError(steps, FieldLimits.steps) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Daily tracking")
                .intentText(.sectionTitle)
                .foregroundStyle(Color.intent.foreground)
                .padding(.bottom, 4)

            if locked {
                Text("Once your program's built, your daily tracking lives here.")
                    .intentText(.caption)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .padding(.vertical, 6)
            }

            VStack(spacing: 0) {
                row("Weight:", field: .weight, text: $weight, placeholder: "0.0",
                    decimal: true, unit: weightUnit, error: weightError != nil)
                if !healthConnected {
                    row("Steps:", field: .steps, text: $steps, placeholder: "0",
                        decimal: false, unit: nil, error: stepsError != nil)
                }
            }
            .opacity(locked ? 0.5 : 1)

            if let error = weightError ?? stepsError {
                message(error)
            }
            if saveFailed {
                message("Couldn't save. Please try again.")
            }
        }
        .onAppear(perform: prefill)
        .onChange(of: model.week) { _, _ in prefill() }
        .onChange(of: focus) { old, _ in
            if let old { Task { await save(old) } }
        }
        // The number pads have no return key: Done is how a field is left (as is
        // scrolling the page), and leaving it saves.
        .toolbar {
            if focus != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                        .font(.intent(15, .medium))
                }
            }
        }
    }

    private func row(_ label: String, field: Field, text: Binding<String>, placeholder: String,
                     decimal: Bool, unit: String?, error: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.intent(16))
                .foregroundStyle(Color.intent.foreground)
            Spacer(minLength: 12)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("", text: text, prompt: Text(placeholder).foregroundColor(Color.intent.mutedForeground.opacity(0.5)))
                    .keyboardType(decimal ? .decimalPad : .numberPad)
                    .font(.intent(22, .light))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(Color.intent.foreground)
                    .focused($focus, equals: field)
                    .submitLabel(.done)
                    .onSubmit { focus = nil }
                    .disabled(locked)
                    // A Swedish decimal pad types "82,5"; the API wants 82.5.
                    .onChange(of: text.wrappedValue) { _, v in
                        if decimal, v.contains(",") { text.wrappedValue = v.replacingOccurrences(of: ",", with: ".") }
                    }
                if let unit {
                    Text(unit).font(.intent(13)).foregroundStyle(Color.intent.mutedForeground).fixedSize()
                }
            }
            .padding(.bottom, 6)
            .frame(width: 120)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(error ? Color.intent.destructive
                          : focus == field ? Color.intent.foreground : Color.intent.border)
                    .frame(height: 1)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture { if !locked { focus = field } }
        .accessibilityElement(children: .combine)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.intent(12, .medium))
            .foregroundStyle(Color.intent.destructive)
            .padding(.top, 6)
    }

    // Only on load, so a background refresh doesn't clobber what's being typed.
    private func prefill() {
        guard !prefilled, let e = todayEntry else { return }
        prefilled = true
        weight = e.weight.map(DashboardFormat.js) ?? ""
        steps = e.steps.map(String.init) ?? ""
        savedWeight = weight
        savedSteps = steps
    }

    /// Saves the one field that was just left, if it changed and is valid. The
    /// upsert keeps fields that aren't sent, so the other field is untouched.
    private func save(_ field: Field) async {
        guard !locked else { return }
        let raw = (field == .weight ? weight : steps).trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, raw != (field == .weight ? savedWeight : savedSteps) else { return }
        guard (field == .weight ? weightError : stepsError) == nil else { return }

        var input = IntentSchemas.DailyCheckinInput(date: model.today)
        switch field {
        case .weight:
            guard let w = Double(raw), w.isFinite else { return }
            input.weight = w
        case .steps:
            guard let s = Int(raw) else { return }
            input.steps = s
        }

        saveFailed = false
        do {
            _ = try await client.api.submitDailyCheckin(body: .json(input)).ok.body.json
        } catch {
            saveFailed = true
            return
        }
        if field == .weight { savedWeight = raw } else { savedSteps = raw }
        onSaved(field == .weight ? "Weight saved" : "Steps saved")

        // Mirror the upsert locally (the mock backend is stateless), then refresh
        // what the save feeds.
        var week = model.week ?? IntentSchemas.DailyLogsWeekResult(days: [])
        var entry = model.todayEntry ?? IntentSchemas.DailyLogWeekEntry(date: model.today)
        if let v = input.weight { entry.weight = v; entry.weightUnit = weightUnit }
        if let v = input.steps { entry.steps = v }
        if let i = week.days.firstIndex(where: { $0.date == model.today }) { week.days[i] = entry } else { week.days.append(entry) }
        model.week = week
        await model.reloadGoalAndProfile(client)
    }
}

/// The small confirmation pill that slides in at the top of Home after a save.
struct DashboardSavedPill: View {
    let text: String?

    var body: some View {
        VStack {
            if let text {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                    Text(text).font(.intent(13))
                }
                .foregroundStyle(Color.intent.foreground)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.intent.border, lineWidth: 1))
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(text)
            }
        }
        .animation(.easeOut(duration: 0.25), value: text)
        .allowsHitTesting(false)
    }
}
