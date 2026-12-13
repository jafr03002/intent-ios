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
/// the user is off on a detour (Progress, from the Program chapter), and `tapMarker`
/// draws Genie's "finger" on an anchor while it taps something itself.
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
    /// Where Genie's tap marker pulses, if anywhere. Cleared on every step change.
    public var tapMarker: TourAnchorID?
    /// Bumped by `advance()`; the overlay moves on when it changes.
    private(set) var advanceRequests = 0

    public init() {}

    /// Moves the tour to its next step (or finishes it after the last).
    public func advance() { advanceRequests += 1 }

    /// Called by the overlay as steps change; nil when the tour closes.
    func report(stepID: String?, anchor: TourAnchorID?) {
        guard stepID != currentStepID || anchor != currentAnchor else { return }
        currentStepID = stepID
        currentAnchor = anchor
        demoReady = false
        tapMarker = nil
    }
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
