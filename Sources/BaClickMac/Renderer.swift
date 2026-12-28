import AppKit
import MetalKit

/// Coordinates a single display's simulation, render passes and frame completion.
final class Renderer: NSObject, MTKViewDelegate {
    let particleSystem = ParticleSystem()
    private let geometry: ParticleGeometry
    private let particles: ParticlePass
    private let bloom: BloomPass
    private let commandQueue: MTLCommandQueue
    private let bloomDebugView = getenv("BA_BLOOM_DEBUG_VIEW") != nil
    let bloomEnabled = getenv("BA_DISABLE_BLOOM") == nil
    private(set) var frame = DisplayFrameState()
    private(set) var bloomResolutionScale: CGFloat = 0.5
    private weak var currentView: MTKView?
    private var viewportSize = SIMD2<Float>(1, 1)
    private var settings: FXSettings

    init?(view: MTKView, settings: FXSettings) {
        guard let device = view.device, let queue = device.makeCommandQueue(),
              let resources = RenderResources(device: device, pixelFormat: view.colorPixelFormat) else { return nil }
        commandQueue = queue
        self.settings = settings
        geometry = ParticleGeometry(particles: particleSystem, settings: settings)
        particles = ParticlePass(resources: resources)
        bloom = BloomPass(resources: resources)
        super.init()
        particleSystem.ringScale = settings.ringScale
        particleSystem.shardScale = settings.shardScale
        view.delegate = self
        currentView = view
        updateProjection(view: view)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        updateProjection(view: view)
    }

    func setBloomResolution(_ scale: CGFloat) {
        guard scale != bloomResolutionScale else { return }
        bloomResolutionScale = scale
        if let view = currentView { updateProjection(view: view) }
    }

    func applySettings(_ newSettings: FXSettings) {
        let resize = newSettings.bloomLevels != settings.bloomLevels ||
            newSettings.bloomDiffusion != settings.bloomDiffusion
        settings = newSettings
        geometry.apply(newSettings)
        particleSystem.ringScale = newSettings.ringScale
        particleSystem.shardScale = newSettings.shardScale
        if resize, let view = currentView { updateProjection(view: view) }
    }

    private func updateProjection(view: MTKView) {
        let bounds = view.bounds
        viewportSize = SIMD2(Float(max(bounds.width, 1)), Float(max(bounds.height, 1)))
        geometry.setViewportHeight(bounds.height)
        particleSystem.setViewportHeight(bounds.height)

        var pixelSize = view.drawableSize
        if pixelSize.width <= 0 || pixelSize.height <= 0 {
            let backing = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            pixelSize = CGSize(width: bounds.width * backing, height: bounds.height * backing)
        }
        guard bloomEnabled, pixelSize.width > 0, pixelSize.height > 0 else { return }
        bloom.resize(pixelSize: pixelSize, scale: bloomResolutionScale, settings: settings)
    }

    func draw(in view: MTKView) {
        guard !frame.inFlight else { return }
        let now = CACurrentMediaTime()
        particleSystem.update(now: now)
        let hasContent = particles.prepare(geometry: geometry, now: now)
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let drawBloom = bloomEnabled && hasContent && bloom.encode(into: commandBuffer, settings: settings) { encoder in
            particles.drawParticles(encoder: encoder, viewport: viewportSize, settings: settings, sceneTarget: true)
        }

        guard let renderPassDescriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable else {
            return
        }
        renderPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderPassDescriptor.colorAttachments[0].loadAction = .clear
        renderPassDescriptor.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else { return }

        if !bloomDebugView {
            particles.drawParticles(encoder: encoder, viewport: viewportSize, settings: settings, sceneTarget: false)
        }
        if drawBloom { bloom.composite(into: encoder, settings: settings) }
        encoder.endEncoding()

        frame.submit(hasContent: hasContent)
        commandBuffer.addCompletedHandler { [weak self] buffer in
            let success = buffer.status == .completed
            DispatchQueue.main.async { [weak self] in
                self?.frame.complete(success: success)
            }
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
