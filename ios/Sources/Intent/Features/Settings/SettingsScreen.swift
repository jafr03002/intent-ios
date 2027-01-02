import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI
import UIKit

/// Debug states CI screenshots (see DebugScreen).
enum SettingsDebug {
    case none
    /// Scrolled to the calendar colours.
    case colors
    /// Scrolled to the bottom (subscription + account).
    case bottom
    /// The delete-account confirm open, scrolled to it.
    case deleteConfirm
    /// Scrolled to Privacy & data (LEGAL-1a/1b).
    case privacy
    /// The mode-switch confirm open.
    case modeConfirm
    /// Scrolled to Notifications (FEAT-4).
    case notifications
}

/// The "You" tab (port of pages/settings.tsx): Profile, Training mode, Calendar
/// colours, Subscription and Account as iOS inset grouped lists, with boxless
/// right-aligned inputs and confirms that open inside the group. Guided tours skipped.
struct SettingsScreen: View {
    @Environment(AppServices.self) private var services
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    @Environment(DashboardTourController.self) private var tour: DashboardTourController?
    @State private var data = SettingsData()

    @State private var name = ""
    @State private var weight = ""
    @State private var weightUnit = "kg"
    @State private var age = ""
    @State private var filled = false
    @State private var saved = false
    @State private var isSaving = false

    @State private var showModeConfirm = false
    @State private var pendingMode: String?
    @State private var isSwitchingMode = false

    @State private var colorMap: [String: String] = [:]
    @State private var colorWrites: [String: Task<Void, Never>] = [:]

    @State private var showDeleteConfirm = false
    @State private var showPaywall = false
    @State private var isDeleting = false
    @State private var isOpeningPortal = false
    @State private var alert: SettingsAlert?
    @State private var isExporting = false
    @State private var exportFile: SettingsExportFile?
    @State private var showWithdrawConfirm = false
    @State private var isWithdrawing = false
    @State private var sendsCrashReports = ErrorReporting.isOn
    @State private var sharesUsage = Analytics.isOn

    private let debug: SettingsDebug

    init(debug: SettingsDebug = .none) {
        self.debug = debug
    }

    var body: some View {
        ScrollViewReader { proxy in
            IntentPage {
                header
                if data.isLoaded {
                    profileSection
                    trainingSection.id("training")
                    notificationsSection.id("notifications")
                    colorsSection.id("colors")
                    subscriptionSection.id("subscription")
                    privacySection.id("privacy")
                    accountSection.id("account")
                    nutritionCredit.id("credit")
                } else if let failure = data.loadFailure {
                    LoadFailureView(failure: failure) { await reload() }
                    // Both switches live on this phone, so they work without the server.
                    if hasPhoneSwitches {
                        IntentGroupedSection("Privacy & data") { phoneSwitches }
                    }
                } else {
                    // Blank fields would invite typing that the load then overwrites.
                    SettingsSkeleton()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .task {
                await data.load(services.api)
                fillFields()
                await applyDebug(proxy)
            }
        }
        .reloadsWhenBackOnline { await reload() }
        .task { await Reminders.shared.refreshPermission() }
        // Back from iOS Settings, where notifications may have been switched on.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await Reminders.shared.refreshPermission() } }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $showPaywall) {
            PaywallScreen(onClose: { showPaywall = false }, onUnlocked: {
                showPaywall = false
                Task { await data.load(services.api) }
            })
            .intentTextRange() // a cover doesn't inherit the root's
            .clearsWindowButtons()
            .environment(services)
        }
        .sheet(item: $exportFile) { file in
            SettingsShareSheet(url: file.url).ignoresSafeArea()
        }
        .alert(alert?.title ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }), presenting: alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { a in
            Text(a.message)
        }
    }

    private func reload() async {
        await data.load(services.api)
        fillFields()
    }

    /// Required by the licence of the food values behind the Nutrition tab
    /// (api-server/src/lib/nutrition/ingredients.ts): name the source, link the licence, say it was changed.
    private var nutritionCredit: some View {
        Text("Nutrition data from [USDA FoodData Central](https://fdc.nal.usda.gov) and [Livsmedelsverket](https://www.livsmedelsverket.se/en/about-us/open-data/food-composition-data/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), adapted.")
            .font(.intent(13))
            .foregroundStyle(Color.intent.mutedForeground)
            .tint(Color.intent.foreground)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            // "You", matching the tab it lives under.
            Text("You").intentText(.screenTitle).accessibilityAddTraits(.isHeader)
            if let email = services.auth.state.user?.email {
                Text(email)
                    .font(.intent(15))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Profile

    private var profileSection: some View {
        let errors = SettingsLogic.profileErrors(age: age, weight: weight, weightUnit: weightUnit)
        return VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader(title: "Profile")
            IntentGroupedSection {
                SettingsFieldRow(label: "Name") {
                    TextField("", text: $name, prompt: placeholder("Your name"))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .modifier(SettingsInputStyle())
                        .inputRule($name, .name(max: FieldLimits.maxProfileName))
                        .accessibilityLabel("Display name")
                }
                SettingsFieldRow(label: "Age", error: errors.age) {
                    TextField("", text: $age, prompt: placeholder("-"))
                        .keyboardType(.numberPad)
                        .inputRule($age, .number(FieldLimits.age))
                        .modifier(SettingsInputStyle())
                        .accessibilityLabel("Age")
                }
                SettingsFieldRow(label: "Weight", error: errors.weight) {
                    TextField("", text: $weight, prompt: placeholder("-"))
                        .keyboardType(.decimalPad)
                        .inputRule($weight, .number(FieldLimits.weight(unit: weightUnit)))
                        .modifier(SettingsInputStyle())
                        .accessibilityLabel("Weight")
                    // The input gives up the space, not the toggle.
                    SettingsUnitToggle(unit: $weightUnit)
                }
            }

            Button {
                Task { await saveProfile() }
            } label: {
                HStack(spacing: 8) {
                    if isSaving { ProgressView().controlSize(.small).tint(Color.intent.primaryForeground) }
                    Text(saved ? "Saved" : "Save changes")
                }
            }
            .buttonStyle(SettingsSaveButtonStyle())
            .disabled(isSaving || errors.age != nil || errors.weight != nil)
            .padding(.top, 12)
        }
    }

    private func placeholder(_ text: String) -> Text {
        Text(text).foregroundStyle(Color.intent.mutedForeground.opacity(0.5))
    }

    private func fillFields() {
        guard !filled, let p = data.profile else { return }
        filled = true
        // As the web: an unnamed profile starts from the sign-in account's first name.
        name = p.name.flatMap { $0.isEmpty ? nil : $0 } ?? services.auth.state.user?.firstName ?? ""
        weight = p.weight.map { SettingsFormat.js($0) } ?? ""
        weightUnit = p.weightUnit ?? "kg"
        age = p.age.map(String.init) ?? ""
    }

    private func saveProfile() async {
        let errors = SettingsLogic.profileErrors(age: age, weight: weight, weightUnit: weightUnit)
        guard errors.age == nil, errors.weight == nil else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await data.saveProfile(SettingsLogic.profilePatch(name: name, age: age, weight: weight, weightUnit: weightUnit),
                                       client: services.api)
        } catch SettingsSaveError.noProfile {
            // Nothing to edit: onboarding never saved a profile for this account.
            appLog.error("settings: profile save hit 404 - no profile row")
            alert = SettingsAlert(title: "Couldn't save your profile",
                                  message: "Your account has no profile yet. Finish onboarding, then try again.")
            return
        } catch {
            appLog.error("settings: profile save failed: \(String(describing: error), privacy: .public)")
            // A profile saved before the ranges existed can still hold an impossible
            // value, which the server now rejects on the way back in. Anything else is
            // the connection's or the server's fault, not what was typed.
            var refused = false
            if case .http(400, _) = IntentAPIError.from(error) { refused = true }
            alert = SettingsAlert(title: "Couldn't save your profile",
                                  message: refused ? "Check that your age and weight look right, then try again."
                                                   : IntentFailure(error).short)
            return
        }
        saved = true
        try? await Task.sleep(for: .seconds(2))
        saved = false
    }

    // MARK: Training

    private var trainingSection: some View {
        let isAI = data.mode == "ai"
        return IntentGroupedSection("Training") {
            IntentGroupedRow("Mode") {
                if isAI {
                    IntentBadge("AI Coach", tint: .accent)
                } else {
                    IntentBadge("Independent")
                }
            }
            SettingsActionRow(
                title: isAI ? "Switch to Independent" : "Switch to AI Coach",
                subtitle: isAI ? "Build and manage your own program without AI." : "Get AI-generated programs and weekly adjustments."
            ) {
                pendingMode = isAI ? "independent" : "ai"
                showModeConfirm = true
            }
            // Standalone debug hosts have no shell, so no tour to replay.
            if let tour {
                SettingsActionRow(title: "Replay tour", subtitle: "A quick look around Home and the tabs.") {
                    tour.requestReplay()
                }
            }
            if showModeConfirm {
                SettingsConfirmSheet(
                    title: "Switch to \(pendingMode == "ai" ? "AI Coach" : "Independent") mode?",
                    message: pendingMode == "ai"
                        ? "Your own program stays intact. We'll take you to AI Coach to set up and generate your program - it may ask a few quick questions first."
                        : "Your existing program will remain, but AI check-ins and adjustments will be disabled.",
                    onCancel: { showModeConfirm = false; pendingMode = nil }
                ) {
                    Button("Confirm") { Task { await switchMode() } }
                        .buttonStyle(SettingsSheetButtonStyle(kind: .primary))
                        .disabled(isSwitchingMode)
                }
            }
        }
    }

    // MARK: Notifications (FEAT-4)

    /// Local reminders: one toggle per type, how early, and the way back in when iOS
    /// has them off. Kept on the phone (the reminders are scheduled there too).
    private var notificationsSection: some View {
        let reminders = Reminders.shared
        return IntentGroupedSection("Notifications",
                                    footer: "Reminders come at 17:00 until you've logged three sessions, then before your usual start time. Never at night.") {
            switch reminders.permission {
            case .denied:
                SettingsActionRow(title: "Notifications are off",
                                  subtitle: "Turn them on for Intent in iOS Settings.",
                                  systemImage: "arrow.up.right") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            case .notDetermined:
                SettingsActionRow(title: "Turn on reminders",
                                  subtitle: "Before your training and when your check-in opens. At most one a day.",
                                  systemImage: "bell") {
                    Task { await reminders.requestPermission() }
                }
            case .allowed, .unknown:
                EmptyView()
            }
            IntentGroupedRow("Training reminders", subtitle: "On planned training days.") {
                Toggle("Training reminders", isOn: Binding(
                    get: { reminders.settings.training },
                    set: { reminders.settings.training = $0 }))
                    .labelsHidden()
                    .tint(Color.intent.sessionsCyan)
            }
            if data.mode == "ai" {
                IntentGroupedRow("Check-in", subtitle: "When your check-in opens.") {
                    Toggle("Check-in reminders", isOn: Binding(
                        get: { reminders.settings.checkin },
                        set: { reminders.settings.checkin = $0 }))
                        .labelsHidden()
                        .tint(Color.intent.sessionsCyan)
                }
            }
            IntentGroupedRow("Remind me") {
                Picker("Remind me", selection: Binding(
                    get: { reminders.settings.leadMinutes },
                    set: { reminders.settings.leadMinutes = $0 })) {
                    Text("On time").tag(0)
                    Text("15 min before").tag(15)
                    Text("30 min before").tag(30)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(Color.intent.mutedForeground)
                .hugsText()
            }
        }
    }

    private func switchMode() async {
        guard let target = pendingMode else { return }
        isSwitchingMode = true
        defer { isSwitchingMode = false }
        do {
            try await data.switchMode(to: target, client: services.api)
        } catch {
            appLog.error("settings: mode switch failed: \(String(describing: error), privacy: .public)")
            alert = SettingsAlert(title: "Couldn't switch mode", message: IntentFailure(error).short)
            return
        }
        showModeConfirm = false
        pendingMode = nil
        // The web then routes to /program/ai or /program/my: the Program tab picks
        // the page from the new mode. Standalone debug hosts have no launcher.
        launcher?.selectTab?(.program)
    }

    // MARK: Calendar colours

    @ViewBuilder private var colorsSection: some View {
        let colors = data.colorLabels
        if !colors.labels.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SettingsSectionHeader(title: "Calendar colours",
                                      caption: "Each training day's colour, used on your calendar, your program page and in the editor.")
                IntentGroupedSection {
                    ForEach(colors.labels, id: \.self) { label in
                        let hex = DayColors.dayColorHex(label, order: colors.order, custom: mergedColors)
                        IntentGroupedRow(label) {
                            SettingsColorWell(hex: hex, label: label) { picked in
                                changeColor(label, picked)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Stored colours with this session's picks on top (the web's `colorMap`).
    private var mergedColors: [String: String] {
        var map: [String: String] = [:]
        for c in data.storedColors { map[c.dayLabel] = c.hexColor }
        return map.merging(colorMap) { _, picked in picked }
    }

    /// The web upserts on every `input` event of the colour input; the native picker
    /// streams changes while dragging, so the write waits for 400ms of quiet.
    private func changeColor(_ label: String, _ hex: String) {
        guard mergedColors[label] != hex else { return }
        colorMap[label] = hex
        colorWrites[label]?.cancel()
        let client = services.api
        colorWrites[label] = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            do { try await data.upsertColor(label: label, hex: hex, client: client) } catch {
                appLog.error("settings: colour save failed: \(String(describing: error), privacy: .public)")
                // Back to the stored colour: the calendar would show that one anyway.
                if colorMap[label] == hex { colorMap[label] = nil }
                alert = SettingsAlert(title: "Couldn't save that colour", message: IntentFailure(error).short)
            }
        }
    }

    // MARK: Subscription

    private var subscriptionSection: some View {
        IntentGroupedSection("Subscription") {
            if data.subscriptionLoading {
                IntentGroupedRow("Loading...")
            } else if data.subscriptionFailed {
                SettingsActionRow(title: "Couldn't load your plan", subtitle: "Tap to try again.",
                                  systemImage: "arrow.clockwise") {
                    Task { await reload() }
                }
            } else {
                IntentGroupedRow("Plan") {
                    HStack(spacing: 12) {
                        if let end = data.subscription?.currentPeriodEnd, let date = SettingsLogic.renewsDate(end) {
                            Text("Renews \(date)").font(.intent(13))
                        }
                        IntentBadge(data.isPro ? "Pro" : "Free")
                    }
                }
                if !data.isPro {
                    // Opens the Intent Pro paywall (RevenueCat / StoreKit).
                    Button { showPaywall = true } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Upgrade to Pro").font(.intent(15))
                                Text("Weekly coaching, your AI program and meal plan.")
                                    .font(.intent(12.5))
                                    .foregroundStyle(Color.intent.mutedForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.intent.mutedForeground)
                        }
                        .foregroundStyle(Color.intent.foreground)
                        .frame(minHeight: 52)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .settingsRowChrome()
                } else {
                    SettingsActionRow(title: "Manage billing", systemImage: "arrow.up.right.square", isPending: isOpeningPortal) {
                        Task { await openPortal() }
                    }
                }
            }
        }
    }

    private func openPortal() async {
        isOpeningPortal = true
        defer { isOpeningPortal = false }
        do {
            if let url = try await data.portalURL(client: services.api) { openURL(url) }
        } catch {
            appLog.error("settings: portal failed: \(String(describing: error), privacy: .public)")
            alert = SettingsAlert(title: "Couldn't open billing", message: IntentFailure(error).short)
        }
    }

    // MARK: Account

    // MARK: Privacy & data (LEGAL-1a/1b)

    private var privacySection: some View {
        IntentGroupedSection("Privacy & data") {
            SettingsActionRow(title: "Export my data", subtitle: "Everything Intent stores about you, as a JSON file.",
                              systemImage: "square.and.arrow.up", isPending: isExporting) {
                Task { await exportData() }
            }
            phoneSwitches
            SettingsActionRow(title: "Withdraw health-data consent", subtitle: consentSubtitle) {
                showWithdrawConfirm = true
            }
            if showWithdrawConfirm {
                SettingsConfirmSheet(
                    title: "Withdraw consent?",
                    message: "Your AI coach stops until you accept again. Your data stays until you delete your account: export it first if you want a copy.",
                    onCancel: { showWithdrawConfirm = false }
                ) {
                    Button { Task { await withdrawConsent() } } label: {
                        HStack(spacing: 8) {
                            if isWithdrawing { ProgressView().controlSize(.small).tint(Color.intent.destructiveForeground) }
                            Text("Withdraw")
                        }
                    }
                    .buttonStyle(SettingsSheetButtonStyle(kind: .destructive))
                    .disabled(isWithdrawing)
                }
            }
        }
    }

    private var hasPhoneSwitches: Bool {
        ErrorReporting.isConfigured || services.isMock || Analytics.isAvailable(isMock: services.isMock)
    }

    /// Crash reports and usage statistics: kept on this phone, so also shown when the
    /// profile couldn't load.
    @ViewBuilder private var phoneSwitches: some View {
        // Nothing to switch off until crash reports are set up (mock: for screenshots).
        if ErrorReporting.isConfigured || services.isMock {
            SettingsToggleRow(title: "Send crash reports",
                              subtitle: "What went wrong, your iPhone model and iOS version. Never your training or health data.",
                              isOn: $sendsCrashReports)
                .onChange(of: sendsCrashReports) { _, on in
                    ErrorReporting.setOn(on, isMock: services.isMock)
                }
        }
        if Analytics.isAvailable(isMock: services.isMock) {
            SettingsToggleRow(title: "Share usage statistics",
                              subtitle: "Which parts of the app you use, so we can improve them. Never what you write or log, or your health data.",
                              isOn: $sharesUsage)
                .onChange(of: sharesUsage) { _, on in Analytics.answer(on) }
        }
    }

    /// "Terms v1.0 accepted 14 Dec 2026", when known.
    private var consentSubtitle: String {
        guard let p = data.profile, let at = p.legalAcceptedAt,
              let date = Self.parseISO(at) else {
            return "Intent can't build or update plans without it."
        }
        return "Terms v\(p.legalVersion ?? "?") accepted \(date.formatted(date: .abbreviated, time: .omitted))."
    }

    private static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// GDPR Art. 15/20: the person's own data (curated on the server), shared as a JSON file.
    private func exportData() async {
        isExporting = true
        defer { isExporting = false }
        do {
            let export = try await services.api.api.exportAccount().ok.body.json
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            // The generated type encodes its additionalProperties (one key per section) too.
            let data = try encoder.encode(export)
            let day = Calibration.localDateString(Date())
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("intent-export-\(day).json")
            try data.write(to: url, options: .atomic)
            exportFile = SettingsExportFile(url: url)
        } catch {
            appLog.error("settings: export failed: \(String(describing: error), privacy: .public)")
            alert = SettingsAlert(title: "Couldn't export your data", message: IntentFailure(error).short)
        }
    }

    /// Withdrawing stops the AI (the server refuses AI calls); the root then shows
    /// the accept + health-check screens again.
    private func withdrawConsent() async {
        isWithdrawing = true
        defer { isWithdrawing = false }
        do {
            _ = try await services.api.api.withdrawLegal().ok
            await services.api.invalidateCache()
            showWithdrawConfirm = false
            services.needsLegalAcceptance = true
        } catch {
            alert = SettingsAlert(title: "Couldn't withdraw consent", message: IntentFailure(error).short)
        }
    }

    /// Destructive actions are red text, not a red box.
    private var accountSection: some View {
        IntentGroupedSection("Account") {
            SettingsActionRow(title: "Sign out") {
                Task {
                    do { try await services.auth.signOut() } catch {
                        alert = SettingsAlert(title: "Couldn't sign you out",
                                              message: "I couldn't reach the sign-in service. Try again in a moment.")
                    }
                }
            }
            SettingsActionRow(title: "Delete account", subtitle: "Permanently delete your account and all data.", isDestructive: true) {
                showDeleteConfirm = true
            }
            if showDeleteConfirm {
                SettingsConfirmSheet(
                    title: "Delete everything?",
                    message: "This will permanently delete your account and all training data. This cannot be undone.",
                    onCancel: { showDeleteConfirm = false }
                ) {
                    Button { Task { await deleteAccount() } } label: {
                        HStack(spacing: 8) {
                            if isDeleting { ProgressView().controlSize(.small).tint(Color.intent.destructiveForeground) }
                            Text("Yes, delete everything")
                        }
                    }
                    .buttonStyle(SettingsSheetButtonStyle(kind: .destructive))
                    .disabled(isDeleting)
                }
            }
        }
    }

    /// Application data first, then the sign-in account. If the server call fails we
    /// stop: the account can still sign in and retry.
    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        let userId = services.auth.state.user?.id
        // A workout still going up could otherwise land after the delete and leave a row behind.
        await launcher?.uploads.pause()
        do {
            try await data.deleteAccount(client: services.api)
        } catch {
            launcher?.uploads.resume()
            // Never "nothing was deleted": the answer may be what got lost. Asking twice is safe.
            alert = SettingsAlert(title: "Couldn't confirm that your data was deleted", message: IntentFailure(error).short)
            return
        }
        // What this phone kept for them: saved pages, workouts waiting to upload, check-in answers.
        await services.api.useSavedReads(for: nil)
        if let userId {
            LocalFileStore.standard().removeValues(containing: userId)
            let defaults = UserDefaults.standard
            for key in defaults.dictionaryRepresentation().keys where key.contains(userId) { defaults.removeObject(forKey: key) }
        }
        // Then the Clerk user itself, as the web's `user.delete()` (Apple requires real
        // in-app account deletion). Signing out covers the case where that fails.
        showDeleteConfirm = false
        do {
            try await services.auth.deleteUser()
        } catch {
            appLog.error("settings: Clerk user delete failed: \(String(describing: error), privacy: .public)")
        }
        try? await services.auth.signOut()
    }

    // MARK: Debug

    private func applyDebug(_ proxy: ScrollViewProxy) async {
        switch debug {
        case .none: return
        case .colors:
            try? await Task.sleep(for: .milliseconds(150))
            proxy.scrollTo("colors", anchor: .top)
        case .bottom:
            try? await Task.sleep(for: .milliseconds(150))
            proxy.scrollTo("credit", anchor: .bottom)
        case .privacy:
            try? await Task.sleep(for: .milliseconds(150))
            proxy.scrollTo("privacy", anchor: .center)
        case .deleteConfirm:
            showDeleteConfirm = true
            try? await Task.sleep(for: .milliseconds(250))
            proxy.scrollTo("account", anchor: .bottom)
        case .notifications:
            try? await Task.sleep(for: .milliseconds(150))
            proxy.scrollTo("notifications", anchor: .top)
        case .modeConfirm:
            pendingMode = data.mode == "ai" ? "independent" : "ai"
            showModeConfirm = true
            try? await Task.sleep(for: .milliseconds(250))
            proxy.scrollTo("training", anchor: .center)
        }
    }
}

struct SettingsAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Weight as JS `toString()` prints it: 78.4, 80 (no ".0").
enum SettingsFormat {
    static func js(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }
}

/// Boxless, right-aligned value input: the row is the field, like iOS Settings.
private struct SettingsInputStyle: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .font(.intent(15))
            .multilineTextAlignment(.trailing)
            .foregroundStyle(focused ? Color.intent.foreground : Color.intent.mutedForeground)
            .tint(Color.intent.foreground)
            .frame(maxWidth: .infinity)
    }
}

/// "Save changes": `h-11 rounded-full bg-primary px-6`, 13pt semibold caps.
private struct SettingsSaveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.intent(13, .semibold))
            .tracking(0.78)
            .textCase(.uppercase)
            .foregroundStyle(Color.intent.primaryForeground)
            .padding(.horizontal, 24)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.intent.primary.opacity(configuration.isPressed ? 0.9 : 1)))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.6)
    }
}

/// The day's colour disc; tapping it opens the system colour picker (the web's hidden
/// `<input type="color">` over the disc).
private struct SettingsColorWell: View {
    let hex: String
    let label: String
    let onPick: (String) -> Void

    var body: some View {
        let rgb = DayColors.hexToRgb(hex)
        let color = Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
        ZStack {
            Circle().fill(color).frame(width: 28, height: 28)
            ColorPicker("Colour for \(label)", selection: Binding(
                get: { color },
                set: { new in
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    UIColor(new).getRed(&r, green: &g, blue: &b, alpha: &a)
                    onPick(SettingsLogic.hex(r: Double(r), g: Double(g), b: Double(b)))
                }
            ), supportsOpacity: false)
            .labelsHidden()
            // Invisible but still hit-testable, so the disc is the button.
            .opacity(0.02)
            .frame(width: 44, height: 44)
        }
        .padding(-8)
    }
}

/// The exported JSON file, for the share sheet.
struct SettingsExportFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// UIKit's share sheet: save the export to Files, AirDrop it, mail it.
struct SettingsShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
