// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation

private final class ClearRecorder: ClearOutput {
    var reports = [[UInt8]]()
    var checks = [Int]()
    func status() throws -> Modes {
        checks.append(reports.count)
        return Modes(light:20,display:20)
    }
    func send(_ levels: [UInt8]) throws {
        reports.append(try levelReport(levels))
    }
}

@main struct Check {
    static func main() {
        do { try run() } catch { print(error.localizedDescription); exit(1) }
    }
    static func run() throws {
        let meter = MeterInput()
        meter.receive(0x20b0147f,at:1) // wrong MIDI channel
        precondition(!meter.snapshot(at:1).connected)
        meter.receive(0x20bf147f,at:1)
        meter.receive(0x20bf157f,at:1)
        meter.receive(0x20bf1620,at:1)
        let live = meter.snapshot(at:1.04)
        precondition(live.connected && live.a == 127 && live.b == 32 && live.beatA && !live.beatB)
        precondition(live.bars.count == 21 && live.bars[0] == 8 && live.bars[20] == 0)
        precondition(live.bars[1...8].allSatisfy { $0 == 8 } && live.bars[10] == 0)
        precondition(!meter.snapshot(at:1.14).beatA)
        meter.receive(0x20bf177f,at:1.2)
        precondition(meter.snapshot(at:1.21).beatB)
        precondition(meter.snapshot(at:1.5).bars == Spectrum.silence)
        precondition(!meter.snapshot(at:1.5).connected)
        for v in 0...127 {
            let row = DeckMeters(a:v,b:127-v,beatA:true,beatB:true,connected:true).bars
            let packet = try levelReport(row)
            precondition(row.allSatisfy { $0 <= 8 } && Array(packet[8..<29]) == row)
        }
        print("PASS · Mixxx levels, beat timing, stale input and 128 USB level combinations")
        var dsp = Spectrum()
        let silence = [Float](repeating:0,count:Spectrum.count)
        precondition(dsp.analyse(silence,rate:48000)==Spectrum.silence)
        let raw = RecentAudio()
        precondition(raw.take() == nil)
        let seq = (0..<3000).map { Float($0) }
        seq.withUnsafeBufferPointer { p in
            raw.push(p.baseAddress!,frames:1000)
            raw.push(p.baseAddress!+1000,frames:2000)
        }
        precondition(raw.take() == Array(seq.suffix(2048)))
        precondition(raw.take() == nil)
        for rate in [32000,44100,48000,96000,192000] {
            var f = Spectrum()
            let pcm: [Float] = (0..<Spectrum.count).map { i in Float(sin(Double(i)*2*Double.pi*1000.0/Double(rate))) }
            let bins = f.analyse(pcm,rate:Double(rate))
            precondition(bins.count==21 && bins.max() == 9)
        }
        precondition(ClearBars.heights.count==40 && ClearBars.heights.max()==8)
        precondition(ClearBars.heights.suffix(15).allSatisfy { $0==0 })
        let cap = try levelReport([UInt8](repeating:9,count:21))
        precondition(cap[8..<29].allSatisfy { $0==8 })
        let recorder = ClearRecorder()
        var passes = [Int]()
        let start = ProcessInfo.processInfo.systemUptime
        try ClearBars.run(on:recorder) { passes.append($0) }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        precondition(passes == [1,2] && recorder.checks == [0,40])
        precondition(recorder.reports.count == 80)
        for (r,h) in zip(recorder.reports, ClearBars.heights + ClearBars.heights) {
            precondition(r[0]==13 && r[7]==242 && r[8..<29].allSatisfy { $0==h })
        }
        print(String(format:"PASS · Two clear passes · 80 level reports · %.2f s offline",elapsed))
        let frames = (0..<96).map { dsp.analyse(Spectrum.test($0),rate:48000) }
        let visited = Set(frames.compactMap { $0.firstIndex(of:$0.max()!) })
        precondition(visited.count >= 15)
        for row in frames {
            let r = try levelReport(row)
            precondition(r.count==64 && r[0]==13 && r[7]==242 && Array(r[8..<29])==row.map({ min(8,$0) }) && r[29...].allSatisfy{$0==0})
        }
        for _ in 0..<8 { _ = dsp.analyse(silence,rate:48000) }
        precondition(dsp.analyse(silence,rate:48000)==Spectrum.silence)
        precondition((try? levelReport([10]+Array(Spectrum.silence.dropFirst()))) == nil)
        precondition((try? levelReport([1])) == nil)
        precondition(!Modes(light:4,display:20).ready && !Modes(light:20,display:3).ready)
        precondition(!Modes(light:3,display:20).acceptsLevels && Modes(light:20,display:3).acceptsLevels)
        print("PASS · FFT sweep visited \(visited.count) bands · silence, bounds, mode lock and USB layout")
        guard CommandLine.arguments.contains("--sweep") || CommandLine.arguments.contains("--status") else { return }
        let p = try Panel()
        let pair = try p.status()
        print("Before · \(pair.text)")
        if CommandLine.arguments.contains("--status") { return }
        guard pair.acceptsLevels else { throw DeckError("Select Music Follow first.") }
        for i in 0..<240 {
            try p.send(frames[i%frames.count])
            if i%60==0 {print("USB level frame \(i+1) of 240")}
            Thread.sleep(forTimeInterval:0.05)
        }
        try p.send(Spectrum.silence)
        print("After · \(try p.status().text)")
    }
}
