import Foundation
import Metal

/// Immutable GPU resources shared by the passes for one display.
final class RenderResources {
    let device: MTLDevice
    let sampler: MTLSamplerState

    let sceneDiskPipeline: MTLRenderPipelineState
    let sceneRingPipeline: MTLRenderPipelineState
    let sceneTrailPipeline: MTLRenderPipelineState
    let diskPipeline: MTLRenderPipelineState
    let ringPipeline: MTLRenderPipelineState
    let trailPipeline: MTLRenderPipelineState
    let trianglePipeline: MTLRenderPipelineState
    let bloomAddPipeline: MTLRenderPipelineState
    let prefilterPipeline: MTLRenderPipelineState
    let downsamplePipeline: MTLRenderPipelineState
    let upsamplePipeline: MTLRenderPipelineState
    let circleTexture: MTLTexture
    let ringTexture: MTLTexture
    let triangleTexture: MTLTexture
    let trailTexture: MTLTexture

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        guard let library = try? device.makeLibrary(source: ShaderSource.source, options: nil) else {
            dlog("[renderer] FAILED to compile Metal shaders")
            return nil
        }
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            return nil
        }
        self.sampler = sampler

        // Load the original game-derived textures from the web project.
        guard let circle = Self.loadTexture(device: device, name: "circle", ext: "rgba", width: 512, height: 512, pixelFormat: .rgba8Unorm_srgb),
              let ring = Self.loadTexture(device: device, name: "ring", ext: "raw", width: 256, height: 128, pixelFormat: .r8Unorm),
              let triangle = Self.loadTexture(device: device, name: "triangle", ext: "rgba", width: 256, height: 128, pixelFormat: .rgba8Unorm_srgb),
              let trail = Self.loadTexture(device: device, name: "trail", ext: "rgba", width: 512, height: 512, pixelFormat: .rgba8Unorm_srgb) else {
            return nil
        }
        self.circleTexture = circle
        self.ringTexture = ring
        self.triangleTexture = triangle
        self.trailTexture = trail

        func pipeline(_ vertex: String, _ fragment: String, hdr: Bool = false,
                      over: Bool = false) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = hdr ? .rgba16Float : pixelFormat
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = over ? .oneMinusSourceAlpha : .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }

        do {
            sceneDiskPipeline = try pipeline("textured_vertex", "disk_scene_fragment", hdr: true)
            sceneRingPipeline = try pipeline("ring_vertex", "ring_scene_fragment", hdr: true)
            sceneTrailPipeline = try pipeline("textured_vertex", "trail_scene_fragment", hdr: true)
            // Only the visible disk uses over-blending at the center.
            diskPipeline = try pipeline("textured_vertex", "disk_fragment", over: true)
            ringPipeline = try pipeline("ring_vertex", "ring_fragment")
            trailPipeline = try pipeline("textured_vertex", "trail_fragment")
            trianglePipeline = try pipeline("textured_vertex", "triangle_fragment")
            bloomAddPipeline = try pipeline("fullscreen_vertex", "bloom_add_fragment")
            prefilterPipeline = try pipeline("fullscreen_vertex", "prefilter_fragment", hdr: true)
            downsamplePipeline = try pipeline("fullscreen_vertex", "downsample_fragment", hdr: true)
            upsamplePipeline = try pipeline("fullscreen_vertex", "upsample_fragment", hdr: true)
        } catch {
            dlog("[renderer] pipeline creation failed: \(error)")
            return nil
        }
    }

    private static func loadTexture(
        device: MTLDevice,
        name: String,
        ext: String,
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat
    ) -> MTLTexture? {
        guard let url = findResourceURL(name: name, ext: ext),
              let data = try? Data(contentsOf: url) else {
            dlog("[renderer] texture \(name).\(ext): file not found")
            return nil
        }

        // Validate the raw resource matches the hardcoded dimensions instead of
        // silently uploading garbage (or crashing on a force-unwrap).
        let bytesPerPixel = pixelFormat == .r8Unorm ? 1 : 4
        let expected = width * height * bytesPerPixel
        guard data.count == expected else {
            dlog("[renderer] texture \(name).\(ext): expected \(expected) bytes, found \(data.count) — refusing to upload")
            return nil
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            dlog("[renderer] texture \(name).\(ext): failed to create MTLTexture")
            return nil
        }

        let region = MTLRegionMake2D(0, 0, width, height)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(
                region: region,
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: width * bytesPerPixel
            )
        }
        return texture
    }
}
