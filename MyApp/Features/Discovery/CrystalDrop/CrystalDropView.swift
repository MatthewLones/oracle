import MetalKit
import SwiftUI

/// A single native pass using the source project's Crystal Drop shader.
/// No web view, runtime shader compilation, microphone, or particle renderer.
struct CrystalDropView: View {
    var phase: CrystalDropPhase = .idle
    var visible = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        CrystalDropSurface(phase: phase, running: visible && scenePhase == .active && !reduceMotion)
            .accessibilityHidden(true)
    }
}

private struct CrystalDropSurface: UIViewRepresentable {
    let phase: CrystalDropPhase
    let running: Bool
    func makeCoordinator() -> CrystalDropRenderer { CrystalDropRenderer() }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = false
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        context.coordinator.prepare(view)
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.setPhase(phase, animated: running)
        view.isPaused = !running
        if !running { DispatchQueue.main.async { view.draw() } }
    }
    static func dismantleUIView(_ view: MTKView, coordinator: CrystalDropRenderer) {
        view.isPaused = true
        view.delegate = nil
    }
}

final class CrystalDropRenderer: NSObject, MTKViewDelegate {
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var phase = CrystalDropPhase.idle
    private var from = CrystalDropPreset.idle
    private var target = CrystalDropPreset.idle
    private var values = CrystalDropPreset.idle
    private var transitionStart = CACurrentMediaTime()
    private var duration = 0.0
    private var lastFrame = CACurrentMediaTime()
    private var motionTime = 0.0
    private let lock = NSLock()
    private(set) var initializationError: String?
    private var frameDurations: [Double] = []
    var gpuFrameDurations: [Double] { lock.lock(); defer { lock.unlock() }; return frameDurations }

    func prepare(_ view: MTKView) {
        do {
            guard let device = view.device, let library = device.makeDefaultLibrary(),
                  let vertex = library.makeFunction(name: "vs_main"),
                  let fragment = library.makeFunction(name: "fs_main") else {
                throw NSError(domain: "CrystalDrop", code: 1, userInfo: [NSLocalizedDescriptionKey: "The Crystal Drop shader is unavailable."])
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            queue = device.makeCommandQueue()
        } catch { initializationError = error.localizedDescription }
    }
    func setPhase(_ next: CrystalDropPhase, animated: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard phase != next else { return }
        from = sample(CACurrentMediaTime())
        target = CrystalDropPreset.values(next)
        phase = next
        transitionStart = CACurrentMediaTime()
        duration = animated ? (next == .idle ? 0.85 : next == .thinking ? 0.42 : 0.48) : 0
    }
    private func sample(_ time: Double) -> [Float] {
        let mix = CrystalDropPreset.quadratic(duration == 0 ? 1 : (time-transitionStart)/duration)
        for index in 3..<136 { values[index] = from[index] + (target[index]-from[index])*mix }
        return values
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard view.bounds.width > 0, view.bounds.height > 0, let pipeline, let queue else { return }
        // Bound fill work on older phones while retaining a full-resolution SwiftUI edge/glow.
        let scale = min(view.contentScaleFactor, 512 / max(view.bounds.width, view.bounds.height))
        let size = CGSize(width: max(1, view.bounds.width*scale), height: max(1, view.bounds.height*scale))
        if view.drawableSize != size { view.drawableSize = size }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        lock.lock()
        var uniforms = sample(now)
        let dt = view.isPaused ? 0 : min(0.05, max(0, now-lastFrame))
        motionTime += dt*Double(uniforms[3]); lastFrame = now
        uniforms[0] = Float(size.width); uniforms[1] = Float(size.height)
        uniforms[2] = Float(motionTime/max(0.001, Double(uniforms[3])))
        lock.unlock()
        encoder.setRenderPipelineState(pipeline)
        uniforms.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.addCompletedHandler { [weak self] buffer in
            guard let self, buffer.status == .completed else { return }
            self.lock.lock()
            if self.frameDurations.count < 180 { self.frameDurations.append(max(0, buffer.gpuEndTime-buffer.gpuStartTime)) }
            self.lock.unlock()
        }
        command.present(drawable)
        command.commit()
    }
}
