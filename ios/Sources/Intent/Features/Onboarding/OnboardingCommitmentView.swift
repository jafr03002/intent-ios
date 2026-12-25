import IntentCore
import IntentDesign
import SwiftUI

/// "Start day" (the Nov 2026 review's scroll picker; replaces CommitmentScreen's
/// option cards). Each day is one big row - the month over a huge date, the weekday,
/// the session and what it trains. Rows snap to the middle; the middle day is the
/// pick, and the button follows it. Days slide up behind the fixed title and fade.
/// The first week scrolls freely; "Pick a later date" opens the rest of the 30-day
/// window. The first day with a real session is tagged Recommended and opened on.
struct OnboardingCommitmentView: View {
    let program: IntentCore.Program
    let isSaving: Bool
    let error: String?
    let onConfirm: (Date) -> Void

    private let today: Date
    private let calendar: Calendar
    private let recommended: Int

    @State private var showAll: Bool
    @State private var centred: Int
    @State private var didOpen = false

    private static let firstWeek = 7
    private static let lastOffset = 30
    private static let rowHeight: CGFloat = 170
    private static let gateHeight: CGFloat = 110
    /// Where the title block ends, measured from the top of the scroll area. It moves
    /// down when larger text or a narrow phone gives the title more lines.
    @State private var headerBottom: CGFloat = 150

    init(program: IntentCore.Program, isSaving: Bool, error: String?, initialPickingOther: Bool = false,
         now: Date = Date(), onConfirm: @escaping (Date) -> Void) {
        self.program = program; self.isSaving = isSaving; self.error = error; self.onConfirm = onConfirm
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        calendar = cal
        let start = cal.startOfDay(for: now)
        today = start
        let rec = PresentationDeck.recommendedStartOffset(program: program, today: start, calendar: cal)
        recommended = rec
        _showAll = State(initialValue: initialPickingOther)
        _centred = State(initialValue: rec)
    }

    private func date(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            // The snap point: halfway down the space under the title.
            let snapCentre = headerBottom + (height - headerBottom) / 2
            // The same point on screen: rows measure themselves globally, which is
            // immune to the scroll view's safe-area padding.
            let globalSnap = geo.frame(in: .global).minY + snapCentre
            ZStack(alignment: .top) {
                Color.intent.background.ignoresSafeArea()
                OnboardingLetterWash(bookend: false)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(0..<(showAll ? Self.lastOffset + 1 : Self.firstWeek), id: \.self) { i in
                                    row(i, snapCentre: globalSnap) {
                                        withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(i, anchor: .top) }
                                    }
                                    .id(i)
                                }
                            }
                            .scrollTargetLayout()
                            if !showAll {
                                gate {
                                    showAll = true
                                    DispatchQueue.main.async {
                                        withAnimation(.easeOut(duration: 0.4)) { proxy.scrollTo(Self.firstWeek, anchor: .top) }
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    // Row tops align here, which puts their middles on the snap point.
                    .safeAreaPadding(.top, snapCentre - Self.rowHeight / 2)
                    .safeAreaPadding(.bottom, max(0, height - snapCentre - Self.rowHeight / 2))
                    .mask(fade(height: height))
                    .onPreferenceChange(RowMidKey.self) { mids in
                        guard let nearest = mids.min(by: { abs($0.value - globalSnap) < abs($1.value - globalSnap) })?.key,
                              nearest != centred else { return }
                        centred = nearest
                    }
                    .onChange(of: headerBottom) { proxy.scrollTo(recommended, anchor: .top) }
                    .task {
                        guard !didOpen else { return }
                        didOpen = true
                        proxy.scrollTo(recommended, anchor: .top)
                    }
                }
                header.allowsHitTesting(false)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            OnboardingLetterDock(
                label: centred == 0 ? "Start today" : "Start \(Self.format(date(centred), "EEE d MMM"))",
                disabled: isSaving,
                onNext: { onConfirm(date(centred)) }
            ) {
                if let error {
                    Text(error).font(.intent(13)).foregroundStyle(Color.intent.destructiveText).padding(.top, 12)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingPageHead(title: "Start day", parts: [.fact("When do you want to start?"),
                                                           .plain(" I'll line your first week up from there.")])
                // The days need the rest of the screen.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerBottom = max(150, $0 + 40) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 40)
    }

    /// Clear under the title, solid through the middle, gone again above the button.
    private func fade(height: CGFloat) -> some View {
        let top = headerBottom
        return LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: max(0, (top - 20) / height)),
            .init(color: .black, location: min(1, (top + 110) / height)),
            .init(color: .black, location: max(0, 1 - 90 / height)),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    private func row(_ i: Int, snapCentre: CGFloat, onTap: @escaping () -> Void) -> some View {
        let d = date(i)
        let session = PresentationDeck.session(on: d, program: program, calendar: calendar)
        return Button(action: onTap) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.format(d, "MMM").uppercased())
                        .font(.intent(13, .medium)).tracking(2.6).foregroundStyle(Color.intent.mutedForeground)
                        .padding(.leading, 6)
                    Text("\(calendar.component(.day, from: d))")
                        .font(.intent(104, .light)).tracking(-5).monospacedDigit()
                        .lineLimit(1).fixedSize()
                }
                .frame(minWidth: 122, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    if i == 0 || i == recommended {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { tags(i) }
                            VStack(alignment: .leading, spacing: 4) { tags(i) }
                        }
                        .padding(.bottom, 2)
                    }
                    Text(Self.format(d, "EEEE")).font(.intent(15, .light)).foregroundStyle(Color.intent.mutedForeground)
                    Text(session?.label ?? "Rest").font(.intent(30, .light)).tracking(-0.6).lineLimit(1)
                        .foregroundStyle(session == nil ? Color.intent.mutedForeground : Color.intent.foreground)
                    Text(session.map { PresentationDeck.capitalise($0.focus) } ?? "A day off")
                        .font(.intent(14, .light)).foregroundStyle(Color.intent.mutedForeground)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(height: Self.rowHeight)
            .gridTextSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(GeometryReader { g in
            Color.clear.preference(key: RowMidKey.self, value: [i: g.frame(in: .global).midY])
        })
        // Full size on the snap point, shrinking and dimming with distance.
        .visualEffect { [rowHeight = Self.rowHeight] content, proxy in
            let mid = proxy.frame(in: .global).midY
            let t = min(abs(mid - snapCentre) / (rowHeight * 2.2), 1)
            return content
                .scaleEffect(1 - t * 0.42, anchor: .leading)
                .offset(y: (mid > snapCentre ? -1 : 1) * t * 18)
                .opacity(1 - t * 0.78)
        }
        .accessibilityLabel("\(Self.format(d, "EEEE d MMMM")), \(session?.label ?? "rest day")\(i == 0 ? ", today" : "")\(i == recommended ? ", recommended" : "")")
        .accessibilityAddTraits(i == centred ? .isSelected : [])
    }

    @ViewBuilder
    private func tags(_ i: Int) -> some View {
        if i == 0 {
            Text("TODAY").font(.intent(10, .semibold)).tracking(1.2).foregroundStyle(Color.intent.mutedForeground)
                .lineLimit(1).fixedSize()
        }
        if i == recommended {
            Text("RECOMMENDED").font(.intent(10, .semibold)).tracking(0.8).foregroundStyle(Color.black)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.intent.sessionsCyan))
        }
    }

    private func gate(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text("Pick a later date").font(.intent(15, .light))
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Color.intent.foreground)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Capsule().fill(Color.intent.card))
            .overlay(Capsule().strokeBorder(Color.intent.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(height: Self.gateHeight)
    }

    /// date-fns `format` patterns in English.
    static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = pattern
        return f.string(from: date)
    }
}

/// Each visible row's middle, in the scroll view's space, keyed by day offset.
private struct RowMidKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}
