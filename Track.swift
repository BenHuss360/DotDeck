// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import AVFoundation
import Foundation

// Analysis is upstream of the output mixer and restricted to this player.
final class Track {
    let signal = RecentAudio()
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let file: AVAudioFile
    private var installed = false
    private var started = false
    private let lock = NSLock()
    private var didEnd = false
    var finished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didEnd
    }
    var rate: Double { file.processingFormat.sampleRate }
    init(_ url: URL) throws {
        file = try AVAudioFile(forReading:url)
        guard (32000...192000).contains(rate), file.length > 0,
              file.processingFormat.channelCount <= 2 else {
            throw DeckError("Choose a mono or stereo file at 32–192 kHz.")
        }
    }
    func start(volume: Float = 0.75) throws {
        engine.attach(node)
        engine.connect(node,to:engine.mainMixerNode,format:file.processingFormat)
        engine.mainMixerNode.outputVolume = volume
        let sink = signal
        node.installTap(onBus:0,bufferSize:1024,format:nil) { buffer,_ in
            guard let channels = buffer.floatChannelData, buffer.frameLength>0 else { return }
            let n = Int(buffer.frameLength)
            let ch = buffer.format.channelCount>1 && abs(channels[1][n/2])>abs(channels[0][n/2]) ? 1 : 0
            sink.push(channels[ch],frames:n)
        }
        installed = true
        try engine.start()
        node.scheduleFile(file,at:nil,completionCallbackType:.dataPlayedBack) { [weak self] _ in
            guard let owner = self else { return }
            owner.lock.lock()
            owner.didEnd = true
            owner.lock.unlock()
        }
        node.play()
        started = true
    }
    deinit {
        if started { node.stop() }
        if installed { node.removeTap(onBus:0) }
        engine.stop()
    }
}
