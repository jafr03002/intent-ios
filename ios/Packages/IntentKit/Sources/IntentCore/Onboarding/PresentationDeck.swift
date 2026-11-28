import Foundation

// Port of the pure parts of components/onboarding/PresentationDeck.tsx and
// CommitmentScreen.tsx: the coach's-letter wording helpers, the phase timeline,
// weekly volume, the week grid, and the start-day quick picks / month grid.

public enum PresentationDeck {
    /// Sessions merged into Program (the Nov 2026 deck review), so five pages.
    public enum Page: String, Sendable, CaseIterable {
        case letter, program, journey, volume, happy
    }

    /// A piece of a letter sentence: facts read white, the words between grey.
    public struct Part: Sendable, Equatable {
        public var text: String
        public var fact: Bool
        public static func plain(_ s: String) -> Part { Part(text: s, fact: false) }
        public static func fact(_ s: String) -> Part { Part(text: s, fact: true) }
    }

    /// The Program page's sentences, at most three: what it's built around, the
    /// split on the days they have, then the injury it works around (or, with no
    /// injury, how long a session runs).
    public static func programSentences(_ program: Program, focus: [String], injuries: String?) -> [Part] {
        var parts: [Part] = []
        let focusText = joinWithAnd(focus.map(muscleKey))
        if !focusText.isEmpty {
            parts += [.plain("Built around your "), .fact(focusText), .plain(". ")]
        }
        let split = splitText(program.splitType)
        let days = "\(numberWord(program.days.count)) days"
        if split.isEmpty {
            parts += [.plain(focusText.isEmpty ? "Built for the " : "On the "), .fact(days), .plain(" you have.")]
        } else {
            parts += [.plain(article(split)), .fact("\(split) split"), .plain(" on the "), .fact(days), .plain(" you have.")]
        }
        let injury = JS.trim(injuries ?? "")
        if !injury.isEmpty {
            parts += [.plain(" Exercises are picked to "), .fact("work around your injury"), .plain(".")]
        } else if let duration = durationText(program.days) {
            parts += [.plain(" About "), .fact(duration), .plain(" a session.")]
        }
        return parts
    }

    static func article(_ word: String) -> String {
        guard let first = word.lowercased().first else { return "A " }
        return "aeiou".contains(first) ? "An " : "A "
    }

    // MARK: Journey

    /// One step down the Journey rail: a weight you pass through, or a phase
    /// stretched between two of them.
    public enum JourneyItem: Sendable, Equatable {
        case node(weight: Double, kind: NodeKind)
        case span(title: String, weeks: Int?, live: Bool, deloadEvery: Int?)
    }

    public enum NodeKind: Sendable, Equatable { case start, estimate, goal }

    /// Weeks a phase lasts (calibration is one; maintenance is open-ended).
    static func phaseWeeks(_ p: Phase) -> Int? {
        if p.phase == "calibration" { return 1 }
        guard let length = p.length, let n = Int(length.split(separator: " ").first ?? "") else { return nil }
        return n
    }

    /// How fast each phase moves the scale, relative to the others: the mini cut is
    /// the short, sharp one; calibration and deload hold weight.
    static func paceFactor(_ phase: String) -> Double {
        switch phase {
        case "mini_cut": 1.5
        case "diet", "bulk": 1
        default: 0
        }
    }

    /// The journey as weights and the phases between them. Estimates are spread
    /// over the moving phases by length and pace, rounded to whole units, and a
    /// weight is only shown where it changes.
    public static func journey(goal: String, start: Double?, goalWeight: Double?) -> [JourneyItem] {
        let phases = timeline(goal: goal)
        let moving = goal == "gain_weight" || goal == "lose_weight"
        let target = moving ? goalWeight : nil
        let totalPace = phases.reduce(0.0) { $0 + Double(phaseWeeks($1) ?? 0) * paceFactor($1.phase) }
        var items: [JourneyItem] = []
        if let start { items.append(.node(weight: JS.round(start), kind: .start)) }
        var lastShown = start.map(JS.round)
        var done = 0.0
        for (i, p) in phases.enumerated() {
            let weeks = phaseWeeks(p)
            items.append(.span(title: p.title, weeks: weeks, live: i == 0, deloadEvery: p.deloads ? 8 : nil))
            done += Double(weeks ?? 0) * paceFactor(p.phase)
            if i == phases.count - 1 {
                if let target { items.append(.node(weight: target, kind: .goal)) }
            } else if let start, let target, totalPace > 0 {
                let estimate = JS.round(start + (target - start) * done / totalPace)
                if estimate != lastShown {
                    items.append(.node(weight: estimate, kind: .estimate))
                    lastShown = estimate
                }
            }
        }
        return items
    }

    // MARK: Start day

    /// The session on a date, from the Monday-first week (nil on a rest day).
    public static func session(on date: Date, program: Program, calendar: Calendar) -> ProgramDay? {
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        return week(program)[(weekday + 5) % 7]
    }

    /// The first day from today that has a real session, as days from today; 0
    /// when the week has none.
    public static func recommendedStartOffset(program: Program, today: Date, calendar: Calendar) -> Int {
        for i in 0..<7 {
            guard let d = calendar.date(byAdding: .day, value: i, to: today) else { break }
            if session(on: d, program: program, calendar: calendar) != nil { return i }
        }
        return 0
    }

    static let numberWords = ["zero", "one", "two", "three", "four", "five", "six", "seven"]

    public static func numberWord(_ n: Int) -> String {
        numberWords.indices.contains(n) ? numberWords[n] : String(n)
    }

    public static func capitalise(_ s: String) -> String {
        guard let first = s.first else { return "" }
        return first.uppercased() + s.dropFirst()
    }

    /// `m.replace(/([a-z])([A-Z])/g, "$1 $2").toLowerCase().replace(/\s+/g, " ").trim()`:
    /// "upperBack" and "Upper Back" both become "upper back".
    public static func muscleKey(_ m: String) -> String {
        var spaced = String.UnicodeScalarView()
        var prev: Unicode.Scalar?
        for u in m.unicodeScalars {
            if let p = prev, p.value >= 0x61, p.value <= 0x7A, u.value >= 0x41, u.value <= 0x5A { spaced.append(" ") }
            spaced.append(u)
            prev = u
        }
        let lowered = String(spaced).lowercased()
        var collapsed = ""
        var inSpace = false
        for u in lowered.unicodeScalars {
            if JS.isWhitespace(u) {
                if !inSpace { collapsed.append(" ") }
                inSpace = true
            } else {
                collapsed.unicodeScalars.append(u)
                inSpace = false
            }
        }
        return JS.trim(collapsed)
    }

    public static func muscleLabel(_ m: String) -> String { capitalise(muscleKey(m)) }

    /// "a", "a and b", "a, b and c".
    public static func joinWithAnd(_ items: [String]) -> String {
        if items.count <= 1 { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    /// `splitType.split(/[\/,]/).map(formatSplitType(trim).toLowerCase()).filter(Boolean).join(" / ")`.
    public static func splitText(_ splitType: String) -> String {
        splitType.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "," }
            .map { part -> String in
                let trimmed = JS.trim(String(part))
                // formatSplitType("") is the literal "undefined" on the web - and truthy.
                return SplitType.format(trimmed).lowercased()
            }
            .filter { !$0.isEmpty }
            .joined(separator: " / ")
    }

    /// The real fixed schedule as 7 Monday-first slots, or the days laid out in order.
    public static func week(_ program: Program) -> [ProgramDay?] {
        let byNumber = Dictionary(program.days.map { ($0.dayNumber, $0) }, uniquingKeysWith: { _, last in last })
        if let schedule = program.schedule, schedule.mode == .fixed, schedule.slots.count == 7 {
            return schedule.slots.map { n in n.flatMap { byNumber[$0] } }
        }
        var week: [ProgramDay?] = Array(repeating: nil, count: 7)
        for (i, d) in program.days.prefix(7).enumerated() { week[i] = d }
        return week
    }

    public static func isRealSchedule(_ program: Program) -> Bool { program.schedule?.mode == .fixed }

    public struct Phase: Sendable, Equatable {
        public var phase: String
        public var weeks: String
        public var length: String?
        public var title: String
        public var motive: String
        public var deloads: Bool
    }

    /// The per-goal phase sequence (display copy of the server's PHASE_TEMPLATES).
    /// Calibration is "a week" with no count; later phases are numbered from week 2.
    public static func timeline(goal: String) -> [Phase] {
        let calibration = Phase(phase: "calibration", weeks: "First", length: nil, title: "Calibration",
                                motive: "Learn your sessions and settle your form before the real work starts.", deloads: false)
        switch goal {
        case "gain_weight":
            return [calibration,
                    Phase(phase: "bulk", weeks: "Weeks 2–27", length: "26 wk", title: "Bulk",
                          motive: "A steady surplus to build size.", deloads: true)]
        case "lose_weight":
            return [calibration,
                    Phase(phase: "mini_cut", weeks: "Weeks 2–7", length: "6 wk", title: "Mini cut",
                          motive: "A short, sharp push to start the fat loss.", deloads: false),
                    Phase(phase: "deload", weeks: "Week 8", length: "1 wk", title: "Deload",
                          motive: "A week at maintenance to recover.", deloads: false),
                    Phase(phase: "diet", weeks: "Weeks 9–22", length: "14 wk", title: "Diet",
                          motive: "A steady deficit, all the way down.", deloads: false)]
        default:
            return [calibration,
                    Phase(phase: "maintenance", weeks: "Week 2 →", length: nil, title: "Maintenance",
                          motive: "Steady training at maintenance until you change your goal.", deloads: false)]
        }
    }

    public static func goalWeek(_ goal: String) -> Int? {
        ["gain_weight": 27, "lose_weight": 22][goal]
    }

    /// A deload during a bulk lights the bulk row.
    public static func isCurrentPhase(_ phase: String, shortTermPhase: String?, goal: String) -> Bool {
        guard let short = shortTermPhase, !short.isEmpty else { return false }
        if short == "deload" && goal == "gain_weight" { return phase == "bulk" }
        return phase == short
    }

    public static func currentIndex(_ phases: [Phase], shortTermPhase: String?, goal: String) -> Int {
        max(0, phases.firstIndex { isCurrentPhase($0.phase, shortTermPhase: shortTermPhase, goal: goal) } ?? -1)
    }

    public struct MuscleVolume: Sendable, Equatable {
        public var muscle: String
        public var sets: Int
    }

    /// Weekly hard sets per muscle (checklist items and muscle-less rows skipped),
    /// most first; ties keep first-seen order (JS sort is stable).
    public static func weeklyVolume(_ days: [ProgramDay]) -> [MuscleVolume] {
        var order: [String] = []
        var totals: [String: Int] = [:]
        for day in days {
            for ex in day.exercises where ex.kind != .checklist && !ex.muscle.isEmpty {
                let key = muscleKey(ex.muscle)
                if totals[key] == nil { order.append(key) }
                totals[key, default: 0] += ex.sets
            }
        }
        let rows = order.map { MuscleVolume(muscle: $0, sets: totals[$0]!) }
        return JS.stableSorted(rows) { a, b in Double(b.sets - a.sets) }
    }

    /// "an hour" for a 50-70 minute average, else the average to the nearest 5.
    public static func durationText(_ days: [ProgramDay]) -> String? {
        let durations = days.compactMap(\.estimatedDurationMinutes)
        guard !durations.isEmpty else { return nil }
        let avg = Double(durations.reduce(0, +)) / Double(durations.count)
        if avg >= 50 && avg <= 70 { return "an hour" }
        return "\(JS.string(JS.round(avg / 5) * 5)) minutes"
    }

    /// Highlights minus any that talk about calibration (Jakob: no calibration talk here).
    public static func highlights(_ program: Program) -> [ProgramHighlight] {
        program.programHighlights.filter { !"\($0.title) \($0.detail)".lowercased().contains("calibrat") }
    }

    /// The focus muscles without "No preference".
    /// Whether the program really gives the focus muscles extra volume: every focus
    /// muscle has more weekly sets than the other muscles' average. The Volume page
    /// only claims "with extra for your …" when this holds.
    public static func focusGetsExtra(_ volume: [MuscleVolume], focus: [String]) -> Bool {
        let keys = Set(focus.map(muscleKey))
        guard !keys.isEmpty else { return false }
        let others = volume.filter { !keys.contains($0.muscle) }
        let othersAverage = others.isEmpty ? 0 : Double(others.reduce(0) { $0 + $1.sets }) / Double(others.count)
        return keys.allSatisfy { key in
            guard let row = volume.first(where: { $0.muscle == key }) else { return false }
            return Double(row.sets) > othersAverage
        }
    }

    public static func focus(_ priorityMuscles: [String]) -> [String] {
        priorityMuscles.filter { $0 != "No preference" }
    }

    /// "bulk" / "cut" / nil (maintenance) for the letter's sentence.
    public static func longTerm(goal: String) -> String? {
        goal == "gain_weight" ? "bulk" : goal == "lose_weight" ? "cut" : nil
    }
}

public enum StartDayPicker {
    public struct QuickPick: Sendable, Equatable {
        public var key: String
        public var title: String
        public var date: Date
    }

    static func calendar(_ tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        c.firstWeekday = 2
        return c
    }

    /// Today, Tomorrow, and next Monday unless it's already one of those
    /// (date-fns `nextMonday` is always strictly after today).
    public static func quickPicks(today: Date, timeZone: TimeZone = .current) -> [QuickPick] {
        let cal = calendar(timeZone)
        let start = cal.startOfDay(for: today)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: start)!
        var picks = [QuickPick(key: "today", title: "Today", date: start),
                     QuickPick(key: "tomorrow", title: "Tomorrow", date: tomorrow)]
        let weekday = cal.component(.weekday, from: start) // 1 = Sunday
        let daysToMonday = ((2 - weekday) + 7) % 7
        let monday = cal.date(byAdding: .day, value: daysToMonday == 0 ? 7 : daysToMonday, to: start)!
        if !picks.contains(where: { cal.isDate($0.date, inSameDayAs: monday) }) {
            picks.append(QuickPick(key: "monday", title: "Monday", date: monday))
        }
        return picks
    }

    /// Monday-first month grid padded to whole weeks; nil cells are padding.
    public static func monthCells(_ month: Date, timeZone: TimeZone = .current) -> [Date?] {
        let cal = calendar(timeZone)
        let comps = cal.dateComponents([.year, .month], from: month)
        let monthStart = cal.date(from: comps)!
        let daysInMonth = cal.range(of: .day, in: .month, for: monthStart)!.count
        let startPadding = (cal.component(.weekday, from: monthStart) + 5) % 7
        let total = Int((Double(startPadding + daysInMonth) / 7).rounded(.up)) * 7
        return (0..<total).map { i in
            let dayNum = i - startPadding + 1
            guard dayNum >= 1, dayNum <= daysInMonth else { return nil }
            return cal.date(byAdding: .day, value: dayNum - 1, to: monthStart)
        }
    }

    /// `monthCells` without the leading week rows that are entirely before `today`,
    /// so the picker opens on days that can actually be picked instead of a block
    /// of greyed-out past days pushing them below the fold.
    public static func monthCellsFrom(_ month: Date, today: Date, timeZone: TimeZone = .current) -> [Date?] {
        let cells = monthCells(month, timeZone: timeZone)
        var firstRow = 0
        while firstRow * 7 < cells.count {
            let row = cells[(firstRow * 7)..<min(cells.count, firstRow * 7 + 7)]
            if row.contains(where: { $0.map { $0 >= today } ?? false }) { break }
            firstRow += 1
        }
        return firstRow * 7 >= cells.count ? cells : Array(cells[(firstRow * 7)...])
    }

    /// The window a start day can be picked in: today through 30 days out.
    public static func rangeEnd(today: Date, timeZone: TimeZone = .current) -> Date {
        let cal = calendar(timeZone)
        return cal.date(byAdding: .day, value: 30, to: cal.startOfDay(for: today))!
    }
}
