import IntentMotion
import MetalKit

/// What the how-to page shows in its room.
enum HowToStage {
    case loading
    /// No animation for this exercise: `HowToFigure` stands there.
    case placeholder
    case playing(HowToLifter)

    var isLoading: Bool { if case .loading = self { true } else { false } }
    var isPlaceholder: Bool { if case .placeholder = self { true } else { false } }
    var lifter: HowToLifter? { if case .playing(let lifter) = self { lifter } else { nil } }
}

/// One exercise, ready to be drawn: its fixed parts in the graphics memory, and a few slots for
/// the moving ones. A new moment is worked out in the background, in a slot nobody is drawing.
/// On a slow phone the picture then skips moments; it never falls behind the clock.
final class HowToLifter: @unchecked Sendable {
    /// The same for every exercise.
    final class Shared: @unchecked Sendable {
        let kit: LifterKit
        let skinIndex, materials: MTLBuffer
        let light: MTLTexture

        init?(_ device: MTLDevice, _ kit: LifterKit) {
            let colors = kit.materials.flatMap { m -> [SIMD4<Float>] in
                let c = SIMD3(Float(m.color >> 16 & 255), Float(m.color >> 8 & 255), Float(m.color & 255)) / 255
                return [SIMD4(c, 1), SIMD4(m.metal, m.rough, m.double ? 1 : 0, 0)]
            }
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 66, height: 192, mipmapped: false)
            guard kit.light.count == 66 * 192 * 4, let index = device.buffer(kit.skinIndices),
                  let materials = device.buffer(colors), let light = device.makeTexture(descriptor: desc) else { return nil }
            kit.light.withUnsafeBytes {
                light.replace(region: MTLRegionMake2D(0, 0, 66, 192), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 66 * 8)
            }
            (self.kit, skinIndex, self.materials, self.light) = (kit, index, materials, light)
        }
    }

    private struct Slot {
        var skin, nodes, gear: MTLBuffer
    }

    let motion: LifterMotion
    let shared: Shared
    private let paint, gearIndex: MTLBuffer
    private let slots: [Slot]
    private let work = LifterMotion.Workspace()
    private let line = DispatchQueue(label: "how-to lifter", qos: .userInteractive)
    @MainActor private var front = 0
    @MainActor private var busy = false
    @MainActor private var start: Double?
    @MainActor private var shown = 0.0
    @MainActor private static var ready: Shared?

    /// Nil when the animation isn't in the app or can't be drawn.
    @MainActor static func load(_ key: String) async -> HowToLifter? {
        guard let renderer = await HowToRenderer.load() else { return nil }
        do {
            let motion = try await LifterLibrary.motion(key), kit = try await LifterLibrary.sharedKit()
            let known = ready
            let lifter = await Task.detached(priority: .userInitiated) { () -> HowToLifter? in
                guard let shared = known ?? Shared(renderer.device, kit) else { return nil }
                return HowToLifter(renderer.device, motion, shared)
            }.value
            ready = lifter?.shared ?? ready
            if lifter == nil { appLog.error("how-to: no memory for \(key, privacy: .public)") }
            return lifter
        } catch {
            appLog.error("how-to: animation \(key, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private init?(_ device: MTLDevice, _ motion: LifterMotion, _ shared: Shared) {
        // An exercise without gear still needs a buffer to bind.
        guard let paint = device.buffer(motion.paint),
              let gearIndex = device.buffer(motion.gearIndices.isEmpty ? [0] : motion.gearIndices),
              let gear = device.makeBuffer(length: max(1, motion.gear.count) * MemoryLayout<LifterMotion.GearPoint>.stride) else { return nil }
        motion.gear.withUnsafeBytes { if let from = $0.baseAddress { gear.contents().copyMemory(from: from, byteCount: $0.count) } }
        var slots: [Slot] = []
        for i in 0..<4 {
            guard let skin = device.makeBuffer(length: shared.kit.skinPoints * 6 * MemoryLayout<Float>.stride),
                  let nodes = device.makeBuffer(length: motion.nodeCount * 8 * MemoryLayout<SIMD4<Float>>.stride) else { return nil }
            var own = gear
            if motion.gearBends, i > 0 {
                guard let copy = device.makeBuffer(bytes: gear.contents(), length: gear.length) else { return nil }
                own = copy
            }
            slots.append(Slot(skin: skin, nodes: nodes, gear: own))
        }
        (self.motion, self.shared, self.paint, self.gearIndex, self.slots) = (motion, shared, paint, gearIndex, slots)
        fill(slots[0], at: 0)
    }

    private func fill(_ slot: Slot, at time: Double) {
        let nodes = motion.nodes(at: time)
        motion.write(nodes, to: slot.nodes.contents().assumingMemoryBound(to: SIMD4<Float>.self))
        motion.writeSkin(at: time, nodes, work, to: slot.skin.contents().assumingMemoryBound(to: Float.self))
        if motion.gearBends { motion.writeGear(at: time, work, to: slot.gear.contents().assumingMemoryBound(to: LifterMotion.GearPoint.self)) }
    }

    /// Asks for the moment `now`. The one before it stays on screen until that is ready.
    @MainActor func play(_ now: Double) {
        let begin = start ?? now
        start = begin
        let time = now - begin
        guard !busy, time - shown > 1 / 40 else { return }
        busy = true
        shown = time
        let next = (front + 1) % slots.count
        line.async { [self] in
            fill(slots[next], at: time.truncatingRemainder(dividingBy: motion.seconds))
            Task { @MainActor in
                front = next
                busy = false
            }
        }
    }

    @MainActor func draw(_ frame: inout HowToRenderer.Frame, skin: MTLRenderPipelineState, gear: MTLRenderPipelineState,
                         _ encoder: MTLRenderCommandEncoder) {
        let slot = slots[front]
        encoder.setVertexBytes(&frame, length: MemoryLayout<HowToRenderer.Frame>.stride, index: 0)
        encoder.setRenderPipelineState(skin)
        encoder.setVertexBuffer(slot.skin, offset: 0, index: 1)
        encoder.setVertexBuffer(paint, offset: 0, index: 2)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: shared.kit.skinIndices.count, indexType: .uint32,
                                      indexBuffer: shared.skinIndex, indexBufferOffset: 0)
        guard !motion.gearIndices.isEmpty else { return }
        encoder.setRenderPipelineState(gear)
        encoder.setVertexBuffer(slot.gear, offset: 0, index: 1)
        encoder.setVertexBuffer(slot.nodes, offset: 0, index: 2)
        encoder.setVertexBuffer(shared.materials, offset: 0, index: 3)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: motion.gearIndices.count, indexType: .uint32,
                                      indexBuffer: gearIndex, indexBufferOffset: 0)
    }
}

private extension MTLDevice {
    func buffer<T>(_ values: [T]) -> MTLBuffer? {
        values.withUnsafeBytes { bytes in bytes.baseAddress.flatMap { makeBuffer(bytes: $0, length: bytes.count) } }
    }
}
