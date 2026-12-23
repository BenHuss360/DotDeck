// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers

// Confine the USB handle, audio tap and FFT state to the worker queue.
final class Music: ObservableObject {
    let bridge = try? MixxxBridge()
    @Published var sendingMixxx = false
    private var useMixxx = false
    @Published var bars = Spectrum.silence
    @Published var status = "Checking wired connection…"
    @Published var gain = 0.0
    @Published var running = false
    @Published var linked = false
    @Published var pending = false
    @Published var displayActive = false
    @Published var frames = 0
    private let worker = DispatchQueue(label:"local.dotdeck.music",qos:.userInitiated)
    private var panel: Panel?
    private var audio: MacOutput?
    private var song: Track?
    private var held = Spectrum.silence
    private var timer: DispatchSourceTimer?
    private var fft = Spectrum()
    private var index = 0, empty = 0
    private var boost = 0.0

    private var signalled = false
    private var lastDisplay: Bool?
    private func note(_ text: String) {
        if CommandLine.arguments.contains("--listen") {
            let data = Data((text + "\n").utf8)
            FileHandle.standardOutput.write(data)
            if let folder = ProcessInfo.processInfo.environment["DOTDECK_DIAGNOSTICS"], folder == "1" {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("dotdeck-music-status.txt")
                let summary = "Signal detected: \(signalled)\nDisplay selected: \(lastDisplay == true)\n" + text + "\n"
                try? Data(summary.utf8).write(to:url,options:.atomic)
            }
        }
    }
    func clearPixels() {
        guard linked, displayActive, !pending else { return }
        pending = true
        status = "Checking display…"
        worker.async {
            do {
                let device = try self.panel ?? Panel()
                try ClearBars.run(on:device) { pass in
                    DispatchQueue.main.async {
                        self.status = "Clearing pixels · Pass \(pass) of \(ClearBars.passes)"
                    }
                }
                self.held = Spectrum.silence
                self.fft = Spectrum()
                DispatchQueue.main.async {
                    self.pending = false
                    self.bars = Spectrum.silence
                    self.status = "Both passes sent · Check the display"
                }
            } catch { self.failed(error) }
        }
    }
    func enableDisplay() {
        guard running && !displayActive && !pending else { return }
        pending = true
        worker.async {
            guard let device = self.panel else { self.failed(DeckError("Stream stopped.")); return }
            do {
                try DisplaySelection.request(on:device)
                DispatchQueue.main.async { self.pending = false; self.displayActive = true }
            } catch { self.failed(error) }
        }
    }
    func changeGain(_ value: Double) { worker.async { self.boost = value } }
    func refresh() {
        guard !running && !pending else { return }
        pending = true
        worker.async {
            do {
                let mode = try Panel().status()
                DispatchQueue.main.async {
                    self.linked = mode.acceptsLevels
                    self.displayActive = mode.ready
                    self.status = mode.acceptsLevels ? "Music Follow · \(mode.text)" : "\(mode.text) · Music Follow required"
                    self.pending = false
                }
            } catch { self.failed(error) }
        }
    }
    func chooseSong() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let url = p.url { start(demo:false,url:url) }
    }
    func start(demo: Bool, url: URL? = nil, mixxx: Bool = false) {
        guard !running && !pending else { return }
        pending = true
        status = demo || mixxx || url != nil ? "Checking USB…" : "Waiting for Mac audio access…"
        worker.async {
            do {
                let device = try Panel()
                let m = try device.status()
                guard m.acceptsLevels else { throw DeckError("\(m.text) · Music Follow required. No settings changed.") }
                self.held = Spectrum.silence
                self.useMixxx = mixxx
                if mixxx {
                    guard self.bridge?.input.snapshot().connected == true else {
                        throw DeckError("Waiting for Mixxx input.")
                    }
                } else if let url {
                    let song = try Track(url)
                    try song.start()
                    self.song = song
                } else if !demo {
                    let tap = MacOutput()
                    try tap.start()
                    self.audio = tap
                    self.note("Mac output tap started")
                }
                self.panel = device
                self.index = 0
                self.signalled = false
                self.lastDisplay = nil
                self.empty = 0
                self.fft = Spectrum()
                let clock = DispatchSource.makeTimerSource(queue:self.worker)
                clock.schedule(deadline:.now(),repeating:.milliseconds(50),leeway:.milliseconds(4))
                clock.setEventHandler { [weak self] in self?.tick() }
                self.timer = clock
                DispatchQueue.main.async {
                    self.frames = 0
                    self.displayActive = m.ready
                    self.sendingMixxx = mixxx
                    self.running = true
                    self.pending = false
                    self.linked = true
                }
                clock.resume()
            } catch { self.failed(error) }
        }
    }
    private func tick() {
        guard let device = panel else { return }
        var levels: [UInt8]
        var label: String
        if useMixxx {
            let decks = bridge?.input.snapshot() ?? DeckMeters()
            levels = decks.bars
            label = decks.connected ? "Mixxx · Beats and levels" : "Mixxx disconnected · Levels cleared"
        } else if let song {
            if song.finished {
                close(clear:true)
                DispatchQueue.main.async {
                    self.sendingMixxx = false
                    self.running = false
                    self.pending = false
                    self.bars = Spectrum.silence
                    self.status = "Playback finished"
                }
                return
            }
            if let pcm = song.signal.take() {
                empty = 0
                held = fft.analyse(pcm,rate:song.rate,gain:boost)
            } else {
                empty += 1
                if empty >= 6 { held = Spectrum.silence }
            }
            levels = held
            label = "Local track · Playing"
        } else if let tap = audio {
            if let pcm = tap.signal.take() {
                levels = fft.analyse(pcm,rate:tap.rate,gain:boost)
                if empty > 120 || index == 0 { note("Receiving audio buffers") }
                empty = 0
            } else {
                levels = Spectrum.silence
                empty += 1
            }
            label = levels.contains(where:{$0>0}) ? "Mac audio · Streaming" : "Listening · Play audio on your Mac"
            if empty == 120 { note("No audio callbacks") }
            if empty > 120 { label = "No signal · Check Mac audio permission and play music" }
            if empty > 500 { failed(DeckError("No Mac audio received. Check permission or open a track.")); return }
        } else {
            let sweep = fft.analyse(Spectrum.test(index),rate:48000)
            levels = (index/100)%2 == 0 ? (0..<21).map { UInt8(($0 + self.index/3)%9) } : sweep
            label = "Silent test · Moving bars"
        }
        do { try device.send(levels) } catch { failed(error); return }
        let active = device.displayActive
        if lastDisplay != active {
            note(active ? "Streaming to keys and display" : "Streaming to keys only")
            lastDisplay = active
        }
        if audio != nil && levels.contains(where: { $0 > 0 }) && !signalled {
            signalled = true
            note("Nonzero Mac audio detected and sent")
        }
        index += 1
        if index == 40 || index % 600 == 0 { note("Frames delivered: \(index)") }
        let n = index, message = label, values = levels
        DispatchQueue.main.async {
            self.displayActive = active
            self.bars = values
            self.frames = n
            self.status = message
        }
    }
    private func close(clear: Bool) {
        timer?.cancel()
        timer = nil
        useMixxx = false
        song = nil
        audio = nil
        if clear, let device = panel {
            // Give the stock renderer several opportunities to release peak holds.
            for _ in 0..<8 {
                do { try device.send(Spectrum.silence) } catch { break }
                Thread.sleep(forTimeInterval:0.05)
            }
        }
        panel = nil
    }
    private func failed(_ error: Error) {
        note(error.localizedDescription)
        close(clear:false)
        DispatchQueue.main.async {
            self.bars = Spectrum.silence
            self.sendingMixxx = false
            self.running = false
            self.linked = false
            self.pending = false
            self.status = error.localizedDescription
        }
    }
    func stop() {
        pending = true
        worker.async {
            self.close(clear:true)
            DispatchQueue.main.async {
                self.sendingMixxx = false
                self.running = false
                self.pending = false
                self.bars = Spectrum.silence
                self.status = "Stopped · Music Follow may stay dark without audio"
            }
        }
    }
    func shutdown() { worker.async { self.close(clear:true) } }
}

struct MusicView: View {
    @ObservedObject var music: Music
    @State private var confirm = false
    @State private var appeared = false
    private let mint = Color(red:0.42,green:0.95,blue:0.75)
    private let base = Color(red:0.055,green:0.08,blue:0.11)
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack {
                Label("DotDeck",systemImage:"waveform").font(.title2.bold()).foregroundStyle(mint)
                Text("Music Follow").font(.title2)
                Spacer()
                Text("DYNATAB 75X   /   UK").font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
            }
            VStack(spacing:10) {
                Canvas { ctx,size in
                    let dx = size.width/21, dy = size.height/9
                    for x in 0..<21 {
                        for y in 0..<9 {
                            let bright = y<Int(music.bars[x])
                            let ink = bright ? Color(hue:0.46-Double(y)*0.043,saturation:0.7,brightness:1) : Color.white.opacity(0.075)
                            let rect = CGRect(x:Double(x)*dx+2,y:Double(8-y)*dy+2,width:dx-4,height:dy-4)
                            ctx.fill(Path(roundedRect:rect,cornerRadius:3),with:.color(ink))
                        }
                    }
                }.frame(height:126).accessibilityLabel("21 frequency levels")
                HStack {
                    Text(music.sendingMixxx ? "DECK 1" : "BASS")
                    Spacer()
                    Text("21 BANDS")
                    Spacer()
                    Text(music.sendingMixxx ? "DECK 2" : "TREBLE")
                }.font(.system(.caption2,design:.monospaced)).foregroundStyle(.secondary)
            }.padding(16).background(.black.opacity(0.42),in:RoundedRectangle(cornerRadius:15))
            DeckStrip(music:music)
            HStack {
                Circle().fill(music.linked ? mint : .orange).frame(width:8,height:8)
                Text(music.status).lineLimit(2)
                Spacer()
                if music.pending { ProgressView().controlSize(.small) }
                else if music.running { Text("\(music.frames) sent").monospacedDigit().foregroundStyle(.secondary) }
                else { Button("Check USB") { music.refresh() } }
            }.frame(height:30)
            HStack(spacing:14) {
                if music.running {
                    Button("Stop",systemImage:"stop.fill") { music.stop() }.keyboardShortcut(.escape, modifiers: [])
                } else {
                    Button("Start Mac audio",systemImage:"play.fill") { music.start(demo:false) }
                        .buttonStyle(.borderedProminent).disabled(!music.linked)
                    Button("Open track…") { music.chooseSong() }.disabled(!music.linked)
                    Button("Test bars") { music.start(demo:true) }.disabled(!music.linked)
                }
                Spacer()
                Text("Gain")
                Slider(value:$music.gain,in:-12...24,step:1).disabled(music.sendingMixxx).frame(width:128).accessibilityLabel("Audio gain")
                    .onChange(of:music.gain) { _,v in music.changeGain(v) }
                Text(String(format:"%+.0f dB",music.gain)).monospacedDigit().frame(width:53)
            }.controlSize(.large).disabled(music.pending)
            HStack {
                Label(music.linked ? (music.displayActive ? "Keys + display" : "Keys only") : "USB unavailable",
                      systemImage:"keyboard").fontWeight(.medium)
                Spacer()
                if music.linked && music.displayActive {
                    Text("Two passes · About 5 s").foregroundStyle(.secondary)
                    Button("Clear pixels") { music.clearPixels() }
                        .disabled(music.pending)
                        .help("Raise all bars and fade to black twice. Playback continues. No settings save.")
                } else if music.linked {
                    if music.running {
                        Button("Enable display…") { confirm = true }.disabled(music.pending)
                            .alert("Save Music Follow to the keyboard?", isPresented:$confirm) {
                                Button("Cancel",role:.cancel) {}
                                Button("Save once") { music.enableDisplay() }
                            } message: {
                                Text("This sends one normal lighting selection. It can rewrite flash settings. Firmware stays unchanged. If the display times out, DotDeck will never save again automatically.")
                            }
                    } else {
                        Text("Start playback to enable the display.").foregroundStyle(.secondary)
                    }
                }
            }.frame(height:26)
            Text("Mixxx preview leaves your lighting alone. Sending to the wired keyboard also animates the keys. Mac audio analyses all system output. Audio stays in memory.")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
        }.padding(26).frame(width:748).background(base).preferredColorScheme(.dark).tint(mint)
        .onAppear {
            if !appeared && CommandLine.arguments.contains("--listen") {
                appeared = true
                music.start(demo:false)
            } else { music.refresh() }
        }
        .onDisappear { music.stop() }
    }
}

@main struct MusicApp: App {
    @StateObject private var music = Music()
    var body: some Scene {
        Window("DotDeck Music", id:"music") {
            MusicView(music:music)
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in music.shutdown() }
        }.windowResizability(.contentSize)
    }
}
