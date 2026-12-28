import Metal

/// Upload once, then draw the same buffers into the HDR and visible targets.
final class ParticlePass {
    private let resources: RenderResources
    private let disks = VertexBatch<TexturedVertex>()
    private let rings = VertexBatch<RingVertex>()
    private let triangles = VertexBatch<TexturedVertex>()
    private let trails = VertexBatch<TexturedVertex>()

    init(resources: RenderResources) { self.resources = resources }

    func prepare(geometry: ParticleGeometry, now: Double) -> Bool {
        geometry.build(at: now, disks: &disks.vertices, rings: &rings.vertices,
                       triangles: &triangles.vertices, trails: &trails.vertices)
        let device = resources.device
        disks.prepare(device)
        rings.prepare(device)
        triangles.prepare(device)
        trails.prepare(device)
        return !disks.vertices.isEmpty || !rings.vertices.isEmpty ||
            !triangles.vertices.isEmpty || !trails.vertices.isEmpty
    }

    static func clickEmission(_ settings: FXSettings, sceneTarget: Bool) -> Float {
        sceneTarget ? max(0, settings.clickBrightness) * settings.clickBloomStrength
                    : max(1, settings.clickBrightness)
    }

    func drawParticles(encoder: MTLRenderCommandEncoder, viewport: SIMD2<Float>,
                       settings: FXSettings, sceneTarget: Bool) {
        var viewportSize = viewport
        let diskPipeline = sceneTarget ? resources.sceneDiskPipeline : resources.diskPipeline
        let ringPipeline = sceneTarget ? resources.sceneRingPipeline : resources.ringPipeline
        let trailPipeline = sceneTarget ? resources.sceneTrailPipeline : resources.trailPipeline

        encoder.setVertexBytes(&viewportSize, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)

        // Separate glow source intensity for click vs trail: the HDR scene
        // brightness controls how strongly each contributes to bloom.
        // settings.clickBrightness scales the whole click effect, but the
        // VISIBLE pass never drops below 1.0 — below that only the glow
        // fades, otherwise 0 would paint the sprites BLACK (color x 0 with
        // alpha intact) instead of the plain blue "glow off" look.
        var diskEmission = BAEffect.disk.emission * Self.clickEmission(settings, sceneTarget: sceneTarget)
        encoder.setFragmentBytes(&diskEmission, length: MemoryLayout<Float>.size, index: 2)
        draw(disks, texture: resources.circleTexture, pipeline: diskPipeline, encoder: encoder)

        var ringEmission = BAEffect.rings.hdrIntensity * Self.clickEmission(settings, sceneTarget: sceneTarget)
        encoder.setFragmentBytes(&ringEmission, length: MemoryLayout<Float>.size, index: 2)
        draw(rings, texture: resources.ringTexture, pipeline: ringPipeline, encoder: encoder)

        if sceneTarget {
            var trailEmission = settings.trailBloomStrength
            encoder.setFragmentBytes(&trailEmission, length: MemoryLayout<Float>.size, index: 2)
        }
        draw(trails, texture: resources.trailTexture, pipeline: trailPipeline, encoder: encoder)
        if !sceneTarget {
            draw(triangles, texture: resources.triangleTexture, pipeline: resources.trianglePipeline, encoder: encoder)
        }
    }

    /// One reusable buffer per particle type. The frame gate prevents a CPU
    /// write during a GPU read, even if the next display tick arrives early.
    private final class VertexBatch<Vertex> {
        var vertices: [Vertex] = []
        private var buffer: MTLBuffer?
        private var byteCount: Int { vertices.count * MemoryLayout<Vertex>.stride }

        func prepare(_ device: MTLDevice) {
            guard byteCount > 4096 else { return }
            if (buffer?.length ?? 0) < byteCount {
                buffer = device.makeBuffer(length: byteCount, options: .storageModeShared)
            }
            guard let buffer else { return }
            vertices.withUnsafeBytes { bytes in
                buffer.contents().copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
            }
        }

        func bind(to encoder: MTLRenderCommandEncoder) -> Bool {
            guard !vertices.isEmpty else { return false }
            if byteCount <= 4096 {
                vertices.withUnsafeBytes { bytes in
                    encoder.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 0)
                }
            } else if let buffer {
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            } else { return false }
            return true
        }
    }

    private func draw<Vertex>(_ batch: VertexBatch<Vertex>, texture: MTLTexture,
                              pipeline: MTLRenderPipelineState, encoder: MTLRenderCommandEncoder) {
        guard batch.bind(to: encoder) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(resources.sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: batch.vertices.count)
    }
}
