// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CoreMIDI

struct DeckMeters {
    var a = 0, b = 0
    var beatA = false, beatB = false
    var connected = false

    // The stock screen repeats these 21 values across its width.
    var bars: [UInt8] {
        var values = [UInt8](repeating:0,count:21)
        for i in 0..<8 {
            values[8-i] = UInt8(min(8,max(0, (a*64+63)/127-i*8)))
            values[12+i] = UInt8(min(8,max(0, (b*64+63)/127-i*8)))
        }
        if beatA { values[0] = 8; values[9] = 8 }
        if beatB { values[11] = 8; values[20] = 8 }
        return values
    }
}

final class MeterInput {
    private let lock = NSLock()
    private var values = [Int](repeating:0,count:4)
    private var seen = [TimeInterval](repeating:-Double.infinity,count:4)
    private var until = [TimeInterval](repeating:-Double.infinity,count:2)

    // MIDI 1.0 control changes on channel 16, CC 20–23.
    func receive(_ word: UInt32, at time: TimeInterval) {
        guard word >> 28 == 2, (word >> 16) & 255 == 0xbf else { return }
        let i = Int((word >> 8) & 255) - 20, v = Int(word & 255)
        guard (0..<4).contains(i), v < 128 else { return }
        lock.lock()
        defer { lock.unlock() }
        if i%2 == 1 && v > 0 && (values[i] == 0 || time-seen[i] > 0.4) {
            until[i/2] = time + 0.12
        }
        values[i] = v
        seen[i] = time
    }

    func snapshot(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> DeckMeters {
        lock.lock()
        defer { lock.unlock() }
        let left = time - seen[0] < 0.4, right = time - seen[2] < 0.4
        return DeckMeters(a:left ? values[0] : 0, b:right ? values[2] : 0,
                          beatA:left && time < until[0], beatB:right && time < until[1],
                          connected:left || right)
    }
}

final class MixxxBridge {
    let input = MeterInput()
    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()
    private(set) var destination = MIDIEndpointRef()

    init(name: String = "DotDeck") throws {
        let label = name as CFString
        guard MIDIClientCreateWithBlock(label,&client,nil) == noErr else {
            throw DeckError("Core MIDI is unavailable.")
        }
        // Mixxx pairs equal-name input and output endpoints. The source stays silent.
        let receiver = input
        guard MIDISourceCreateWithProtocol(client,label,._1_0,&source) == noErr,
              MIDIDestinationCreateWithProtocol(client,label,._1_0,&destination,{ list,_ in
                  let now = ProcessInfo.processInfo.systemUptime
                  list.unsafeSequence().forEach { packet in
                      for word in packet.words() { receiver.receive(word,at:now) }
                  }
              }) == noErr else {
            throw DeckError("Could not create the DotDeck MIDI port.")
        }
    }
    deinit { if client != 0 { MIDIClientDispose(client) } }
}
