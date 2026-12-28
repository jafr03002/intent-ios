import IntentCore
import IntentDesign
import SwiftUI

/// The user's generated plan, as variant B ("Your plan") and E's letter line show it.
struct PaywallPlanSummary: Hashable {
    var name: String?
    /// "80 kg"
    let goal: String
    /// "June"
    let date: String
    /// Weight line: today, the next milestone (estimated), the goal.
    let start: String
    let milestone: String
    /// Stat band.
    let phase: String
    let days: String
    let kcal: String

    static let sample = PaywallPlanSummary(name: "Sam", goal: "80 kg", date: "June", start: "74 kg",
                                           milestone: "77 kg", phase: "Bulk", days: "4", kcal: "2,850")
}

/// Intent Pro paywall (prototype: Lavish "Intent paywall", five layouts A–E). Black,
/// the deck's storm wash, one white pill. Every layout shares the close button, the
/// plan model, the button block and the Restore / Terms / Privacy footer.
struct PaywallScreen: View {
    var variant: PaywallVariant = .live
    var summary: PaywallPlanSummary?
    var onClose: () -> Void = {}
    var onUnlocked: () -> Void = {}
    /// D's carousel turns itself every 3.8s; off for the CI screenshots.
    var autoAdvance = true
    /// The first check-in is just done: C leads with "Unlock the full Intent app".
    var afterFirstCheckin = false
    /// "80 kg", for "Your road to 80 kg, coached every week." (nil: no weight goal).
    var goalText: String?
    /// CI's screenshot of the App Store not answering.
    var pricesFail = false
    /// CI's screenshot of the line someone losing weight sees; nil reads their goal.
    var cutting: Bool?

    @Environment(AppServices.self) private var services
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: PaywallModel?
    @State private var appeared = false
    @State private var closeVisible = false
    @State private var showAllPlans = false
    @State private var page = 0
    /// iPhone SE, and iPads (which run the app at that size): C tightens up so the plans'
    /// prices show without scrolling.
    @State private var isShort = false
    /// C4's switch; opens on Pro.
    @State private var showPro = true
    /// The selected plan's ring, shared across C's columns so it slides on a tap.
    @Namespace private var planRing

    private var showsCutLine: Bool { cutting ?? (launcher?.profile?.isCutting == true) }
    private var plan: PaywallPlanSummary { summary ?? .sample }
    // For the usage statistics.
    private var source: AnalyticsEvent.PaywallSource { afterFirstCheckin ? .firstCheckin : .settings }
    private var layout: AnalyticsEvent.PaywallLayout { .init(rawValue: variant.rawValue) ?? .other }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.intent.background.ignoresSafeArea()
            if variant == .single {
                IntentEclipseBackdrop()
            } else {
                // The dashboard's live metallic wash, placed like the check-in popups'.
                DashboardWash()
                    .frame(maxWidth: .infinity)
                    .frame(height: 520)
                    .ignoresSafeArea(edges: [.top, .horizontal])
            }
            if let model { content(model) }
            topBar
        }
        .hidesIntentTabBar()
        .onGeometryChange(for: Bool.self) {
            $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 720
        } action: { isShort = $0 }
        .task {
            guard model == nil else { return }
            let m = PaywallModel(isMock: services.isMock, pricesFail: pricesFail, onUnlocked: onUnlocked)
            model = m
            appeared = true
            Analytics.capture(.paywallViewed(source, layout))
            await m.load()
        }
        .task {
            // The close button arrives a beat after the page (always visible, never hidden).
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 900))
            withAnimation(.easeOut(duration: 0.3)) { closeVisible = true }
        }
    }

    // MARK: Layouts

    @ViewBuilder private func content(_ m: PaywallModel) -> some View {
        VStack(spacing: 0) {
            if variant == .carousel {
                carousel
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        switch variant {
                        case .timeline: timelineBody(m)
                        case .yourPlan: yourPlanBody(m)
                        case .compare: compareBody(m)
                        case .compareCards: compareCardsBody(m)
                        case .compareRows: compareRowsBody(m)
                        case .compareToggle: compareToggleBody(m)
                        case .single: singleBody(m)
                        case .carousel: EmptyView()
                        }
                    }
                    .padding(.horizontal, IntentSpacing.gutter)
                    .padding(.top, isShort ? 52 : 58)
                    .padding(.bottom, isShort ? 4 : 12)
                    .frame(minHeight: variant == .single ? 560 : nil, alignment: .bottom)
                }
                .scrollIndicators(.hidden)
            }
            bottomBlock(m)
        }
    }

    /// A: headline, four benefit rows, two plan cards, the honest trial timeline.
    @ViewBuilder private func timelineBody(_ m: PaywallModel) -> some View {

        Text(PaywallCopy.headline)
            .intentText(.screenTitle).foregroundStyle(Color.intent.foreground)
            .fixedSize(horizontal: false, vertical: true)
            .staggered(1, appeared: appeared)
            .padding(.bottom, 24)
        benefitList.padding(.bottom, 28)
        eyebrow("Choose your plan")
        planCards(m).staggered(6, appeared: appeared)
        if m.selectedPlan.trialDays > 0 {
            trialTimeline(m).padding(.top, 16).transition(.opacity)
        }
    }

    /// B: their own plan first (peak investment), then the pitch.
    @ViewBuilder private func yourPlanBody(_ m: PaywallModel) -> some View {

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your plan is ready").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
                (Text(plan.goal).foregroundStyle(Color.intent.foreground)
                    + Text(" by ").foregroundStyle(Color.intent.mutedForeground)
                    + Text(plan.date).foregroundStyle(Color.intent.foreground))
                    .font(.intent(26, .light)).tracking(-0.5)
                weightLine.padding(.top, 10)
            }
            .padding(20)
            IntentDivider()
            HStack(spacing: 0) {
                stat(plan.phase, "Phase")
                IntentDivider(.vertical)
                stat(plan.days, "Days / wk")
                IntentDivider(.vertical)
                stat(plan.kcal, "Kcal / day")
            }
            .frame(height: 64)
        }
        .intentSurface(radius: IntentRadius.hero)
        .staggered(1, appeared: appeared)
        .padding(.bottom, 24)
        eyebrow("Pro keeps it on track")
        chips.staggered(2, appeared: appeared).padding(.bottom, 24)
        eyebrow("Choose your plan")
        planCards(m).staggered(3, appeared: appeared)
    }

    /// C: what free keeps, what Pro adds.
    @ViewBuilder private func compareBody(_ m: PaywallModel) -> some View {
        compareHeadline
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("Free").intentText(.caps).foregroundStyle(Color.intent.mutedForeground).gridTextSize().frame(width: 48)
                Text("Pro").intentText(.caps).foregroundStyle(Color.intent.sessionsCyan).gridTextSize().frame(width: 48)
            }
            .padding(.horizontal, IntentSpacing.rowInset).padding(.top, 10).padding(.bottom, 2)
            ForEach(Array(PaywallCopy.comparison.enumerated()), id: \.offset) { i, row in
                if i > 0 { IntentDivider().padding(.leading, IntentSpacing.rowInset) }
                HStack {
                    Text(row.title).intentText(.rowTitle).foregroundStyle(Color.intent.foreground)
                    Spacer()
                    mark(row.free).frame(width: 48)
                    mark(true, pro: true).frame(width: 48)
                }
                .padding(.horizontal, IntentSpacing.rowInset).padding(.vertical, isShort ? 3 : 7)
            }
        }
        .intentSurface(radius: IntentRadius.groupedList)
        .staggered(2, appeared: appeared)
        .padding(.bottom, isShort ? 10 : 22)
        planColumns(m).staggered(3, appeared: appeared)
    }

    /// C layouts: "Unlock the full Intent app" after the first check-in, "Upgrade to Pro" in Settings.
    @ViewBuilder private var compareHeadline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(afterFirstCheckin ? PaywallCopy.unlockTitle : PaywallCopy.upgradeTitle)
                .intentText(.screenTitle).foregroundStyle(Color.intent.foreground)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.7)
            if afterFirstCheckin {
                // On the wash the usual grey is 2.5:1; white at 70%, as on the calendar, is 5:1.
                Text(PaywallCopy.unlockLine(goal: goalText))
                    .intentText(.lede).foregroundStyle(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Settings: a quieter line under the title, a step smaller.
                Text(PaywallCopy.upgradeLine)
                    .font(.intent(12.5))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .staggered(1, appeared: appeared)
        .padding(.bottom, isShort ? 10 : 16)
    }

    /// C2: Free and Pro joined in one table, the Pro half outlined in white.
    @ViewBuilder private func compareCardsBody(_ m: PaywallModel) -> some View {
        compareHeadline
        // One joined table, as in C: Free on the left, Pro on the right, outlined.
        let proHalf = UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: 0,
            bottomTrailingRadius: IntentRadius.groupedList, topTrailingRadius: IntentRadius.groupedList,
            style: .continuous)
        HStack(alignment: .top, spacing: 0) {
            tierCard("Free", note: "Track on your own", items: PaywallCopy.freeTier, pro: false)
            tierCard("Pro", note: "Coached every week", items: PaywallCopy.proTier, pro: true)
                .background(proHalf.fill(Color.intent.secondary))
                .overlay(proHalf.strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
        }
        .fixedSize(horizontal: false, vertical: true)
        .intentSurface(radius: IntentRadius.groupedList)
        .staggered(2, appeared: appeared)
        .padding(.bottom, 28)
        eyebrow("Choose your plan")
        planCards(m).staggered(3, appeared: appeared)
    }

    private func tierCard(_ name: String, note: String, items: [String], pro: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).intentText(.caps)
                .foregroundStyle(pro ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
            Text(note).intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                .padding(.top, 4).padding(.bottom, 16)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(pro ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
                        Text(item).font(.intent(14))
                            .foregroundStyle(pro ? Color.intent.foreground : Color.intent.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// C3: each category, the free way over the Pro way.
    @ViewBuilder private func compareRowsBody(_ m: PaywallModel) -> some View {
        compareHeadline
        VStack(spacing: 0) {
            ForEach(Array(PaywallCopy.twoWays.enumerated()), id: \.offset) { i, row in
                if i > 0 { IntentDivider().padding(.leading, 70) }
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Color.intent.foreground)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.intent.secondary))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.title).intentText(.rowTitle).foregroundStyle(Color.intent.foreground)
                            .padding(.bottom, 1)
                        wayLine("Free", row.free, pro: false)
                        wayLine("Pro", row.pro, pro: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .intentSurface(radius: IntentRadius.groupedList)
        .staggered(2, appeared: appeared)
        .padding(.bottom, 28)
        eyebrow("Choose your plan")
        planCards(m).staggered(3, appeared: appeared)
    }

    private func wayLine(_ tier: String, _ text: String, pro: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tier).intentText(.caps)
                .foregroundStyle(pro ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
                .lineLimit(1).fixedSize()
                .frame(width: 40, alignment: .leading)
            Text(text).font(.intent(13.5))
                .foregroundStyle(pro ? Color.intent.foreground : Color.intent.mutedForeground)
        }
    }

    /// C4: Free | Pro switch over one list; Free shows the Pro rows locked.
    @ViewBuilder private func compareToggleBody(_ m: PaywallModel) -> some View {
        HStack(spacing: 0) {
            tierSegment("Free", selected: !showPro) { showPro = false }
            tierSegment("Pro", selected: showPro) { showPro = true }
        }
        .padding(3)
        .background(Capsule().fill(Color.intent.card))
        .staggered(1, appeared: appeared)
        .padding(.bottom, 22)
        VStack(alignment: .leading, spacing: 6) {
            Text(showPro ? "Pro coaches." : "Free tracks.")
                .intentText(.screenTitle).foregroundStyle(Color.intent.foreground)
            Text(showPro ? PaywallCopy.proLine : PaywallCopy.freeLine)
                .intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
        }
        .staggered(2, appeared: appeared)
        .padding(.bottom, 20)
        VStack(spacing: 0) {
            ForEach(Array(PaywallCopy.comparison.enumerated()), id: \.offset) { i, row in
                let on = row.free || showPro
                if i > 0 { IntentDivider().padding(.leading, IntentSpacing.rowInset) }
                HStack {
                    Text(row.title).intentText(.rowTitle)
                        .foregroundStyle(on ? Color.intent.foreground : Color.intent.mutedForeground)
                    Spacer()
                    Image(systemName: on ? "checkmark" : "lock")
                        .font(.system(size: 13, weight: on ? .semibold : .light))
                        .foregroundStyle(on ? (row.free ? Color.intent.mutedForeground : Color.intent.sessionsCyan)
                                            : Color.intent.mutedForeground)
                }
                .padding(.horizontal, IntentSpacing.rowInset).padding(.vertical, 14)
            }
        }
        .intentSurface(radius: IntentRadius.groupedList)
        .staggered(3, appeared: appeared)
        .padding(.bottom, 28)
        eyebrow("Choose your plan")
        planCards(m).staggered(4, appeared: appeared)
    }

    private func tierSegment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22), action)
        } label: {
            Text(title).font(.intent(15, .medium))
                .foregroundStyle(selected ? Color.black : Color.intent.mutedForeground)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Capsule().fill(selected ? Color.white : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// E: the deck's coach letter over the Eclipse sun, one plan.
    @ViewBuilder private func singleBody(_ m: PaywallModel) -> some View {
        Spacer(minLength: 0)
        Group {
            Text(plan.name.map { "\($0), " } ?? "").foregroundStyle(Color.intent.foreground)
                + Text("your plan gets you to ").foregroundStyle(Color.intent.mutedForeground)
                + Text(plan.goal).foregroundStyle(Color.intent.foreground)
                + Text(" by ").foregroundStyle(Color.intent.mutedForeground)
                + Text("\(plan.date).").foregroundStyle(Color.intent.foreground)
        }
        .font(.intent(30, .light, relativeTo: .largeTitle)).tracking(-0.6)
        .fixedSize(horizontal: false, vertical: true)
        .staggered(0, appeared: appeared)
        .padding(.bottom, 14)
        HStack(spacing: 8) {
            IntentSunMark(size: 16)
            Text("Your coach · Intent").intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
        }
        .staggered(1, appeared: appeared)
        .padding(.bottom, 22)
        chips.staggered(2, appeared: appeared).padding(.bottom, 20)
        if showAllPlans {
            planCards(m).transition(.opacity)
        } else if let a = m.annual {
            VStack(spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(a.perMonth ?? a.price).font(.intent(30, .light)).foregroundStyle(Color.intent.foreground)
                        + Text(a.perMonth == nil ? "/year" : "/month").font(.intent(15)).foregroundStyle(Color.intent.mutedForeground)
                    Spacer()
                    Text("Billed \(a.price)/yr").intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                }
                .padding(.horizontal, 22).padding(.vertical, 18)
                .intentSurface(radius: IntentRadius.card)
                Button("View all plans") {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { showAllPlans = true }
                }
                .font(.intent(13.5)).foregroundStyle(Color.intent.foreground).underline()
            }
            .staggered(3, appeared: appeared)
        }
    }

    /// D: one full card per benefit, swiped; plans pinned below.
    private var carousel: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Array(PaywallCopy.benefits.enumerated()), id: \.element.id) { i, b in
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer()
                        Image(systemName: b.symbol)
                            .font(.system(size: 50, weight: .ultraLight))
                            .foregroundStyle(Color.intent.sessionsCyan)
                            .frame(width: 130, height: 130)
                            .background(Circle().fill(Color.white.opacity(0.05)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                            .frame(maxWidth: .infinity)
                        Spacer()
                        Text(b.title).intentText(.screenTitle).foregroundStyle(Color.intent.foreground)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 8)
                        Text(b.line).intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                    }
                    .padding(.horizontal, IntentSpacing.gutter)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 6) {
                ForEach(PaywallCopy.benefits.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Color.intent.foreground : Color.intent.input)
                        .frame(width: i == page ? 18 : 6, height: 6)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: page)
            .padding(.vertical, 18)
        }
        .padding(.top, 50)
        .task {
            // Advance every 3.8s until the user touches it; never with Reduce Motion.
            guard autoAdvance, !reduceMotion else { return }
            var last = page
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(3800))
                guard page == last else { return } // they swiped: hand over
                withAnimation(.easeInOut(duration: 0.45)) { page = (page + 1) % PaywallCopy.benefits.count }
                last = page
            }
        }
    }

    // MARK: Pieces

    /// The sun and PRO on the left, close on the right (E keeps the letter's quiet top).
    /// Never close on the left: iPadOS 27 draws its window buttons there, and they take
    /// the tap. In onboarding it's the only way past this page without buying.
    private var topBar: some View {
        HStack(spacing: 8) {
            if variant != .single {
                IntentSunMark(size: 20)
                IntentBadge("Pro", tint: .accent)
            }
            Spacer()
            closeButton
        }
        .padding(.leading, IntentSpacing.gutter)
        .padding(.trailing, 16)
        .padding(.top, 8)
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text).intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground).padding(.bottom, 12)
    }

    /// A's grouped list: icon disc, title, one line.
    private var benefitList: some View {
        VStack(spacing: 0) {
            ForEach(Array(PaywallCopy.benefits.enumerated()), id: \.element.id) { i, b in
                if i > 0 { IntentDivider().padding(.leading, 74) }
                HStack(spacing: 16) {
                    Image(systemName: b.symbol)
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Color.intent.foreground)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.intent.secondary))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).intentText(.rowTitle).foregroundStyle(Color.intent.foreground)
                        Text(b.line).intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .staggered(i + 2, appeared: appeared)
            }
        }
        .intentSurface(radius: IntentRadius.groupedList)
    }

    /// B and E: the four categories as small chips.
    private var chips: some View {
        let rows = [Array(PaywallCopy.benefits.prefix(2)), Array(PaywallCopy.benefits.suffix(2))]
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 8) {
                    ForEach(rows[r]) { b in
                        HStack(spacing: 7) {
                            Image(systemName: b.symbol).font(.system(size: 12, weight: .light))
                            Text(b.short).font(.intent(13.5))
                        }
                        .foregroundStyle(Color.intent.foreground)
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(Capsule().fill(Color.intent.card))
                    }
                }
            }
        }
    }

    private var weightLine: some View {
        VStack(spacing: 8) {
            ZStack {
                Rectangle().fill(Color.intent.input).frame(height: 1)
                HStack {
                    Circle().fill(Color.white).frame(width: 11, height: 11)
                    Spacer()
                    Circle().strokeBorder(Color.white, lineWidth: 1.2).background(Circle().fill(Color.intent.card))
                        .frame(width: 9, height: 9)
                    Spacer()
                    Circle().fill(Color.white).frame(width: 11, height: 11)
                }
            }
            HStack {
                Text("\(plan.start) · today")
                Spacer()
                Text(plan.milestone) + Text(" est").foregroundStyle(Color.intent.sessionsCyan)
                Spacer()
                Text("\(plan.goal) · \(plan.date)")
            }
            .font(.intent(11.5))
            .foregroundStyle(Color.intent.mutedForeground)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.intent(19, .light)).foregroundStyle(Color.intent.foreground)
            Text(label).intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
        }
        .frame(maxWidth: .infinity)
    }

    private func mark(_ on: Bool, pro: Bool = false) -> some View {
        Group {
            if on {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(pro ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
            } else {
                Text("–").foregroundStyle(Color.intent.input)
            }
        }
    }

    /// Stacked plan cards with a radio; annual pre-selected. White = selected, as on
    /// onboarding's option cards.
    private func planCards(_ m: PaywallModel) -> some View {
        VStack(spacing: IntentSpacing.stack) {
            ForEach(m.plans) { p in
                let on = m.selected == p.kind
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { m.selected = p.kind }
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().strokeBorder(on ? Color.clear : Color.intent.mutedForeground, lineWidth: 1.2)
                            if on {
                                Circle().fill(Color.black)
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(p.title).intentText(.optionTitle).lineLimit(1).fixedSize()
                                if let badge = p.badge {
                                    Text(badge).intentText(.badge).lineLimit(1).fixedSize()
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .foregroundStyle(on ? Color.white : Color.black)
                                        .background(Capsule().fill(on ? Color.black : Color.intent.sessionsCyan))
                                }
                            }
                            Text(p.trialDays > 0 ? "\(p.trialDays) days free" : p.billed)
                                .intentText(.optionSubtitle)
                                .foregroundStyle(on ? Color.black.opacity(0.55) : Color.intent.mutedForeground)
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(p.price)/\(p.shortPeriod)").font(.intent(17, .medium))
                            if let pm = p.perMonth {
                                Text("\(pm)/mo").intentText(.caption)
                                    .foregroundStyle(on ? Color.black.opacity(0.55) : Color.intent.mutedForeground)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .foregroundStyle(on ? Color.black : Color.intent.foreground)
                    .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                        .fill(on ? Color.white : Color.intent.card))
                    .contentShape(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// C's plans, E3: three outlined columns. The pick lights up in cyan: one ring that
    /// slides between columns (matched geometry), a cyan saving strip and a cyan price.
    /// Taps press in, release on a spring, and tick a selection haptic. The billed price
    /// is the biggest price on each column (Apple 3.1.2).
    private func planColumns(_ m: PaywallModel) -> some View {
        let shape = RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
        let strip = UnevenRoundedRectangle(topLeadingRadius: IntentRadius.card, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: 0, topTrailingRadius: IntentRadius.card,
                                           style: .continuous)
        return HStack(spacing: 10) {
            ForEach(m.plans) { p in
                let on = m.selected == p.kind
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                        m.selected = p.kind
                    }
                } label: {
                    VStack(spacing: isShort ? 2 : 6) {
                        Text(p.length).font(.intent(14.5))
                            .foregroundStyle(on ? Color.intent.foreground : Color.intent.mutedForeground)
                        Text(p.price).font(.intent(21.5, .medium)).tracking(-0.2)
                            .foregroundStyle(on ? Color.intent.sessionsCyan : Color.intent.foreground)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .redacted(reason: m.pricesHidden ? .placeholder : [])
                        Text(p.perMonth.map { "\($0)/mo" } ?? "Billed monthly").font(.intent(13))
                            .foregroundStyle(Color.intent.mutedForeground)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .redacted(reason: m.pricesHidden && p.perMonth != nil ? .placeholder : [])
                        if showsCutLine {
                            // Every column keeps the line's room, so the prices stay level.
                            Text(PaywallCopy.cutLine).font(.intent(12))
                                .foregroundStyle(Color.intent.foreground.opacity(0.8))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .opacity(p.kind == .quarterly ? 1 : 0)
                                .accessibilityHidden(true) // read out in the column's label
                        }
                    }
                    .gridTextSize()
                    .frame(maxWidth: .infinity, minHeight: isShort ? 76 : 150)
                    .padding(.top, isShort ? 26 : 18)
                    .padding(.horizontal, 10)
                    .overlay(alignment: .top) {
                        let badge = m.pricesHidden ? nil : p.badge
                        Text(badge ?? " ").intentText(.badge).lineLimit(1).fixedSize().gridTextSize()
                            .foregroundStyle(on ? Color.black : Color.intent.mutedForeground)
                            .frame(maxWidth: .infinity).frame(height: 28)
                            .background(strip.fill(on && badge != nil ? Color.intent.sessionsCyan : Color.clear))
                    }
                    .background {
                        ZStack {
                            shape.strokeBorder(Color.intent.input, lineWidth: 1.5)
                            if on {
                                shape.fill(Color.intent.sessionsCyan.opacity(0.06))
                                    .overlay(shape.strokeBorder(Color.intent.sessionsCyan, lineWidth: 2))
                                    .shadow(color: Color.intent.sessionsCyan.opacity(0.35), radius: 14, y: 8)
                                    .matchedGeometryEffect(id: "planRing", in: planRing)
                            }
                        }
                    }
                    .contentShape(shape)
                }
                .buttonStyle(PlanPressStyle())
                .accessibilityLabel(m.pricesHidden ? "\(p.length), price not loaded"
                    : ([p.length, p.price] + [p.perMonth.map { "\($0) a month" }, p.badge,
                        showsCutLine && p.kind == .quarterly ? PaywallCopy.cutLine : nil].compactMap { $0 }).joined(separator: ", "))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: m.selected)
        .padding(.top, 4)
    }

    /// D's side-by-side tiles.
    private func planTiles(_ m: PaywallModel) -> some View {
        HStack(spacing: 10) {
            ForEach(m.plans) { p in
                let on = m.selected == p.kind
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { m.selected = p.kind }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title).font(.intent(13.5, .medium))
                        Text(p.perMonth.map { "\($0)/mo" } ?? "\(p.price)/mo").font(.intent(19, .medium))
                        Text(p.kind == .monthly ? p.billed : "\(p.price)/\(p.shortPeriod)").intentText(.caption)
                            .foregroundStyle(on ? Color.black.opacity(0.55) : Color.intent.mutedForeground)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .foregroundStyle(on ? Color.black : Color.intent.foreground)
                    .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                        .fill(on ? Color.white : Color.intent.card))
                    .overlay(alignment: .top) {
                        if let badge = p.badge {
                            Text(badge).intentText(.badge)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(Color.white)
                                .background(Capsule().fill(Color.black))
                                .offset(y: -9)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// Blinkist's honest trial: what happens and when you're charged.
    private func trialTimeline(_ m: PaywallModel) -> some View {
        let p = m.selectedPlan
        let steps: [(String, String, String)] = [
            ("lock.open", "Today", "Full access to your coach"),
            ("bell", "Day \(max(p.trialDays - 2, 1))", "We remind you before it ends"),
            ("creditcard", "Day \(p.trialDays)", "\(p.price) billed. Cancel anytime before."),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 0) {
                        Image(systemName: s.0).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(i == 0 ? Color.black : Color.intent.foreground)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(i == 0 ? Color.intent.sessionsCyan : Color.intent.secondary))
                        if i < steps.count - 1 {
                            Rectangle().fill(Color.intent.border).frame(width: 1, height: 20)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.1).intentText(.rowTitle).foregroundStyle(Color.intent.foreground)
                        Text(s.2).intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(IntentSpacing.rowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .intentSurface(radius: IntentRadius.card)
    }

    /// Pinned bottom: the billed price (as prominent as the trial, Apple 3.1.2), the
    /// button, reassurance, legal links.
    private func bottomBlock(_ m: PaywallModel) -> some View {
        VStack(spacing: isShort ? 8 : 12) {
            if variant == .carousel { planTiles(m).padding(.bottom, 4) }
            Text(m.termsLine).font(.intent(13.5)).foregroundStyle(Color.intent.foreground)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
            Button {
                Task { await m.purchase() }
            } label: {
                HStack(spacing: 8) {
                    if m.isPurchasing { ProgressView().controlSize(.small).tint(.black) }
                    Text(m.ctaTitle).contentTransition(.opacity)
                }
            }
            .buttonStyle(.intentPrimary)
            .disabled(m.isPurchasing || m.isRestoring || m.prices == .loading)
            Group {
                if let error = m.error {
                    Text(error).foregroundStyle(Color.intent.destructiveText)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.intent.sessionsCyan)
                        Text(m.reassurance).foregroundStyle(Color.intent.mutedForeground)
                    }
                }
            }
            .intentText(.caption)
            HStack(spacing: 20) {
                footerLink(m.isRestoring ? "Restoring…" : "Restore purchases") { Task { await m.restore() } }
                footerLink("Terms") { openURL(PaywallCopy.termsURL) }
                footerLink("Privacy") { openURL(PaywallCopy.privacyURL) }
            }
            .font(.intent(12))
            .foregroundStyle(Color.intent.mutedForeground)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1) // three links on one line
        }
        // Never squeezed by the page above it: the page scrolls.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, IntentSpacing.gutter)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: m.selected)
    }

    private func footerLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).touchTarget(visible: 44, vertical: 15) }
    }

    private var closeButton: some View {
        Button {
            Analytics.capture(.paywallClosed(source, layout))
            onClose()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.intent.foreground.opacity(0.8))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .touchTarget(visible: 34)
        }
        .accessibilityLabel("Close")
        .opacity(closeVisible ? 1 : 0)
    }
}

/// A plan column under the finger: presses in fast, springs back on release.
/// Reduce Motion: no scaling.
private struct PlanPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : .spring(response: 0.3, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}

/// Fade-and-rise in on appear, 60ms apart. Reduce Motion: no offset, no animation.
private struct Staggered: ViewModifier {
    let index: Int
    let appeared: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 10)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.45).delay(Double(index) * 0.06), value: appeared)
    }
}

private extension View {
    func staggered(_ index: Int, appeared: Bool) -> some View {
        modifier(Staggered(index: index, appeared: appeared))
    }
}
