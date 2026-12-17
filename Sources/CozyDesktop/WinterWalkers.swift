import CoreGraphics

struct WinterWalker {
    var x: CGFloat
    var direction: CGFloat
    var speed: CGFloat
    var scale: CGFloat
    var kind: Int
    var coat: Int
    var umbrella: Int
    var phase: CGFloat
    var pause: CGFloat
    var pauseCooldown: CGFloat
    var bag: Bool
}

struct SnowFootprint {
    var x: CGFloat
    var age: CGFloat
}

struct BreathPuff {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var life: CGFloat
    var maxLife: CGFloat
}

private enum WalkerInk {
    static let skin = cozyRGBA(0.93, 0.78, 0.67, 1)
    static let boot = cozyRGBA(0.16, 0.14, 0.15, 1)
    static let scarf = cozyRGBA(0.82, 0.22, 0.28, 1)
    static let leash = cozyRGBA(0.25, 0.22, 0.2, 1)
    static let dog = cozyRGBA(0.93, 0.86, 0.72, 1)
    static let dogDark = cozyRGBA(0.45, 0.32, 0.22, 1)
    static let cup = cozyRGBA(0.95, 0.95, 0.93, 1)
    static let steam = cozyRGBA(0.95, 0.97, 1, 0.45)
    static let breath = cozyRGBA(0.94, 0.97, 1, 0.4)
    static let printMark = cozyRGBA(0.55, 0.66, 0.78, 0.45)
    static let coats = [
        cozyRGBA(0.58, 0.16, 0.24, 1),
        cozyRGBA(0.78, 0.58, 0.18, 1),
        cozyRGBA(0.18, 0.38, 0.28, 1),
        cozyRGBA(0.16, 0.24, 0.48, 1),
        cozyRGBA(0.93, 0.88, 0.78, 1),
        cozyRGBA(0.72, 0.45, 0.52, 1)
    ]
    static let beanies = [
        cozyRGBA(0.82, 0.22, 0.28, 1),
        cozyRGBA(0.2, 0.28, 0.46, 1),
        cozyRGBA(0.86, 0.72, 0.28, 1),
        cozyRGBA(0.35, 0.22, 0.18, 1)
    ]
}

extension ScreenWorld {
    func seedWalkers(crowding: CGFloat, phase: TimeOfDayPhase) {
        walkers.removeAll()
        let target = walkerTarget(crowding: crowding, phase: phase)
        guard target > 0, bounds.width > 40 else { return }
        for index in 0..<target {
            let span = bounds.width * 0.84
            let x = bounds.width * 0.08 + span * (CGFloat(index) + 0.5) / CGFloat(target)
            let direction: CGFloat = index % 2 == 0 ? 1 : -1
            walkers.append(makeWalker(x: x, direction: direction, phase: phase))
        }
    }

    func updateWalkers(dt: CGFloat, env: WorldInput) {
        guard env.walkersOn else { return }
        let target = walkerTarget(crowding: env.walkerCrowding, phase: env.phase)
        if walkers.isEmpty {
            seedWalkers(crowding: env.walkerCrowding, phase: env.phase)
        }
        walkerSpawnDebt += dt
        if walkers.count > target && walkerSpawnDebt > 1.6 {
            walkers.removeLast()
            walkerSpawnDebt = 0
        } else if walkers.count < target && walkerSpawnDebt > 1.15 {
            walkerSpawnDebt = 0
            let direction: CGFloat = Bool.random() ? 1 : -1
            let x: CGFloat = direction > 0 ? -28 : bounds.width + 28
            walkers.append(makeWalker(x: x, direction: direction, phase: env.phase))
        }

        var index = 0
        while index < walkers.count {
            if (env.phase == .evening || env.phase == .night) && walkers[index].pause <= 0 && nearLamp(walkers[index].x) && CGFloat.random(in: 0...1) < dt * 0.45 {
                walkers[index].pause = CGFloat.random(in: 1.1...2.2)
            }
            if walkers[index].pause > 0 {
                walkers[index].pause -= dt
                walkers[index].phase += dt * 0.6
            } else {
                walkers[index].pauseCooldown -= dt
                if walkers[index].pauseCooldown <= 0 {
                    walkers[index].pause = CGFloat.random(in: 0.55...1.15)
                    walkers[index].pauseCooldown = CGFloat.random(in: 6...11)
                }
                let previous = walkers[index].phase
                let pace = walkerPace(env.phase)
                walkers[index].x += walkers[index].direction * walkers[index].speed * pace * dt
                walkers[index].phase += dt * walkers[index].speed * 0.62
                if sin(previous) <= 0 && sin(walkers[index].phase) > 0 {
                    plantFootprint(at: walkers[index].x)
                }
                if CGFloat.random(in: 0...1) < dt * 0.35 {
                    let feet = bankTop(at: walkers[index].x, time: env.time)
                    breaths.append(BreathPuff(
                        x: walkers[index].x + walkers[index].direction * 4,
                        y: feet + 28 * walkers[index].scale,
                        vx: env.wind * 18 + walkers[index].direction * 6,
                        life: 0,
                        maxLife: 0.9
                    ))
                }
            }
            let goneRight = walkers[index].direction > 0 && walkers[index].x > bounds.width + 48
            let goneLeft = walkers[index].direction < 0 && walkers[index].x < -48
            if goneRight || goneLeft {
                walkers.remove(at: index)
            } else {
                index += 1
            }
        }

        var puff = 0
        while puff < breaths.count {
            breaths[puff].life += dt
            breaths[puff].x += breaths[puff].vx * dt
            breaths[puff].y += 10 * dt
            if breaths[puff].life >= breaths[puff].maxLife {
                breaths.remove(at: puff)
            } else {
                puff += 1
            }
        }
        var mark = 0
        while mark < footprints.count {
            footprints[mark].age += dt
            if footprints[mark].age > 2.4 {
                footprints.remove(at: mark)
            } else {
                mark += 1
            }
        }
        if footprints.count > 56 {
            footprints.removeFirst(footprints.count - 56)
        }
    }

    func drawWalkers(in ctx: CGContext, env: WorldInput) {
        guard env.walkersOn else { return }
        for mark in footprints {
            let fade = 1 - mark.age / 2.4
            let y = bankTop(at: mark.x, time: env.time) - 1.5
            ctx.setFillColor(cozyRGBA(0.55, 0.66, 0.78, 0.38 * fade))
            ctx.fillEllipse(in: CGRect(x: mark.x - 3.2, y: y, width: 6.4, height: 2.4))
        }
        for walker in walkers {
            drawWalker(walker, ctx: ctx, env: env)
        }
        for puff in breaths {
            let fade = 1 - puff.life / max(puff.maxLife, 0.01)
            let radius = 1.6 + puff.life * 3.2
            ctx.setFillColor(cozyRGBA(0.95, 0.98, 1, 0.32 * fade))
            ctx.fillEllipse(in: CGRect(x: puff.x - radius, y: puff.y - radius * 0.6, width: radius * 2, height: radius * 1.2))
        }
    }

    func bankTop(at x: CGFloat, time: CGFloat) -> CGFloat {
        let width = max(bounds.width, 1)
        let t = cozyClamp(x / width, 0, 0.999)
        let wave = sin(t * 8.2 + time * 0.16) * 3.4 + sin(t * 15.5 + 1.2) * 1.6
        return groundY + 12 + wave + dockSurface(normalized: t)
    }

    func dockSurface(normalized t: CGFloat) -> CGFloat {
        dockHeight(normalized: t)
    }

    private func walkerTarget(crowding: CGFloat, phase: TimeOfDayPhase) -> Int {
        let mood: CGFloat
        switch phase {
        case .morning: mood = 0.9
        case .day: mood = 1.2
        case .evening: mood = 0.85
        case .night: mood = 0.4
        }
        let base = bounds.width / 340
        return max(1, Int(base * max(crowding, 0.35) * mood + 0.5))
    }

    private func walkerPace(_ phase: TimeOfDayPhase) -> CGFloat {
        switch phase {
        case .morning: return 1.28
        case .day: return 1
        case .evening: return 0.8
        case .night: return 0.58
        }
    }

    private func nearLamp(_ x: CGFloat) -> Bool {
        var lamp = CGFloat(36)
        while lamp < bounds.width + 20 {
            if abs(x - lamp) < 16 { return true }
            lamp += 148
        }
        return false
    }

    private func makeWalker(x: CGFloat, direction: CGFloat, phase: TimeOfDayPhase) -> WinterWalker {
        let roll = Int.random(in: 0...99)
        let kind: Int
        let speed: CGFloat
        var bag = false
        switch phase {
        case .morning:
            speed = CGFloat.random(in: 42...64)
            if roll < 34 { kind = 4 }
            else if roll < 58 { kind = 2 }
            else if roll < 78 { kind = 0 }
            else if roll < 90 { kind = 1 }
            else { kind = 3 }
        case .day:
            speed = CGFloat.random(in: 30...50)
            if roll < 22 { kind = 0; bag = true }
            else if roll < 44 { kind = 0 }
            else if roll < 62 { kind = 1 }
            else if roll < 78 { kind = 2 }
            else if roll < 90 { kind = 3 }
            else { kind = 4 }
        case .evening:
            speed = CGFloat.random(in: 22...36)
            if roll < 28 { kind = 3 }
            else if roll < 50 { kind = 0 }
            else if roll < 70 { kind = 1 }
            else if roll < 86 { kind = 4 }
            else { kind = 2 }
        case .night:
            speed = CGFloat.random(in: 16...26)
            if roll < 46 { kind = 0 }
            else if roll < 74 { kind = 1 }
            else { kind = 2 }
        }
        return WinterWalker(
            x: x,
            direction: direction,
            speed: speed,
            scale: CGFloat.random(in: 0.86...1.14),
            kind: kind,
            coat: Int.random(in: 0...5),
            umbrella: Int.random(in: 0...3),
            phase: CGFloat.random(in: 0...6.2),
            pause: 0,
            pauseCooldown: CGFloat.random(in: 2...8),
            bag: bag
        )
    }

    private func plantFootprint(at x: CGFloat) {
        footprints.append(SnowFootprint(x: x, age: 0))
    }

    private func drawWalker(_ walker: WinterWalker, ctx: CGContext, env: WorldInput) {
        let scale = walker.scale
        let ground = bankTop(at: walker.x, time: env.time)
        let bob = abs(sin(walker.phase)) * 1.5 * scale
        let facing = walker.direction
        ctx.saveGState()
        ctx.translateBy(x: walker.x, y: ground + bob)
        if walker.kind == 3 {
            drawBody(ctx, scale: scale * 0.92, facing: facing, coat: (walker.coat + 1) % 6, phase: walker.phase + 0.4, env: env, pause: walker.pause, coffee: false, bag: false, offset: -16 * scale * facing)
        }
        drawBody(ctx, scale: scale, facing: facing, coat: walker.coat, phase: walker.phase, env: env, pause: walker.pause, coffee: walker.kind == 4, bag: walker.bag, offset: 0)
        if walker.kind == 1 {
            drawUmbrella(ctx, scale: scale, style: walker.umbrella, time: env.time)
        }
        if walker.kind == 2 {
            drawDog(ctx, scale: scale, facing: facing, phase: walker.phase)
        }
        ctx.restoreGState()
    }

    private func drawBody(_ ctx: CGContext, scale: CGFloat, facing: CGFloat, coat: Int, phase: CGFloat, env: WorldInput, pause: CGFloat, coffee: Bool, bag: Bool, offset: CGFloat) {
        let coatColor = WalkerInk.coats[coat % WalkerInk.coats.count]
        let beanie = WalkerInk.beanies[coat % WalkerInk.beanies.count]
        let stride = sin(phase)
        let lift = max(0, stride) * 3.2 * scale
        let hipY = 11 * scale
        let shoulderY = 22 * scale
        let headY = (pause > 0 ? 31.5 : 30) * scale
        ctx.setStrokeColor(WalkerInk.boot)
        ctx.setLineWidth(max(1.4, 2.1 * scale))
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: offset, y: hipY))
        ctx.addLine(to: CGPoint(x: offset + facing * stride * 5.5 * scale, y: lift))
        ctx.move(to: CGPoint(x: offset, y: hipY))
        ctx.addLine(to: CGPoint(x: offset - facing * stride * 5.5 * scale, y: max(0, -stride) * 3.2 * scale))
        ctx.strokePath()
        ctx.setFillColor(coatColor)
        let body = CGRect(x: offset - 6.5 * scale, y: 10 * scale, width: 13 * scale, height: 14 * scale)
        ctx.fill(body)
        ctx.setStrokeColor(coatColor)
        ctx.setLineWidth(max(1.3, 1.8 * scale))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: offset - 5 * scale, y: shoulderY))
        ctx.addLine(to: CGPoint(x: offset - facing * stride * 4 * scale - 6 * scale, y: 14 * scale))
        ctx.move(to: CGPoint(x: offset + 5 * scale, y: shoulderY))
        ctx.addLine(to: CGPoint(x: offset + facing * (coffee ? 3 : stride * 4) * scale + 2 * scale, y: coffee ? 16 * scale : 14 * scale))
        ctx.strokePath()
        let scarfWave = sin(env.time * 3.2 + phase) * 0.55 + env.wind * 0.9
        ctx.setStrokeColor(WalkerInk.scarf)
        ctx.setLineWidth(max(1.6, 2.4 * scale))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: offset - 4 * scale, y: 24 * scale))
        ctx.addLine(to: CGPoint(x: offset + 5 * scale, y: 23.2 * scale))
        ctx.move(to: CGPoint(x: offset + 2 * scale, y: 23.4 * scale))
        ctx.addLine(to: CGPoint(x: offset + scarfWave * 8 * scale, y: 16 * scale))
        ctx.strokePath()
        ctx.setFillColor(WalkerInk.skin)
        ctx.fillEllipse(in: CGRect(x: offset - 4.2 * scale, y: headY, width: 8.4 * scale, height: 8.4 * scale))
        ctx.setFillColor(beanie)
        ctx.fillEllipse(in: CGRect(x: offset - 4.6 * scale, y: headY + 3.2 * scale, width: 9.2 * scale, height: 6.2 * scale))
        ctx.fill(CGRect(x: offset - 4.8 * scale, y: headY + 3 * scale, width: 9.6 * scale, height: 2.1 * scale))
        if coffee {
            let cupX = offset + facing * 7 * scale
            let cupY = 15 * scale
            ctx.setFillColor(WalkerInk.cup)
            ctx.fill(CGRect(x: cupX, y: cupY, width: 3.4 * scale, height: 4.2 * scale))
            let steamLift = sin(env.time * 2.4 + phase) * 1.5
            ctx.setFillColor(WalkerInk.steam)
            ctx.fillEllipse(in: CGRect(x: cupX + 0.4 * scale, y: cupY + 5 * scale + steamLift, width: 2.4 * scale, height: 3 * scale))
        }
        if bag {
            ctx.setFillColor(cozyRGBA(0.55, 0.32, 0.2, 1))
            ctx.fill(CGRect(x: offset + facing * 6 * scale, y: 11 * scale, width: 4.2 * scale, height: 5.2 * scale))
        }
    }

    private func drawUmbrella(_ ctx: CGContext, scale: CGFloat, style: Int, time: CGFloat) {
        let center = CGPoint(x: 1 * scale, y: 40 * scale)
        let radius = 12 * scale
        let fill: CGColor
        let stroke: CGColor
        switch style % 4 {
        case 1:
            fill = cozyRGBA(0.12, 0.2, 0.42, 0.95)
            stroke = cozyRGBA(0.08, 0.12, 0.28, 1)
        case 2:
            fill = cozyRGBA(0.62, 0.18, 0.22, 0.95)
            stroke = cozyRGBA(0.85, 0.75, 0.35, 1)
        case 3:
            fill = cozyRGBA(0.85, 0.92, 1, 0.28)
            stroke = cozyRGBA(0.7, 0.8, 0.9, 0.8)
        default:
            fill = cozyRGBA(0.78, 0.14, 0.18, 0.96)
            stroke = cozyRGBA(0.45, 0.08, 0.1, 1)
        }
        ctx.setFillColor(fill)
        ctx.beginPath()
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: CGFloat.pi, clockwise: false)
        ctx.addLine(to: center)
        ctx.closePath()
        ctx.fillPath()
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(1)
        ctx.beginPath()
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: CGFloat.pi, clockwise: false)
        ctx.strokePath()
        if style % 4 == 2 {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: center.x - radius * 0.45, y: center.y + 2))
            ctx.addLine(to: CGPoint(x: center.x - radius * 0.15, y: center.y + radius * 0.85))
            ctx.strokePath()
        }
        ctx.setStrokeColor(cozyRGBA(0.2, 0.18, 0.16, 1))
        ctx.setLineWidth(1.2)
        ctx.beginPath()
        ctx.move(to: center)
        ctx.addLine(to: CGPoint(x: center.x, y: 24 * scale))
        ctx.strokePath()
        ctx.setFillColor(cozyRGBA(1, 1, 1, 0.85))
        for speck in 0..<3 {
            let shift = sin(time * 2 + CGFloat(speck)) * 2
            let sx = center.x - 6 * scale + CGFloat(speck) * 5 * scale + shift
            let sy = center.y + 4 * scale + CGFloat(speck)
            ctx.fillEllipse(in: CGRect(x: sx, y: sy, width: 1.7, height: 1.7))
        }
    }

    private func drawDog(_ ctx: CGContext, scale: CGFloat, facing: CGFloat, phase: CGFloat) {
        let x = facing * 18 * scale
        let stride = sin(phase * 1.3)
        ctx.setStrokeColor(WalkerInk.leash)
        ctx.setLineWidth(0.8)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: facing * 6 * scale, y: 16 * scale))
        ctx.addLine(to: CGPoint(x: x, y: 8 * scale))
        ctx.strokePath()
        ctx.setFillColor(WalkerInk.dog)
        ctx.fillEllipse(in: CGRect(x: x - 6 * scale, y: 4 * scale, width: 12 * scale, height: 6 * scale))
        ctx.fillEllipse(in: CGRect(x: x + facing * 4 * scale, y: 7 * scale, width: 5 * scale, height: 4.5 * scale))
        ctx.setStrokeColor(WalkerInk.dogDark)
        ctx.setLineWidth(1.1)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x - 3 * scale, y: 4 * scale))
        ctx.addLine(to: CGPoint(x: x - 3 * scale + stride * 2, y: 0))
        ctx.move(to: CGPoint(x: x + 2 * scale, y: 4 * scale))
        ctx.addLine(to: CGPoint(x: x + 2 * scale - stride * 2, y: 0))
        let tail = sin(phase * 6) * 0.8
        ctx.move(to: CGPoint(x: x - facing * 5 * scale, y: 8 * scale))
        ctx.addLine(to: CGPoint(x: x - facing * 8 * scale, y: 11 * scale + tail * 3))
        ctx.strokePath()
    }

    func drawCity(in ctx: CGContext, env: WorldInput) {
        guard env.walkersOn, bounds.width > 20 else { return }
        let lit = env.phase == .evening || env.phase == .night
        var cursor = CGFloat(4)
        var index = 0
        while cursor < bounds.width - 6 {
            let width = 24 + CGFloat((index * 13) % 18)
            let height = 13 + CGFloat((index * 17) % 15)
            let base = bankTop(at: cursor + width * 0.5, time: env.time)
            ctx.setFillColor(cozyRGBA(0.16, 0.18, 0.24, lit ? 0.78 : 0.42))
            ctx.fill(CGRect(x: cursor, y: base, width: width, height: height))
            ctx.setFillColor(cozyRGBA(0.96, 0.98, 1, 0.92))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cursor - 2, y: base + height))
            ctx.addLine(to: CGPoint(x: cursor + width * 0.5, y: base + height + 6))
            ctx.addLine(to: CGPoint(x: cursor + width + 2, y: base + height))
            ctx.closePath()
            ctx.fillPath()
            let glow: CGFloat = lit ? 0.92 : 0.2
            ctx.setFillColor(cozyRGBA(1, 0.78, 0.42, glow))
            ctx.fill(CGRect(x: cursor + 5, y: base + 4, width: 3.5, height: 4.5))
            if width > 34 {
                ctx.fill(CGRect(x: cursor + 14, y: base + 4, width: 3.5, height: 4.5))
            }
            if index % 3 == 0 {
                ctx.setFillColor(cozyRGBA(0.28, 0.22, 0.2, 0.85))
                ctx.fill(CGRect(x: cursor + width * 0.68, y: base + height + 3, width: 3, height: 5))
                let drift = sin(env.time * 0.7 + CGFloat(index)) * 2
                ctx.setFillColor(cozyRGBA(0.86, 0.9, 0.94, 0.28))
                ctx.fillEllipse(in: CGRect(x: cursor + width * 0.6 + drift, y: base + height + 10, width: 7, height: 3.2))
            }
            cursor += width + 9
            index += 1
        }
        var lamp = CGFloat(36)
        while lamp < bounds.width - 8 {
            let base = bankTop(at: lamp, time: env.time)
            ctx.setStrokeColor(cozyRGBA(0.14, 0.13, 0.15, 0.9))
            ctx.setLineWidth(1.4)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: lamp, y: base))
            ctx.addLine(to: CGPoint(x: lamp, y: base + 32))
            ctx.addLine(to: CGPoint(x: lamp + 7, y: base + 32))
            ctx.strokePath()
            if lit {
                ctx.setFillColor(cozyRGBA(1, 0.75, 0.32, env.phase == .night ? 0.2 : 0.12))
                ctx.fillEllipse(in: CGRect(x: lamp - 20, y: base - 3, width: 46, height: 14))
                ctx.setFillColor(cozyRGBA(1, 0.84, 0.45, 0.45))
                ctx.fillEllipse(in: CGRect(x: lamp - 6, y: base + 24, width: 16, height: 12))
                ctx.setFillColor(cozyRGBA(1, 0.93, 0.72, 0.95))
                ctx.fillEllipse(in: CGRect(x: lamp + 4, y: base + 28, width: 4.2, height: 4.2))
            } else {
                ctx.setFillColor(cozyRGBA(0.4, 0.42, 0.46, 0.85))
                ctx.fillEllipse(in: CGRect(x: lamp + 4, y: base + 28, width: 4, height: 4))
            }
            lamp += 148
        }
    }
}
