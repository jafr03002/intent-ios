import IntentDesign
import MetalKit
import SwiftUI

/// The grey gym room behind the lifter: a round wall, a floor, the big Intent sun on the
/// horizon and soft beams of light coming from it. Turning the view (`yaw`) moves past the
/// sun, which stays where it is in the room.
///
/// The lifter is drawn on top of this view, so no beam can ever cross them. The 3D animation
/// goes there too, on a transparent background, with the same camera (`Camera`).
///
/// Compiled from source at runtime, like LiveWash (xtool has no Metal compiler). Without
/// Metal only the plain gradient underneath shows.
struct HowToRoom: View {
    /// The room's camera: a 26 degree lens looking at a point 0.885 m above the floor.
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
            distance = picture * 0.5 / 0.23087 * 2.008 / max(height, 1)
        }
    }

    var camera: Camera
    /// Radians around the lifter.
    var yaw: CGFloat
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renderer = RoomRenderer.ready

    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .black, location: 0.16),
                .init(color: Color(white: 0.11), location: 0.33),
                .init(color: Color(white: 0.30), location: 0.60),
                .init(color: Color(white: 0.34), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            if let renderer {
                RoomMetalView(renderer: renderer, camera: camera, yaw: yaw, paused: paused, reduceMotion: reduceMotion)
                    .transition(.opacity)
            }
        }
        .task {
            guard renderer == nil, let built = await RoomRenderer.load() else { return }
            withAnimation(.easeOut(duration: 0.3)) { renderer = built }
        }
        .accessibilityHidden(true)
    }
}

private struct RoomMetalView: UIViewRepresentable {
    let renderer: RoomRenderer
    var camera: HowToRoom.Camera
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
        view.yawTarget = Float(yaw)
        // Reduce Motion: a still picture, drawn again only when something changes.
        view.isPaused = paused || reduceMotion
        view.enableSetNeedsDisplay = reduceMotion
        view.still = reduceMotion
        if reduceMotion { view.setNeedsDisplay() }
    }
}

/// Built once, away from the main thread: compiling the shader there held up the whole page
/// (black on a slow iPad simulator). Metal's objects may be used from any thread.
private final class RoomRenderer: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let sun: MTLTexture

    private static let build = Task.detached(priority: .userInitiated) { RoomRenderer() }
    /// Set once built, so the next page or fullscreen shows the room from its first frame.
    @MainActor private(set) static var ready: RoomRenderer?

    /// Nil when there is no Metal device, no sun picture, or the shader fails to compile.
    @MainActor static func load() async -> RoomRenderer? {
        let built = await build.value
        ready = built
        return built
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let sun = Self.sunTexture(device, queue) else {
            appLog.error("how-to room: no Metal device or no sun picture")
            return nil
        }
        do {
            let library = try device.makeLibrary(source: roomShaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "room_vertex")
            desc.fragmentFunction = library.makeFunction(name: "room_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            appLog.error("how-to room: shader build failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        self.device = device
        self.queue = queue
        self.sun = sun
    }

    /// The sun's pixels with premultiplied alpha, plus smaller copies for clean edges.
    private static func sunTexture(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        guard let data = IntentBrand.sunDataHD, let image = UIImage(data: data)?.cgImage else { return nil }
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        guard let pixels = context.data, let texture = device.makeTexture(descriptor: desc),
              let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        buffer.commit()
        return texture
    }
}

/// Matches `struct Uniforms` in the shader.
private struct RoomUniforms {
    var frame: SIMD4<Float>  // width, picture height, y of the lifter's middle (points), seconds
    var view: SIMD4<Float>   // yaw, pitch, distance, ray strength
    var pixels: SIMD4<Float> // pixels per point
}

private final class RoomMTKView: MTKView {
    private static let pitch: Float = 0.105
    /// "Very soft", Jakob's pick (2026-12-29).
    private static let rays: Float = 0.4

    private let renderer: RoomRenderer
    private let start = CACurrentMediaTime()
    private var last = CACurrentMediaTime()
    private var yaw: Float?

    var camera = HowToRoom.Camera(picture: 1, middle: 0, figureHeight: 1)
    var yawTarget: Float = 0
    var still = false

    init(renderer: RoomRenderer) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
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
        guard window != nil, bounds.width > 0,
              let drawable = currentDrawable,
              let pass = currentRenderPassDescriptor,
              let buffer = renderer.queue.makeCommandBuffer() else { return }

        let from = yaw ?? yawTarget
        let next = still ? yawTarget : from + (yawTarget - from) * (1 - exp(-dt * 14))
        yaw = next
        // The beams drift slowly; only turning needs every frame.
        preferredFramesPerSecond = abs(yawTarget - next) > 0.001 ? 60 : 30

        var u = RoomUniforms(
            frame: SIMD4(Float(bounds.width), Float(camera.picture), Float(camera.middle), still ? 12 : Float(now - start) + 12),
            view: SIMD4(next, Self.pitch, Float(camera.distance), Self.rays),
            pixels: SIMD4(Float(drawableSize.width / bounds.width), 0, 0, 0))

        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(renderer.pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<RoomUniforms>.stride, index: 0)
        encoder.setFragmentTexture(renderer.sun, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

// MARK: - Shader

/// Sizes are metres. The room and the sun have the same measurements as the 3D scene the page
/// was designed in, so the animation drops in without moving anything.
private let roomShaderSource = """
#include <metal_stdlib>
using namespace metal;

#define TARGET_Y 0.885
#define ROOM 6.5
#define SUN_X -0.22
#define SUN_Y 0.78
#define SUN_Z 6.1
#define SUN_SIZE 2.62
#define SUN_ARG texture2d<float> sun
#define SUN_AT(uv) sun.sample(sunSampler, uv, level(0.6))

constexpr sampler sunSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);

struct Uniforms {
    float4 frame;
    float4 view;
    float4 pixels;
};

struct VOut { float4 pos [[position]]; };

vertex VOut room_vertex(uint vid [[vertex_id]]) {
    const float2 corners[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    VOut o;
    o.pos = float4(corners[vid], 0.0, 1.0);
    return o;
}

static float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
static float n1(float x) {
    float i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(h1(i), h1(i + 1.0), f);
}

/// Light from the soft round glow, 0 at the rim.
static float glow(float2 p) { float d = clamp(1.0 - length(p), 0.0, 1.0); return d * d * (3.0 - 2.0 * d); }

struct Look { float3 eye; float3 right; float3 up; float3 ahead; };

static Look lookAt(float yaw, float pitch, float dist) {
    float3 back = float3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch));
    Look l;
    l.eye = float3(0.0, TARGET_Y, 0.0) + back * dist;
    l.ahead = -back;
    l.right = float3(cos(yaw), 0.0, -sin(yaw));
    l.up = cross(l.right, l.ahead);
    return l;
}

/// The room at one pixel. `frag` counts down from the top left. `frame`: width, picture height, y of
/// the lifter's middle, seconds. `view`: yaw, pitch, distance, ray strength. `sun` is its picture.
static float3 room(float2 frag, float4 frame, float4 view, SUN_ARG) {
    Look l = lookAt(view.x, view.y, view.z);
    float focal = frame.y * 0.5 / 0.23087;                       // a 26 degree lens
    float2 q = float2(frag.x - frame.x * 0.5, frame.z - frag.y) / focal;
    float3 dir = normalize(l.ahead + l.right * q.x + l.up * q.y);

    // The round wall and the floor.
    float a = dot(dir.xz, dir.xz), b = dot(l.eye.xz, dir.xz), c = dot(l.eye.xz, l.eye.xz) - ROOM * ROOM;
    float wallT = (-b + sqrt(max(b * b - a * c, 0.0))) / max(a, 1e-5);
    float floorT = dir.y < -1e-5 ? -l.eye.y / dir.y : 1e6;
    bool onFloor = floorT < wallT;
    float3 hit = l.eye + dir * min(floorT, wallT);

    float up = hit.y;
    float3 wall = mix(float3(0.169, 0.173, 0.188), float3(0.102, 0.106, 0.118), smoothstep(0.1, 1.2, up));
    wall = mix(wall, float3(0.0), smoothstep(0.8, 2.5, up));
    float far = length(hit.xz - float2(0.0, 2.2)) / (ROOM + 2.2);
    float3 ground = mix(float3(0.375, 0.38, 0.42), float3(0.169, 0.173, 0.188), smoothstep(0.1, 0.98, far));
    float edge = clamp(0.5 + (wallT - floorT) * 0.6, 0.0, 1.0);  // no hard line at the horizon
    float3 col = mix(wall, ground, edge);

    // The sun stands on the horizon, far behind the lifter.
    float sunT = (-SUN_Z - l.eye.z) / dir.z;
    if (sunT > 0.0) {
        float3 s = l.eye + dir * sunT;
        float2 p = float2(s.x - SUN_X, s.y - SUN_Y);
        if (!onFloor) {
            col += float3(0.90, 0.94, 1.0) * glow(p / float2(3.2, 2.7)) * 0.15;
            float2 uv = float2(p.x, -p.y) / SUN_SIZE + 0.5;
            if (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) {
                float4 t = SUN_AT(uv);                           // premultiplied
                float k = 0.8 * smoothstep(0.0, 0.10, up);
                col = col * (1.0 - t.a * k) + t.rgb * k;
            }
        }
    }
    if (onFloor) {
        col += float3(0.90, 0.94, 1.0) * glow((hit.xz - float2(SUN_X * 0.8, -4.2)) / float2(2.3, 2.4)) * 0.13;
        col *= 1.0 - 0.62 * exp(-dot(hit.xz * float2(1.0, 1.7), hit.xz * float2(1.0, 1.7)) * 5.5);  // the lifter's shadow
    }

    // Beams fan out from where the sun is on screen. They are light on the wall and the floor,
    // and the lifter is drawn on top of this picture, so they can never cross them.
    float3 toSun = float3(SUN_X, SUN_Y, -SUN_Z) - l.eye;
    float depth = dot(toSun, l.ahead);
    if (depth > 0.5) {
        float2 at = float2(dot(toSun, l.right), dot(toSun, l.up)) / depth * focal;
        float2 v = float2(frag.x - frame.x * 0.5 - at.x, frag.y - frame.z + at.y) / min(frame.x, frame.y * 1.1);
        float r = length(v), ang = atan2(v.x, v.y);
        float beam = 0.62 * n1(ang * 6.5 + frame.w * 0.09 + 20.0) + 0.38 * n1(ang * 15.0 - frame.w * 0.13 + 60.0);
        beam = smoothstep(0.40, 0.86, beam);
        float fall = exp(-r * 2.1) * smoothstep(0.10, 0.24, r);
        float side = (0.35 + 0.65 * exp(-ang * ang * 0.55)) * (1.0 - smoothstep(2.5, 3.14, abs(ang)));
        float off = max(0.0, abs(at.x) / (frame.x * 0.5) - 0.9);
        col += float3(0.90, 0.94, 1.0) * (beam * 0.62 + 0.10) * fall * side * view.w * exp(-off * 1.1);
    }
    // Dither, so the long dark gradients don't band.
    return col + (fract(52.9829189 * fract(dot(frag, float2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
}

fragment float4 room_fragment(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                              texture2d<float> sun [[texture(0)]]) {
    return float4(room(in.pos.xy / u.pixels.x, u.frame, u.view, sun), 1.0);
}
"""
