import Foundation
import Metal

/// All per-display HDR targets and the glow pyramid share one lifetime.
final class BloomPass {
    private let resources: RenderResources
    private var hdrSceneTexture: MTLTexture?
    private var bloomDownTextures: [MTLTexture] = []
    private var bloomUpTextures: [MTLTexture] = []
    private var bloomLevelCount: Int = 4
    private var bloomSampleScale: Float = 1.0
    private var sceneSize: CGSize = .zero
    // Reused render pass descriptors (set per pass every frame) to avoid
    // per-frame allocation churn.
    private let scenePassDescriptor = MTLRenderPassDescriptor()
    private let prefilterPassDescriptor = MTLRenderPassDescriptor()
    private let downsamplePassDescriptor = MTLRenderPassDescriptor()
    private let upsamplePassDescriptor = MTLRenderPassDescriptor()

    init(resources: RenderResources) { self.resources = resources }

    /// Composite only if we encoded a fresh scene for this frame.
    func encode(into commandBuffer: MTLCommandBuffer, settings: FXSettings,
                drawScene: (MTLRenderCommandEncoder) -> Void) -> Bool {
        guard let hdr = hdrSceneTexture, !bloomDownTextures.isEmpty,
              !bloomUpTextures.isEmpty else { return false }
        let scenePass = scenePassDescriptor
        scenePass.colorAttachments[0].texture = hdr
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) else { return false }
        drawScene(encoder)
        encoder.endEncoding()

        // Prefilter bright energy, downsample, upsample.
        renderPrefilter(settings: settings, source: hdr, dest: bloomDownTextures[0], commandBuffer: commandBuffer)
        for i in 1..<bloomLevelCount {
            renderDownsample(source: bloomDownTextures[i - 1], dest: bloomDownTextures[i], commandBuffer: commandBuffer)
        }
        let last = bloomLevelCount - 1
        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.copy(from: bloomDownTextures[last], to: bloomUpTextures[last])
            blit.endEncoding()
        }
        if bloomLevelCount >= 2 {
            for i in stride(from: bloomLevelCount - 2, through: 0, by: -1) {
                renderUpsample(
                    coarse: bloomUpTextures[i + 1],
                    fine: bloomDownTextures[i],
                    dest: bloomUpTextures[i],
                    commandBuffer: commandBuffer
                )
            }
        }
        return true
    }

    func composite(into encoder: MTLRenderCommandEncoder, settings: FXSettings) {
        guard let finalBloom = bloomUpTextures.first, let hdrScene = hdrSceneTexture else { return }
        encoder.setRenderPipelineState(resources.bloomAddPipeline)
        encoder.setFragmentTexture(finalBloom, index: 0)
        encoder.setFragmentTexture(hdrScene, index: 1)
        encoder.setFragmentSamplerState(resources.sampler, index: 0)
        var bloomTexel = SIMD2<Float>(
            1.0 / Float(max(finalBloom.width, 1)),
            1.0 / Float(max(finalBloom.height, 1))
        )
        encoder.setFragmentBytes(&bloomTexel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        let intensityFactor = Float(Foundation.exp(Double(settings.bloomStrength) / 10.0 * 0.6931471805599453) - 1.0) * settings.bloomBoost
        var sampleScaleAndIntensity = SIMD2<Float>(bloomSampleScale, intensityFactor)
        encoder.setFragmentBytes(&sampleScaleAndIntensity, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        var falloff = settings.bloomFalloff
        encoder.setFragmentBytes(&falloff, length: MemoryLayout<Float>.size, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func renderPrefilter(settings: FXSettings, source: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = prefilterPassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(resources.prefilterPipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(resources.sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(source.width), 1.0 / Float(source.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        let linearThreshold = Self.gammaToLinearUnit(settings.bloomThreshold)
        let knee = linearThreshold * 0.0 + 0.00001
        var thresholdVec = SIMD4<Float>(
            linearThreshold,
            linearThreshold - knee,
            knee * 2.0,
            0.25 / knee
        )
        encoder.setFragmentBytes(&thresholdVec, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        var clampValue: Float = 65504.0
        encoder.setFragmentBytes(&clampValue, length: MemoryLayout<Float>.size, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func renderDownsample(source: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = downsamplePassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(resources.downsamplePipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(resources.sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(source.width), 1.0 / Float(source.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func renderUpsample(coarse: MTLTexture, fine: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = upsamplePassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(resources.upsamplePipeline)
        encoder.setFragmentTexture(coarse, index: 0)
        encoder.setFragmentTexture(fine, index: 1)
        encoder.setFragmentSamplerState(resources.sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(coarse.width), 1.0 / Float(coarse.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        var sampleScale = bloomSampleScale
        encoder.setFragmentBytes(&sampleScale, length: MemoryLayout<Float>.size, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    func resize(pixelSize: CGSize, scale: CGFloat, settings: FXSettings) {
        let device = resources.device
        // Bloom is soft, so render it at reduced resolution to cut memory/GPU
        // cost (0.5x native normally, 0.25x under GPU pressure).
        let bloomWidth = max(1, Int(pixelSize.width * scale))
        let bloomHeight = max(1, Int(pixelSize.height * scale))

        // Original MXFinalBloom: iterations and sampleScale come from the
        // diffusion parameter and the starting (half-res) texture size.
        let maxSize = Double(max(bloomWidth, bloomHeight))
        let logSize = log2(max(maxSize, 1.0))
        let logIterations = logSize + Double(settings.bloomDiffusion) - 10.0
        let iterationFloor = floor(logIterations)
        var iterations = Int(iterationFloor)
        iterations = max(1, min(iterations, 16))
        if settings.bloomLevels > 0 {
            iterations = min(iterations, settings.bloomLevels)
        }
        bloomLevelCount = iterations
        bloomSampleScale = Float(0.5 + logIterations - iterationFloor)

        if hdrSceneTexture != nil && bloomDownTextures.count == iterations &&
            sceneSize.width == CGFloat(bloomWidth) && sceneSize.height == CGFloat(bloomHeight) {
            return
        }

        sceneSize = CGSize(width: bloomWidth, height: bloomHeight)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: bloomWidth,
            height: bloomHeight,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        hdrSceneTexture = device.makeTexture(descriptor: descriptor)

        bloomDownTextures.removeAll()
        bloomUpTextures.removeAll()
        guard hdrSceneTexture != nil else { return }
        var w = bloomWidth
        var h = bloomHeight
        for _ in 0..<bloomLevelCount {
            let levelDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: w,
                height: h,
                mipmapped: false
            )
            levelDesc.usage = [.renderTarget, .shaderRead, .shaderWrite]
            guard let down = device.makeTexture(descriptor: levelDesc),
                  let up = device.makeTexture(descriptor: levelDesc) else {
                // Never leave a partial pyramid for the next frame to index.
                bloomDownTextures.removeAll()
                bloomUpTextures.removeAll()
                hdrSceneTexture = nil
                return
            }
            bloomDownTextures.append(down)
            bloomUpTextures.append(up)
            w = max(1, w / 2)
            h = max(1, h / 2)
        }
    }

    /// Unity's GammaToLinearSpace for a normalized [0,1] sRGB value.
    private static func gammaToLinearUnit(_ value: Float) -> Float {
        let c = min(max(value, 0), 1)
        if c <= 0.04045 {
            return c / 12.92
        }
        return pow((c + 0.055) / 1.055, 2.4)
    }
}
