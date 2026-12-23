// Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const states = [{ play:1, vu_meter:0.5, beat_active:1 }, { play:0, vu_meter:0.9, beat_active:2 }];
const out = [];
let timer;
const ctx = {
    engine: {
        getValue: (group, key) => states[["[Channel1]", "[Channel2]"].indexOf(group)][key],
        beginTimer: (period, fn) => { assert.equal(period,40); timer=fn; return 8; },
        stopTimer: id => { assert.equal(id,8); timer=null; }
    },
    midi: { sendShortMsg: (...args) => out.push(args) }
};
vm.runInNewContext(fs.readFileSync(__dirname+"/../mixxx/DotDeck.js","utf8"),ctx);
ctx.DotDeck.init();
timer();
assert.deepEqual(out.splice(0),[[191,20,64],[191,21,127],[191,22,114],[191,23,0]]);
states[0].vu_meter=-1;
states[0].beat_active=0;
states[1].play=1;
states[1].vu_meter=1.1;
timer();
assert.deepEqual(out.splice(0),[[191,20,0],[191,21,0],[191,22,127],[191,23,127]]);
ctx.DotDeck.shutdown();
assert.equal(timer,null);
assert.deepEqual(out, [20,21,22,23].map(cc => [191,cc,0]));
console.log("PASS · Mixxx output, reverse beat, pause, clipping and shutdown");
