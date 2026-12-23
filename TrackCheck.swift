// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
@main struct TrackCheck {
    static func main() {
        do {
            let target = CommandLine.arguments.contains("--keys") ? try Panel() : nil
            if let p = target {
                let pair = try p.status()
                print("Before",pair.text)
                guard pair.acceptsLevels else { throw DeckError("Music Follow required") }
            }
            let t = try Track(URL(fileURLWithPath:"/System/Library/Sounds/Frog.aiff"))
            try t.start(volume:0.12)
            var fft = Spectrum()
            var count = 0
            for _ in 0..<65 {
                if let pcm = t.signal.take() {
                    let bands = fft.analyse(pcm,rate:t.rate)
                    if bands.contains(where:{$0>0}) {
                        try target?.send(bands)
                        count += 1
                    }
                }
                if t.finished {break}
                Thread.sleep(forTimeInterval:0.05)
            }
            try target?.send(Spectrum.silence)
            if let p = target { print("After",try p.status().text) }
            print("Nonzero FFT samples",count,"finished",t.finished)
            if count==0 || !t.finished {exit(1)}
        } catch {print(error.localizedDescription);exit(1)}
    }
}
