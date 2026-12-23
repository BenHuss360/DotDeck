// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import Foundation
import IOKit.hid

struct DeckError: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

struct Modes: Equatable {
    let light, display: UInt8
    var ready: Bool { light == 20 && display == 20 }
    var acceptsLevels: Bool { ready || (light == 20 && display == 3) }
    var text: String { "Lighting \(light) · Display \(display)" }
}

func levelReport(_ levels: [UInt8]) throws -> [UInt8] {
    guard levels.count == 21, levels.allSatisfy({ $0 <= 9 }) else { throw DeckError("Invalid band data") }
    var report = [UInt8](repeating: 0, count: 64)
    report[0] = 13
    report[7] = 242
    // The stock panel counts from row 0. Level 8 already reaches the top.
    report.replaceSubrange(8..<29, with: levels.map { min(8,$0) })
    return report
}

// All HID operations run on one serial queue. Never seize keyboard input.
final class Panel {
    private let manager: IOHIDManager
    let device: IOHIDDevice
    private var opened = false
    private var lastCheck = -Double.infinity
    private var ready = false
    private(set) var displayActive = false
    init() throws {
        let m = IOHIDManagerCreate(nil, 0)
        manager = m
        IOHIDManagerSetDeviceMatching(m, ["VendorID": 0x3151, "ProductID": 0x4015,
            "Transport": "USB", "PrimaryUsagePage": 65535, "PrimaryUsage": 2] as CFDictionary)
        let all = IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice> ?? []
        guard all.count == 1, let d = all.first,
              IOHIDDeviceGetProperty(d,"Product" as CFString) as? String == "EPOMAKER DynaTab 75X",
              IOHIDDeviceGetProperty(d,"MaxFeatureReportSize" as CFString) as? Int == 64 else {
            throw DeckError("Connect one DynaTab 75X in wired mode.")
        }
        device = d
        let result = IOHIDDeviceOpen(d, 0)
        guard result == 0 else { throw DeckError("USB access failed (\(result)).") }
        opened = true
        guard try read(.board).prefix(2).elementsEqual([0xbb,6]),
              try read(.keyboard).prefix(2).elementsEqual([2,1]),
              try read(.panel).prefix(2).elementsEqual([3,1]) else {
            throw DeckError("Expected UK 1723 with V102 and V103. Stream locked.")
        }
    }
    deinit { if opened { IOHIDDeviceClose(device,0) } }
    private enum Query: UInt8 { case board = 143, keyboard = 128, panel = 173, lighting = 135, display = 171 }
    private func read(_ q: Query) throws -> [UInt8] {
        var packet = [UInt8](repeating:0,count:64)
        packet[0] = q.rawValue
        packet[7] = ~q.rawValue
        guard IOHIDDeviceSetReport(device,kIOHIDReportTypeFeature,0,packet,64) == 0 else {
            throw DeckError("USB query failed. Check the cable.")
        }
        Thread.sleep(forTimeInterval: 0.045)
        var reply = [UInt8](repeating:0,count:64)
        var n = 64
        guard IOHIDDeviceGetReport(device,kIOHIDReportTypeFeature,0,&reply,&n) == 0,
              n >= 5, reply[0] == q.rawValue else { throw DeckError("No matching keyboard reply. Stream stopped.") }
        return Array(reply[1..<n])
    }
    func status() throws -> Modes {
        ready = false
        let pair = try Modes(light: read(.lighting)[0], display: read(.display)[0])
        lastCheck = ProcessInfo.processInfo.systemUptime
        displayActive = pair.ready
        ready = pair.acceptsLevels
        return pair
    }
    func send(_ levels: [UInt8]) throws {
        if ProcessInfo.processInfo.systemUptime - lastCheck > 3 { _ = try status() }
        guard ready else { throw DeckError("Music Follow is off. Settings left unchanged.") }
        let packet = try levelReport(levels)
        guard IOHIDDeviceSetReport(device,kIOHIDReportTypeFeature,0,packet,64) == 0 else {
            ready = false
            throw DeckError("USB transfer stopped. Reconnect the cable and try again.")
        }
    }
}
