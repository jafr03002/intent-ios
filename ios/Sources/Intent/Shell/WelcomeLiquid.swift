import IntentDesign
import MetalKit
import SwiftUI
import UIKit

/// The welcome screen's backdrop (IOS-3): graphite liquid metal with teal ridges.
///
/// It opens on a bundled still frame (`IntentBrand.welcomeLiquid`), so the very
/// first frame is the finished picture with nothing to compile. Once the shared
/// Metal build is ready (prewarmed at launch, awaited off the main thread here) the
/// live shader fades in over it, starting from the same moment (t = 52) the still
/// was rendered at, so the handover is invisible and the liquid just starts moving.
/// Reduce Motion, or no Metal: the still frame stays.
struct WelcomeLiquid: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var metalReady = false
    @State private var live = false

    var body: some View {
        Color.black
            .overlay {
                if let still = IntentBrand.welcomeLiquid {
                    still.resizable().scaledToFill()
                }
            }
            .overlay {
                if metalReady && !reduceMotion, let renderer = WashRenderer.shared, renderer.welcomePipeline != nil {
                    WelcomeLiquidMetalView(renderer: renderer) { live = true }
                        .opacity(live ? 1 : 0)
                        .animation(.easeOut(duration: 0.8), value: live)
                }
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                guard !reduceMotion else { return }
                await WashRenderer.ready()
                metalReady = true
            }
    }
}

private struct WelcomeLiquidMetalView: UIViewRepresentable {
    let renderer: WashRenderer
    var onFirstFrame: () -> Void

    func makeUIView(context: Context) -> WelcomeLiquidMTKView {
        let view = WelcomeLiquidMTKView(renderer: renderer)
        view.onFirstFrame = onFirstFrame
        return view
    }

    func updateUIView(_ view: WelcomeLiquidMTKView, context: Context) {
        view.onFirstFrame = onFirstFrame
    }
}

/// Matches `struct WelcomeUniforms` in the shader.
private struct WelcomeUniforms {
    var frame: SIMD4<Float> // res.x, res.y, time, unused
    var cyan: SIMD4<Float>
}

final class WelcomeLiquidMTKView: MTKView {
    /// The still frame's moment; the live liquid starts here.
    private static let startTime: Float = 52
    private let renderer: WashRenderer
    private let start = CACurrentMediaTime()
    private let cyan: SIMD4<Float>
    var onFirstFrame: (() -> Void)?
    private var drawnOnce = false

    init(renderer: WashRenderer) {
        self.renderer = renderer
        var r: CGFloat = 0.378, g: CGFloat = 0.876, b: CGFloat = 0.942, a: CGFloat = 1
        UIColor(Color.intent.sessionsCyan).getRed(&r, green: &g, blue: &b, alpha: &a)
        cyan = SIMD4(Float(r), Float(g), Float(b), 1)
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        isOpaque = true
        backgroundColor = .black
        preferredFramesPerSecond = 60
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Soft gradients only, so it renders below device resolution like LiveWash.
        if let window {
            contentScaleFactor = min(window.screen.scale, 2) * 0.6
        }
    }

    override func draw(_ rect: CGRect) {
        guard let pipeline = renderer.welcomePipeline,
              let drawable = currentDrawable,
              let pass = currentRenderPassDescriptor,
              let buffer = renderer.queue.makeCommandBuffer() else { return }

        let size = drawableSize
        let t = Self.startTime + Float(CACurrentMediaTime() - start)
        var u = WelcomeUniforms(frame: SIMD4(Float(size.width), Float(size.height), t, 0), cyan: cyan)

        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<WelcomeUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()

        if !drawnOnce {
            drawnOnce = true
            let callback = onFirstFrame
            DispatchQueue.main.async { callback?() }
        }
    }
}
