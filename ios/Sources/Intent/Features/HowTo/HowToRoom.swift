import IntentDesign
import IntentMotion
import MetalKit
import SwiftUI

/// The picture on the how-to page: a grey gym room with the big Intent sun on the horizon and
/// soft beams of light, and in front of it the lifter doing the exercise. Turning the view
/// (`yaw`) moves past the sun, which stays where it is in the room.
///
/// The lifter is drawn on top of the room, so no beam can ever cross them. Without a lifter
/// the room stays empty and `HowToFigure` stands in front of it.
///
/// Compiled from source at runtime, like LiveWash (xtool has no Metal compiler). Without
/// Metal only the plain gradient underneath shows.
struct HowToRoom: View {
    /// The camera for `HowToFigure`: a 26 degree lens looking at a point 0.885 m above the floor.
    struct Camera: Equatable {
        /// Height of the picture the lens fills; the view itself may be taller.
        var picture: CGFloat
        /// Where the lifter's middle is, from the top.
        var middle: CGFloat
        /// Metres from the lifter.
        var distance: CGFloat

        /// Places a figure `height` points tall (`HowToFigure`, all of its picture).
        init(picture: CGFloat, middle: CGFloat, figureHeight height: CGFloat) {
            self.picture = picture
            self.middle = middle
            distance = picture * 0.5 / CGFloat(HowToFraming.lens) * 2.008 / max(height, 1)
        }
    }

    var camera: Camera
    /// The free part of the picture, where the 3D lifter has to fit.
    var space: HowToFraming.Space
    var stage: HowToStage
    /// Radians around the lifter.
    var yaw: CGFloat
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renderer = HowToRenderer.ready

    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .black, location: 0.16),
                .init(color: Color(white: 0.11), location: 0.33),
                .init(color: Color(white: 0.30), location: 0.60),
                .init(color: Color(white: 0.34), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            // The room waits for the lifter: where the camera stands depends on the exercise.
            if let renderer, !stage.isLoading {
                RoomMetalView(renderer: renderer, camera: camera, space: space, lifter: stage.lifter, yaw: yaw,
                              paused: paused, reduceMotion: reduceMotion)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.35), value: stage.isLoading)
        .task {
            guard renderer == nil, let built = await HowToRenderer.load() else { return }
            withAnimation(.easeOut(duration: 0.3)) { renderer = built }
        }
        .accessibilityHidden(true)
    }
}

private struct RoomMetalView: UIViewRepresentable {
    let renderer: HowToRenderer
    var camera: HowToRoom.Camera
    var space: HowToFraming.Space
    var lifter: HowToLifter?
    var yaw: CGFloat
    var paused: Bool
    var reduceMotion: Bool

    func makeUIView(context: Context) -> RoomMTKView {
        let view = RoomMTKView(renderer: renderer)
        update(view)
        return view
    }

    func updateUIView(_ view: RoomMTKView, context: Context) { update(view) }

    private func update(_ view: RoomMTKView) {
        view.camera = camera
        view.space = space
        view.lifter = lifter
        view.yawTarget = Float(yaw)
        view.calm = reduceMotion
        // Reduce Motion: the beams stand still and turning doesn't glide. The lifter keeps
        // moving, that is what the page is for; an empty room is a still picture.
        let still = reduceMotion && lifter == nil
        view.isPaused = paused || still
        view.enableSetNeedsDisplay = still
        view.still = still
        if still { view.setNeedsDisplay() }
    }
}

private final class RoomMTKView: MTKView {
    /// "Very soft", Jakob's pick (2026-12-29).
    private static let rays: Float = 0.4
    /// Half the width of the floor that catches shadows, in metres.
    private static let shadowFloor: Float = 2.1

    private let renderer: HowToRenderer
    private let start = CACurrentMediaTime()
    private var last = CACurrentMediaTime()
    private var yaw: Float?

    var camera = HowToRoom.Camera(picture: 1, middle: 0, figureHeight: 1)
    var space = HowToFraming.Space(width: 1, top: 0, height: 1, sunTop: 0)
    var lifter: HowToLifter?
    var yawTarget: Float = 0
    var still = false
    var calm = false

    init(renderer: HowToRenderer) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = HowToRenderer.color
        depthStencilPixelFormat = HowToRenderer.depth
        sampleCount = HowToRenderer.samples
        clearDepth = 1
        framebufferOnly = true
        isOpaque = true
        backgroundColor = .black
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { contentScaleFactor = min(window.screen.scale, 2) }
        if still { setNeedsDisplay() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if still { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, now - last))
        last = now
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }

        let from = yaw ?? yawTarget
        let next = calm ? yawTarget : from + (yawTarget - from) * (1 - exp(-dt * 14))
        yaw = next
        // 30 a second is how the animations were made; only turning needs every frame.
        preferredFramesPerSecond = abs(yawTarget - next) > 0.001 ? 60 : 30
        lifter?.play(now)

        guard let drawable = currentDrawable, let pass = currentRenderPassDescriptor,
              let buffer = renderer.queue.makeCommandBuffer() else { return }
        var frame = self.frame(yaw: next, seconds: calm ? 12 : Float(now - start) + 12)
        if let lifter { renderer.drawShadows(of: lifter, &frame, buffer) }
        pass.colorAttachments[0].loadAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        renderer.draw(lifter, &frame, encoder)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private func frame(yaw: Float, seconds: Float) -> HowToRenderer.Frame {
        let size = SIMD2(Float(bounds.width), Float(bounds.height)), picture = Float(camera.picture)
        let scale = Float(drawableSize.width / bounds.width)
        guard let lifter else {
            return .init(toScreen: .init(1), toShadow: .init(1), eye: .zero, lightTurn: SIMD4(1, 0, 0, Self.shadowFloor),
                         frame: SIMD4(size.x, picture, Float(camera.middle), seconds),
                         view: SIMD4(yaw, 0.105, Float(camera.distance), Self.rays),
                         place: SIMD4(0.885, 0, 0, 0), pixels: SIMD4(scale, 0.78, 0, 0))
        }
        let shot = lifter.motion.framing.shot(yaw: yaw, space: space, picture: picture, size: size)
        return .init(toScreen: .init(columns: (shot.toScreen[0], shot.toScreen[1], shot.toScreen[2], shot.toScreen[3])),
                     toShadow: .init(columns: (shot.toShadow[0], shot.toShadow[1], shot.toShadow[2], shot.toShadow[3])),
                     eye: SIMD4(shot.eye, 1), lightTurn: SIMD4(shot.lightTurn.x, shot.lightTurn.y, 1, Self.shadowFloor),
                     frame: SIMD4(size.x, picture, shot.middle, seconds),
                     view: SIMD4(yaw, shot.pitch, shot.distance, Self.rays),
                     place: SIMD4(shot.target.y, shot.target.x, shot.target.z, shot.turn),
                     pixels: SIMD4(scale, shot.sunHeight, 0, 0))
    }
}
