// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CoreAudio
import AudioToolbox

// The audio callback only copies into a fixed size buffer. No disk or USB I/O.
final class RecentAudio {
    private var ring = [Float](repeating: 0,count: Spectrum.count)
    private var next = 0
    private var received = false
    private let lock = NSLock()
    func push(_ p: UnsafePointer<Float>, frames: Int) {
        guard frames > 0, lock.try() else { return }
        defer { lock.unlock() }
        for i in max(0,frames-ring.count)..<frames {
            ring[next] = p[i]
            next = (next+1) % ring.count
        }
        received = true
    }
    func take() -> [Float]? {
        lock.lock()
        defer { lock.unlock() }
        guard received else { return nil }
        received = false
        return Array(ring[next...])+Array(ring[..<next])
    }
}

final class MacOutput {
    let signal = RecentAudio()
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var callback: AudioDeviceIOProcID?
    private(set) var rate: Double = 48000
    private let queue = DispatchQueue(label:"local.dotdeck.capture",qos:.userInteractive)
    private func check(_ result: OSStatus) throws {
        guard result == noErr else { throw DeckError("Mac audio unavailable (\(result)). Check System Audio Recording permission.") }
    }
    func start() throws {
        let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        desc.name = "DotDeck Music"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(desc,&tap))
        var address = AudioObjectPropertyAddress(mSelector:kAudioTapPropertyFormat,
            mScope:kAudioObjectPropertyScopeGlobal, mElement:kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue:format))
        try check(AudioObjectGetPropertyData(tap,&address,0,nil,&size,&format))
        guard format.mFormatID == kAudioFormatLinearPCM, format.mChannelsPerFrame == 1,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
              (32000...192000).contains(format.mSampleRate) else {
            throw DeckError("Use a Mac output device with a standard audio sample rate.")
        }
        rate = format.mSampleRate
        address.mSelector = kAudioTapPropertyUID
        var actualUID: CFString = "" as CFString
        size = UInt32(MemoryLayout<CFString>.stride)
        let result = withUnsafeMutablePointer(to:&actualUID) {
            AudioObjectGetPropertyData(tap,&address,0,nil,&size,$0)
        }
        try check(result)
        guard CFStringGetLength(actualUID)>0 else { throw DeckError("Missing Core Audio tap ID.") }
        let spec: [String:Any] = [
            kAudioAggregateDeviceNameKey:"DotDeck Music",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:actualUID as String,
                kAudioSubTapDriftCompensationKey:true] as [String:Any]]
        ]
        try check(AudioHardwareCreateAggregateDevice(spec as CFDictionary,&aggregate))
        let sink = signal
        try check(AudioDeviceCreateIOProcIDWithBlock(&callback,aggregate,queue) { _,input,_,_,_ in
            guard input.pointee.mNumberBuffers == 1 else { return }
            let b = input.pointee.mBuffers
            guard b.mNumberChannels == 1, let data = b.mData else { return }
            sink.push(data.assumingMemoryBound(to:Float.self),frames:Int(b.mDataByteSize)/4)
        })
        try check(AudioDeviceStart(aggregate, callback))
    }
    deinit {
        if let cb = callback {
            AudioDeviceStop(aggregate,cb)
            AudioDeviceDestroyIOProcID(aggregate,cb)
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
    }
}
