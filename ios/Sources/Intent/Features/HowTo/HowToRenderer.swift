import IntentDesign
import IntentMotion
import MetalKit

/// Draws the how-to page's room, lifter and gear. Built once, away from the main thread:
/// compiling the shader there held up the whole page (black on a slow iPad simulator).
/// Metal's objects may be used from any thread.
final class HowToRenderer: @unchecked Sendable {
    static let color = MTLPixelFormat.bgra8Unorm, depth = MTLPixelFormat.depth32Float, samples = 4
    private static let shadowSize = 2048, groundSize = 256

    /// Matches `struct Frame` in the shader.
    struct Frame {
        var toScreen, toShadow: simd_float4x4
        var eye, lightTurn, frame, view, place, pixels: SIMD4<Float>
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let room, skin, gear, skinShadow, gearShadow, skinGround, gearGround: MTLRenderPipelineState
    private let behind, solid: MTLDepthStencilState
    private let sun, shadow, ground, groundDepth: MTLTexture

    private static let build = Task.detached(priority: .userInitiated) { HowToRenderer() }
    /// Set once built, so the next page or fullscreen shows the room from its first frame.
    @MainActor private(set) static var ready: HowToRenderer?

    /// Nil when there is no Metal device, no sun picture, or the shader fails to compile.
    @MainActor static func load() async -> HowToRenderer? {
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
            let library = try device.makeLibrary(source: howToShaderSource, options: nil)
            func pipeline(_ vertex: String, _ fragment: String?, color: MTLPixelFormat, samples: Int) throws -> MTLRenderPipelineState {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = library.makeFunction(name: vertex)
                desc.fragmentFunction = fragment.flatMap { library.makeFunction(name: $0) }
                desc.colorAttachments[0].pixelFormat = color
                desc.depthAttachmentPixelFormat = Self.depth
                desc.rasterSampleCount = samples
                return try device.makeRenderPipelineState(descriptor: desc)
            }
            room = try pipeline("room_vertex", "room_fragment", color: Self.color, samples: Self.samples)
            skin = try pipeline("skin_vertex", "skin_fragment", color: Self.color, samples: Self.samples)
            gear = try pipeline("gear_vertex", "gear_fragment", color: Self.color, samples: Self.samples)
            skinShadow = try pipeline("skin_shadow", nil, color: .invalid, samples: 1)
            gearShadow = try pipeline("gear_shadow", nil, color: .invalid, samples: 1)
            skinGround = try pipeline("skin_shadow", "ground_fragment", color: .r16Float, samples: 1)
            gearGround = try pipeline("gear_shadow", "ground_fragment", color: .r16Float, samples: 1)
        } catch {
            appLog.error("how-to room: shader build failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        func texture(_ format: MTLPixelFormat, _ size: Int) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }
        func depthState(_ compare: MTLCompareFunction, write: Bool) -> MTLDepthStencilState? {
            let desc = MTLDepthStencilDescriptor()
            desc.depthCompareFunction = compare
            desc.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: desc)
        }
        guard let shadow = texture(Self.depth, Self.shadowSize), let ground = texture(.r16Float, Self.groundSize),
              let groundDepth = texture(Self.depth, Self.groundSize),
              let behind = depthState(.always, write: false), let solid = depthState(.lessEqual, write: true) else { return nil }
        (self.shadow, self.ground, self.groundDepth) = (shadow, ground, groundDepth)
        (self.behind, self.solid) = (behind, solid)
        self.device = device
        self.queue = queue
        self.sun = sun
    }

    // MARK: Drawing

    /// Two small pictures: what the key light sees, and the floor seen from below.
    @MainActor func drawShadows(of lifter: HowToLifter, _ frame: inout Frame, _ buffer: MTLCommandBuffer) {
        let light = MTLRenderPassDescriptor()
        light.depthAttachment.texture = shadow
        light.depthAttachment.loadAction = .clear
        light.depthAttachment.clearDepth = 1
        light.depthAttachment.storeAction = .store
        let under = MTLRenderPassDescriptor()
        under.colorAttachments[0].texture = ground
        under.colorAttachments[0].loadAction = .clear
        under.colorAttachments[0].clearColor = MTLClearColor(red: 9, green: 9, blue: 9, alpha: 9)
        under.colorAttachments[0].storeAction = .store
        under.depthAttachment.texture = groundDepth
        under.depthAttachment.loadAction = .clear
        under.depthAttachment.clearDepth = 1
        under.depthAttachment.storeAction = .dontCare
        for (pass, skin, gear, number) in [(light, skinShadow, gearShadow, UInt32(0)), (under, skinGround, gearGround, UInt32(1))] {
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { continue }
            var number = number
            encoder.setDepthStencilState(solid)
            encoder.setVertexBytes(&number, length: MemoryLayout<UInt32>.stride, index: 4)
            lifter.draw(&frame, skin: skin, gear: gear, encoder)
            encoder.endEncoding()
        }
    }

    @MainActor func draw(_ lifter: HowToLifter?, _ frame: inout Frame, _ encoder: MTLRenderCommandEncoder) {
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        encoder.setFragmentTexture(sun, index: 0)
        encoder.setFragmentTexture(shadow, index: 1)
        encoder.setFragmentTexture(ground, index: 2)
        encoder.setDepthStencilState(behind)
        encoder.setRenderPipelineState(room)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        guard let lifter else { return }
        encoder.setFragmentTexture(lifter.shared.light, index: 3)
        encoder.setDepthStencilState(solid)
        lifter.draw(&frame, skin: skin, gear: gear, encoder)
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
