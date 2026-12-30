import Foundation
import simd

/// Vertex payloads are built from float4 lanes only, so the Swift layout is
/// guaranteed to match the MSL struct byte-for-byte (no packed/alignment doubt).
struct TexturedVertex {
    var a: SIMD4<Float> // position.xy
    var b: SIMD4<Float> // uv.xy
    var c: SIMD4<Float> // color.rgb + particleAlpha
    var d: SIMD4<Float> // highlightProtection

    init(position: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD3<Float>, particleAlpha: Float, highlightProtection: Float) {
        self.a = SIMD4(position.x, position.y, 0, 0)
        self.b = SIMD4(uv.x, uv.y, 0, 0)
        self.c = SIMD4(color.x, color.y, color.z, particleAlpha)
        self.d = SIMD4(highlightProtection, 0, 0, 0)
    }
}

struct RingVertex {
    var a: SIMD4<Float> // position.xy
    var b: SIMD4<Float> // uv.xy
    var c: SIMD4<Float> // color.rgb + dissolveThreshold
    var d: SIMD4<Float> // highlightProtection

    init(position: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD3<Float>, dissolveThreshold: Float, highlightProtection: Float) {
        self.a = SIMD4(position.x, position.y, 0, 0)
        self.b = SIMD4(uv.x, uv.y, 0, 0)
        self.c = SIMD4(color.x, color.y, color.z, dissolveThreshold)
        self.d = SIMD4(highlightProtection, 0, 0, 0)
    }
}

/// Builds the four vertex streams from a simulation snapshot without touching Metal.
final class ParticleGeometry {
    private let particleSystem: ParticleSystem
    private var settings: FXSettings
    private var palettes = PaletteCache()
    private var scale: Float = 1

    init(particles: ParticleSystem, settings: FXSettings) {
        particleSystem = particles
        self.settings = settings
        palettes.apply(settings)
    }

    func apply(_ settings: FXSettings) {
        self.settings = settings
        palettes.apply(settings)
    }

    func setViewportHeight(_ height: CGFloat) {
        scale = Float(max(height, 1)) / BAEffect.referenceHeight
    }

    func build(at now: Double, disks: inout [TexturedVertex], rings: inout [RingVertex],
               triangles: inout [TexturedVertex], trails: inout [TexturedVertex]) {
        disks.removeAll(keepingCapacity: true)
        rings.removeAll(keepingCapacity: true)
        triangles.removeAll(keepingCapacity: true)
        trails.removeAll(keepingCapacity: true)
        appendDisks(to: &disks)
        appendRings(to: &rings)
        appendShards(to: &triangles)
        for trail in particleSystem.trails.values {
            appendTrail(trail.points, palette: palettes.palette(for: trail.slot), to: &trails, now: now)
        }
    }

    private func appendDisks(to vertices: inout [TexturedVertex]) {
        for burst in particleSystem.bursts {
            let progress = Float(burst.ageMs / Double(BAEffect.disk.lifetimeMs))
            guard progress >= 0, progress < 1 else { continue }

            let alpha = BAEval.number(BAEffect.disk.alphaKeys, progress)
            guard alpha > 0.01 else { continue }

            // disk.radius is a radius in px; the sprite size is the full width (2r) so
            // the disk matches the arcs' radius (both ~0.12 world units).
            let size = BAEffect.disk.radius * 2 * settings.diskScale * BAEval.hermite(BAEffect.disk.sizeKeys, progress) * scale
            let palette = palettes.palette(for: burst.slot)
            let color = BAEval.color(palette.disk, progress)
            let material = Self.linearEnergy(color, intensity: BAEffect.disk.emission)
            appendTexturedSprite(
                center: burst.position,
                size: size,
                angle: burst.diskRotation,
                uvMin: SIMD2(0, 0),
                uvMax: SIMD2(1, 1),
                color: material,
                particleAlpha: alpha * settings.clickDiskOpacity,
                highlightProtection: palette.highlightProtection,
                to: &vertices
            )
        }
    }

    private func appendRings(to vertices: inout [RingVertex]) {
        for burst in particleSystem.bursts {
            let progress = Float(burst.ageMs / Double(BAEffect.rings.lifetimeMs))
            guard progress >= 0, progress < 1 else { continue }

            let sizeFactor = BAEval.hermite(BAEffect.rings.sizeKeys, progress)
            // Original Custom1.x dissolve is a linear key curve (1 -> 0 -> 1).
            let dissolve = BAEval.number(BAEffect.rings.dissolveKeys, progress)
            let palette = palettes.palette(for: burst.slot)
            let color = BAEval.color(palette.rings, progress)
            let material = Self.linearEnergy(color, intensity: BAEffect.rings.hdrIntensity)

            let widthMultiplier = BAEval.lerp(BAEffect.rings.widthStart, BAEffect.rings.widthEnd, progress)

            for ring in burst.rings {
                let outerRadius = ring.radius * sizeFactor
                let width = outerRadius * BAEffect.rings.bandToOuterRadius * widthMultiplier
                let radius = outerRadius - width * 0.5
                appendRingGeometry(
                    center: burst.position,
                    radius: radius,
                    width: width,
                    rotation: ring.rotation,
                    color: material,
                    dissolveThreshold: dissolve,
                    highlightProtection: settings.tintedRings ? 1 : palette.highlightProtection * 0.8,
                    to: &vertices
                )
            }
        }
    }

    private func appendShards(to vertices: inout [TexturedVertex]) {
        for shard in particleSystem.shards {
            let progress = Float(shard.ageMs / shard.lifetimeMs)
            guard progress >= 0, progress < 1 else { continue }

            let alpha = BAEval.number(BAEffect.shards.alphaKeys, progress)
            guard alpha > 0.01 else { continue }

            let size = shard.size * BAEval.hermite(BAEffect.shards.sizeKeys, progress)
            let palette = palettes.palette(for: shard.slot)
            let color = BAEval.color(palette.shards, progress)
            let material = Self.linearEnergy(color, intensity: BAEffect.shards.hdrIntensity) * BAEffect.shards.startColor * max(settings.clickBrightness, 1.0)
            // Original FX_TEX_Triangle_02_1 is a 2x1 atlas: left frame is the
            // base triangle, right frame is its vertical flip.
            let frame = shard.textureFrame % 2
            let uMin = Float(frame) * 0.5
            let uMax = uMin + 0.5
            let uvMin = SIMD2<Float>(uMin, 0)
            let uvMax = SIMD2<Float>(uMax, 1)
            appendTexturedSprite(
                center: shard.position,
                size: size,
                angle: 0,
                uvMin: uvMin,
                uvMax: uvMax,
                color: material,
                particleAlpha: alpha * settings.triangleOpacity,
                highlightProtection: palette.highlightProtection,
                to: &vertices
            )
        }
    }

    private func appendTrail(_ points: [TrailPoint], palette: EffectPalette, to vertices: inout [TexturedVertex], now: Double) {
        guard points.count >= 2 else { return }
        let lifetime = BAEffect.trail.lifetimeSec

        let totalLength = zip(points, points.dropFirst()).reduce(Float(0)) { acc, pair in
            acc + simd_distance(pair.0.position, pair.1.position)
        }
        guard totalLength > 0 else { return }

        var distances: [Float] = [0]
        for i in 1..<points.count {
            distances.append(distances[i - 1] + simd_distance(points[i - 1].position, points[i].position))
        }

        let halfWidth = BAEffect.trail.width * settings.trailScale * scale * 0.5
        let trailColor = Self.linearEnergy(palette.trail, intensity: Self.trailMaterialIntensity)
        let protection = palette.highlightProtection

        for i in 1..<points.count {
            let from = points[i - 1]
            let to = points[i]
            let delta = to.position - from.position
            let length = simd_length(delta)
            guard length > 0.0001 else { continue }

            let tangent = delta / length
            let normal = SIMD2(-tangent.y, tangent.x)

            // Width tapers with age so the tail narrows and fades by shape,
            // not by becoming transparent (which mixes with the background).
            let fromAge = max(0, min(1, (now - from.time) / lifetime))
            let toAge = max(0, min(1, (now - to.time) / lifetime))
            let fromWidthFade = max(Float(1 - fromAge), 0)
            let toWidthFade = max(Float(1 - toAge), 0)
            if fromWidthFade < 0.02 && toWidthFade < 0.02 { continue }

            let fromOffset = normal * halfWidth * fromWidthFade
            let toOffset = normal * halfWidth * toWidthFade

            let fromProgress = distances[i - 1] / totalLength
            let toProgress = distances[i] / totalLength
            let uFrom = 1 - fromProgress
            let uTo = 1 - toProgress

            let fromLeft = from.position + fromOffset
            let fromRight = from.position - fromOffset
            let toLeft = to.position + toOffset
            let toRight = to.position - toOffset
            // Color and opacity stay constant along the trail.
            let v0 = TexturedVertex(position: fromLeft, uv: SIMD2(uFrom, 1), color: trailColor, particleAlpha: 1, highlightProtection: protection)
            let v1 = TexturedVertex(position: toLeft, uv: SIMD2(uTo, 1), color: trailColor, particleAlpha: 1, highlightProtection: protection)
            let v2 = TexturedVertex(position: toRight, uv: SIMD2(uTo, 0), color: trailColor, particleAlpha: 1, highlightProtection: protection)
            let v3 = TexturedVertex(position: fromRight, uv: SIMD2(uFrom, 0), color: trailColor, particleAlpha: 1, highlightProtection: protection)
            vertices.append(contentsOf: [v0, v1, v2, v0, v2, v3])
        }

        // Pointed caps at both ends (original numCapVertices=1) so the trail
        // head is rounded/pointed instead of a flat square cut.
        appendTrailCap(points: points, color: trailColor, protection: protection, distances: distances, totalLength: totalLength, halfWidth: halfWidth, now: now, atEnd: true, to: &vertices)
        appendTrailCap(points: points, color: trailColor, protection: protection, distances: distances, totalLength: totalLength, halfWidth: halfWidth, now: now, atEnd: false, to: &vertices)
    }

    private func appendTrailCap(
        points: [TrailPoint],
        color: SIMD3<Float>,
        protection: Float,
        distances: [Float],
        totalLength: Float,
        halfWidth: Float,
        now: Double,
        atEnd: Bool,
        to vertices: inout [TexturedVertex]
    ) {
        let lifetime = BAEffect.trail.lifetimeSec
        let index = atEnd ? points.count - 1 : 0
        let point = points[index]
        let neighbor = atEnd ? points[index - 1] : points[index + 1]
        let delta = point.position - neighbor.position
        let length = simd_length(delta)
        guard length > 0.0001 else { return }
        let direction = delta / length
        let normal = SIMD2(-direction.y, direction.x)

        let age = max(0, min(1, (now - point.time) / lifetime))
        let widthFade = max(Float(1 - age), 0)
        let offset = normal * halfWidth * widthFade
        let forward: Float = atEnd ? 1 : -1
        let left = point.position + offset
        let right = point.position - offset
        let tip = point.position + direction * halfWidth * widthFade * forward

        let progress = distances[index] / totalLength
        let u = 1 - progress

        let c0 = TexturedVertex(position: left, uv: SIMD2(u, 1), color: color, particleAlpha: 1, highlightProtection: protection)
        let c1 = TexturedVertex(position: tip, uv: SIMD2(u, 0.5), color: color, particleAlpha: 1, highlightProtection: protection)
        let c2 = TexturedVertex(position: right, uv: SIMD2(u, 0), color: color, particleAlpha: 1, highlightProtection: protection)
        vertices.append(contentsOf: [c0, c1, c2])
    }

    // MARK: - Vertex builders

    private func appendTexturedSprite(
        center: SIMD2<Float>,
        size: Float,
        angle: Float,
        uvMin: SIMD2<Float>,
        uvMax: SIMD2<Float>,
        color: SIMD3<Float>,
        particleAlpha: Float,
        highlightProtection: Float,
        to vertices: inout [TexturedVertex]
    ) {
        let half = size * 0.5
        let c = cos(angle)
        let s = sin(angle)
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(-half, -half), SIMD2(uvMin.x, uvMin.y)),
            (SIMD2(half, -half), SIMD2(uvMax.x, uvMin.y)),
            (SIMD2(half, half), SIMD2(uvMax.x, uvMax.y)),
            (SIMD2(-half, half), SIMD2(uvMin.x, uvMax.y))
        ]
        var tri: [TexturedVertex] = []
        tri.reserveCapacity(4)
        for (corner, uv) in corners {
            let rotated = SIMD2(
                corner.x * c - corner.y * s,
                corner.x * s + corner.y * c
            )
            tri.append(TexturedVertex(position: center + rotated, uv: uv, color: color, particleAlpha: particleAlpha, highlightProtection: highlightProtection))
        }
        vertices.append(contentsOf: [tri[0], tri[1], tri[2], tri[0], tri[2], tri[3]])
    }

    private func appendRingGeometry(
        center: SIMD2<Float>,
        radius: Float,
        width: Float,
        rotation: Float,
        color: SIMD3<Float>,
        dissolveThreshold: Float,
        highlightProtection: Float,
        to vertices: inout [RingVertex]
    ) {
        let bands = BAEffect.rings.radialSamples
        let segments = BAEffect.rings.arcSamples
        let innerEdge = radius - width * 0.5
        let bandWidth = width / Float(bands)
        let uvMin = BAEffect.rings.textureUvMin
        let uvMax = BAEffect.rings.textureUvMax
        let uvSpan = uvMax - uvMin
        let direction: Float = BAEffect.rings.dissolveDirection >= 0 ? 1 : -1

        vertices.reserveCapacity(vertices.count + bands * segments * 6)
        for band in 0..<bands {
            let innerRadius = innerEdge + bandWidth * Float(band)
            let outerRadius = innerEdge + bandWidth * Float(band + 1)
            let innerV = uvMin + uvSpan * Float(band) / Float(bands)
            let outerV = uvMin + uvSpan * Float(band + 1) / Float(bands)

            for segment in 0..<segments {
                let angle0 = rotation + Float(segment) / Float(segments) * 2 * .pi
                let angle1 = rotation + Float(segment + 1) / Float(segments) * 2 * .pi
                let c0 = cos(angle0), s0 = sin(angle0)
                let c1 = cos(angle1), s1 = sin(angle1)

                let innerStart = center + SIMD2(c0 * innerRadius, s0 * innerRadius)
                let innerEnd = center + SIMD2(c1 * innerRadius, s1 * innerRadius)
                let outerStart = center + SIMD2(c0 * outerRadius, s0 * outerRadius)
                let outerEnd = center + SIMD2(c1 * outerRadius, s1 * outerRadius)

                let progress0 = Float(segment) / Float(segments)
                let progress1 = Float(segment + 1) / Float(segments)
                let u0 = uvMin + uvSpan * (direction > 0 ? progress0 : 1 - progress0)
                let u1 = uvMin + uvSpan * (direction > 0 ? progress1 : 1 - progress1)

                let v00 = RingVertex(position: innerStart, uv: SIMD2(u0, innerV), color: color, dissolveThreshold: dissolveThreshold, highlightProtection: highlightProtection)
                let v01 = RingVertex(position: innerEnd, uv: SIMD2(u1, innerV), color: color, dissolveThreshold: dissolveThreshold, highlightProtection: highlightProtection)
                let v11 = RingVertex(position: outerEnd, uv: SIMD2(u1, outerV), color: color, dissolveThreshold: dissolveThreshold, highlightProtection: highlightProtection)
                let v10 = RingVertex(position: outerStart, uv: SIMD2(u0, outerV), color: color, dissolveThreshold: dissolveThreshold, highlightProtection: highlightProtection)

                vertices.append(contentsOf: [v00, v01, v11, v00, v11, v10])
            }
        }
    }

    /// Trail HDR emission intensity. Original material _Color is 23.97; we
    /// keep the window core readable (not blown white) while the scene energy
    /// is restored to ~24 via trailBloomStrength.
    private static let trailMaterialIntensity: Float = 6.0

    private static func srgbToLinear(_ value: Float) -> Float {
        let c = min(max(value / 255.0, 0), 1)
        if c <= 0.04045 {
            return c / 12.92
        }
        return pow((c + 0.055) / 1.055, 2.4)
    }

    private static func linearEnergy(_ color: SIMD3<Float>, intensity: Float) -> SIMD3<Float> {
        SIMD3(
            srgbToLinear(color.x),
            srgbToLinear(color.y),
            srgbToLinear(color.z)
        ) * intensity
    }
}
