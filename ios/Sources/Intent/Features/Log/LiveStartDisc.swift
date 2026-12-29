import IntentCore
import IntentDesign
import SwiftUI

/// The shell's tab bar with the running workout's clock in Start. Its own view so that
/// the clock redraws the bar once a second, not the whole shell.
struct ShellTabBar: View {
    let launcher: WorkoutLauncher
    let pickerOpen: Bool
    let selection: IntentTabBar.Tab?
    let spotlit: IntentTabBar.Tab?
    let onSelect: (IntentTabBar.Tab) -> Void
    let onStart: () -> Void

    var body: some View {
        IntentTabBar(selection: selection, spotlit: spotlit, start: start, onSelect: onSelect, onStart: onStart)
    }

    private var start: IntentTabBar.Start {
        guard let active = launcher.active else { return pickerOpen ? .pickerOpen : .idle }
        guard let started = active.startedAt else { return .live(clock: "Resume") }
        return .live(clock: SessionDuration.formatClock((launcher.now - started) / 1000))
    }
}

/// `border-2 border-sessions-cyan border-r-transparent animate-spin 3s`: a ring
/// with one quarter missing, turning once every three seconds.
struct SpinningArc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(Color.intent.sessionsCyan, style: StrokeStyle(lineWidth: 2, lineCap: .butt))
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(reduceMotion ? nil : .linear(duration: 3).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
            .allowsHitTesting(false)
    }
}
