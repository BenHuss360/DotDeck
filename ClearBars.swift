// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation

protocol ClearOutput {
    func status() throws -> Modes
    func send(_ levels: [UInt8]) throws
}
extension Panel: ClearOutput {}

// Stock V103 addresses the nine rows as 0...8. A zero-only stream
// can leave stale colours above the firmware's tracked bar heights.
enum ClearBars {
    static let passes = 2
    static let heights: [UInt8] = Array(1...8) + Array(repeating:8,count:10)
        + Array((1...7).reversed()) + Array(repeating:0,count:15)
    static func run(on device: ClearOutput, onPass: (Int) -> Void) throws {
        for pass in 1...passes {
            // Let the panel finish fading the first pass before the next rise.
            if pass > 1 { Thread.sleep(forTimeInterval:1) }
            guard try device.status().ready else {
                throw DeckError("Clear requires Music Follow on both keys and display. No setting changed.")
            }
            onPass(pass)
            for height in heights {
                try device.send(Array(repeating:height,count:21))
                Thread.sleep(forTimeInterval:0.05)
            }
        }
    }
}
