// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct DeckStrip: View {
    @ObservedObject var music: Music
    @State private var meters = DeckMeters()
    private let clock = Timer.publish(every:0.04,on:.main,in:.common).autoconnect()

    private func meter(_ name: String, level: Int, beat: Bool, tint: Color) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(name).font(.caption.bold())
                Spacer()
                Circle().fill(beat ? tint : .white.opacity(0.12)).frame(width:10,height:10)
                Text("BEAT").font(.caption2.monospaced()).foregroundStyle(beat ? tint : .secondary)
            }
            ProgressView(value:Double(level),total:127).tint(tint)
                .accessibilityLabel("\(name) level")
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Mixxx").font(.headline)
                Text(music.bridge == nil ? "MIDI unavailable" :
                     meters.connected ? (music.sendingMixxx ? "Sending levels" : "Mac preview") :
                     "Choose DotDeck in Mixxx → Preferences → Controllers")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if !music.running {
                    Button("Send to keyboard") { music.start(demo:false,mixxx:true) }
                        .disabled(!meters.connected || music.pending || !music.linked)
                        .help("Uses the current Music Follow mode. Key lighting will follow the meters too.")
                }
            }
            HStack(spacing:28) {
                meter("DECK 1",level:meters.a,beat:meters.beatA,tint:.mint)
                meter("DECK 2",level:meters.b,beat:meters.beatB,tint:.orange)
            }
        }.padding(14).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:12))
        .onReceive(clock) { _ in meters = music.bridge?.input.snapshot() ?? DeckMeters() }
    }
}
