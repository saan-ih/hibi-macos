import AVFoundation
import Foundation
import Observation

enum AmbientSoundscape: String, CaseIterable, Identifiable {
    case off = "Off"
    case brownNoise = "Warm Noise"
    case softRain = "Soft Rain"

    var id: Self { self }
}

@MainActor @Observable
final class AmbientSoundPlayer {
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?

    var selected: AmbientSoundscape = .off {
        didSet {
            if selected == .off {
                stop()
            } else {
                start(kind: selected)
            }
        }
    }

    var volume: Float = 0.25 {
        didSet {
            engine?.mainMixerNode.outputVolume = max(0, min(1, volume))
        }
    }

    func stop() {
        engine?.stop()
        if let sourceNode {
            engine?.detach(sourceNode)
        }
        sourceNode = nil
        engine = nil
    }

    private func start(kind: AmbientSoundscape) {
        stop()
        let engine = AVAudioEngine()
        let format = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = format.sampleRate > 0 ? format.sampleRate : 44100

        var lastOut: Float = 0
        var rainFilter: Float = 0
        var rng: UInt32 = 0x1234_5678
        let isRain = kind == .softRain

        let node = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                rng ^= rng << 13
                rng ^= rng >> 17
                rng ^= rng << 5
                let white = Float(Int32(bitPattern: rng)) / Float(Int32.max)
                lastOut = (lastOut + (0.02 * white)) / 1.02
                var sample = lastOut * 2.2
                if isRain {
                    rainFilter = rainFilter * 0.85 + white * 0.15
                    sample = sample * 0.65 + rainFilter * 0.45
                }
                let clamped = max(-0.4, min(0.4, sample))
                for buffer in ablPointer {
                    guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    ptr[frame] = clamped
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        engine.mainMixerNode.outputVolume = max(0, min(1, volume))

        do {
            try engine.start()
            self.engine = engine
            self.sourceNode = node
        } catch {
            self.engine = nil
            self.sourceNode = nil
        }
    }
}
