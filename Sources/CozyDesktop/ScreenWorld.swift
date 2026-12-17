import AppKit
import CoreGraphics

struct WorldInput {
    var scene: WeatherScene
    var intensity: CGFloat
    var wind: CGFloat
    var battery: Bool
    var fireplace: Bool
    var fairy: Bool
    var fairyMode: FairyMode
    var bury: CGFloat
    var time: CGFloat
    var freeze: Bool
    var pointerX: CGFloat
    var pointerY: CGFloat
    var pointerVX: CGFloat
    var pointerVY: CGFloat
    var pointerHere: Bool
    var walkersOn: Bool
    var walkerCrowding: CGFloat
    var phase: TimeOfDayPhase
}

struct DriftPalette {
    var shadow: CGColor
    var body: CGColor
    var ridge: CGColor
}

private enum FlakeTint {
    static let morning = cozyRGBA(1, 0.97, 0.9, 1)
    static let day = cozyRGBA(0.98, 0.99, 1, 1)
    static let evening = cozyRGBA(1, 0.86, 0.68, 1)
    static let night = cozyRGBA(0.74, 0.86, 1, 1)
    static let lamp = cozyRGBA(1, 0.78, 0.4, 1)
}

struct RollingDraw {
    var point: CGPoint
    var radius: CGFloat
    var rotation: CGFloat
}

private enum ParticleKind {
    case snow
    case rain
    case leaf
    case petal
    case firefly
    case meteor
    case mist
    case cloud
}

private struct Particle {
    var kind: ParticleKind = .snow
    var x: CGFloat = 0
    var y: CGFloat = 0
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var size: CGFloat = 3
    var rotation: CGFloat = 0
    var spin: CGFloat = 0
    var life: CGFloat = -1
    var depth: Int = 0
    var phase: CGFloat = 0
    var tint: UInt8 = 0
}

private struct Drift {
    static let binCount = 36
    var bins: [CGFloat] = Array(repeating: 0, count: Drift.binCount)
    var lag: CGFloat = 0

    func surfaceHeight(normalized t: CGFloat) -> CGFloat {
        guard !bins.isEmpty else { return 0 }
        let clamped = cozyClamp(t, 0, 0.999)
        let index = min(bins.count - 1, max(0, Int(clamped * CGFloat(bins.count))))
        return bins[index]
    }

    mutating func deposit(t: CGFloat, amount: CGFloat, cap: CGFloat) {
        guard !bins.isEmpty else { return }
        let clamped = cozyClamp(t, 0, 0.999)
        let index = min(bins.count - 1, max(0, Int(clamped * CGFloat(bins.count))))
        bins[index] = min(cap, bins[index] + amount)
        if index > 0 { bins[index - 1] = min(cap, bins[index - 1] + amount * 0.4) }
        if index + 1 < bins.count { bins[index + 1] = min(cap, bins[index + 1] + amount * 0.4) }
    }

    mutating func addUniform(_ amount: CGFloat, cap: CGFloat) {
        for index in 0..<bins.count {
            bins[index] = min(cap, bins[index] + amount)
        }
    }

    mutating func melt(_ amount: CGFloat) {
        guard amount > 0 else { return }
        for index in 0..<bins.count {
            bins[index] = max(0, bins[index] - amount)
        }
    }

    mutating func clearRange(t0: CGFloat, t1: CGFloat) {
        guard !bins.isEmpty else { return }
        var start = t0
        var end = t1
        if start > end {
            let swap = start
            start = end
            end = swap
        }
        let i0 = max(0, Int(start * CGFloat(bins.count)))
        let i1 = min(bins.count - 1, Int(end * CGFloat(bins.count)))
        if i0 > i1 { return }
        for index in i0...i1 {
            bins[index] = 0
        }
    }

    mutating func diffuse() {
        guard bins.count > 2 else { return }
        var next = bins
        let last = bins.count - 1
        for index in 0...last {
            let left = bins[max(0, index - 1)]
            let right = bins[min(last, index + 1)]
            next[index] = bins[index] * 0.84 + left * 0.08 + right * 0.08
        }
        bins = next
    }
}

private struct WindowRecord {
    var frame: CGRect
    var drift: Drift
    var velocity: CGVector

    func pileHeight(at x: CGFloat) -> CGFloat {
        guard frame.width > 1 else { return 0 }
        return drift.surfaceHeight(normalized: (x - frame.minX) / frame.width)
    }
}

private struct Snowball {
    var x: CGFloat
    var y: CGFloat
    var radius: CGFloat
    var vy: CGFloat
    var rotation: CGFloat
    var resting: Bool
}

private struct Snowman {
    var x: CGFloat
    var y: CGFloat
    var scale: CGFloat
}

private struct Plough {
    var x: CGFloat
    var speed: CGFloat
}

private struct Splash {
    var x: CGFloat
    var y: CGFloat
    var age: CGFloat
    var maxAge: CGFloat
}

private struct Ember {
    var x: CGFloat
    var y: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var size: CGFloat
}

private enum AbsorbTarget {
    case none
    case dock
    case window(CGWindowID)
}

final class ScreenWorld {
    var bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
    var groundY: CGFloat = 0
    let frost = FrostLayer()

    private var particles: [Particle] = []
    private var records: [CGWindowID: WindowRecord] = [:]
    private var dock = Drift()
    private var snowballs: [Snowball] = []
    private var snowmen: [Snowman] = []
    private var plough: Plough?
    private var splashes: [Splash] = []
    private var embers: [Ember] = []
    private var spawnDebt: CGFloat = 0
    private var emberDebt: CGFloat = 0
    private var pileCap: CGFloat = 44
    private var flash: CGFloat = 0
    private var lightningWait: CGFloat = 4
    private var swirlX: CGFloat = 0
    private var swirlY: CGFloat = 0
    private var swirlStrength: CGFloat = 0
    var walkers: [WinterWalker] = []
    var footprints: [SnowFootprint] = []
    var breaths: [BreathPuff] = []
    var walkerSpawnDebt: CGFloat = 0

    init() {
        lightningWait = CGFloat.random(in: 2...7)
    }

    func beginScene(_ scene: WeatherScene, intensity: CGFloat) {
        particles.removeAll()
        splashes.removeAll()
        spawnDebt = 0
        guard bounds.width > 2, bounds.height > 2 else { return }
        let clamped = cozyClamp(intensity, 0, 1)
        let count: Int
        switch scene {
        case .snow: count = min(460, Int(170 + clamped * 210))
        case .rain: count = Int(24 + clamped * 50)
        case .storm: count = Int(30 + clamped * 60)
        case .leaves: count = Int(clamped * 28)
        case .petals: count = Int(clamped * 30)
        case .fireflies: count = 36
        case .meteors: count = clamped > 0.05 ? 2 : 0
        case .mist: count = 8
        case .clouds: count = 5
        case .clear: count = 0
        }
        for _ in 0..<count {
            particles.append(makeParticle(scene: scene, inView: true))
        }
        if scene == .snow {
            dock.addUniform(12, cap: 48)
        }
    }

    func resetAll() {
        particles.removeAll()
        splashes.removeAll()
        embers.removeAll()
        snowballs.removeAll()
        snowmen.removeAll()
        plough = nil
        swirlStrength = 0
        flash = 0
        spawnDebt = 0
        emberDebt = 0
        dock = Drift()
        walkers.removeAll()
        footprints.removeAll()
        breaths.removeAll()
        walkerSpawnDebt = 0
        for id in Array(records.keys) {
            mutateWindow(id) { record in
                record.drift = Drift()
            }
        }
        frost.clear()
    }

    func clearFigures() {
        snowballs.removeAll()
        snowmen.removeAll()
    }

    func dumpSnow(amount: CGFloat) {
        dock.addUniform(amount, cap: 100)
        for id in Array(records.keys) {
            mutateWindow(id) { record in
                record.drift.addUniform(amount, cap: 100)
            }
        }
    }

    func launchPlough() {
        plough = Plough(x: -70, speed: 280)
    }

    func dropSnowball(at point: CGPoint, radius: CGFloat) {
        guard snowballs.count < 12 else { return }
        snowballs.append(Snowball(x: point.x, y: point.y, radius: radius, vy: -40, rotation: 0, resting: false))
    }

    func burstSnow(at point: CGPoint, count: Int) {
        guard bounds.width > 2 else { return }
        for index in 0..<count {
            var particle = makeSnow(inView: false, life: 3.6)
            let angle = (CGFloat(index) / CGFloat(max(count, 1))) * (CGFloat.pi * 2)
            let radius = CGFloat.random(in: 6...36)
            particle.x = point.x + cos(angle) * radius
            particle.y = point.y + sin(angle) * radius
            particle.vx = cos(angle) * CGFloat.random(in: 50...160)
            particle.vy = sin(angle) * CGFloat.random(in: 40...150)
            particle.depth = 0
            particles.append(particle)
        }
        swirlX = point.x
        swirlY = point.y
        swirlStrength = 1
    }

    func step(dt: CGFloat, frames: [TrackedFrame], env: WorldInput) -> Bool {
        pileCap = env.bury > 0 ? 100.0 : 44.0
        reconcile(frames)
        if env.bury > 0 {
            let add = 24 * dt
            dock.addUniform(add, cap: pileCap)
            for id in Array(records.keys) {
                mutateWindow(id) { record in
                    record.drift.addUniform(add, cap: pileCap)
                }
            }
        }
        if env.fireplace {
            melt(dt: dt)
            spawnEmbers(dt: dt)
        }
        updatePlough(dt: dt)
        spawn(env, dt: dt)
        updateParticles(dt: dt, env: env)
        diffusePiles()
        updateSnowballs(dt: dt)
        let built = fuseSnowmen()
        updateSplashes(dt: dt)
        updateEmbers(dt: dt)
        if swirlStrength > 0 {
            swirlStrength = max(0, swirlStrength - dt * 0.35)
        }
        updateLightning(dt: dt, env: env)
        updateWalkers(dt: dt, env: env)
        let hardCap = particleCap(for: env.scene, battery: env.battery) + 180
        if particles.count > hardCap {
            particles.removeFirst(particles.count - hardCap)
        }
        return built
    }

    func draw(in ctx: CGContext, env: WorldInput, rolling: RollingDraw?) {
        let canvas = CGRect(origin: .zero, size: bounds.size)
        ctx.saveGState()
        ctx.clear(canvas)
        ctx.clip(to: canvas)
        drawAtmosphere(ctx)
        drawSnow(in: ctx, env: env, minimum: 0, maximum: 1)
        drawParticles(ctx, env: env)
        drawSplashes(ctx)
        drawPiles(ctx, env: env)
        drawCity(in: ctx, env: env)
        drawWalkers(in: ctx, env: env)
        drawSnow(in: ctx, env: env, minimum: 2, maximum: 3)
        if env.fairy { drawFairyLights(ctx, env: env) }
        drawSnowballs(ctx)
        drawSnowmen(ctx)
        if let rolling = rolling {
            drawSnowball(x: rolling.point.x, y: rolling.point.y, radius: rolling.radius, rotation: rolling.rotation, ctx: ctx)
        }
        if env.fireplace { drawFire(ctx, time: env.time) }
        drawPlough(ctx)
        drawSwirl(ctx)
        if flash > 0 {
            ctx.setFillColor(cozyRGBA(0.9, 0.95, 1, min(CGFloat(0.42), flash * 0.5)))
            ctx.fill(canvas)
        }
        if env.freeze {
            frost.draw(in: ctx, bounds: canvas)
        }
        ctx.restoreGState()
    }

    private func reconcile(_ frames: [TrackedFrame]) {
        var seen = Set<CGWindowID>()
        for frame in frames {
            seen.insert(frame.id)
            if var record = records[frame.id] {
                let dx = frame.local.minX - record.frame.minX
                let speed = hypot(frame.velocity.dx, frame.velocity.dy)
                if frame.isShake || speed > 1100 {
                    spill(record)
                    record.drift = Drift()
                } else {
                    record.drift.lag = cozyClamp(record.drift.lag * 0.78 + dx * 0.35, -22, 22)
                }
                record.frame = frame.local
                record.velocity = frame.velocity
                records[frame.id] = record
            } else {
                records[frame.id] = WindowRecord(frame: frame.local, drift: Drift(), velocity: frame.velocity)
            }
        }
        for id in Array(records.keys) where !seen.contains(id) {
            if let record = records[id] { spill(record) }
            records.removeValue(forKey: id)
        }
    }

    private func spill(_ record: WindowRecord) {
        let bins = record.drift.bins
        guard !bins.isEmpty, record.frame.width > 1 else { return }
        for (index, height) in bins.enumerated() where height > 1.4 {
            let t = (CGFloat(index) + 0.5) / CGFloat(bins.count)
            var particle = makeSnow(inView: false, life: -1)
            particle.x = record.frame.minX + record.frame.width * t
            particle.y = record.frame.maxY + height
            particle.vx = record.velocity.dx * 0.22 + CGFloat.random(in: -50...50)
            particle.vy = -120 - height * 2
            particle.size = min(18, 7 + height * 0.18)
            particle.depth = 2
            particle.tint = UInt8(height > 8 ? 6 : 5)
            particles.append(particle)
        }
    }

    private func melt(dt: CGFloat) {
        let base = 7 * dt
        let hearth = hearthX + 30
        for id in Array(records.keys) {
            mutateWindow(id) { record in
                let dx = abs(record.frame.midX - hearth) / max(bounds.width, 1)
                let near = 1.2 - min(CGFloat(0.75), dx)
                let low: CGFloat = record.frame.maxY < bounds.height * 0.5 ? 1.25 : 0.8
                record.drift.melt(base * near * low)
            }
        }
        dock.melt(base * 1.45)
    }

    private func updatePlough(dt: CGFloat) {
        guard var active = plough else { return }
        let start = active.x
        active.x += active.speed * dt
        let bladeEnd = active.x + 36
        if bounds.width > 1 {
            dock.clearRange(t0: start / bounds.width, t1: bladeEnd / bounds.width)
        }
        for id in Array(records.keys) {
            mutateWindow(id) { record in
                guard record.frame.maxY < groundY + 140, record.frame.width > 1 else { return }
                let a = (start - record.frame.minX) / record.frame.width
                let b = (bladeEnd - record.frame.minX) / record.frame.width
                record.drift.clearRange(t0: a, t1: b)
            }
        }
        snowballs.removeAll { ball in
            ball.x >= start - 8 && ball.x <= bladeEnd && ball.y < groundY + 100
        }
        if active.x > bounds.width + 140 {
            plough = nil
        } else {
            plough = active
        }
    }

    private func spawn(_ env: WorldInput, dt: CGFloat) {
        switch env.scene {
        case .fireflies:
            let target = env.battery ? 20 : 40
            maintain(kind: .firefly, target: target) { makeFirefly() }
        case .mist:
            maintain(kind: .mist, target: env.battery ? 5 : 8) { makeMist() }
        case .clouds:
            maintain(kind: .cloud, target: env.battery ? 3 : 6) { makeCloud() }
        case .clear:
            break
        default:
            let widthScale = max(CGFloat(0.45), bounds.width / 1440)
            let batteryScale: CGFloat = env.battery ? 0.6 : 1.0
            var rate = spawnRate(for: env.scene) * max(0, env.intensity) * widthScale * batteryScale
            if env.bury > 0 && (env.scene == .snow || env.scene == .clear) {
                rate += 40
            }
            spawnDebt += rate * dt
            let cap = particleCap(for: env.scene, battery: env.battery)
            var guardrail = 0
            while spawnDebt >= 1 && particles.count < cap && guardrail < 24 {
                particles.append(makeParticle(scene: env.scene, inView: false))
                spawnDebt -= 1
                guardrail += 1
            }
        }
    }

    private func maintain(kind: ParticleKind, target: Int, make: () -> Particle) {
        var have = 0
        for particle in particles where particle.kind == kind {
            have += 1
        }
        var added = 0
        while have < target && added < 4 {
            particles.append(make())
            have += 1
            added += 1
        }
    }

    private func updateParticles(dt: CGFloat, env: WorldInput) {
        var index = 0
        while index < particles.count {
            var particle = particles[index]
            let oldY = particle.y
            accelerate(&particle, dt: dt, env: env)
            let canSwirl = particle.kind == .snow || particle.kind == .leaf || particle.kind == .petal
            if swirlStrength > 0 && canSwirl {
                applySwirl(&particle, dt: dt)
            }
            particle.x += particle.vx * dt
            particle.y += particle.vy * dt
            var remove = false
            if particle.life >= 0 {
                particle.life -= dt
                if particle.life <= 0 { remove = true }
            }
            if !remove && (particle.kind == .snow || particle.kind == .rain) {
                if absorb(particle, oldY: oldY, time: env.time) { remove = true }
            }
            if !remove && contain(&particle) { remove = true }
            if remove {
                particles.remove(at: index)
            } else {
                particles[index] = particle
                index += 1
            }
        }
    }

    private func accelerate(_ particle: inout Particle, dt: CGFloat, env: WorldInput) {
        let wind = env.wind * 240
        switch particle.kind {
        case .snow:
            let depthScale = snowParallax(particle.depth)
            let breeze = snowBreeze(env.phase)
            let field = snowWind(x: particle.x, y: particle.y, time: env.time, base: env.wind) * depthScale * breeze
            let flutter = sin(env.time * (0.85 + CGFloat(particle.depth) * 0.28) + particle.phase) * (5 + CGFloat(particle.depth) * 4)
            particle.vx += (field + flutter - particle.vx) * min(CGFloat(1), dt * 0.8)
            let fall = snowFall(depth: particle.depth, intensity: env.intensity)
            particle.vy += (fall - particle.vy) * min(CGFloat(1), dt * 0.3)
            let spinScale: CGFloat = particle.depth == 3 ? 0.35 : 1.0
            particle.rotation += particle.spin * spinScale * dt
            applyWake(&particle, dt: dt, env: env)
            _ = wind
        case .rain:
            particle.vx += (wind * 1.35 - particle.vx) * min(CGFloat(1), dt * 1.4)
            if env.scene == .storm {
                particle.vy += (-1120 - particle.vy) * min(CGFloat(1), dt * 0.8)
            }
        case .leaf, .petal:
            particle.vx += sin(env.time * 2.2 + particle.phase) * 36 * dt
            particle.vx += wind * 0.55 * dt
            let fall: CGFloat = particle.kind == .leaf ? -36.0 : -30.0
            particle.vy += (fall - env.intensity * 18 - particle.vy) * min(CGFloat(1), dt * 0.4)
            particle.rotation += particle.spin * dt
        case .firefly:
            particle.vx += sin(env.time * 1.4 + particle.phase) * 12 * dt
            particle.vy += cos(env.time * 1.1 + particle.phase) * 8 * dt
            particle.vx = cozyClamp(particle.vx, -28, 28)
            particle.vy = cozyClamp(particle.vy, -20, 20)
        case .meteor:
            break
        case .mist:
            particle.vx += (wind * 0.22 - particle.vx) * min(CGFloat(1), dt * 0.3)
        case .cloud:
            let drift: CGFloat = particle.vx >= 0 ? 16.0 : -16.0
            particle.vx += (wind * 0.1 + drift - particle.vx) * min(CGFloat(1), dt * 0.15)
        }
    }

    private func applySwirl(_ particle: inout Particle, dt: CGFloat) {
        let dx = particle.x - swirlX
        let dy = particle.y - swirlY
        let distance = max(CGFloat(24), hypot(dx, dy))
        guard distance < 340 else { return }
        let influence = (1 - distance / 340) * swirlStrength
        let tx = -dy / distance
        let ty = dx / distance
        particle.vx += tx * influence * 560 * dt
        particle.vy += ty * influence * 560 * dt
        particle.vx += (-dx / distance) * influence * 50 * dt
        particle.vy += (-dy / distance) * influence * 50 * dt
    }

    private func contain(_ particle: inout Particle) -> Bool {
        switch particle.kind {
        case .firefly:
            if particle.x < 0 { particle.x = 0; particle.vx = abs(particle.vx) }
            if particle.x > bounds.width { particle.x = bounds.width; particle.vx = -abs(particle.vx) }
            let low = bounds.height * 0.08
            let high = max(low + 10, bounds.height * 0.78)
            if particle.y < low { particle.y = low; particle.vy = abs(particle.vy) }
            if particle.y > high { particle.y = high; particle.vy = -abs(particle.vy) }
            return false
        case .cloud, .mist:
            let margin = particle.size
            if particle.x < -margin { particle.x = bounds.width + margin }
            if particle.x > bounds.width + margin { particle.x = -margin }
            return false
        default:
            return particle.y < -40 || particle.x < -120 || particle.x > bounds.width + 120
        }
    }

    private func absorb(_ particle: Particle, oldY: CGFloat, time: CGFloat) -> Bool {
        let newY = particle.y
        if newY > oldY { return false }
        if particle.kind == .snow && (particle.depth < 1 || particle.depth > 2) {
            return false
        }
        var surface: CGFloat?
        var target: AbsorbTarget = .none
        let hitsWindows = particle.kind == .snow || particle.depth == 0
        if hitsWindows {
            for (id, record) in records {
                if particle.x < record.frame.minX || particle.x > record.frame.maxX { continue }
                let top = record.frame.maxY + record.pileHeight(at: particle.x)
                if oldY >= top && newY <= top {
                    if surface == nil || top > surface! {
                        surface = top
                        target = .window(id)
                    }
                }
            }
        }
        let groundT = particle.x / max(bounds.width, 1)
        let ground = particle.kind == .snow ? bankTop(at: particle.x, time: time) : groundY + dock.surfaceHeight(normalized: groundT)
        if oldY >= ground && newY <= ground {
            if surface == nil || ground > surface! {
                surface = ground
                target = .dock
            }
        }
        guard let hitY = surface else { return false }
        if particle.kind == .rain {
            addSplash(x: particle.x, y: hitY)
            return true
        }
        let amount = max(CGFloat(0.2), min(1.4, particle.size * 0.045))
        switch target {
        case .window(let id):
            mutateWindow(id) { record in
                let t = (particle.x - record.frame.minX) / max(record.frame.width, 1)
                record.drift.deposit(t: t, amount: amount, cap: pileCap)
            }
        case .dock:
            dock.deposit(t: groundT, amount: amount, cap: pileCap)
        case .none:
            break
        }
        return true
    }

    private func addSplash(x: CGFloat, y: CGFloat) {
        if splashes.count > 50 {
            splashes.removeFirst(splashes.count - 50)
        }
        splashes.append(Splash(x: x, y: y, age: 0, maxAge: 0.34))
    }

    private func diffusePiles() {
        dock.diffuse()
        for id in Array(records.keys) {
            mutateWindow(id) { record in
                record.drift.diffuse()
            }
        }
    }

    private func updateSnowballs(dt: CGFloat) {
        let order = snowballs.indices.sorted { snowballs[$0].y < snowballs[$1].y }
        for index in order {
            if snowballs[index].resting { continue }
            let oldY = snowballs[index].y
            snowballs[index].vy -= 1200 * dt
            if snowballs[index].vy < -860 { snowballs[index].vy = -860 }
            snowballs[index].y += snowballs[index].vy * dt
            snowballs[index].rotation += dt * 2.4
            if let floor = crossedFloor(ball: snowballs[index], oldY: oldY, ignoring: index) {
                snowballs[index].y = floor + snowballs[index].radius
                snowballs[index].vy = 0
                snowballs[index].resting = true
            }
        }
    }

    private func crossedFloor(ball: Snowball, oldY: CGFloat, ignoring: Int) -> CGFloat? {
        let oldBottom = oldY - ball.radius
        let newBottom = ball.y - ball.radius
        if newBottom > oldBottom { return nil }
        var best: CGFloat?
        func consider(_ surface: CGFloat) {
            if oldBottom + 0.5 >= surface && newBottom <= surface + 1.5 {
                if best == nil || surface > best! {
                    best = surface
                }
            }
        }
        let t = ball.x / max(bounds.width, 1)
        consider(groundY + dock.surfaceHeight(normalized: t))
        for record in records.values {
            if ball.x < record.frame.minX || ball.x > record.frame.maxX { continue }
            consider(record.frame.maxY + record.pileHeight(at: ball.x))
        }
        for (otherIndex, other) in snowballs.enumerated() where otherIndex != ignoring && other.resting {
            if abs(other.x - ball.x) < (ball.radius + other.radius) * 0.62 {
                consider(other.y + other.radius)
            }
        }
        return best
    }

    private func fuseSnowmen() -> Bool {
        let resting = snowballs.indices.filter { snowballs[$0].resting }
        if resting.count < 3 { return false }
        var used = Set<Int>()
        var created = false
        for base in resting {
            if used.contains(base) { continue }
            var group = [base]
            let anchorX = snowballs[base].x
            for other in resting where other != base && !used.contains(other) {
                if abs(snowballs[other].x - anchorX) < 34 {
                    group.append(other)
                }
            }
            if group.count < 3 { continue }
            let sorted = group.sorted { snowballs[$0].y < snowballs[$1].y }
            let bottom = sorted[0]
            let middle = sorted[1]
            let top = sorted[2]
            let bottomTop = snowballs[bottom].y + snowballs[bottom].radius
            let middleBottom = snowballs[middle].y - snowballs[middle].radius
            let middleTop = snowballs[middle].y + snowballs[middle].radius
            let topBottom = snowballs[top].y - snowballs[top].radius
            let stacked = abs(bottomTop - middleBottom) < 10 && abs(middleTop - topBottom) < 10
            if !stacked { continue }
            used.insert(bottom)
            used.insert(middle)
            used.insert(top)
            if snowmen.count < 15 {
                let radiusSum = snowballs[bottom].radius + snowballs[middle].radius + snowballs[top].radius
                let scale = cozyClamp(radiusSum / 52, 0.75, 1.55)
                let x = (snowballs[bottom].x + snowballs[middle].x + snowballs[top].x) / 3
                let y = snowballs[bottom].y - snowballs[bottom].radius
                snowmen.append(Snowman(x: x, y: y, scale: scale))
                created = true
            }
        }
        if !used.isEmpty {
            snowballs = snowballs.enumerated().compactMap { pair in
                used.contains(pair.offset) ? nil : pair.element
            }
        }
        return created
    }

    private func updateSplashes(dt: CGFloat) {
        var index = 0
        while index < splashes.count {
            splashes[index].age += dt
            if splashes[index].age >= splashes[index].maxAge {
                splashes.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    private func spawnEmbers(dt: CGFloat) {
        emberDebt += dt * 9
        while emberDebt >= 1 && embers.count < 26 {
            embers.append(Ember(
                x: hearthX + CGFloat.random(in: 8...52),
                y: groundY + 16,
                vy: CGFloat.random(in: 28...72),
                life: CGFloat.random(in: 0.6...1.5),
                size: CGFloat.random(in: 1.5...2.8)
            ))
            emberDebt -= 1
        }
    }

    private func updateEmbers(dt: CGFloat) {
        var index = 0
        while index < embers.count {
            embers[index].y += embers[index].vy * dt
            embers[index].x += CGFloat.random(in: -10...10) * dt
            embers[index].life -= dt
            if embers[index].life <= 0 {
                embers.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    private func updateLightning(dt: CGFloat, env: WorldInput) {
        if env.scene == .storm {
            lightningWait -= dt
            if lightningWait <= 0 {
                flash = 1
                lightningWait = CGFloat.random(in: 3.2...8.5)
            }
        }
        if flash > 0 {
            flash = max(0, flash - dt * 2.8)
        }
    }

    private func mutateWindow(_ id: CGWindowID, _ body: (inout WindowRecord) -> Void) {
        guard var record = records[id] else { return }
        body(&record)
        records[id] = record
    }

    private var hearthX: CGFloat { max(16, bounds.width - 156) }

    private func spawnRate(for scene: WeatherScene) -> CGFloat {
        switch scene {
        case .snow: return 34
        case .rain: return 76
        case .storm: return 128
        case .leaves: return 10
        case .petals: return 12
        case .meteors: return 0.42
        case .fireflies, .mist, .clouds, .clear: return 0
        }
    }

    private func particleCap(for scene: WeatherScene, battery: Bool) -> Int {
        let base: Int
        switch scene {
        case .snow: base = 460
        case .rain: base = 460
        case .storm: base = 620
        case .leaves: base = 140
        case .petals: base = 150
        case .fireflies: base = 48
        case .meteors: base = 10
        case .mist: base = 10
        case .clouds: base = 7
        case .clear: base = 0
        }
        if battery { return max(6, base / 2) }
        return base
    }

    private func makeParticle(scene: WeatherScene, inView: Bool) -> Particle {
        switch scene {
        case .snow:
            return makeSnow(inView: inView, life: -1)
        case .rain:
            return makeRain(inView: inView, storm: false)
        case .storm:
            return makeRain(inView: inView, storm: true)
        case .leaves:
            return makeLeaf(inView: inView, petal: false)
        case .petals:
            return makeLeaf(inView: inView, petal: true)
        case .fireflies:
            return makeFirefly()
        case .meteors:
            return makeMeteor(inView: inView)
        case .mist:
            return makeMist()
        case .clouds:
            return makeCloud()
        case .clear:
            return makeSnow(inView: inView, life: 0.05)
        }
    }

    private func makeSnow(inView: Bool, life: CGFloat) -> Particle {
        var particle = Particle()
        particle.kind = .snow
        particle.x = CGFloat.random(in: -30...(max(30, bounds.width) + 30))
        particle.y = inView ? CGFloat.random(in: 0...max(10, bounds.height)) : bounds.height + CGFloat.random(in: 0...48)
        let roll = CGFloat.random(in: 0...1)
        let layer: Int
        if roll < 0.40 {
            layer = 0
        } else if roll < 0.68 {
            layer = 1
        } else if roll < 0.90 {
            layer = 2
        } else {
            layer = 3
        }
        particle.depth = layer
        switch layer {
        case 0:
            particle.tint = 0
            particle.size = CGFloat.random(in: 3.4...6.8)
            particle.vy = CGFloat.random(in: -32 ... -16)
            particle.spin = CGFloat.random(in: -0.45...0.45)
        case 1:
            particle.tint = UInt8(Int.random(in: 0...4))
            particle.size = CGFloat.random(in: 7...13)
            particle.vy = CGFloat.random(in: -64 ... -34)
            particle.spin = CGFloat.random(in: -1.2...1.2)
        case 2:
            particle.tint = UInt8(Int.random(in: 2...6))
            particle.size = CGFloat.random(in: 11...19)
            particle.vy = CGFloat.random(in: -98 ... -56)
            particle.spin = CGFloat.random(in: -1.5...1.5)
        default:
            particle.tint = 7
            particle.size = CGFloat.random(in: 28...46)
            particle.vy = CGFloat.random(in: -150 ... -88)
            particle.spin = CGFloat.random(in: -0.4...0.4)
        }
        particle.vx = CGFloat.random(in: -12...12)
        particle.life = life
        particle.phase = CGFloat.random(in: 0...6.2)
        return particle
    }

    private func makeRain(inView: Bool, storm: Bool) -> Particle {
        var particle = Particle()
        particle.kind = .rain
        particle.x = CGFloat.random(in: -30...(max(30, bounds.width) + 30))
        particle.y = inView ? CGFloat.random(in: 0...max(10, bounds.height)) : bounds.height + CGFloat.random(in: 0...50)
        particle.vx = CGFloat.random(in: -30...30)
        if storm {
            particle.vy = CGFloat.random(in: -1280 ... -860)
            particle.size = CGFloat.random(in: 16...30)
        } else {
            particle.vy = CGFloat.random(in: -920 ... -600)
            particle.size = CGFloat.random(in: 11...20)
        }
        particle.life = -1
        particle.depth = CGFloat.random(in: 0...1) < 0.7 ? 0 : 1
        particle.phase = CGFloat.random(in: 0...6)
        return particle
    }

    private func makeLeaf(inView: Bool, petal: Bool) -> Particle {
        var particle = Particle()
        particle.kind = petal ? .petal : .leaf
        particle.x = CGFloat.random(in: -20...(max(20, bounds.width) + 20))
        particle.y = inView ? CGFloat.random(in: 0...max(10, bounds.height)) : bounds.height + CGFloat.random(in: 0...30)
        particle.vx = CGFloat.random(in: -24...24)
        particle.vy = petal ? CGFloat.random(in: -48 ... -22) : CGFloat.random(in: -62 ... -26)
        particle.size = petal ? CGFloat.random(in: 4...7) : CGFloat.random(in: 5.5...9.5)
        particle.rotation = CGFloat.random(in: 0...6.2)
        particle.spin = CGFloat.random(in: -2.2...2.2)
        particle.life = -1
        particle.phase = CGFloat.random(in: 0...6.2)
        particle.tint = UInt8.random(in: 0...3)
        return particle
    }

    private func makeFirefly() -> Particle {
        var particle = Particle()
        particle.kind = .firefly
        particle.x = CGFloat.random(in: 0...max(10, bounds.width))
        let low = bounds.height * 0.12
        let high = max(low + 20, bounds.height * 0.72)
        particle.y = CGFloat.random(in: low...high)
        particle.vx = CGFloat.random(in: -16...16)
        particle.vy = CGFloat.random(in: -10...10)
        particle.size = CGFloat.random(in: 2.2...3.6)
        particle.life = -1
        particle.phase = CGFloat.random(in: 0...6.2)
        return particle
    }

    private func makeMist() -> Particle {
        var particle = Particle()
        particle.kind = .mist
        particle.x = CGFloat.random(in: -80...(max(80, bounds.width) + 80))
        let mistLow = bounds.height * 0.12
        let mistHigh = max(mistLow + 8, bounds.height * 0.86)
        particle.y = CGFloat.random(in: mistLow...mistHigh)
        particle.vx = CGFloat.random(in: -10...14)
        particle.size = CGFloat.random(in: 90...170)
        particle.life = -1
        particle.phase = CGFloat.random(in: 0.035...0.09)
        return particle
    }

    private func makeCloud() -> Particle {
        var particle = Particle()
        particle.kind = .cloud
        particle.x = CGFloat.random(in: -40...(max(40, bounds.width) + 40))
        let cloudLow = bounds.height * 0.55
        let cloudHigh = max(cloudLow + 8, bounds.height * 0.95)
        particle.y = CGFloat.random(in: cloudLow...cloudHigh)
        let cloudDirection: CGFloat = Bool.random() ? 1 : -1
        particle.vx = CGFloat.random(in: 8...20) * cloudDirection
        particle.size = CGFloat.random(in: 150...280)
        particle.life = -1
        particle.phase = CGFloat.random(in: 0.05...0.12)
        return particle
    }

    private func makeMeteor(inView: Bool) -> Particle {
        var particle = Particle()
        particle.kind = .meteor
        let meteorLeft = bounds.width * 0.15
        let meteorRight = max(meteorLeft + 8, bounds.width + 20)
        particle.x = CGFloat.random(in: meteorLeft...meteorRight)
        let meteorLow = bounds.height * 0.45
        let meteorHigh = max(meteorLow + 8, bounds.height)
        particle.y = inView ? CGFloat.random(in: meteorLow...meteorHigh) : bounds.height + 8
        particle.vx = CGFloat.random(in: -560 ... -300)
        particle.vy = CGFloat.random(in: -720 ... -420)
        particle.size = CGFloat.random(in: 16...26)
        particle.life = CGFloat.random(in: 0.65...1.25)
        return particle
    }

    private func drawAtmosphere(_ ctx: CGContext) {
        for particle in particles where particle.kind == .cloud || particle.kind == .mist {
            let alpha = particle.kind == .cloud ? particle.phase : particle.phase * 0.7
            ctx.setFillColor(cozyRGBA(0.92, 0.95, 1, alpha))
            let width = particle.size * (particle.kind == .cloud ? 1.8 : 1.3)
            let height = particle.size * (particle.kind == .cloud ? 0.62 : 0.7)
            ctx.fillEllipse(in: CGRect(x: particle.x - width * 0.5, y: particle.y - height * 0.5, width: width, height: height))
            if particle.kind == .cloud {
                ctx.fillEllipse(in: CGRect(x: particle.x - width * 0.2, y: particle.y - height * 0.15, width: width * 0.7, height: height * 0.8))
            }
        }
    }

    private func drawParticles(_ ctx: CGContext, env: WorldInput) {
        ctx.setLineCap(.round)
        ctx.setLineWidth(env.scene == .storm ? 1.35 : 1.1)
        ctx.setStrokeColor(env.scene == .storm ? cozyRGBA(0.78, 0.86, 1, 0.72) : cozyRGBA(0.82, 0.9, 1, 0.62))
        ctx.beginPath()
        for particle in particles where particle.kind == .rain {
            let speed = max(CGFloat(1), hypot(particle.vx, particle.vy))
            let length = particle.size
            ctx.move(to: CGPoint(x: particle.x, y: particle.y))
            ctx.addLine(to: CGPoint(x: particle.x - particle.vx / speed * length, y: particle.y - particle.vy / speed * length))
        }
        ctx.strokePath()

        for particle in particles where particle.kind == .leaf || particle.kind == .petal {
            drawFlutter(particle, ctx: ctx)
        }
        for particle in particles where particle.kind == .firefly {
            drawFirefly(particle, ctx: ctx, time: env.time)
        }
        ctx.setStrokeColor(cozyRGBA(0.85, 0.92, 1, 0.85))
        ctx.setLineWidth(1.6)
        ctx.beginPath()
        for particle in particles where particle.kind == .meteor {
            let speed = max(CGFloat(1), hypot(particle.vx, particle.vy))
            ctx.move(to: CGPoint(x: particle.x, y: particle.y))
            ctx.addLine(to: CGPoint(x: particle.x - particle.vx / speed * particle.size, y: particle.y - particle.vy / speed * particle.size))
        }
        ctx.strokePath()
        ctx.setFillColor(cozyRGBA(1, 0.98, 0.92, 0.95))
        for particle in particles where particle.kind == .meteor {
            ctx.fillEllipse(in: CGRect(x: particle.x - 1.6, y: particle.y - 1.6, width: 3.2, height: 3.2))
        }
    }

    private func drawFlutter(_ particle: Particle, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: particle.x, y: particle.y)
        ctx.rotate(by: particle.rotation)
        ctx.setFillColor(particle.kind == .petal ? petalColor(particle.tint) : leafColor(particle.tint))
        let w = particle.size
        let h = particle.size * (particle.kind == .petal ? 0.55 : 0.62)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: h))
        ctx.addQuadCurve(to: CGPoint(x: 0, y: -h), control: CGPoint(x: w, y: 0))
        ctx.addQuadCurve(to: CGPoint(x: 0, y: h), control: CGPoint(x: -w * 0.45, y: 0))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawFirefly(_ particle: Particle, ctx: CGContext, time: CGFloat) {
        let pulse = 0.35 + 0.65 * abs(sin(time * 3 + particle.phase))
        ctx.setFillColor(cozyRGBA(0.8, 1, 0.55, 0.18 * pulse))
        ctx.fillEllipse(in: CGRect(x: particle.x - 8, y: particle.y - 8, width: 16, height: 16))
        ctx.setFillColor(cozyRGBA(0.96, 1, 0.75, 0.95 * pulse))
        ctx.fillEllipse(in: CGRect(x: particle.x - particle.size * 0.5, y: particle.y - particle.size * 0.5, width: particle.size, height: particle.size))
    }

    private func drawSplashes(_ ctx: CGContext) {
        for splash in splashes {
            let t = splash.age / max(splash.maxAge, 0.01)
            let radius = 2 + t * 13
            ctx.setStrokeColor(cozyRGBA(1, 1, 1, (1 - t) * 0.7))
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: CGRect(x: splash.x - radius, y: splash.y - radius * 0.35, width: radius * 2, height: radius * 0.7))
        }
    }

    func dockHeight(normalized t: CGFloat) -> CGFloat {
        dock.surfaceHeight(normalized: t)
    }

    private func driftPalette(_ phase: TimeOfDayPhase) -> DriftPalette {
        switch phase {
        case .morning:
            return DriftPalette(
                shadow: cozyRGBA(0.62, 0.74, 0.86, 0.55),
                body: cozyRGBA(0.98, 0.96, 0.9, 0.94),
                ridge: cozyRGBA(1, 0.98, 0.9, 0.95)
            )
        case .day:
            return DriftPalette(
                shadow: cozyRGBA(0.58, 0.74, 0.9, 0.5),
                body: cozyRGBA(0.97, 0.99, 1, 0.96),
                ridge: cozyRGBA(1, 1, 1, 0.98)
            )
        case .evening:
            return DriftPalette(
                shadow: cozyRGBA(0.42, 0.4, 0.62, 0.55),
                body: cozyRGBA(0.98, 0.9, 0.8, 0.94),
                ridge: cozyRGBA(1, 0.86, 0.62, 0.95)
            )
        case .night:
            return DriftPalette(
                shadow: cozyRGBA(0.28, 0.36, 0.55, 0.6),
                body: cozyRGBA(0.78, 0.86, 0.98, 0.94),
                ridge: cozyRGBA(0.9, 0.95, 1, 0.9)
            )
        }
    }

    private func snowParallax(_ depth: Int) -> CGFloat {
        switch depth {
        case 0: return 0.32
        case 1: return 0.72
        case 2: return 1.05
        default: return 1.45
        }
    }

    private func snowBreeze(_ phase: TimeOfDayPhase) -> CGFloat {
        switch phase {
        case .morning: return 1.18
        case .day: return 1
        case .evening: return 0.82
        case .night: return 0.62
        }
    }

    private func snowFall(depth: Int, intensity: CGFloat) -> CGFloat {
        let base: CGFloat
        switch depth {
        case 0: base = -24
        case 1: base = -48
        case 2: base = -78
        default: base = -118
        }
        return base - intensity * (depth == 0 ? 8 : 18)
    }

    private func snowWind(x: CGFloat, y: CGFloat, time: CGFloat, base: CGFloat) -> CGFloat {
        let gust = sin(time * 0.33 + y * 0.0032) * 32
        let ribbon = sin(time * 0.61 + x * 0.0055 + y * 0.0016) * 40
        let eddy = sin(time * 1.04 + x * 0.017) * cos(time * 0.46 + y * 0.011) * 20
        return base * 150 + gust + ribbon + eddy
    }

    private func applyWake(_ particle: inout Particle, dt: CGFloat, env: WorldInput) {
        guard env.pointerHere else { return }
        let speed = hypot(env.pointerVX, env.pointerVY)
        guard speed > 35 else { return }
        let dx = particle.x - env.pointerX
        let dy = particle.y - env.pointerY
        let distance = hypot(dx, dy)
        guard distance < 70, distance > 2 else { return }
        let influence = (1 - distance / 70) * 0.2
        particle.vx += env.pointerVX * influence * 0.035
        particle.vy += env.pointerVY * influence * 0.015
        particle.vx += (-dy / distance) * influence * 180 * dt
        particle.vy += (dx / distance) * influence * 180 * dt
    }

    private func drawSnow(in ctx: CGContext, env: WorldInput, minimum: Int, maximum: Int) {
        ctx.saveGState()
        ctx.interpolationQuality = env.battery ? .low : .medium
        let atlas = SnowflakeAtlas.shared
        for particle in particles where particle.kind == .snow && particle.depth >= minimum && particle.depth <= maximum {
            guard let image = atlas.image(at: Int(particle.tint)) else { continue }
            let warmth = lampWarmth(x: particle.x, y: particle.y, phase: env.phase, time: env.time)
            let side = particle.size
            let rect = CGRect(x: -side * 0.5, y: -side * 0.5, width: side, height: side)
            ctx.saveGState()
            ctx.translateBy(x: particle.x, y: particle.y)
            ctx.rotate(by: particle.rotation)
            ctx.clip(to: rect, mask: image)
            ctx.setFillColor(baseFlakeTint(env.phase))
            let fade: CGFloat
            switch particle.depth {
            case 0: fade = 0.4
            case 3: fade = 0.48
            case 1: fade = 0.78
            default: fade = 0.92
            }
            ctx.setAlpha(fade * (0.86 + 0.14 * abs(sin(particle.phase))))
            ctx.fill(rect)
            if warmth > 0.08 {
                ctx.setFillColor(FlakeTint.lamp)
                ctx.setAlpha(warmth * 0.8)
                ctx.fill(rect)
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    private func baseFlakeTint(_ phase: TimeOfDayPhase) -> CGColor {
        switch phase {
        case .morning: return FlakeTint.morning
        case .day: return FlakeTint.day
        case .evening: return FlakeTint.evening
        case .night: return FlakeTint.night
        }
    }

    private func lampWarmth(x: CGFloat, y: CGFloat, phase: TimeOfDayPhase, time: CGFloat) -> CGFloat {
        guard phase == .evening || phase == .night else { return 0 }
        let bank = bankTop(at: x, time: time)
        if y < bank - 2 || y > bank + 84 { return 0 }
        var best = CGFloat(1000)
        var lamp = CGFloat(36)
        let limit = bounds.width + 148
        while lamp < limit {
            let delta = abs(x - lamp)
            if delta < best { best = delta }
            lamp += 148
        }
        let horizontal = max(0, 1 - best / 32)
        let vertical = max(0, 1 - (y - bank) / 78)
        return horizontal * vertical
    }

    private func drawPiles(_ ctx: CGContext, env: WorldInput) {
        let colors = driftPalette(env.phase)
        for record in records.values {
            drawSculpted(
                bins: record.drift.bins,
                x0: record.frame.minX,
                x1: record.frame.maxX,
                baseY: record.frame.maxY,
                lag: record.drift.lag,
                lift: 0,
                icicles: true,
                ctx: ctx,
                env: env,
                colors: colors
            )
        }
        drawGroundBank(ctx, env: env, colors: colors)
    }

    private func drawGroundBank(_ ctx: CGContext, env: WorldInput, colors: DriftPalette) {
        guard bounds.width > 8 else { return }
        let samples = 48
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: groundY))
        for index in 0..<samples {
            let x = bounds.width * CGFloat(index) / CGFloat(samples - 1)
            ctx.addLine(to: CGPoint(x: x, y: bankTop(at: x, time: env.time)))
        }
        ctx.addLine(to: CGPoint(x: bounds.width, y: groundY))
        ctx.closePath()
        ctx.setFillColor(colors.shadow)
        ctx.fillPath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: groundY + 3))
        for index in 0..<samples {
            let x = bounds.width * CGFloat(index) / CGFloat(samples - 1)
            ctx.addLine(to: CGPoint(x: x, y: bankTop(at: x, time: env.time) - 2))
        }
        ctx.addLine(to: CGPoint(x: bounds.width, y: groundY + 3))
        ctx.closePath()
        ctx.setFillColor(colors.body)
        ctx.fillPath()
        ctx.setStrokeColor(colors.ridge)
        ctx.setLineWidth(1.3)
        ctx.beginPath()
        for index in 0..<samples {
            let x = bounds.width * CGFloat(index) / CGFloat(samples - 1)
            let y = bankTop(at: x, time: env.time)
            if index == 0 {
                ctx.move(to: CGPoint(x: x, y: y))
            } else {
                ctx.addLine(to: CGPoint(x: x, y: y))
            }
        }
        ctx.strokePath()
        if env.phase == .evening || env.phase == .night {
            var lamp = CGFloat(36)
            while lamp < bounds.width {
                let y = bankTop(at: lamp, time: env.time)
                ctx.setFillColor(cozyRGBA(1, 0.72, 0.32, env.phase == .night ? 0.22 : 0.14))
                ctx.fillEllipse(in: CGRect(x: lamp - 26, y: y - 5, width: 52, height: 14))
                lamp += 148
            }
        }
    }

    private func drawSculpted(bins: [CGFloat], x0: CGFloat, x1: CGFloat, baseY: CGFloat, lag: CGFloat, lift: CGFloat, icicles: Bool, ctx: CGContext, env: WorldInput, colors: DriftPalette) {
        guard bins.count > 1, x1 > x0 + 1 else { return }
        var mass: CGFloat = 0
        for value in bins { mass += value }
        if mass < 1.2 && lift < 1 { return }
        let shift = -lag
        let step = (x1 - x0) / CGFloat(bins.count)
        func ridge(_ index: Int) -> CGPoint {
            let x = x0 + shift + step * (CGFloat(index) + 0.5)
            let wave = sin(x * 0.09 + env.time * 0.2) * 1.5 + sin(x * 0.23) * 0.7
            return CGPoint(x: x, y: baseY + lift + bins[index] + wave)
        }
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x0 + shift, y: baseY - 3))
        for index in 0..<bins.count {
            let point = ridge(index)
            ctx.addLine(to: CGPoint(x: point.x, y: point.y - 2))
        }
        ctx.addLine(to: CGPoint(x: x1 + shift, y: baseY - 3))
        ctx.closePath()
        ctx.setFillColor(colors.shadow)
        ctx.fillPath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x0 + shift, y: baseY))
        for index in 0..<bins.count {
            ctx.addLine(to: ridge(index))
        }
        ctx.addLine(to: CGPoint(x: x1 + shift, y: baseY))
        ctx.closePath()
        ctx.setFillColor(colors.body)
        ctx.fillPath()
        ctx.setStrokeColor(colors.ridge)
        ctx.setLineWidth(1.15)
        ctx.beginPath()
        for index in 0..<bins.count {
            let point = ridge(index)
            if index == 0 { ctx.move(to: point) } else { ctx.addLine(to: point) }
            if sin(env.time * 3.4 + CGFloat(index) * 1.7) > 0.86 && bins[index] > 2 {
                ctx.setFillColor(colors.ridge)
            }
        }
        ctx.strokePath()
        ctx.setFillColor(cozyRGBA(1, 1, 1, 0.85))
        for index in stride(from: 0, to: bins.count, by: 3) where bins[index] > 3 {
            if sin(env.time * 4 + CGFloat(index)) > 0.72 {
                let point = ridge(index)
                ctx.fillEllipse(in: CGRect(x: point.x - 0.8, y: point.y - 0.4, width: 1.6, height: 1.6))
            }
        }
        if icicles {
            ctx.setFillColor(cozyRGBA(0.82, 0.92, 1, 0.55))
            for index in stride(from: 2, to: bins.count - 1, by: 5) where bins[index] > 7 {
                let point = ridge(index)
                let length = 4 + bins[index] * 0.12
                ctx.beginPath()
                ctx.move(to: CGPoint(x: point.x - 1.2, y: baseY))
                ctx.addLine(to: CGPoint(x: point.x + 1.2, y: baseY))
                ctx.addLine(to: CGPoint(x: point.x, y: baseY - length))
                ctx.closePath()
                ctx.fillPath()
            }
        }
    }

    private func drawFairyLights(_ ctx: CGContext, env: WorldInput) {
        for record in records.values {
            let left = record.frame.minX + 10
            let right = record.frame.maxX - 10
            let span = right - left
            if span < 80 { continue }
            let bulbs = max(4, Int(span / 26))
            ctx.setStrokeColor(cozyRGBA(0.15, 0.14, 0.12, 0.85))
            ctx.setLineWidth(1.1)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: left, y: record.frame.maxY - 3))
            for index in 1...bulbs {
                let t = CGFloat(index) / CGFloat(bulbs)
                let x = left + span * t
                let y = record.frame.maxY - 3 - sin(t * CGFloat.pi) * 11
                ctx.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.strokePath()
            for index in 0...bulbs {
                let t = CGFloat(index) / CGFloat(bulbs)
                let x = left + span * t
                let y = record.frame.maxY - 3 - sin(t * CGFloat.pi) * 11
                let brightness = bulbBrightness(index: index, time: env.time, mode: env.fairyMode)
                let color = bulbColor(index: index, mode: env.fairyMode, brightness: brightness)
                ctx.setFillColor(color.glow)
                ctx.fillEllipse(in: CGRect(x: x - 6, y: y - 6, width: 12, height: 12))
                ctx.setFillColor(color.core)
                ctx.fillEllipse(in: CGRect(x: x - 2.1, y: y - 2.1, width: 4.2, height: 4.2))
            }
        }
    }

    private func bulbBrightness(index: Int, time: CGFloat, mode: FairyMode) -> CGFloat {
        switch mode {
        case .warmWhite:
            return 0.82 + 0.18 * sin(time * 1.5 + CGFloat(index))
        case .festive:
            return 0.72 + 0.28 * sin(time * 2.1 + CGFloat(index) * 0.8)
        case .twinkle:
            let wave = sin(time * 6.5 + CGFloat(index) * 1.7)
            return wave > 0.25 ? 1.0 : 0.12
        }
    }

    private func bulbColor(index: Int, mode: FairyMode, brightness: CGFloat) -> (glow: CGColor, core: CGColor) {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        switch mode {
        case .warmWhite:
            red = 1
            green = 0.86
            blue = 0.62
        case .festive:
            switch index % 4 {
            case 0: red = 0.95; green = 0.28; blue = 0.3
            case 1: red = 0.28; green = 0.78; blue = 0.42
            case 2: red = 1; green = 0.82; blue = 0.35
            default: red = 0.45; green = 0.7; blue = 1
            }
        case .twinkle:
            red = 1
            green = 0.96
            blue = 0.88
        }
        return (cozyRGBA(red, green, blue, 0.24 * brightness), cozyRGBA(red, green, blue, 0.95 * brightness))
    }

    private func drawSnowballs(_ ctx: CGContext) {
        for ball in snowballs {
            drawSnowball(x: ball.x, y: ball.y, radius: ball.radius, rotation: ball.rotation, ctx: ctx)
        }
    }

    private func drawSnowball(x: CGFloat, y: CGFloat, radius: CGFloat, rotation: CGFloat, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: rotation)
        ctx.setFillColor(cozyRGBA(0.98, 0.99, 1, 0.97))
        ctx.fillEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        ctx.setStrokeColor(cozyRGBA(0.75, 0.8, 0.86, 0.8))
        ctx.setLineWidth(max(1, radius * 0.08))
        ctx.strokeEllipse(in: CGRect(x: -radius * 0.55, y: -radius * 0.15, width: radius * 0.9, height: radius * 0.42))
        ctx.restoreGState()
    }

    private func drawSnowmen(_ ctx: CGContext) {
        for snowman in snowmen {
            let scale = snowman.scale
            let x = snowman.x
            let ground = snowman.y
            let r1 = 26 * scale
            let r2 = 18 * scale
            let r3 = 12 * scale
            let c1 = ground + r1
            let c2 = c1 + r1 + r2 - 4 * scale
            let c3 = c2 + r2 + r3 - 3 * scale
            ctx.setFillColor(cozyRGBA(0, 0, 0, 0.12))
            ctx.fillEllipse(in: CGRect(x: x - r1, y: ground - 3, width: r1 * 2, height: 7 * scale))
            func ball(_ cy: CGFloat, _ radius: CGFloat) {
                ctx.setFillColor(cozyRGBA(0.98, 0.99, 1, 0.98))
                ctx.fillEllipse(in: CGRect(x: x - radius, y: cy - radius, width: radius * 2, height: radius * 2))
            }
            ball(c1, r1)
            ball(c2, r2)
            ball(c3, r3)
            ctx.setFillColor(cozyRGBA(0.12, 0.12, 0.14, 1))
            ctx.fillEllipse(in: CGRect(x: x - 4.2 * scale, y: c3 + 1.5 * scale, width: 2.4 * scale, height: 2.4 * scale))
            ctx.fillEllipse(in: CGRect(x: x + 1.8 * scale, y: c3 + 1.5 * scale, width: 2.4 * scale, height: 2.4 * scale))
            ctx.setFillColor(cozyRGBA(1, 0.55, 0.16, 1))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x, y: c3))
            ctx.addLine(to: CGPoint(x: x + 14 * scale, y: c3 - 1.5 * scale))
            ctx.addLine(to: CGPoint(x: x, y: c3 - 3.2 * scale))
            ctx.closePath()
            ctx.fillPath()
            for index in 0..<3 {
                let by = c2 - 6 * scale + CGFloat(index) * 7 * scale
                ctx.setFillColor(cozyRGBA(0.15, 0.16, 0.2, 1))
                ctx.fillEllipse(in: CGRect(x: x - 1.6 * scale, y: by, width: 3.2 * scale, height: 3.2 * scale))
            }
            ctx.setStrokeColor(cozyRGBA(0.38, 0.24, 0.14, 1))
            ctx.setLineWidth(max(1.2, 2 * scale))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x - r2, y: c2))
            ctx.addLine(to: CGPoint(x: x - r2 - 14 * scale, y: c2 + 8 * scale))
            ctx.move(to: CGPoint(x: x + r2, y: c2))
            ctx.addLine(to: CGPoint(x: x + r2 + 14 * scale, y: c2 + 6 * scale))
            ctx.strokePath()
            ctx.setStrokeColor(cozyRGBA(0.78, 0.16, 0.22, 1))
            ctx.setLineWidth(max(1.5, 3 * scale))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x - r3, y: c3 - r3 + 2 * scale))
            ctx.addLine(to: CGPoint(x: x + r3, y: c3 - r3))
            ctx.move(to: CGPoint(x: x + 4 * scale, y: c3 - r3))
            ctx.addLine(to: CGPoint(x: x + 7 * scale, y: c3 - r3 - 12 * scale))
            ctx.strokePath()
            ctx.setFillColor(cozyRGBA(0.08, 0.08, 0.1, 1))
            ctx.fill(CGRect(x: x - 14 * scale, y: c3 + r3 - 2 * scale, width: 28 * scale, height: 4 * scale))
            ctx.fill(CGRect(x: x - 8 * scale, y: c3 + r3 + 1 * scale, width: 16 * scale, height: 14 * scale))
        }
    }

    private func drawFire(_ ctx: CGContext, time: CGFloat) {
        let x = hearthX
        let y = groundY
        ctx.setFillColor(cozyRGBA(1, 0.55, 0.2, 0.16))
        ctx.fillEllipse(in: CGRect(x: x - 8, y: y, width: 86, height: 48))
        ctx.setFillColor(cozyRGBA(0.36, 0.2, 0.1, 1))
        ctx.saveGState()
        ctx.translateBy(x: x + 18, y: y + 8)
        ctx.rotate(by: -0.28)
        ctx.fill(CGRect(x: 0, y: 0, width: 38, height: 6))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.translateBy(x: x + 16, y: y + 11)
        ctx.rotate(by: 0.24)
        ctx.fill(CGRect(x: 0, y: 0, width: 38, height: 6))
        ctx.restoreGState()
        for index in 0..<6 {
            let fx = x + 16 + CGFloat(index) * 7
            let height = 16 + sin(time * 7 + CGFloat(index) * 1.3) * 7 + CGFloat(index % 3) * 4
            if index % 2 == 0 {
                ctx.setFillColor(cozyRGBA(1, 0.72, 0.28, 0.92))
            } else {
                ctx.setFillColor(cozyRGBA(1, 0.42, 0.12, 0.88))
            }
            ctx.beginPath()
            ctx.move(to: CGPoint(x: fx, y: y + 10))
            ctx.addQuadCurve(
                to: CGPoint(x: fx + 8, y: y + 10),
                control: CGPoint(x: fx + 4 + sin(time * 5 + CGFloat(index)) * 2, y: y + 10 + height)
            )
            ctx.closePath()
            ctx.fillPath()
        }
        for ember in embers {
            ctx.setFillColor(cozyRGBA(1, 0.62, 0.22, max(0, ember.life)))
            ctx.fillEllipse(in: CGRect(x: ember.x, y: ember.y, width: ember.size, height: ember.size))
        }
    }

    private func drawPlough(_ ctx: CGContext) {
        guard let plough = plough else { return }
        let y = groundY + 2
        let x = plough.x
        ctx.setFillColor(cozyRGBA(0.75, 0.8, 0.84, 0.95))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x + 26, y: y))
        ctx.addLine(to: CGPoint(x: x + 48, y: y + 5))
        ctx.addLine(to: CGPoint(x: x + 44, y: y + 16))
        ctx.addLine(to: CGPoint(x: x + 22, y: y + 10))
        ctx.closePath()
        ctx.fillPath()
        ctx.setFillColor(cozyRGBA(0.16, 0.42, 0.32, 1))
        ctx.fill(CGRect(x: x, y: y + 6, width: 30, height: 12))
        ctx.setFillColor(cozyRGBA(0.1, 0.28, 0.22, 1))
        ctx.fill(CGRect(x: x + 8, y: y + 16, width: 14, height: 8))
        ctx.setFillColor(cozyRGBA(0.7, 0.9, 0.95, 0.85))
        ctx.fill(CGRect(x: x + 10, y: y + 18, width: 8, height: 4))
        ctx.setFillColor(cozyRGBA(0.08, 0.08, 0.09, 1))
        ctx.fillEllipse(in: CGRect(x: x + 2, y: y, width: 8, height: 8))
        ctx.fillEllipse(in: CGRect(x: x + 18, y: y, width: 8, height: 8))
    }

    private func drawSwirl(_ ctx: CGContext) {
        guard swirlStrength > 0.02 else { return }
        let radius = 36 + (1 - swirlStrength) * 170
        ctx.setStrokeColor(cozyRGBA(1, 1, 1, swirlStrength * 0.28))
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: swirlX - radius, y: swirlY - radius, width: radius * 2, height: radius * 2))
    }

    private func leafColor(_ tint: UInt8) -> CGColor {
        switch tint % 4 {
        case 0: return cozyRGBA(0.86, 0.45, 0.18, 0.92)
        case 1: return cozyRGBA(0.72, 0.28, 0.16, 0.92)
        case 2: return cozyRGBA(0.93, 0.72, 0.28, 0.92)
        default: return cozyRGBA(0.55, 0.32, 0.16, 0.92)
        }
    }

    private func petalColor(_ tint: UInt8) -> CGColor {
        switch tint % 3 {
        case 0: return cozyRGBA(1, 0.78, 0.84, 0.92)
        case 1: return cozyRGBA(1, 0.55, 0.7, 0.9)
        default: return cozyRGBA(1, 0.86, 0.9, 0.9)
        }
    }
}
