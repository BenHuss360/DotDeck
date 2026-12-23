// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
// Routes test messages only to an endpoint created inside this process.
import Foundation
import CoreMIDI
@main struct Loopback {
    static func main() {
        do {
            let bridge = try MixxxBridge(name:"DotDeck test \(UUID().uuidString)")
            var client = MIDIClientRef()
            var port = MIDIPortRef()
            guard MIDIClientCreateWithBlock("DotDeck check" as CFString,&client,nil) == noErr else {
                throw DeckError("Could not create test client")
            }
            defer { MIDIClientDispose(client) }
            guard MIDIOutputPortCreate(client,"DotDeck check" as CFString,&port) == noErr else {
                throw DeckError("Could not open test port")
            }
            var list = MIDIPacketList()
            let messages: [UInt8] = [0xbf,20,81,0xbf,21,127,0xbf,22,56,0xbf,23,0]
            let result = withUnsafeMutablePointer(to:&list) { ptr -> OSStatus in
                let p = MIDIPacketListInit(ptr)
                _ = MIDIPacketListAdd(ptr,MemoryLayout<MIDIPacketList>.size,p,0,messages.count,messages)
                return MIDISend(port,bridge.destination,ptr)
            }
            guard result == noErr else { throw DeckError("MIDI send failed") }
            for _ in 0..<50 {
                let d = bridge.input.snapshot()
                if d.a == 81 && d.b == 56 && d.beatA && !d.beatB && d.connected {
                    print("PASS · Core MIDI loopback from MIDI 1 bytes to independent deck values and beat")
                    return
                }
                Thread.sleep(forTimeInterval:0.003)
            }
            throw DeckError("MIDI loopback failed")
        } catch { print(error.localizedDescription); exit(1) }
    }
}
