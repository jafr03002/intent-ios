import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// "Your first week": shown once, in place of the dashboard, the first time a client is
/// inside their first week (the `calibration` phase in code and data; the word is never
/// shown). A cover on the Eclipse half sun, what the week holds, then the first check-in
/// on day 7. "Show me around" marks it seen. Steps: 0 cover, 1 week, 2 check-in.
struct DashboardCalibrationWalkthrough: View {
    let plan: FirstWeekPlan
    let onFinish: @MainActor () async -> Bool

    @State private var step: Int
    @State private var isSaving = false

    init(plan: FirstWeekPlan, initialStep: Int = 0, onFinish: @escaping @MainActor () async -> Bool) {
        self.plan = plan
        self.onFinish = onFinish
        _step = State(initialValue: initialStep)
    }

    private var weekItems: [(icon: String, title: String, detail: String)] {
        [("dumbbell", plan.sessionsTitle, plan.sessionsDetail),
         ("fork.knife", "Meals ready to pick", "Choose the option you like and log it."),
         ("square.and.pencil", "Notes come straight to me", "Can't find a machine, or something hurts? Write it on the exercise.")]
    }
    private static let weekdayShort = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private var isLast: Bool { step == 2 }
    private var isCover: Bool { step == 0 }

    var body: some View {
        ZStack(alignment: .top) {
            Color.intent.background.ignoresSafeArea()
            if isCover {
                IntentEclipseBackdrop().transition(.opacity)
                cover.transition(.opacity)
            } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        pageDots
                    }
                    .padding(.top, 16)
                    Group {
                        if step == 1 { week } else { checkin }
                    }
                    .padding(.top, 28)
                    .id(step)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 20)),
                                            removal: .opacity.combined(with: .offset(x: -20))))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 140)
                .background(alignment: .top) {
                    DashboardWash().frame(height: 560 + 120).offset(y: -120)
                }
            }
            .scrollIndicators(.hidden)
            .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        // Full screen like the deck and Start day before it: no tab bar or Start disc
        // under "Next" (and no way to skip the letter from the bar).
        .hidesIntentTabBar()
        .foregroundStyle(Color.intent.foreground)
    }

    // MARK: Pages

    /// The chapter opener: the plan-ready page's layout with a bold title.
    private var cover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your first week").font(.intent(44, .semibold)).tracking(-1.8)
                .gridTextSize().lineLimit(1).minimumScaleFactor(0.6)
            say("Get to know your plan. ", b: "On day 7 we tune it together", ", in your first check-in.")
                .font(.intent(21, .light)).tracking(-0.42).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 72)
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: 0) {
            pageHead("Your first week", say("Settle in. ", b: "I'll handle the numbers.", ""))
            VStack(spacing: 0) {
                ForEach(Array(weekItems.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: item.icon)
                            .font(.system(size: 16, weight: .light))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.intent.card))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.intent(16)).foregroundStyle(Color.intent.foreground)
                            Text(item.detail).font(.intent(13)).lineSpacing(4).foregroundStyle(Color.white.opacity(0.7))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 16)
                    .accessibilityElement(children: .combine)
                    .overlay(alignment: .bottom) {
                        if i < weekItems.count - 1 { IntentDivider() }
                    }
                }
            }
            .padding(.top, 28)
            Text("A few morning weigh-ins show me your average.")
                .font(.intent(13)).lineSpacing(4).foregroundStyle(Color.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
        }
    }

    private var checkin: some View {
        VStack(alignment: .leading, spacing: 0) {
            pageHead("Your first check-in", plan.isCheckinOpen
                ? say("", b: "It's open now.", " A few short questions, then ", b2: "I'll adjust your plan", ".")
                : say("Opens ", b: plan.checkinDate, ". A few short questions, then ", b2: "I'll adjust your plan", "."))
            // A week of dates: fixed columns, so the text stops growing where it stops fitting.
            HStack(alignment: .top, spacing: 6) {
                ForEach(Array(plan.days.enumerated()), id: \.offset) { i, day in dayColumn(i + 1, day) }
            }
            .gridTextSize()
            .padding(.top, 32)
        }
    }

    /// Day 7 blue, today white, session days filled, rest days an outline.
    private func dayColumn(_ number: Int, _ day: FirstWeekPlan.Day) -> some View {
        let isCheckin = number == plan.days.count
        let isToday = number == plan.todayNumber
        let fill: Color = isCheckin ? Color.intent.sessionsCyan : isToday ? .white
            : day.session != nil ? Color.intent.secondary : .clear
        return VStack(spacing: 6) {
            Text(weekday(day.date)).font(.intent(10)).tracking(0.6).textCase(.uppercase)
                .foregroundStyle(isCheckin ? Color.intent.sessionsCyan : Color.white.opacity(0.7))
                .lineLimit(1).fixedSize()
            Circle()
                .fill(fill)
                .overlay { Circle().strokeBorder(Color.white.opacity(fill == .clear ? 0.18 : 0), lineWidth: 1) }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 40)
                .overlay {
                    Text("\(dayOfMonth(day.date))")
                        .font(.intent(13, isCheckin || isToday ? .medium : .regular))
                        .foregroundStyle(isCheckin || isToday ? Color.black : Color.intent.foreground)
                        .lineLimit(1).fixedSize()
                }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel([
            "\(weekday(day.date)) \(dayOfMonth(day.date))", isToday ? "today" : nil, day.session,
            isCheckin ? "first check-in" : nil,
        ].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: Letter kit (components/onboarding/letter.tsx)

    /// `Say`: facts white, the words between softer, light 20pt.
    private func say(_ a: String, b: String, _ c: String, b2: String? = nil, _ d: String = "") -> Text {
        var t = Text(a).foregroundColor(Color.white.opacity(0.7)) + Text(b).foregroundColor(Color.intent.foreground)
            + Text(c).foregroundColor(Color.white.opacity(0.7))
        if let b2 { t = t + Text(b2).foregroundColor(Color.intent.foreground) + Text(d).foregroundColor(Color.white.opacity(0.7)) }
        return t
    }

    private func pageHead(_ title: String, _ sentence: Text) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).intentText(.screenTitle).accessibilityAddTraits(.isHeader)
            sentence.font(.intent(20, .light)).tracking(-0.4).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(1..<3, id: \.self) { i in
                Capsule().fill(i == step ? Color.white : Color.white.opacity(0.28))
                    .frame(width: i == step ? 24 : 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(step) of 2")
    }

    /// `LetterDock`: one white pill in thumb reach, a round Back beside it.
    private var dock: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button {
                    withAnimation(.easeOut(duration: 0.22)) { step = max(0, step - 1) }
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .light))
                        .foregroundStyle(Color.intent.foreground)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Color.intent.card))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }
            Button(isCover ? "Show me how" : isLast ? "Show me around" : "Next") {
                if isLast {
                    Task {
                        isSaving = true
                        _ = await onFinish()
                        isSaving = false
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.22)) { step = min(2, step + 1) }
                }
            }
            .buttonStyle(.intentPrimary)
            .disabled(isSaving)
        }
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 8) // as OnboardingLetterDock; the tab bar is hidden here
        .background(
            LinearGradient(colors: [.clear, Color.black.opacity(0.9), .black], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
                .ignoresSafeArea())
    }

    // MARK: Dates (local)

    private func weekday(_ d: Date) -> String {
        Self.weekdayShort[Calendar.current.component(.weekday, from: d) - 1]
    }

    private func dayOfMonth(_ d: Date) -> Int { Calendar.current.component(.day, from: d) }
}

/// The preCalibrationPhase lock: an AI program committed to a future start date.
/// Takes precedence over the walkthrough.
struct DashboardPreCalibrationLock: View {
    let name: String
    let startDate: String
    let onStartToday: @MainActor () async -> Bool

    @State private var isSaving = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            IntentBrandMark()
            VStack(alignment: .leading, spacing: 4) {
                DashboardEyebrow(text: DashboardLogic.greeting())
                DashboardTitle(text: name)
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("Your plan starts \(DashboardFormat.date(startDate, "EEE d MMM")). Want to start today instead?")
                    .intentText(.body)
                    .foregroundStyle(Color.intent.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if failed {
                    Text("I couldn't move your start date. Try again?")
                        .font(.intent(12, .medium)).foregroundStyle(Color.intent.destructiveText)
                }
                Button {
                    Task {
                        isSaving = true
                        failed = !(await onStartToday())
                        isSaving = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isSaving { ProgressView().tint(.black).controlSize(.small) }
                        Text("Start today")
                    }
                }
                .buttonStyle(.intentPrimary)
                .fixedSize()
                .disabled(isSaving)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .intentSurface(radius: IntentRadius.groupedList)
        }
    }
}

