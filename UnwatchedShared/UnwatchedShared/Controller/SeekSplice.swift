//
//  SeekSplice.swift
//  UnwatchedShared
//

import AVFoundation

/// Hides the cut a seek makes: a waveform that stops or starts away from zero is heard as a pop.
public enum SeekSplice {
    /// How far past its target a seek may land to start between two words.
    static let reach: Double = 0.3
    public static let fade: Double = 0.01
    public static let fadeSteps = 4
    private static let window: Double = 0.02
    private static let hop: Double = 0.005
    /// How far below the average a gap has to be (-10 dB), so that music isn't moved around.
    private static let gapEnergy: Float = 0.1

    /// Frames into `buffer` where the first gap starts, 0 when there is none.
    /// Never before the target: that could be inside a chapter that was just skipped.
    public static func gapOffset(in buffer: AVAudioPCMBuffer) -> Int {
        guard let data = buffer.floatChannelData else { return 0 }
        let rate = buffer.format.sampleRate
        let (window, hop) = (Int(rate * window), Int(rate * hop))
        let frames = Int(buffer.frameLength)
        guard hop > 0, frames >= window * 2 else { return 0 }

        let starts = Array(stride(from: 0, through: frames - window, by: hop))
        let energies = starts.map { start in
            (0..<Int(buffer.format.channelCount)).reduce(Float(0)) { sum, channel in
                (start..<(start + window)).reduce(sum) { $0 + data[channel][$1] * data[channel][$1] }
            }
        }
        let average = energies.reduce(0, +) / Float(energies.count)
        guard let quietest = energies.min(), quietest < average * gapEnergy else { return 0 }
        let index = energies.firstIndex { $0 <= Swift.max(quietest * 2, average * gapEnergy / 4) } ?? 0
        return starts[index]
    }

    /// Fades in audio of which `done` frames have played already. Returns how many have after this buffer.
    public static func fadeIn(_ buffer: AVAudioPCMBuffer, done: Int) -> Int {
        let length = Int(buffer.format.sampleRate * fade)
        let count = min(Int(buffer.frameLength), length - done)
        guard count > 0, let data = buffer.floatChannelData else { return done }
        for channel in 0..<Int(buffer.format.channelCount) {
            for frame in 0..<count {
                data[channel][frame] *= Float(done + frame) / Float(length)
            }
        }
        return done + count
    }
}
