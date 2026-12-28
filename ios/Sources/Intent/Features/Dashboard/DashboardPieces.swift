import IntentCore
import IntentDesign
import SwiftUI

// Small Sessions pieces the dashboard uses (pages/dashboard.tsx, bottom of file).

// MARK: - Colour bridges (IntentCore data -> SwiftUI)

func dashboardColor(_ hsl: HSLColor, opacity: Double = 1) -> Color {
    let h = hsl.h, s = hsl.s / 100, l = hsl.l / 100
    let a = s * min(l, 1 - l)
    func channel(_ n: Double) -> Double {
        let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
        return l - a * max(-1, min(k - 3, 9 - k, 1))
    }
    return Color(.sRGB, red: channel(0), green: channel(8), blue: channel(4), opacity: opacity)
}

func dashboardColor(hex: String, opacity: Double = 1) -> Color {
    let c = DayColors.hexToRgb(hex)
    return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity)
}

/// `phaseSolid(phase)`, grey for a phase with no hue.
func dashboardPhaseColor(_ phase: String, opacity: Double = 1) -> Color {
    if let hue = PhaseColors.hue(phase) { return dashboardColor(hue, opacity: opacity) }
    return dashboardColor(hex: PhaseColors.fallbackHex, opacity: opacity)
}

// MARK: - Wash

/// The grey-to-teal light behind the date arc and greeting, fading into black:
/// the web's live shader (DashboardWash.tsx) over the `.sessions-wash` gradient,
/// gathering over today's column. See LiveWash.
struct DashboardWash: View {
    var body: some View {
        LiveWash()
    }
}

// MARK: - Text bits

/// `DASHBOARD_TITLE_CLASS`: the user's name, never cut off. One line at full size when
/// it fits, then a slightly smaller line, then two lines (a 20-character name of wide
/// letters on the narrowest phone). At the accessibility text sizes it simply wraps.
struct DashboardTitle: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                Text(text).intentText(.screenTitle)
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(text).intentText(.screenTitle).lineLimit(1)
                    Text(text).font(.intent(28, .light, relativeTo: .largeTitle)).tracking(-0.7).lineLimit(1)
                    Text(text).font(.intent(28, .light, relativeTo: .largeTitle)).tracking(-0.7)
                        .lineLimit(2).minimumScaleFactor(0.6)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .foregroundStyle(Color.intent.foreground)
    }
}

/// The eyebrow over the name: `text-[11px] uppercase tracking-[0.14em] text-white/65`.
struct DashboardEyebrow: View {
    let text: String
    var body: some View {
        Text(text).intentText(.eyebrow).foregroundStyle(Color.white.opacity(0.65))
    }
}

// MARK: - Hero action row

/// `HERO_ACTION_CLASS`: the bottom-sheet row inside the hero card - a caps title and a
/// muted subtitle on the left, a white 52pt circle on the right.
struct DashboardHeroActionLabel: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.intent(12, .semibold))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.intent.foreground)
                Text(subtitle)
                    .intentText(.caption)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .oneLine()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 52, height: 52)
                .background(Circle().fill(.white))
        }
        .padding(.vertical, 12)
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .contentShape(Rectangle())
    }
}

/// The hero's bottom row on a rest day: calm, no big white play disc. Genie naps,
/// the line says when the next session is, and "Train anyway" stays one tap away
/// (to the Program tab, as Start workout does) - a rest day never blocks training.
struct DashboardRestDayRow: View {
    /// "Rest day. Next session Thu."
    let line: String
    /// The next scheduled session's label.
    let nextLabel: String?
    /// The session "Train anyway" would open (for VoiceOver).
    let anywayLabel: String?
    /// "Train anyway": the dashboard switches to the Program tab.
    let onTrainAnyway: () -> Void

    var body: some View {
        AdaptiveRow(spacing: 12) {
            HStack(spacing: 12) {
                GenieView(size: 36, mood: .sleep)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line)
                        .font(.intent(15))
                        .foregroundStyle(Color.intent.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                    if let nextLabel {
                        Text("\(nextLabel) is next.")
                            .intentText(.caption)
                            .foregroundStyle(Color.intent.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: onTrainAnyway) {
                Text("Train anyway")
            }
            .buttonStyle(DashboardSmallPillStyle(primary: false))
            .accessibilityHint(anywayLabel.map { "Opens your program at \($0)" } ?? "Opens your program")
            .hugsText()
        }
        .padding(.vertical, 14)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
            .fill(Color.intent.secondary))
    }
}

/// Progress toward goal before there's anything to show: one quiet card instead of
/// zeroed stats and an empty chart.
struct DashboardNewcomerProgressCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Progress toward goal")
                .intentText(.sectionTitle)
                .foregroundStyle(Color.intent.foreground)
                .padding(.bottom, IntentSpacing.sectionTitle)
            HStack(spacing: 14) {
                GenieView(size: 36, mood: .idle)
                    .accessibilityHidden(true)
                Text("This fills in after your first few sessions. I'll track the trend for you.")
                    .intentText(.caption)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
            .intentSurface(radius: IntentRadius.groupedList)
        }
    }
}

struct DashboardSurfaceButtonStyle: ButtonStyle {
    var fill: Color = Color.intent.secondary
    var pressed: Color = Color.intent.accent
    var radius: CGFloat = IntentRadius.card

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(configuration.isPressed ? pressed : fill))
    }
}

/// A small pill button (`h-9 rounded-full px-4 text-[12px] font-semibold uppercase`).
struct DashboardSmallPillStyle: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.intent(12, .semibold))
            .tracking(0.72)
            .textCase(.uppercase)
            .oneLine()
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .foregroundStyle(primary ? Color.intent.primaryForeground : Color.intent.foreground)
            .background(Capsule().fill(primary ? Color.white.opacity(configuration.isPressed ? 0.9 : 1)
                                               : (configuration.isPressed ? Color.intent.accent : Color.intent.secondary)))
            .touchTarget(visible: 44, vertical: 36)
            .opacity(isEnabled ? 1 : 0.5)
    }
}

// MARK: - Formatting

enum DashboardFormat {
    /// `toLocaleString()`: grouped in the device locale.
    static func grouped(_ n: Int) -> String { n.formatted(.number) }

    /// `toFixed(1)`.
    static func fixed1(_ x: Double) -> String { String(format: "%.1f", x) }

    /// A JS number as `${x}` prints it (78 not 78.0, 78.5).
    static func js(_ x: Double) -> String {
        x == x.rounded() && abs(x) < 1e15 ? String(Int(x)) : String(x)
    }

    /// date-fns `format(parseLocalDateString(s), pattern)` in English.
    static func date(_ s: String, _ pattern: String) -> String {
        guard let d = Calibration.parseLocalDateString(s) else { return s }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = pattern
        return f.string(from: d)
    }
}
