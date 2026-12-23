// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
import IOKit.hid

// This is a normal, persistent lighting selection. Only invoked from the
// explicit confirmation button. Never invoked from a timer or on reconnect.
enum DisplaySelection {
    static func request(on panel: Panel) throws {
        let expected = Modes(light:20,display:3)
        guard try panel.status() == expected, try panel.status() == expected else {
            throw DeckError("The mode changed. No setting sent.")
        }
        let h: [UInt8] = [7,20,4,2,0,62,193,154]
        let packet = h + [~h.reduce(UInt8(0), &+)] + [UInt8](repeating:0,count:55)
        guard IOHIDDeviceSetReport(panel.device,kIOHIDReportTypeFeature,0,packet,64) == 0 else {
            throw DeckError("Selection failed. No automatic retry.")
        }
        Thread.sleep(forTimeInterval:0.45)
        guard try panel.status().ready else { throw DeckError("Display selection unconfirmed. No automatic retry.") }
    }
}
