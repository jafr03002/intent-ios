#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// Every Genie mood at three sizes, plus a `GenieBubble`. The `genie` debug screen.
public struct GenieGallery: View {
    private static let sizes: [CGFloat] = [28, 56, 120]

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IntentSpacing.section) {
                Text("Genie")
                    .intentText(.screenTitle)
                    .foregroundStyle(Color.intent.foreground)

                Text("Tap to wave, hold to think, drag to tug.")
                    .intentText(.lede)
                    .foregroundStyle(Color.intent.mutedForeground)

                ForEach(GenieMood.allCases, id: \.self) { mood in
                    VStack(alignment: .leading, spacing: IntentSpacing.sectionTitle) {
                        Text(mood.rawValue)
                            .intentText(.eyebrow)
                            .foregroundStyle(Color.intent.mutedForeground)
                        HStack(alignment: .bottom, spacing: 28) {
                            ForEach(Self.sizes, id: \.self) { size in
                                GenieView(size: size, mood: mood, onTap: {})
                            }
                        }
                        .padding(.vertical, 24)
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .intentSurface()
                    }
                }

                VStack(alignment: .leading, spacing: IntentSpacing.sectionTitle) {
                    Text("Bubble")
                        .intentText(.eyebrow)
                        .foregroundStyle(Color.intent.mutedForeground)
                    GenieBubble(
                        "Nice work. That's your first week done. I've got everything I need to build your program.",
                        mood: .cheer,
                        actionTitle: "See my program",
                        action: {}
                    )
                    GenieBubble("Today's a rest day. Recovery is training too.", mood: .sleep, genieSize: 32)
                }
            }
            .padding(IntentSpacing.gutter)
        }
        .background(Color.intent.background.ignoresSafeArea())
    }
}

#Preview("Genie gallery") {
    GenieGallery()
}
#endif
