// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Accelerate

struct Spectrum {
    static let count = 2048
    static let silence = [UInt8](repeating: 0, count: 21)
    private var filtered = [Float](repeating: 0, count: 21)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: count, isHalfWindow: false)
    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
    mutating func analyse(_ samples: [Float], rate: Double, gain: Double = 0) -> [UInt8] {
        guard samples.count == Self.count, rate >= 32000, rate <= 192000, gain.isFinite else { return Self.silence }
        let input = vDSP.multiply(window,samples)
        let n = Self.count/2
        var re = [Float](repeating:0,count:n), im = re
        var energy = re
        re.withUnsafeMutableBufferPointer { real in
            im.withUnsafeMutableBufferPointer { imag in
                var z = DSPSplitComplex(realp:real.baseAddress!,imagp:imag.baseAddress!)
                input.withUnsafeBytes { p in
                    vDSP_ctoz(p.bindMemory(to:DSPComplex.self).baseAddress!,2,&z,1,vDSP_Length(n))
                }
                fft.forward(input:z, output:&z)
                vDSP_zvmags(&z,1,&energy,1,vDSP_Length(n))
            }
        }
        var lo = max(1,Int(45*Double(Self.count)/rate))
        return (0..<21).map { i in
            let f = 45.0 * pow(16000.0/45, Double(i+1)/21)
            let hi = min(n,max(lo+1,Int((f*Double(Self.count)/rate).rounded())))
            let peak = energy[lo..<hi].max() ?? 0
            lo = hi
            let db = 10*log10(max(1e-12,Double(peak)/Double(n*n))) + gain
            let value = peak.isFinite ? Float(min(9,max(0,(db+65)*9/58))) : 0
            filtered[i] = max(value,filtered[i]-1.4)
            return UInt8(filtered[i].rounded())
        }
    }
    // PCM generated in memory only. Never sent to speakers.
    static func test(_ t: Int) -> [Float] {
        let j = t % 96
        let x = Double(min(j,96-j))/48
        let a = 2*Double.pi*(90*pow(115,x))/48000
        let b = 2*Double.pi*(10500*pow(0.011,x))/48000
        return (0..<count).map { i in
            let phase = Double(i)
            return Float(0.35*sin(phase*a)+0.17*sin(phase*b))
        }
    }
}
