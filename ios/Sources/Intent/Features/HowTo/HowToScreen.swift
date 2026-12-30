import IntentAPI
import IntentCore
import IntentDesign
import IntentMotion
import SwiftUI

/// The exercise whose "How to" was tapped.
struct HowToRequest: Identifiable {
    let name: String
    let muscle: String
    let cue: String?
    var id: String { name }
}

/// How to do one exercise: the lifter in a black room with the Intent sun behind them, one
/// sentence under it, then the muscles. The button at the bottom left switches the sentence
/// between how-to and setup.
///
/// The lifter is live 3D: a finger turns it. An exercise without an animation (made up by the
/// user, say) shows `HowToFigure` in its place, and missing texts read "coming soon".
struct HowToScreen: View {
    enum Mode { case howTo, setup }

    let request: HowToRequest

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var guide: ExerciseGuide?
    @State private var mode: Mode
    @State private var fullscreen: Bool
    @State private var yaw: CGFloat
    /// `yaw` when the finger went down; nil when no finger is turning the view.
    @State private var grabbedYaw: CGFloat?
    @State private var scrolled = false
    /// The picture is scrolled out of sight.
    @State private var away = false
    @State private var stage = HowToStage.loading
    private let startAtMuscles: Bool

    init(request: HowToRequest, mode: Mode = .howTo, fullscreen: Bool = false, yaw: CGFloat = 0, startAtMuscles: Bool = false) {
        self.request = request
        self.startAtMuscles = startAtMuscles
        _mode = State(initialValue: mode)
        _fullscreen = State(initialValue: fullscreen)
        _yaw = State(initialValue: yaw)
    }

    private var content: HowToContent {
        HowToContent(name: request.name, muscle: request.muscle, cue: request.cue, guide: guide)
    }

    private var turned: Bool { abs(yaw.remainder(dividingBy: 2 * .pi)) > 0.1 }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let size = CGSize(width: geo.size.width, height: geo.size.height + safeTop + geo.safeAreaInsets.bottom)
            ZStack(alignment: .top) {
                Color.black
                page(HowToLayout(screen: size, safeTop: safeTop))
                    .accessibilityHidden(fullscreen)
                if fullscreen {
                    landscape(size)
                        .transition(.opacity)
                        .accessibilityAddTraits(.isModal)
                }
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .foregroundStyle(Color.intent.foreground)
        .statusBarHidden(fullscreen)
        .persistentSystemOverlays(fullscreen ? .hidden : .automatic)
        .task {
            await loadGuide()
            await loadLifter()
        }
    }

    private func loadGuide() async {
        do {
            let answer = try await services.api.api.listExerciseGuides().ok.body.json
            let book = try JSONDecoder().decode(ExerciseGuideBook.self, from: JSONEncoder().encode(answer))
            guide = book.guide(named: request.name)
        } catch {
            // The page still works: it shows the exercise's muscle group.
            appLog.error("how-to: guides didn't load: \(String(describing: error), privacy: .public)")
        }
    }

    private func loadLifter() async {
        if let animation = guide?.animation, animation.approved, let lifter = await HowToLifter.load(animation.key) {
            stage = .playing(lifter)
        } else {
            stage = .placeholder
        }
    }

    // MARK: Page

    private func page(_ layout: HowToLayout) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .top) {
                    scene(layout)
                    VStack(alignment: .leading, spacing: 0) {
                        controls
                            .frame(height: layout.picture, alignment: .bottom)
                        sentence
                            .padding(.top, 20)
                        muscles
                            .padding(.top, 40)
                            .id("muscles")
                    }
                    .padding(.horizontal, IntentSpacing.gutter)
                    .padding(.bottom, 48)
                }
                .background {
                    GeometryReader { g in
                        Color.clear.preference(key: ScrollOffsetKey.self, value: g.frame(in: .named("howTo")).minY)
                    }
                }
            }
            .coordinateSpace(name: "howTo")
            .scrollIndicators(.hidden)
            .onPreferenceChange(ScrollOffsetKey.self) { y in
                Task { @MainActor in
                    if scrolled != (y < -40) { scrolled.toggle() }
                    if away != (y < -layout.picture) { away.toggle() }
                }
            }
            .task { if startAtMuscles { proxy.scrollTo("muscles", anchor: .bottom) } }
        }
        .overlay(alignment: .top) { header(layout) }
    }

    private func header(_ layout: HowToLayout) -> some View {
        HStack(spacing: 12) {
            HowToRoundButton(label: "Back", systemImage: "chevron.left", size: 44) { dismiss() }
            Text(content.name)
                .font(.intent(17, .medium))
                .tracking(-0.2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: 44, height: 44) // keeps the name in the middle
        }
        .padding(.horizontal, IntentSpacing.gutter)
        .padding(.top, layout.safeTop)
        .background(alignment: .top) {
            LinearGradient(stops: [
                .init(color: .black, location: scrolled ? 0.58 : 0.46),
                .init(color: .black.opacity(scrolled ? 0.8 : 0.72), location: scrolled ? 0.70 : 0.64),
                .init(color: .black.opacity(scrolled ? 0.35 : 0.28), location: 0.85),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .frame(height: layout.safeTop + 116)
            .allowsHitTesting(false)
        }
    }

    /// The room is taller than the picture, so the light on its floor fades out behind the sentence.
    private func scene(_ layout: HowToLayout) -> some View {
        ZStack(alignment: .top) {
            HowToRoom(camera: layout.camera, space: layout.space, stage: stage, yaw: yaw, paused: fullscreen || away)
            if stage.isPlaceholder {
                HowToFigure(height: layout.figureHeight)
                    .position(x: layout.width / 2, y: layout.camera.middle)
            }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.5), location: 0.34),
                    .init(color: .black.opacity(0.72), location: 0.62),
                    .init(color: .black, location: 0.97),
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: HowToLayout.floor + 60)
            }
        }
        .frame(height: layout.picture + HowToLayout.floor)
        .contentShape(Rectangle())
        .simultaneousGesture(turn)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if !content.needsNoSetup { modeButton }

            Group {
                if turned || !stage.isPlaceholder { Color.clear } else {
                    Text("Animation coming soon")
                        .font(.intent(13))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Color.white.opacity(0.82))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 48)
            .allowsHitTesting(false)

            if turned { resetButton }
            if mode == .howTo {
                HowToRoundButton(label: "Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right", size: 48) {
                    withAnimation(.easeOut(duration: 0.25)) { fullscreen = true }
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var modeButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { mode = mode == .howTo ? .setup : .howTo }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: mode == .howTo ? "wrench.adjustable" : "play.fill")
                    .font(.system(size: 15))
                    .accessibilityHidden(true)
                Text(mode == .howTo ? "Setup" : "How to").font(.intent(15, .medium))
            }
            .padding(.horizontal, 20)
            .frame(minWidth: 116, minHeight: 48)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .howToGlass(Capsule())
        .accessibilityHint(mode == .howTo ? "Shows how to set up" : "Shows how to do it")
        .accessibilityIdentifier("how-to-mode")
    }

    private var resetButton: some View {
        HowToRoundButton(label: "Reset view", systemImage: "arrow.counterclockwise", size: 48) {
            // To the front by the shortest way; the room glides there by itself.
            yaw = (yaw / (2 * .pi)).rounded() * 2 * .pi
        }
    }

    private var sentence: some View {
        let text = mode == .howTo ? content.howTo : content.setup
        return VStack(alignment: .leading, spacing: 6) {
            Text(mode == .howTo ? "How to" : "Setup")
                .howToHeading()
            Text(text ?? (mode == .howTo ? "How-to coming soon" : "Setup coming soon"))
                .font(.intent(19))
                .tracking(-0.23)
                .lineSpacing(4)
                .foregroundStyle(text == nil ? Color.white.opacity(0.72) : Color.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .id(mode)
        .transition(reduceMotion ? AnyTransition(.opacity) : AnyTransition(.blurReplace))
    }

    private var muscles: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Muscles").howToHeading()
            VStack(spacing: 18) {
                HStack(spacing: 10) {
                    HowToBody(image: IntentFigure.front)
                    HowToBody(image: IntentFigure.back)
                }
                VStack(spacing: 4) {
                    Text(content.mainMuscles.joined(separator: ", "))
                        .font(.intent(17, .medium))
                    if !content.otherMuscles.isEmpty {
                        Text("Also " + content.otherMuscles.joined(separator: ", ").lowercased())
                            .font(.intent(14))
                            .foregroundStyle(Color.intent.mutedForeground)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .background(Color.intent.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Fullscreen

    /// The app is portrait only, so the picture is turned instead of the phone's layout.
    /// Its left edge is the phone's top, where the camera cut-out is.
    private func landscape(_ size: CGSize) -> some View {
        let height = size.width
        let figure = height * 0.86
        // Clear of the buttons in the corners.
        let space = HowToFraming.Space(width: Float(size.height * 0.68), top: 20, height: Float(height - 44), sunTop: 105)
        return ZStack {
            HowToRoom(camera: .init(picture: height, middle: height / 2, figureHeight: figure), space: space, stage: stage, yaw: yaw)
            if stage.isPlaceholder { HowToFigure(height: figure) }
        }
        .frame(width: size.height, height: size.width)
        .contentShape(Rectangle())
        .gesture(turn)
        .overlay(alignment: .topLeading) {
            HowToRoundButton(label: "Exit fullscreen", systemImage: "chevron.left", size: 44) {
                withAnimation(.easeOut(duration: 0.25)) { fullscreen = false }
            }
            .padding(.leading, 62)
            .padding(.top, 24)
        }
        .overlay(alignment: .bottomTrailing) {
            resetButton
                .padding(.trailing, 62)
                .padding(.bottom, 24)
        }
        .rotationEffect(.degrees(90))
        .frame(width: size.width, height: size.height)
        .background(Color.black)
    }

    // MARK: Turning

    /// A sideways drag turns the view; an up or down drag still scrolls the page.
    private var turn: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if grabbedYaw == nil {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    grabbedYaw = yaw
                }
                guard let grabbedYaw else { return }
                yaw = grabbedYaw - value.translation.width * 0.0079
            }
            .onEnded { value in
                guard let from = grabbedYaw else { return }
                grabbedYaw = nil
                let end = value.translation.width + (value.predictedEndTranslation.width - value.translation.width) * 0.4
                yaw = from - end * 0.0079
            }
    }
}

/// Where things go on the page, from the size of the screen.
struct HowToLayout {
    /// How far the room's floor runs on behind the text.
    static let floor: CGFloat = 200

    let width: CGFloat
    let safeTop: CGFloat
    /// Height of the picture, down to the buttons' lower edge.
    let picture: CGFloat
    let figureHeight: CGFloat
    let camera: HowToRoom.Camera
    /// Where the 3D lifter and the gear have to fit.
    let space: HowToFraming.Space

    init(screen: CGSize, safeTop: CGFloat) {
        width = screen.width
        self.safeTop = safeTop
        picture = min(560, (screen.height * 0.607).rounded())
        // The lifter stands between the exercise's name and the buttons, so nothing covers them.
        let top = safeTop + 44 + 8, bottom = picture - 56 - 12
        figureHeight = max(120, min(bottom - top, width * 0.86)) / 0.935 // the picture has some air around the body
        space = .init(width: Float(width * 0.94), top: Float(top), height: Float(max(120, bottom - top)), sunTop: Float(top + 39))
        camera = .init(picture: picture, middle: (top + bottom) / 2, figureHeight: figureHeight)
    }
}

private struct ScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
