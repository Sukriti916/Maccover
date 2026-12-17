import AVFoundation
import Foundation

/// Procedural fireplace crackle and a short snowman chime. The engine stays stopped until a sound is needed.
final class AmbientAudio {
    private let engine = AVAudioEngine()
    private let firePlayer = AVAudioPlayerNode()
    private let chimePlayer = AVAudioPlayerNode()
    private let format: AVAudioFormat?
    private var fireBuffer: AVAudioPCMBuffer?
    private var chimeBuffer: AVAudioPCMBuffer?
    private var connected = false
    private var firePlaying = false
    private var chimePlaying = false

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        if let format = format {
            fireBuffer = Self.makeFireBuffer(format: format)
            chimeBuffer = Self.makeChimeBuffer(format: format)
        }
    }

    func startFire() {
        guard !firePlaying, let buffer = fireBuffer else { return }
        do {
            try ensureEngine()
        } catch {
            return
        }
        firePlaying = true
        firePlayer.stop()
        firePlayer.volume = 0.2
        firePlayer.scheduleBuffer(buffer, at: nil, options: .loops)
        firePlayer.play()
    }

    func stopFire() {
        guard firePlaying else { return }
        firePlayer.stop()
        firePlaying = false
        stopIfIdle()
    }

    func playChime(enabled: Bool) {
        guard enabled, let buffer = chimeBuffer else { return }
        do {
            try ensureEngine()
        } catch {
            return
        }
        chimePlaying = true
        chimePlayer.stop()
        chimePlayer.volume = 0.32
        chimePlayer.scheduleBuffer(buffer, at: nil, options: [], completionHandler: { [weak self] in
            DispatchQueue.main.async {
                self?.chimePlaying = false
                self?.stopIfIdle()
            }
        })
        chimePlayer.play()
    }

    func stopAll() {
        firePlayer.stop()
        chimePlayer.stop()
        firePlaying = false
        chimePlaying = false
        if engine.isRunning {
            engine.stop()
        }
    }

    private func ensureEngine() throws {
        guard let format = format else { return }
        if !connected {
            engine.attach(firePlayer)
            engine.attach(chimePlayer)
            engine.connect(firePlayer, to: engine.mainMixerNode, format: format)
            engine.connect(chimePlayer, to: engine.mainMixerNode, format: format)
            connected = true
        }
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func stopIfIdle() {
        if !firePlaying && !chimePlaying && engine.isRunning {
            engine.stop()
        }
    }

    private static func makeFireBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let fadeCount = max(1, Int(rate * 0.04))
        let bodyCount = max(fadeCount + 2, Int(rate * 2))
        var samples = [Float](repeating: 0, count: bodyCount + fadeCount)
        var brown = 0.0
        var crack = 0.0
        for index in 0..<samples.count {
            let white = Double.random(in: -1...1)
            brown = (brown + white * 0.045) * 0.965
            if Double.random(in: 0...1) < 0.0035 {
                crack = Double.random(in: 0.4...1)
                if Double.random(in: 0...1) < 0.5 { crack = -crack }
            }
            crack *= 0.9
            let sample = brown * 0.2 + white * 0.035 + crack * 0.5
            samples[index] = Float(max(-1, min(1, sample)))
        }
        for index in 0..<fadeCount {
            let gain = Float(index) / Float(fadeCount)
            samples[index] = samples[index] * gain + samples[bodyCount + index] * (1 - gain)
        }
        return copy(samples: samples, count: bodyCount, format: format)
    }

    private static func makeChimeBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let duration = 0.95
        let count = max(1, Int(rate * duration))
        let notes: [(Double, Double, Double)] = [
            (523.25, 0.0, 0.28),
            (659.25, 0.12, 0.28),
            (783.99, 0.24, 0.32),
            (1046.5, 0.4, 0.48)
        ]
        var samples = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / rate
            var sample = 0.0
            for note in notes {
                let start = note.1
                let length = note.2
                if time < start || time >= start + length { continue }
                let local = time - start
                let attack = min(1, local / 0.012)
                let release = min(1, (length - local) / 0.09)
                let body = sin(Double.pi * min(1, local / length))
                sample += sin(2 * Double.pi * note.0 * time) * attack * release * body * 0.2
            }
            samples[index] = Float(max(-1, min(1, sample)))
        }
        return copy(samples: samples, count: count, format: format)
    }

    private static func copy(samples: [Float], count: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        guard let channels = buffer.floatChannelData else { return nil }
        let limit = min(count, samples.count)
        for index in 0..<limit {
            channels[0][index] = samples[index]
            if format.channelCount > 1 {
                channels[1][index] = samples[index]
            }
        }
        return buffer
    }
}
