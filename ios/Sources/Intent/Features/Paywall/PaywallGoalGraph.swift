import IntentCore
import IntentDesign
import SwiftUI

/// The user's road to their goal weight, by week: the deck's Journey rail
/// (PresentationDeck.journey) drawn as a line for the onboarding paywall.
struct PaywallGoalPath: Hashable {
    struct Point: Hashable {
        let week: Int
        let weight: Double
        let isGoal: Bool
        let isStart: Bool
    }

    let points: [Point]
    let unit: String

    /// Nil when the goal doesn't move the scale (maintenance) or a weight is missing.
    static func make(goal: String, start: Double?, goalWeight: Double?, unit: String) -> PaywallGoalPath? {
        var week = 0
        var points: [Point] = []
        for item in PresentationDeck.journey(goal: goal, start: start, goalWeight: goalWeight) {
            switch item {
            case let .node(weight, kind):
                if points.last?.week == week { points.removeLast() }
                points.append(Point(week: week, weight: weight, isGoal: kind == .goal, isStart: kind == .start))
            case let .span(_, weeks, _, _):
                week += weeks ?? 0
            }
        }
        guard points.count >= 2, points.contains(where: \.isGoal),
              let first = points.first, let last = points.last, first.weight != last.weight else { return nil }
        return PaywallGoalPath(points: points, unit: unit)
    }

    /// "74 kg", whole numbers without the decimal.
    func text(_ p: Point) -> String {
        let n = p.weight.rounded() == p.weight ? String(Int(p.weight)) : String(format: "%.1f", p.weight)
        return "\(n) \(unit)"
    }

    var goalText: String? { points.last.map(text) }

    /// 74 → 80 kg over 27 weeks, for the debug screen and previews.
    static let sample = make(goal: "gain_weight", start: 74, goalWeight: 80, unit: "kg")
}

struct PaywallGoalGraph: View {
    let path: PaywallGoalPath

    var body: some View {
        let weights = path.points.map(\.weight)
        let lo = weights.min() ?? 0, hi = weights.max() ?? 1
        let maxWeek = max(path.points.last?.week ?? 1, 1)
        GeometryReader { geo in
            let inset: CGFloat = 8, top: CGFloat = 10, bottom: CGFloat = 50
            let plotW = geo.size.width - inset * 2, plotH = geo.size.height - top - bottom
            let pos: (PaywallGoalPath.Point) -> CGPoint = { p in
                CGPoint(x: inset + plotW * CGFloat(p.week) / CGFloat(maxWeek),
                        y: top + plotH * (1 - CGFloat((p.weight - lo) / max(hi - lo, 0.1))))
            }
            let line = Path { l in
                for (i, p) in path.points.enumerated() {
                    if i == 0 { l.move(to: pos(p)) } else { l.addLine(to: pos(p)) }
                }
            }
            ZStack(alignment: .topLeading) {
                // Faint area under the line.
                Path { a in
                    a.addPath(line)
                    if let last = path.points.last, let first = path.points.first {
                        a.addLine(to: CGPoint(x: pos(last).x, y: top + plotH))
                        a.addLine(to: CGPoint(x: pos(first).x, y: top + plotH))
                    }
                    a.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color.intent.sessionsCyan.opacity(0.22), .clear],
                                     startPoint: .top, endPoint: .bottom))
                line.stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                // Baseline.
                Rectangle().fill(Color.intent.input).frame(width: plotW, height: 1)
                    .position(x: inset + plotW / 2, y: top + plotH)
                ForEach(path.points, id: \.self) { p in
                    let c = pos(p)
                    let labelX = min(max(c.x, 32), geo.size.width - 32)
                    dot(p).position(c)
                    // Weight over week, under the axis, so no label ever sits on the line.
                    VStack(spacing: 2) {
                        Text(weightText(p))
                            .font(.intent(14, p.isGoal ? .medium : .regular))
                            .foregroundStyle(p.isGoal ? Color.intent.sessionsCyan : Color.intent.foreground)
                        Text(p.week == 0 ? "Today" : "Week \(p.week)")
                            .intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                    }
                    .fixedSize()
                    .position(x: labelX, y: top + plotH + 26)
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private func dot(_ p: PaywallGoalPath.Point) -> some View {
        if p.isGoal {
            Circle().fill(Color.intent.sessionsCyan).frame(width: 12, height: 12)
        } else if p.isStart {
            Circle().fill(Color.white).frame(width: 10, height: 10)
        } else {
            Circle().strokeBorder(Color.white, lineWidth: 1.5)
                .background(Circle().fill(Color.intent.card)).frame(width: 9, height: 9)
        }
    }

    private func weightText(_ p: PaywallGoalPath.Point) -> String { path.text(p) }

    private var accessibilityText: String {
        guard let first = path.points.first, let last = path.points.last else { return "" }
        return "From \(weightText(first)) today to \(weightText(last)) by week \(last.week)"
    }
}
