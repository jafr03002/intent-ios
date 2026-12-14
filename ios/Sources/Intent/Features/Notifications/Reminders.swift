import Foundation
import IntentAPI
import IntentCore
import Observation
import UserNotifications

/// FEAT-4: training and check-in reminders as local notifications scheduled on the
/// phone (no push server, no device tokens). The plan itself is IntentCore's
/// `ReminderPlanner`; this owns permission, the per-type settings (kept on the phone,
/// like the notifications themselves), the two soft asks, and tap routing.
@MainActor
@Observable
final class Reminders {
    static let shared = Reminders()

    enum Permission: Equatable { case unknown, notDetermined, denied, allowed }

    /// The two in-app asks (soft cards; the iOS prompt only follows a "Remind me").
    enum AskPoint: String { case startDay, checkin }

    private(set) var permission: Permission = .unknown

    var settings: ReminderSettings {
        didSet {
            guard settings != oldValue else { return }
            saveSettings()
            Task { await rescheduleFromLastInputs() }
        }
    }

    /// Set when a notification is tapped ("start" / "checkin"); the tab shell takes it.
    var pendingRoute: String?

    /// The last data the dashboard handed over, so a settings change can reschedule
    /// right away instead of waiting for the next Home load.
    @ObservationIgnored private var lastInputs: ReminderInputs?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let delegate = ReminderNotificationDelegate()
    private var center: UNUserNotificationCenter { .current() }

    private enum Key {
        static let training = "reminders.training"
        static let checkin = "reminders.checkin"
        static let lead = "reminders.leadMinutes"
        static func asked(_ point: AskPoint) -> String { "reminders.asked.\(point.rawValue)" }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let standard = ReminderSettings.standard
        settings = ReminderSettings(
            training: defaults.object(forKey: Key.training) as? Bool ?? standard.training,
            checkin: defaults.object(forKey: Key.checkin) as? Bool ?? standard.checkin,
            leadMinutes: defaults.object(forKey: Key.lead) as? Int ?? standard.leadMinutes)
    }

    /// Called once at launch: taps on a notification that cold-launched the app are
    /// only delivered if the delegate is set before launch finishes.
    func install() {
        center.delegate = delegate
    }

    // MARK: Permission

    func refreshPermission() async {
        let status = await center.notificationSettings().authorizationStatus
        permission = switch status {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .allowed // authorized, provisional, ephemeral
        }
    }

    /// Shows the iOS prompt (once per install; later calls answer from the saved choice).
    @discardableResult
    func requestPermission() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshPermission()
        if granted { await rescheduleFromLastInputs() }
        return granted
    }

    // MARK: Soft asks

    func hasAsked(_ point: AskPoint) -> Bool { defaults.bool(forKey: Key.asked(point)) }

    func markAsked(_ point: AskPoint) { defaults.set(true, forKey: Key.asked(point)) }

    /// Whether a soft card may show here: never once iOS has an answer, and each card
    /// at most once. The check-in card is the only second chance.
    func shouldAsk(_ point: AskPoint) async -> Bool {
        await refreshPermission()
        return permission == .notDetermined && !hasAsked(point)
    }

    // MARK: Scheduling

    /// Rebuilds every pending Intent reminder from the dashboard's data.
    func reschedule(from model: DashboardModel) async {
        lastInputs = Self.inputs(from: model, settings: settings)
        await rescheduleFromLastInputs()
    }

    private func rescheduleFromLastInputs() async {
        guard var inputs = lastInputs else { return }
        inputs.settings = settings
        await refreshPermission()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(ReminderPlanner.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
        guard permission == .allowed else { return }

        for r in ReminderPlanner.plan(inputs) {
            let content = UNMutableNotificationContent()
            content.body = r.body
            content.sound = .default
            content.userInfo = ["route": r.kind.route]
            content.threadIdentifier = r.kind == .training ? "training" : "checkin"
            var parts = Calendar.current.dateComponents([.year, .month, .day], from: r.fireAt)
            parts.hour = r.hour
            parts.minute = r.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: r.id, content: content, trigger: trigger))
            } catch {
                appLog.error("reminders: schedule failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func saveSettings() {
        defaults.set(settings.training, forKey: Key.training)
        defaults.set(settings.checkin, forKey: Key.checkin)
        defaults.set(settings.leadMinutes, forKey: Key.lead)
    }

    static func inputs(from model: DashboardModel, settings: ReminderSettings) -> ReminderInputs {
        let program = model.program
        var opensOn: String?
        if !model.isIndependent, program != nil, !model.isCalibrationProgram {
            let gate = Calibration.checkinGate(model.phaseRows, latestCheckinAt: model.latestCheckin?.submittedAt)
            opensOn = ReminderPlanner.checkinOpensOn(gate: gate, latestSubmittedAt: model.latestCheckin?.submittedAt)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        let sessions = model.workouts.map { w in
            ReminderSession(date: w.date, startedAt: w.startedAt.flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) })
        }
        return ReminderInputs(
            schedule: model.coreSchedule, programStartDate: program?.startDate,
            days: (program?.days ?? []).map { ReminderDay(dayNumber: $0.dayNumber, label: $0.label) },
            sessions: sessions, checkinOpensOn: opensOn, settings: settings)
    }
}

/// Foreground notifications are dropped (the person is already in the app); a tap
/// hands its route to the tab shell.
final class ReminderNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let route = response.notification.request.content.userInfo["route"] as? String
        await MainActor.run { Reminders.shared.pendingRoute = route }
    }
}
