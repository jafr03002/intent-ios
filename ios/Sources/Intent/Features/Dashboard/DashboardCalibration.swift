import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The preCalibrationPhase lock: an AI program committed to a future start date.
/// Replaces the dashboard until the start day (or "Start today").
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
                        .font(.intent(12, .medium)).foregroundStyle(Color.intent.destructive)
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
