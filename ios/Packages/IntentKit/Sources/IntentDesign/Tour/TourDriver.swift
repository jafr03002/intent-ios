#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import Observation
import SwiftUI

/// The two-way line between a running navigation tour and the screens under it.
///
/// The overlay reports which step is showing (`currentStepID`, `currentAnchor`), so a
/// screen can scroll its target into view, light a tab, or run Genie's demo. The
/// screens drive it back: `advance()` moves to the next step (an `action` step after
/// the real tap took effect, a `demo` step that finished on its own), `demoReady`
/// shows the Next button on a `demo` step, `isPaused` hides the whole overlay while
/// the user is off on a detour (Progress, from the Program chapter), and `tap(at:)` /
/// `tapMarker` draw Genie's "finger" while it taps something itself.
///
/// The driver never times anything out or advances on its own: a demo runs exactly
/// as long as its screen takes before it calls `advance()` or sets `demoReady`.
///
/// `reset()` puts every field back to its starting value and starts a new session
/// (the overlay rebuilds its layer from step 0 when `session` changes). The tour's
/// owner calls it whenever a tour or chapter opens or closes, so nothing from an
/// earlier run (a pause, a demo-ready flag, a marker) leaks into the next.
@MainActor
@Observable
public final class TourDriver {
    public private(set) var currentStepID: String?
    public private(set) var currentAnchor: TourAnchorID?
    /// Hides the overlay (state kept) until set back to false.
    public var isPaused = false
    /// A `demo` step shows its Next/Done button only once this is true. Reset on
    /// every step change.
    public var demoReady = false
    /// Genie's finger *resting* on an anchor: a glowing marker that presses once when
    /// it lands and keeps rippling until set back to nil. Cleared on every step
    /// change. For a single visible tap prefer `tap(at:)`.
    public var tapMarker: TourAnchorID?
    /// The latest one-shot tap from `tap(at:)` / `tap(frame:)`. Each call gets a new
    /// `id`, so the overlay replays the press even on the same target.
    public private(set) var lastTap: TourTap?
    /// Changes on every `reset()`; the overlay keys its layer on it, so a new
    /// presentation always starts on fresh state.
    public private(set) var session = 0
    /// Bumped by `advance()`; the overlay moves on when it changes.
    private(set) var advanceRequests = 0
    @ObservationIgnored private var tapCounter = 0

    /// How long after `tap(...)` the fingertip is pressed all the way down: make the
    /// real change (open the meal, switch the page) about then, so the press and the
    /// result read as one touch. The whole marker (press, ripple, fade) takes ~1.1s.
    public nonisolated static let tapLandsAfter: Duration = .milliseconds(220)

    public init() {}

    /// Moves the tour to its next step (or finishes it after the last).
    public func advance() { advanceRequests += 1 }

    /// Genie taps `anchor`: a glowing fingertip lands on it, presses, sends a ripple
    /// out and fades (~1.1s), drawn above the scrim. `point` picks where inside the
    /// anchor's frame (default its centre). Call it once per tap; calling it again
    /// (same anchor or not) replays the press. Nothing is drawn if the anchor isn't
    /// on screen. Make the real change ~`tapLandsAfter` later.
    public func tap(at anchor: TourAnchorID, point: UnitPoint = .center) {
        tapCounter += 1
        lastTap = TourTap(id: tapCounter, target: .anchor(anchor, point))
    }

    /// Genie taps a spot that has no `TourAnchorID` (a row in a list, a chevron):
    /// the marker lands on `frame`'s centre. `frame` is in global coordinates
    /// (`GeometryProxy.frame(in: .global)`).
    public func tap(frame: CGRect) {
        tapCounter += 1
        lastTap = TourTap(id: tapCounter, target: .frame(frame))
    }

    /// Everything back to its starting value, and a new session. Called by the tour's
    /// owner when a tour or chapter opens or ends.
    public func reset() {
        currentStepID = nil
        currentAnchor = nil
        isPaused = false
        demoReady = false
        tapMarker = nil
        lastTap = nil
        session += 1
    }

    /// Called by the overlay as steps change; nil when the tour closes.
    func report(stepID: String?, anchor: TourAnchorID?) {
        guard stepID != currentStepID || anchor != currentAnchor else { return }
        currentStepID = stepID
        currentAnchor = anchor
        demoReady = false
        tapMarker = nil
    }
}

/// One of Genie's taps (`TourDriver.tap(at:)` / `tap(frame:)`).
public struct TourTap: Equatable {
    public enum Target: Equatable {
        /// An anchor, at a unit point inside its frame.
        case anchor(TourAnchorID, UnitPoint)
        /// A frame in global coordinates.
        case frame(CGRect)
    }

    /// Unique per tap, so two taps on the same target both play.
    public let id: Int
    public let target: Target
}

/// Global step numbering for a tour split into chapters ("Step 6 of 9" on the
/// Program tab, after Home's four).
public struct TourNumbering: Equatable, Sendable {
    /// Steps counted before this chapter.
    public var offset: Int
    /// Steps counted in the whole tour.
    public var total: Int
    public init(offset: Int, total: Int) {
        self.offset = offset
        self.total = total
    }
}
#endif
