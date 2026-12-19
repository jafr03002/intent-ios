import IntentCore
import IntentDesign
import SwiftUI

// Each screen's first-load placeholder, drawn in the shape of the page it stands in
// for (IntentDesign/Skeleton.swift has the pieces). Only for the static frame a read
// fills in; AI work in progress (generation, a check-in review) keeps its own states.

// MARK: - Dashboard

/// The week strip, greeting and today's hero, then two cards below. Sits inside the
/// dashboard's own page frame (brand mark included, so it doesn't jump on load).
struct DashboardSkeleton: View {
    private typealias Arc = DashboardLogic.Arc

    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            VStack(spacing: 0) {
                HStack { IntentBrandMark(); Spacer(); IntentSkeletonBlock(width: 92, height: 26, radius: 13) }
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<7, id: \.self) { i in
                            let offset = i - 3
                            let size = CGFloat(offset == 0 ? Arc.todaySize : Arc.daySize)
                            let centerX = (CGFloat(i) + 0.5) / 7 * geo.size.width
                            let top = CGFloat(Arc.y(offset: offset)) - size / 2 - CGFloat(offset == 0 ? Arc.todayLift : 0)
                            IntentSkeletonCircle(size: size)
                                .offset(x: centerX - size / 2, y: top)
                                .opacity(Arc.opacity(offset: offset))
                        }
                    }
                }
                .frame(maxWidth: 440)
                .frame(height: Arc.height)
                .padding(.top, 12)
            }
            VStack(alignment: .leading, spacing: 10) {
                IntentSkeletonBlock(width: 90, height: 10)
                IntentSkeletonBlock(width: 170, height: 30, radius: 8)
                IntentSkeletonBlock(width: 220, height: 13)
            }
            IntentSkeletonCard(radius: IntentRadius.hero, padding: 22) {
                IntentSkeletonBlock(width: 110, height: 10)
                IntentSkeletonBlock(width: 190, height: 22, radius: 7)
                IntentSkeletonText(lines: 2, lineHeight: 11, lastLineWidth: 160)
                IntentSkeletonBlock(height: 52, radius: 26).padding(.top, 6)
            }
            IntentSkeletonGroupedList(rows: 3)
        }
        .intentSkeleton("Loading your dashboard")
    }
}

// MARK: - Program

/// The program page: title and meta, the day selector, then the day's exercises.
struct ProgramSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            IntentSkeletonPageHeader(titleWidth: 190)
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { i in
                    IntentSkeletonBlock(width: i == 0 ? 84 : 64, height: 38, radius: 19)
                }
            }
            IntentSkeletonCard {
                IntentSkeletonBlock(width: 140, height: 18, radius: 6)
                IntentSkeletonBlock(width: 200, height: 11)
            }
            VStack(spacing: IntentSpacing.stack) {
                ForEach(0..<4, id: \.self) { i in
                    IntentSkeletonCard(padding: 18) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                IntentSkeletonBlock(width: [170, 140, 190, 120][i], height: 14)
                                IntentSkeletonBlock(width: 96, height: 10)
                            }
                            Spacer(minLength: 0)
                            IntentSkeletonBlock(width: 44, height: 22, radius: 11)
                        }
                    }
                }
            }
        }
        .intentSkeleton("Loading your program")
    }
}

// MARK: - Log

/// The workout logger: header, then exercise cards with their set rows.
struct LogSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    IntentSkeletonBlock(width: 80, height: 10)
                    IntentSkeletonBlock(width: 180, height: 30, radius: 8)
                    IntentSkeletonBlock(width: 120, height: 11)
                }
                .padding(.bottom, IntentSpacing.section - 14)
                ForEach(0..<3, id: \.self) { i in
                    IntentSkeletonCard {
                        HStack {
                            IntentSkeletonBlock(width: [160, 190, 140][i], height: 16)
                            Spacer(minLength: 0)
                            IntentSkeletonCircle(size: 28)
                        }
                        ForEach(0..<3, id: \.self) { _ in
                            HStack(spacing: 10) {
                                IntentSkeletonCircle(size: 24)
                                IntentSkeletonBlock(height: 40, radius: 12)
                                IntentSkeletonBlock(height: 40, radius: 12)
                            }
                        }
                    }
                }
            }
            .padding(IntentSpacing.gutter)
        }
        .scrollDisabled(true)
        .scrollIndicators(.hidden)
        .intentSkeleton("Loading workout")
    }
}

// MARK: - Nutrition

/// The calorie card and the current meal's options (the page header stays real).
struct NutritionSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            IntentSkeletonCard {
                IntentSkeletonBlock(width: 110, height: 10)
                IntentSkeletonBlock(width: 150, height: 36, radius: 8)
                IntentSkeletonBlock(height: 8, radius: 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    IntentSkeletonBlock(width: 120, height: 20, radius: 7)
                    Spacer()
                    IntentSkeletonBlock(width: 60, height: 11)
                }
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { _ in IntentSkeletonCircle(size: 7) }
                }
                VStack(spacing: 9) {
                    ForEach(0..<3, id: \.self) { i in
                        IntentSkeletonCard(padding: 18) {
                            IntentSkeletonBlock(width: [180, 150, 200][i], height: 14)
                            IntentSkeletonBlock(width: 130, height: 10)
                        }
                    }
                }
            }
        }
        .intentSkeleton("Loading today's nutrition")
    }
}

// MARK: - Progress

/// A chart card's placeholder: the big number, then a chart-sized block.
struct ProgressChartSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IntentSkeletonBlock(width: 80, height: 10)
            IntentSkeletonBlock(width: 110, height: 28, radius: 8)
            IntentSkeletonBlock(height: 140, radius: 14).padding(.top, 8)
        }
        .intentSkeleton()
    }
}

/// Muscle bars, for the volume card.
struct ProgressBarsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<5, id: \.self) { i in
                HStack(spacing: 12) {
                    IntentSkeletonBlock(width: 70, height: 10)
                    IntentSkeletonBlock(width: [180, 150, 120, 96, 70][i], height: 6, radius: 3)
                    Spacer(minLength: 0)
                }
            }
        }
        .intentSkeleton()
    }
}

// MARK: - Settings

/// The settings sections under the real "You" header.
struct SettingsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            ForEach([4, 3, 2], id: \.self) { rows in
                VStack(alignment: .leading, spacing: IntentSpacing.sectionTitle) {
                    IntentSkeletonBlock(width: 90, height: 11).padding(.leading, 4)
                    IntentSkeletonGroupedList(rows: rows)
                }
            }
        }
        .intentSkeleton("Loading your settings")
    }
}

// MARK: - First check-in

/// The first check-in's opener while its week loads.
struct FirstCheckinSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: IntentSpacing.section) {
            HStack { IntentSkeletonCircle(size: IntentSpacing.iconButton); Spacer() }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 12) {
                IntentSkeletonBlock(width: 100, height: 10)
                IntentSkeletonBlock(width: 240, height: 30, radius: 8)
                IntentSkeletonText(lines: 3, lineHeight: 12, lastLineWidth: 180)
            }
            Spacer(minLength: 0)
            IntentSkeletonBlock(height: IntentSpacing.controlHeight, radius: IntentSpacing.controlHeight / 2)
        }
        .padding(IntentSpacing.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .intentSkeleton("Loading your first week")
    }
}

// MARK: - Debug preview

/// One screen's skeleton held on screen (DebugScreen `skeleton-*`), since mock data
/// loads too fast for a screenshot to catch the real first-load state.
struct SkeletonPreview: View {
    enum Kind { case dashboard, program, log, nutrition, progress, settings, firstCheckin }
    let kind: Kind

    var body: some View {
        Group {
            switch kind {
            case .dashboard: IntentPage { DashboardSkeleton() }
            case .program: IntentPage { ProgramSkeleton() }
            case .log: LogSkeleton()
            case .nutrition:
                IntentPage {
                    IntentPageHeader("Nutrition", meta: { EmptyView() }, trailing: {
                        IntentIconButton("Other days", systemImage: "calendar") {}
                    })
                    NutritionSkeleton()
                }
            case .progress:
                IntentPage {
                    Text("Progress").intentText(.screenTitle)
                    ForEach(0..<2, id: \.self) { _ in
                        ProgressChartSkeleton().padding(20).intentSurface(radius: IntentRadius.groupedList)
                    }
                    ProgressBarsSkeleton().padding(20).intentSurface(radius: IntentRadius.groupedList)
                }
            case .settings:
                IntentPage {
                    Text("You").intentText(.screenTitle)
                    SettingsSkeleton()
                }
            case .firstCheckin: FirstCheckinSkeleton()
            }
        }
        .background(Color.intent.background.ignoresSafeArea())
    }
}
