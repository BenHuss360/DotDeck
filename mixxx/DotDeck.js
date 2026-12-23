// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
// Output only. Bind this mapping only to the DotDeck MIDI port.
var DotDeck = { timer: null };

DotDeck.update = function () {
    for (var deck = 0; deck < 2; deck++) {
        var group = "[Channel" + (deck + 1) + "]";
        var level = Number(engine.getValue(group, "vu_meter")) || 0;
        var beat = engine.getValue(group, "play") && engine.getValue(group, "beat_active") > 0;
        midi.sendShortMsg(0xBF, 20 + 2 * deck, Math.round(127 * Math.max(0, Math.min(1, level))));
        midi.sendShortMsg(0xBF, 21 + 2 * deck, beat ? 127 : 0);
    }
};

DotDeck.init = function () {
    if (DotDeck.timer !== null) engine.stopTimer(DotDeck.timer);
    DotDeck.timer = engine.beginTimer(40, DotDeck.update);
};

DotDeck.shutdown = function () {
    if (DotDeck.timer !== null) engine.stopTimer(DotDeck.timer);
    DotDeck.timer = null;
    for (var i = 20; i <= 23; i++) midi.sendShortMsg(0xBF, i, 0);
};
