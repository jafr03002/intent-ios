#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

// The first-visit navigation tour: a SwiftUI remake of the web `CoachmarkTour`
// (artifacts/traintent/src/components/onboarding/CoachmarkTour.tsx).
//
// A black scrim covers the whole screen, tab bar and safe areas included, with a
// rounded hole over the step's target so the real element reads at full contrast.
// A Sessions card next to it carries the copy, with Genie hanging off a top corner.
//
// Screens tag targets with `.tourAnchor(_:)`; the root that contains all of them
// (the tab shell) applies `.navigationTour(...)`, which reads `TourAnchorKey`
// and resolves each anchor in its own geometry.

/// How a tour ended.
public enum TourOutcome: String, Sendable, Equatable {
    /// The user went through every step (Done, or tapped through a hand-off).
    case completed
    /// "Skip tour" / "Not now".
    case skipped
    /// Ended without a button: VoiceOver's escape gesture, or the owner closed it
    /// (a replay restarting it, a tab switch during a paused detour). Tapping the
    /// backdrop never ends the tour.
    case dismissed
}

/// What the overlay needs from a step. `IntentCore.TourStep` already has these
/// exact members, so the app conforms it with an empty extension:
///
///     extension TourStep: @retroactive TourStepRepresentable {}
///
/// `kind.rawValue` is "info", "center", "handOff", "action", "optionalAction" or
/// "demo" (anything else reads as info);
/// `anchor` is a `TourAnchorID` raw value, nil for a centred card.
public protocol TourStepRepresentable: Identifiable where ID == String {
    associatedtype Kind: RawRepresentable where Kind.RawValue == String
    var kind: Kind { get }
    var anchor: String? { get }
    var text: String { get }
}

/// A ready-made step for callers (and previews) that don't come from `TourPlanner`.
public struct TourOverlayStep: TourStepRepresentable, Equatable, Sendable {
    public enum Kind: String, Sendable { case info, center, handOff, action, optionalAction, demo }

    public var id: String
    public var kind: Kind
    public var anchor: String?
    public var text: String

    public init(id: String, kind: Kind, anchor: TourAnchorID?, text: String) {
        self.id = id
        self.kind = kind
        self.anchor = anchor?.rawValue
        self.text = text
    }
}

public extension View {
    /// Runs the spotlight tour over this view while `isPresented` is true.
    ///
    /// Apply it at the root that contains every anchor (including the tab bar).
    /// Steps whose anchor isn't on screen when the tour opens are dropped once, and
    /// the numbering is frozen from then on. With `showsIntro`, a leading `.center`
    /// step is an intro card ("Not now" / "Let's go") that isn't counted.
    ///
    /// A `.handOff` step has no Next: its hole passes taps through to the real
    /// element. When the user taps it, `onHandOff(step)` runs and the tour finishes
    /// `.completed`. `isPresented` is set back to false before `onFinish` runs.
    ///
    /// `.action` and `.optionalAction` holes pass taps through too, but the tour stays
    /// up: `onAction(step)` runs and the screen moves it on through `driver`
    /// (`.optionalAction` also has Next). A `.demo` step shows Next only once
    /// `driver.demoReady` is set. `numbering` counts steps across chapters.
    ///
    /// The overlay swallows every touch (taps and scrolls) outside the hole of a
    /// pass-through step: only the card's buttons end the tour. A `.center` step (or
    /// a step whose target is gone) docks its card above the tab bar over a lighter
    /// scrim, so the page it introduces stays readable. The layer starts over from
    /// `startAt` whenever `driver.session` changes, even if `isPresented` stays true.
    func navigationTour<Step: TourStepRepresentable>(
        steps: [Step],
        isPresented: Binding<Bool>,
        showsIntro: Bool = true,
        startAt: Int = 0,
        numbering: TourNumbering? = nil,
        driver: TourDriver? = nil,
        onFinish: @escaping (TourOutcome) -> Void,
        onHandOff: @escaping (Step) -> Void = { _ in },
        onAction: @escaping (Step) -> Void = { _ in }
    ) -> some View {
        modifier(NavigationTourModifier(
            steps: steps,
            isPresented: isPresented,
            showsIntro: showsIntro,
            startAt: startAt,
            numbering: numbering,
            driver: driver,
            onFinish: onFinish,
            onHandOff: onHandOff,
            onAction: onAction
        ))
    }
}

// MARK: - Modifier

/// The current hand-off hole in global coordinates, reported up by the layer so
/// the tap that falls through it to the real element can be recognised here.
private struct HandOffTarget: Equatable {
    var hole: CGRect
    var stepID: String
    /// A tab hand-off (ends the tour) rather than an in-page action.
    var endsTour: Bool
}

private struct NavigationTourModifier<Step: TourStepRepresentable>: ViewModifier {
    let steps: [Step]
    @Binding var isPresented: Bool
    let showsIntro: Bool
    let startAt: Int
    let numbering: TourNumbering?
    let driver: TourDriver?
    let onFinish: (TourOutcome) -> Void
    let onHandOff: (Step) -> Void
    let onAction: (Step) -> Void

    @State private var handOff: HandOffTarget?

    func body(content: Content) -> some View {
        content
            // Watches taps *alongside* the real controls (the tab button still gets
            // its tap), and only while a hand-off hole is open.
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .global).onEnded { value in
                    guard let target = handOff, target.hole.contains(value.location),
                          let step = steps.first(where: { $0.id == target.stepID }) else { return }
                    if target.endsTour { completeHandOff(step) } else { onAction(step) }
                },
                including: handOff == nil ? .subviews : .all
            )
            .overlayPreferenceValue(TourAnchorKey.self) { anchors in
                GeometryReader { safe in
                    GeometryReader { proxy in
                        let rects = Self.resolve(anchors, in: proxy)
                        if isPresented {
                            // A fresh layer per presentation, so its frozen steps and
                            // index start over every time the tour opens.
                            TourLayer(
                                steps: steps,
                                rects: rects,
                                size: proxy.size,
                                safeInsets: safe.safeAreaInsets,
                                globalOrigin: proxy.frame(in: .global).origin,
                                showsIntro: showsIntro,
                                startAt: startAt,
                                numbering: numbering,
                                driver: driver,
                                finish: finish,
                                handOff: completeHandOff,
                                action: onAction,
                                reportHandOff: { handOff = $0 }
                            )
                            // A new session (replay, next chapter) gets a new layer even
                            // when `isPresented` never went false in between, so no
                            // frozen steps or index survive from the last run.
                            .id(driver?.session ?? 0)
                            .transition(.opacity)
                        }
                    }
                    .ignoresSafeArea()
                }
            }
            .onChange(of: isPresented) { _, presented in
                if !presented {
                    handOff = nil
                    driver?.report(stepID: nil, anchor: nil)
                }
            }
    }

    private static func resolve(_ anchors: [TourAnchorID: Anchor<CGRect>], in proxy: GeometryProxy) -> [TourAnchorID: CGRect] {
        anchors.mapValues { proxy[$0] }
    }

    private func completeHandOff(_ step: Step) {
        guard isPresented else { return }
        onHandOff(step)
        finish(.completed)
    }

    private func finish(_ outcome: TourOutcome) {
        guard isPresented else { return }
        handOff = nil
        withAnimation(.easeOut(duration: 0.2)) { isPresented = false }
        onFinish(outcome)
    }
}

// MARK: - Layer

private enum TourStepStyle {
    case info, center, handOff, action, optionalAction, demo

    init(_ raw: String) {
        switch raw {
        case "center": self = .center
        case "handOff": self = .handOff
        case "action": self = .action
        case "optionalAction": self = .optionalAction
        case "demo": self = .demo
        default: self = .info
        }
    }

    /// The hole lets taps through to the real element.
    var passesTaps: Bool { self == .handOff || self == .action || self == .optionalAction }
}

private enum TourMetrics {
    /// How far the undimmed hole reaches past the target, and its corner radius.
    static let holePadding: CGFloat = 8
    static let holeRadius: CGFloat = 14
    /// The white ring sits 4pt outside the target, inside the hole.
    static let ringOutset: CGFloat = 4
    static let gutter: CGFloat = 16
    static let bubbleMaxWidth: CGFloat = 300
    /// A docked card (a `.center` step) spans the screen above the tab bar.
    static let dockMaxWidth: CGFloat = 420
    /// The tour's opening card ("Quick tour") sits in the middle, with a big Genie.
    static let centerMaxWidth: CGFloat = 340
    static let centerGenieSize: CGFloat = 64
    static let gap: CGFloat = 12
    static let genieSize: CGFloat = 40
    static let genieInset: CGFloat = 16
    /// The scrim over a spotlight, and the lighter one under a docked card, which
    /// introduces the page behind it and so lets it show through.
    static let scrimOpacity: Double = 0.7
    static let dockedScrimOpacity: Double = 0.35
}

private struct TourLayer<Step: TourStepRepresentable>: View {
    let steps: [Step]
    let rects: [TourAnchorID: CGRect]
    let size: CGSize
    let safeInsets: EdgeInsets
    let globalOrigin: CGPoint
    let showsIntro: Bool
    /// Index (into the kept steps) to open on; 0 normally, later for debug captures.
    let startAt: Int
    let numbering: TourNumbering?
    let driver: TourDriver?
    let finish: (TourOutcome) -> Void
    let handOff: (Step) -> Void
    let action: (Step) -> Void
    let reportHandOff: (HandOffTarget?) -> Void

    /// The steps that survived the on-screen check, latched when the tour opens.
    @State private var resolved: [Step]?
    @State private var index = 0
    @State private var bubbleHeight: CGFloat = 150
    @AccessibilityFocusState private var bubbleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private var paused: Bool { driver?.isPaused ?? false }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let resolved, resolved.indices.contains(index), !paused {
                ZStack(alignment: .topLeading) {
                    stepView(resolved[index], in: resolved)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                // Reduce Motion: swap whole steps with a crossfade instead of
                // springing the hole, ring and card from one target to the next.
                .id(reduceMotion ? index : 0)
                .transition(.opacity)
            }
            // Genie's finger, above the scrim and the card. Outside the step's
            // subtree, so a tap made just before `advance()` plays out in full.
            if resolved != nil, !paused {
                if let marker = driver?.tapMarker, let point = tapPoint(.anchor(marker, .center)) {
                    TourTouchMarker(rests: true)
                        .id(marker)
                        .position(point)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if let tap = driver?.lastTap, let point = tapPoint(tap.target) {
                    TourTouchMarker(rests: false)
                        .id(tap.id)
                        .position(point)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onAppear(perform: freeze)
        .onChange(of: handOffTarget, initial: true) { _, target in reportHandOff(paused ? nil : target) }
        .onChange(of: paused) { _, isPaused in reportHandOff(isPaused ? nil : handOffTarget) }
        .onChange(of: index) { _, _ in reportCurrent() }
        .onChange(of: driver?.advanceRequests ?? 0) { _, _ in
            if let resolved { advance(in: resolved) }
        }
        .task(id: index) {
            // Let the card land before VoiceOver moves to it.
            try? await Task.sleep(for: .milliseconds(350))
            bubbleFocused = true
        }
    }

    // MARK: Steps

    private func freeze() {
        guard resolved == nil else { return }
        // Keep a step whose target is on the page at all: one below the fold is
        // scrolled into view by its screen (it watches `driver`) when its turn comes.
        let kept = steps.filter { step in
            if TourStepStyle(step.kind.rawValue) == .center { return true }
            guard let rect = target(of: step) else { return false }
            return rect.width > 0 && rect.height > 0
        }
        resolved = kept
        if kept.isEmpty { finish(.completed) } else { index = min(max(startAt, 0), kept.count - 1) }
        reportCurrent()
    }

    private func reportCurrent() {
        guard let resolved, resolved.indices.contains(index) else { return }
        let step = resolved[index]
        driver?.report(stepID: step.id, anchor: step.anchor.flatMap(TourAnchorID.init(rawValue:)))
    }

    private func target(of step: Step) -> CGRect? {
        guard let raw = step.anchor, let id = TourAnchorID(rawValue: raw), var rect = rects[id] else { return nil }
        // A page section taller than the visible area (the daily check-in) would
        // otherwise run its hole down over the tab bar: stop it above the bar.
        // (The raised Start disc pokes above the bar, so it doesn't set the line.)
        if !Self.tabAnchors.contains(id),
           let barTop = Self.tabAnchors.filter({ $0 != .startDisc }).compactMap({ rects[$0]?.minY }).min(),
           rect.maxY > barTop - TourMetrics.holePadding {
            rect.size.height = max(0, barTop - TourMetrics.holePadding * 2 - rect.minY)
        }
        return rect
    }

    private static var tabAnchors: [TourAnchorID] { [.programTab, .nutritionTab, .youTab, .startDisc] }

    /// The top of the tab bar (the raised Start disc included), if it's on screen.
    private var tabBarTop: CGFloat? {
        Self.tabAnchors.compactMap { rects[$0] }.filter { $0.height > 0 }.map(\.minY).min()
    }

    /// Where Genie's finger lands for a tap target, in this layer's coordinates.
    private func tapPoint(_ target: TourTap.Target) -> CGPoint? {
        switch target {
        case let .anchor(id, unit):
            guard let rect = rects[id], rect.width > 0, rect.height > 0 else { return nil }
            return CGPoint(x: rect.minX + rect.width * unit.x, y: rect.minY + rect.height * unit.y)
        case let .frame(frame):
            guard frame.width > 0 || frame.height > 0 else { return nil }
            return CGPoint(x: frame.midX - globalOrigin.x, y: frame.midY - globalOrigin.y)
        }
    }

    private var stepAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.45, dampingFraction: 0.86)
    }

    private func advance(in steps: [Step]) {
        if index + 1 >= steps.count {
            finish(.completed)
        } else {
            withAnimation(stepAnimation) { index += 1 }
        }
    }

    /// The live hand-off hole in global coordinates, while a hand-off step shows.
    private var handOffTarget: HandOffTarget? {
        guard let resolved, resolved.indices.contains(index) else { return nil }
        let step = resolved[index]
        let style = TourStepStyle(step.kind.rawValue)
        guard style.passesTaps, let rect = target(of: step) else { return nil }
        let hole = rect.insetBy(dx: -TourMetrics.holePadding, dy: -TourMetrics.holePadding)
        return HandOffTarget(hole: hole.offsetBy(dx: globalOrigin.x, dy: globalOrigin.y), stepID: step.id,
                             endsTour: style == .handOff)
    }

    // MARK: Step view

    @ViewBuilder
    private func stepView(_ step: Step, in steps: [Step]) -> some View {
        let style = TourStepStyle(step.kind.rawValue)
        // An info step whose target has gone (scrolled away, view swapped) falls
        // back to a docked card rather than pointing at nothing.
        let spot: CGRect? = style == .center ? nil : target(of: step)
        // No target: the card introduces the page, so it docks above the tab bar
        // over a lighter scrim instead of sitting in the middle of what it describes.
        let docked = spot == nil
        let hasIntro = showsIntro && steps.first.map { TourStepStyle($0.kind.rawValue) == .center } == true
        let isIntro = hasIntro && index == 0
        // The whole tour's opening card (Home's "intro") is the one centred card:
        // nothing behind it to read yet. Every other targetless card, the Nutrition
        // chapter's intro included, docks above the tab bar so its page shows.
        let centered = docked && isIntro && step.id == "intro"
        let isLast = index == steps.count - 1
        let counted = numbering?.total ?? steps.count - (hasIntro ? 1 : 0)
        let number = index + 1 - (hasIntro ? 1 : 0) + (numbering?.offset ?? 0)
        let eyebrow = isIntro ? "Quick tour" : "Step \(number) of \(counted)"
        let passThrough = style.passesTaps && spot != nil

        let hole = spot.map { $0.insetBy(dx: -TourMetrics.holePadding, dy: -TourMetrics.holePadding) }
            ?? CGRect(x: size.width / 2, y: size.height / 2, width: 0, height: 0)

        // The dimming. Never hit-tested: touches are the catcher's business.
        TourScrimShape(hole: hole)
            .fill(Color.black.opacity(docked && !centered ? TourMetrics.dockedScrimOpacity : TourMetrics.scrimOpacity),
                  style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            .accessibilityHidden(true)

        // Swallows every touch, taps and drags alike: the backdrop never ends the
        // tour (only the card's buttons do), and the page can't be scrolled or
        // tapped away from under the spotlight. Genie's demos drive the screen in
        // code, so they're unaffected. On a pass-through step (hand-off, action) the
        // catcher has the same hole as the scrim, so a touch there reaches the real
        // element; everywhere else it stops here.
        Color.clear
            .contentShape(TourScrimShape(hole: passThrough ? hole : .zero), eoFill: true)
            .gesture(DragGesture(minimumDistance: 0))
            .accessibilityHidden(true)

        if let spot {
            let ring = spot.insetBy(dx: -TourMetrics.ringOutset, dy: -TourMetrics.ringOutset)
            RoundedRectangle(cornerRadius: TourMetrics.holeRadius - TourMetrics.ringOutset, style: .continuous)
                .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                .frame(width: ring.width, height: ring.height)
                .offset(x: ring.minX, y: ring.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
        }

        let placement = bubblePlacement(target: spot, centered: centered)
        let mood: GenieMood = isIntro ? .wave : (isLast ? .cheer : .idle)

        bubble(
            text: step.text,
            eyebrow: eyebrow,
            centered: centered,
            width: placement.width,
            genieSide: placement.genieSide,
            mood: mood,
            secondary: (isIntro ? "Not now" : "Skip tour", { finish(.skipped) }),
            primary: primaryAction(style: style, step: step, isIntro: isIntro, isLast: isLast, steps: steps),
            modal: !passThrough
        )
        .offset(x: placement.origin.x, y: placement.origin.y)
    }

    private func primaryAction(style: TourStepStyle, step: Step, isIntro: Bool, isLast: Bool, steps: [Step]) -> (String, () -> Void)? {
        if isIntro { return ("Let's go", { advance(in: steps) }) }
        switch style {
        case .handOff:
            // VoiceOver activates elements without a touch, so the pass-through tap
            // never registers; give it an explicit way through instead.
            return voiceOverEnabled ? ("Open", { handOff(step) }) : nil
        case .action:
            return voiceOverEnabled ? ("Next", { advance(in: steps) }) : nil
        case .demo:
            guard driver?.demoReady ?? true else { return nil }
        default:
            break
        }
        return (isLast ? "Done" : "Next", { advance(in: steps) })
    }

    // MARK: Placement

    private struct Placement {
        var origin: CGPoint
        var width: CGFloat
        var genieSide: HorizontalEdge
    }

    private func bubblePlacement(target: CGRect?, centered: Bool = false) -> Placement {
        let gutter = TourMetrics.gutter
        let lift = TourMetrics.genieSize / 2
        // Keep the whole card (Genie's overhang included) on screen.
        let minTop = safeInsets.top + gutter / 2 + lift

        if target == nil, centered {
            // The opening card: in the middle of the screen, as it always was.
            let width = min(TourMetrics.centerMaxWidth, size.width - gutter * 2)
            let y = max(safeInsets.top + TourMetrics.centerGenieSize / 2 + gutter, (size.height - bubbleHeight) / 2)
            return Placement(origin: CGPoint(x: (size.width - width) / 2, y: y), width: width, genieSide: .leading)
        }
        guard let target else {
            // Docked: compact, full width, just above the tab bar (or the bottom
            // safe area when the bar is hidden), so the page stays in view.
            let width = min(TourMetrics.dockMaxWidth, size.width - gutter * 2)
            let dockBottom = tabBarTop ?? (size.height - safeInsets.bottom)
            let top = max(minTop, dockBottom - TourMetrics.gap - bubbleHeight)
            return Placement(origin: CGPoint(x: (size.width - width) / 2, y: top), width: width, genieSide: .leading)
        }

        let width = min(TourMetrics.bubbleMaxWidth, size.width - gutter * 2)
        let ring = target.insetBy(dx: -TourMetrics.ringOutset, dy: -TourMetrics.ringOutset)
        let maxTop = max(minTop, size.height - safeInsets.bottom - gutter / 2 - bubbleHeight)

        // Right below the target, or right above it: take whichever side fits and has
        // more room, so the card never sits on the spotlit element.
        let belowTop = ring.maxY + TourMetrics.gap
        let aboveTop = ring.minY - TourMetrics.gap - bubbleHeight
        let fitsBelow = belowTop <= maxTop
        let fitsAbove = aboveTop >= minTop
        let top: CGFloat
        if fitsBelow && (!fitsAbove || maxTop - belowTop >= aboveTop - minTop) {
            top = belowTop
        } else if fitsAbove {
            top = aboveTop
        } else {
            // A target too tall for either side (a long list): pin the card to the
            // screen edge on the roomier side, covering as little of it as possible.
            let spaceBelow = size.height - safeInsets.bottom - ring.maxY
            let spaceAbove = ring.minY - safeInsets.top
            top = spaceBelow >= spaceAbove ? maxTop : minTop
        }

        let left = min(max(target.midX - width / 2, gutter), size.width - gutter - width)

        // Genie hangs over the card's top edge, which below a small target is the
        // target itself. Take the leading corner unless that's the one in the way.
        func genieBox(_ side: HorizontalEdge) -> CGRect {
            let x = side == .leading
                ? left + TourMetrics.genieInset
                : left + width - TourMetrics.genieInset - TourMetrics.genieSize
            return CGRect(x: x, y: top - lift, width: TourMetrics.genieSize, height: TourMetrics.genieSize)
        }
        let side: HorizontalEdge = genieBox(.leading).intersects(ring) && !genieBox(.trailing).intersects(ring)
            ? .trailing : .leading

        return Placement(origin: CGPoint(x: left, y: top), width: width, genieSide: side)
    }

    // MARK: Bubble

    private func bubble(
        text: String,
        eyebrow: String,
        centered: Bool = false,
        width: CGFloat,
        genieSide: HorizontalEdge,
        mood: GenieMood,
        secondary: (String, () -> Void),
        primary: (String, () -> Void)?,
        modal: Bool
    ) -> some View {
        let genieSize = centered ? TourMetrics.centerGenieSize : TourMetrics.genieSize
        let genieAlignment: Alignment = centered ? .top : (genieSide == .leading ? .topLeading : .topTrailing)

        return VStack(alignment: centered ? .center : .leading, spacing: 0) {
            Text(eyebrow)
                .intentText(.eyebrow)
                .foregroundStyle(Color.intent.mutedForeground)
                .accessibilityHidden(true)
            Text(text)
                .intentText(.body)
                .foregroundStyle(Color.intent.foreground)
                .multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityLabel("\(eyebrow). \(text)")
                .accessibilityFocused($bubbleFocused)
            HStack(spacing: 12) {
                Button(secondary.0, action: secondary.1)
                    .buttonStyle(TourTextButtonStyle())
                Spacer(minLength: 0)
                if let primary {
                    Button(primary.0, action: primary.1)
                        .buttonStyle(TourPillButtonStyle())
                }
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 20)
        // Genie is `size * 214 / 150` tall and hangs half his width above the card,
        // so clear the part of him that sits inside it (his tail) plus a gap.
        .padding(.top, genieSize * 214 / 150 - genieSize / 2 + 12)
        .padding(.bottom, 14)
        .frame(width: width, alignment: centered ? .center : .leading)
        .background(Color.intent.card, in: RoundedRectangle(cornerRadius: IntentRadius.notice, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: IntentRadius.notice, style: .continuous)
                .strokeBorder(Color.intent.cardBorder, lineWidth: IntentMetrics.hairline)
        )
        .overlay(alignment: genieAlignment) {
            GenieView(size: genieSize, mood: mood)
                .padding(.horizontal, centered ? 0 : TourMetrics.genieInset)
                .offset(y: -genieSize / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { bubbleHeight = geo.size.height }
                    .onChange(of: geo.size.height) { _, height in bubbleHeight = height }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(modal ? .isModal : [])
        .accessibilityAction(.escape) { finish(.dismissed) }
    }
}

// MARK: - Pieces

/// The scrim: the whole rect minus a continuous rounded hole (even-odd), with the
/// hole animatable so it springs from one target to the next.
struct TourScrimShape: Shape {
    var hole: CGRect

    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if hole.width > 0.5, hole.height > 0.5 {
            let r = min(TourMetrics.holeRadius, hole.width / 2, hole.height / 2)
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: r, height: r), style: .continuous)
        }
        return path
    }
}

/// Genie's finger when it taps something itself in a demo: a glowing fingertip
/// lands (in from slightly large), presses down (~0.22s in, `TourDriver.tapLandsAfter`),
/// springs back up and sends two rings rippling out. A one-shot (`rests: false`,
/// `TourDriver.tap(at:)`) then fades, ~1.1s in all; a resting one
/// (`TourDriver.tapMarker`) stays and ripples again every 1.3s until removed.
private struct TourTouchMarker: View {
    let rests: Bool

    @State private var landed = false
    @State private var pressed = false
    @State private var gone = false
    /// Each pulse re-creates the rings, which ripple out as they appear.
    @State private var pulses = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // The shine: a soft white glow that swells as the finger presses.
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0)],
                                     center: .center, startRadius: 2, endRadius: 36))
                .frame(width: 72, height: 72)
                .scaleEffect(pressed ? 1.2 : 1)
            if pulses > 0, !reduceMotion {
                Group {
                    TourRippleRing(delay: 0, maxScale: 2.6, lineWidth: 2)
                    TourRippleRing(delay: 0.14, maxScale: 1.9, lineWidth: 1.5)
                }
                .id(pulses)
            }
            // The fingertip.
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 26, height: 26)
                .shadow(color: Color.white.opacity(0.8), radius: 10)
                .shadow(color: Color.black.opacity(0.35), radius: 6, y: 2)
                .scaleEffect(pressed ? 0.78 : (landed ? 1 : 1.4))
        }
        .frame(width: 80, height: 80)
        .opacity(gone ? 0 : (landed ? 1 : 0))
        .task { await play() }
    }

    @MainActor
    private func play() async {
        withAnimation(.easeOut(duration: 0.12)) { landed = true }
        guard await pause(100) else { return }
        withAnimation(.easeIn(duration: 0.12)) { pressed = true }
        guard await pause(120) else { return }
        pulses += 1
        withAnimation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.spring(response: 0.3, dampingFraction: 0.55)) {
            pressed = false
        }
        if rests {
            while await pause(1300) { pulses += 1 }
        } else {
            guard await pause(560) else { return }
            withAnimation(.easeOut(duration: 0.3)) { gone = true }
        }
    }

    /// Sleeps; false once the marker is gone (the task was cancelled).
    private func pause(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }
}

/// One ring of the touch marker's ripple: grows and fades out as it appears.
private struct TourRippleRing: View {
    let delay: Double
    let maxScale: CGFloat
    let lineWidth: CGFloat
    @State private var out = false

    var body: some View {
        Circle()
            .stroke(Color.white, lineWidth: lineWidth)
            .frame(width: 30, height: 30)
            .scaleEffect(out ? maxScale : 0.8)
            .opacity(out ? 0 : 0.85)
            .onAppear {
                withAnimation(.easeOut(duration: 0.85).delay(delay)) { out = true }
            }
    }
}

/// Compact white pill (Next / Done / Let's go).
private struct TourPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.intent(14, .semibold))
            .lineLimit(1)
            .foregroundStyle(Color.intent.primaryForeground)
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .background(Capsule().fill(Color.intent.primary.opacity(configuration.isPressed ? 0.85 : 1)))
            .contentShape(Capsule())
            .padding(.vertical, 2)
    }
}

/// Muted text button (Skip tour / Not now), with a full 44pt tap target.
private struct TourTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.intent(14, .medium))
            .lineLimit(1)
            .foregroundStyle(Color.intent.mutedForeground.opacity(configuration.isPressed ? 0.6 : 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

// MARK: - Preview

private struct TourPreviewScreen: View {
    @State private var showing = true
    @State private var log = "Tour running"
    @State private var tab = 0

    private let steps: [TourOverlayStep] = [
        .init(id: "intro", kind: .center, anchor: nil, text: "I've set up your first week. Quick look around?"),
        .init(id: "today", kind: .info, anchor: .todayHero, text: "Today's session is ready. Tap Start when you're at the gym."),
        .init(id: "dailyCheckin", kind: .info, anchor: .dailyCheckin, text: "One tap a day keeps your plan tuned to you."),
        // Not on screen in this preview, so it's dropped when the tour opens.
        .init(id: "nutrition", kind: .info, anchor: .nutritionTab, text: "Your nutrition lives here."),
        .init(id: "calibration", kind: .center, anchor: nil, text: "This week I'm just watching how you train. I'll prep a quick briefing before each session, and after a week you can ask me for your review."),
        .init(id: "programTab", kind: .handOff, anchor: .programTab, text: "Your whole week lives here. Tap to have a look."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Today").intentText(.screenTitle).foregroundStyle(Color.intent.foreground)
                RoundedRectangle(cornerRadius: IntentRadius.hero, style: .continuous)
                    .fill(Color.intent.card)
                    .frame(height: 210)
                    .tourAnchor(.todayHero)
                RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                    .fill(Color.intent.secondary)
                    .frame(height: 64)
                    .tourAnchor(.weekStrip)
                RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                    .fill(Color.intent.card)
                    .frame(height: 84)
                    .tourAnchor(.dailyCheckin)
                Text(log).intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                Button("Replay tour") { showing = true }
                    .buttonStyle(.intentOutline)
                Spacer(minLength: 0)
            }
            .padding(IntentSpacing.gutter)

            HStack(spacing: 0) {
                tabItem("Today", 0)
                tabItem("Program", 1).tourAnchor(.programTab)
                tabItem("You", 2)
            }
            .background(Color.intent.card.ignoresSafeArea(edges: .bottom))
        }
        .background(Color.intent.background.ignoresSafeArea())
        .navigationTour(
            steps: steps,
            isPresented: $showing,
            onFinish: { log = "Finished: \($0.rawValue)" },
            onHandOff: { log = "Handed off at \($0.id)" }
        )
    }

    private func tabItem(_ title: String, _ i: Int) -> some View {
        Button(title) {
            tab = i
            log = "Opened \(title)"
        }
        .font(.intent(11, .medium))
        .foregroundStyle(tab == i ? Color.intent.foreground : Color.intent.mutedForeground)
        .frame(maxWidth: .infinity, minHeight: IntentMetrics.tabBarHeight)
    }
}

#Preview("Navigation tour") {
    TourPreviewScreen()
}
#endif
