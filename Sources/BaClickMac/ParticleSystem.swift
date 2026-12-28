import Foundation
import CoreGraphics
import QuartzCore
import simd

struct RingParticle {
    var radius: Float
    var rotation: Float
    var angularBlend: Float
    var angularVelocity: Float
}

struct ClickBurst {
    let slot: PointerSlot
    var position: SIMD2<Float>
    var ageMs: Double
    var diskRotation: Float
    var rings: [RingParticle]
}

struct ShardParticle {
    let slot: PointerSlot
    var position: SIMD2<Float>
    var velocity: SIMD2<Float>
    var ageMs: Double
    var lifetimeMs: Double
    var size: Float
    var textureFrame: Int
}

struct TrailPoint {
    var position: SIMD2<Float>
    var time: Double
}

/// A trail owns both the ribbon path and the spacing of its emitted shards.
final class CursorTrail {
    var slot: PointerSlot
    var points: [TrailPoint]
    var anchor: TrailPoint
    var distanceSinceShard: Float = 0

    init(_ first: TrailPoint, slot: PointerSlot) {
        self.slot = slot
        points = [first]
        anchor = first
    }
}

final class ParticleSystem {
    var bursts: [ClickBurst] = []
    var shards: [ShardParticle] = []
    private(set) var trails: [PointerSource: CursorTrail] = [:]
    var trailPointCount: Int { trails.values.reduce(0) { $0 + $1.points.count } }

    private(set) var pendingClicks: [(position: SIMD2<Float>, slot: PointerSlot)] = []
    private var scale: Float = 1
    var ringScale: Float = 1
    var shardScale: Float = 1
    private var lastTime: Double = 0

    func setViewportHeight(_ height: CGFloat) {
        scale = Float(max(height, 1)) / BAEffect.referenceHeight
    }

    func addClick(at position: SIMD2<Float>, slot: PointerSlot = .primary) {
        pendingClicks.append((position, slot))
    }

    func addTrailPoint(at position: SIMD2<Float>, source: PointerSource = .unknown, slot: PointerSlot = .primary,
                       now: Double = CACurrentMediaTime()) {
        let point = TrailPoint(position: position, time: now)
        // A display can be idle without an update to expire its old anchor.
        guard let trail = trails[source], now - trail.anchor.time < BAEffect.trail.lifetimeSec else {
            trails[source] = CursorTrail(point, slot: slot)
            return
        }

        trail.slot = slot
        let length = simd_distance(trail.anchor.position, position)
        if length > 0 {
            spawnTrailShards(from: trail.anchor.position, to: position, distance: length, trail: trail)
        }
        trail.anchor = point
        if let last = trail.points.last,
           simd_distance(last.position, position) < BAEffect.trail.minVertexDistance * scale { return }
        trail.points.append(point)
    }

    func update(now: Double) {
        if lastTime == 0 {
            lastTime = now
        }

        for click in pendingClicks {
            spawnClick(at: click.position, slot: click.slot)
        }
        pendingClicks.removeAll()

        let deltaMs = (now - lastTime) * 1000
        if deltaMs > 0 {
            // Clamp the step so a big frame gap (runloop hiccup, Space
            // animation) advances the effect by at most ~2 frames instead of
            // teleporting/skipping the whole ~0.45s animation.
            let step = min(deltaMs, 33.0)
            updateBursts(deltaMs: step)
            updateShards(deltaMs: step)
        }

        bursts.removeAll { $0.ageMs >= Double(BAEffect.rings.lifetimeMs) }
        shards.removeAll { $0.ageMs >= $0.lifetimeMs }
        for (source, trail) in trails {
            trail.points.removeAll { now - $0.time >= BAEffect.trail.lifetimeSec }
            if trail.points.isEmpty { trails.removeValue(forKey: source) }
        }

        lastTime = now
    }

    func hasActiveParticles() -> Bool {
        !pendingClicks.isEmpty || !bursts.isEmpty || !shards.isEmpty || !trails.isEmpty
    }

    /// Immediately drop every particle/trail/queued click (used when the
    /// effect master switch is turned off).
    func clear() {
        bursts.removeAll()
        shards.removeAll()
        trails.removeAll()
        pendingClicks.removeAll()
    }

    // MARK: - Spawning

    private func spawnClick(at position: SIMD2<Float>, slot: PointerSlot) {
        var rings: [RingParticle] = []
        for _ in 0..<BAEffect.rings.count {
            let angularBlend = Float.random(in: 0...1)
            rings.append(
                RingParticle(
                    radius: Float.random(in: BAEffect.rings.radiusMin...BAEffect.rings.radiusMax) * ringScale * scale,
                    rotation: Float.random(in: 0..<(2 * .pi)),
                    angularBlend: angularBlend,
                    angularVelocity: ringAngularVelocity(angularBlend: angularBlend, progress: 0)
                )
            )
        }

        bursts.append(
            ClickBurst(
                slot: slot,
                position: position,
                ageMs: 0,
                diskRotation: Float.random(in: 0..<(2 * .pi)),
                rings: rings
            )
        )

        let speedRange = BAEffect.shards.clickSpeedMin...BAEffect.shards.clickSpeedMax
        let sizeRange = BAEffect.shards.sizeMin...BAEffect.shards.sizeMax
        let lifetimeRange = BAEffect.shards.clickLifetimeMinMs...BAEffect.shards.clickLifetimeMaxMs

        for _ in 0..<BAEffect.shards.clickCount {
            let angle = Float.random(in: 0..<(2 * .pi))
            let speed = Float.random(in: speedRange) * scale * shardScale
            let radius = BAEffect.shards.clickRadius * scale * shardScale
            let velocity = SIMD2<Float>(cos(angle), sin(angle)) * speed
            shards.append(
                ShardParticle(
                    slot: slot,
                    position: position + SIMD2<Float>(cos(angle), sin(angle)) * radius,
                    velocity: velocity,
                    ageMs: 0,
                    lifetimeMs: Double(Float.random(in: lifetimeRange)),
                    size: Float.random(in: sizeRange) * scale * shardScale,
                    textureFrame: Int.random(in: 0...1)
                )
            )
        }
    }

    private func spawnTrailShards(from: SIMD2<Float>, to: SIMD2<Float>, distance: Float, trail: CursorTrail) {
        let spacing = max(1, BAEffect.shards.trailSpacing * scale)
        let combined = trail.distanceSinceShard + distance
        let strides = Int(combined / spacing)
        guard strides > 0, shards.count < BAEffect.shards.maxCount else {
            trail.distanceSinceShard = combined.truncatingRemainder(dividingBy: spacing)
            return
        }

        for stride in 0..<strides {
            let travelled = spacing - trail.distanceSinceShard + Float(stride) * spacing
            let progress = min(1, travelled / distance)
            let position = from + (to - from) * progress
            spawnTrailShard(at: position, slot: trail.slot)
            if shards.count >= BAEffect.shards.maxCount {
                break
            }
        }
        trail.distanceSinceShard = combined.truncatingRemainder(dividingBy: spacing)
    }

    private func spawnTrailShard(at position: SIMD2<Float>, slot: PointerSlot) {
        let angle = Float.random(in: 0..<(2 * .pi))
        let speed = Float.random(in: BAEffect.shards.trailSpeedMin...BAEffect.shards.trailSpeedMax) * scale * shardScale
        let radius = BAEffect.shards.trailRadius * scale * shardScale
        let direction = SIMD2<Float>(cos(angle), sin(angle))
        let lifetime = Float.random(in: BAEffect.shards.trailLifetimeMinMs...BAEffect.shards.trailLifetimeMaxMs)

        shards.append(
            ShardParticle(
                slot: slot,
                position: position + direction * radius,
                velocity: direction * speed,
                ageMs: 0,
                lifetimeMs: Double(lifetime),
                size: Float.random(in: BAEffect.shards.sizeMin...BAEffect.shards.sizeMax) * scale * shardScale,
                textureFrame: Int.random(in: 0...1)
            )
        )
    }

    private func ringAngularVelocity(angularBlend: Float, progress: Float) -> Float {
        let minV = BAEval.smoothNumber(BAEffect.rings.angularVelocityMinKeys, progress)
        let maxV = BAEval.smoothNumber(BAEffect.rings.angularVelocityMaxKeys, progress)
        let velocity = minV + (maxV - minV) * angularBlend
        return velocity * BAEffect.rings.angularVelocityMultiplier * BAEffect.rings.rotationDirection
    }

    private func updateBursts(deltaMs: Double) {
        for index in bursts.indices {
            let previousAge = bursts[index].ageMs
            bursts[index].ageMs += deltaMs

            for ringIndex in bursts[index].rings.indices {
                let sampleAgeMs = (previousAge + bursts[index].ageMs) * 0.5
                let progress = Float(sampleAgeMs / Double(BAEffect.rings.lifetimeMs))
                bursts[index].rings[ringIndex].angularVelocity = ringAngularVelocity(
                    angularBlend: bursts[index].rings[ringIndex].angularBlend,
                    progress: progress
                )
                bursts[index].rings[ringIndex].rotation +=
                    bursts[index].rings[ringIndex].angularVelocity * Float(deltaMs / 1000)
            }
        }
    }

    private func updateShards(deltaMs: Double) {
        let seconds = Float(deltaMs / 1000)
        for index in shards.indices {
            shards[index].ageMs += deltaMs
            shards[index].position += shards[index].velocity * seconds
        }
    }
}