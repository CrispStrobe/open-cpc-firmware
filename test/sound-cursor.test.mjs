// SPDX-License-Identifier: BSD-3-Clause
// The sound queue with envelopes and noise (every sound chip register write
// logged through a breakpoint on the firmware's psg_write), the cursor blob
// and ESC through KM READ CHAR.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {boot, fixture, glyph, root} from './lib.mjs';

const listing = await readFile(new URL('build/firmware.lst', root), 'utf8');
const symbol = name => {
    const m = listing.match(new RegExp(`^\\s+([0-9A-F]{8})\\s+\\d+\\s+${name}::`, 'm'));
    assert.ok(m, `${name} in the listing`);
    return parseInt(m[1], 16);
};

test('sound queue: envelopes, noise, hold, a full queue, flush', async () => {
    const s = await boot({upper0: await fixture('queue-rom'), frames: 0});
    const {M, h} = s;
    M._bw_set_breakpoint(h, symbol('psg_write'));
    const log = [];      // [time in 1/100 s, register, value]
    let us = 0;
    while (s.peek(0x400F) !== 1 && us < 5e6) {
        M._bw_exec(h, 100);
        us += 100;
        if (M._bw_stopped(h)) log.push([Math.round(us / 1e4), M._bw_cpu_reg(h, 3) & 0xFF, M._bw_cpu_reg(h, 2) >> 8]);
    }
    assert.equal(s.peek(0x400F), 1, 'fixture finished');
    assert.deepEqual([0x4000, 0x4001, 0x4002, 0x4003, 0x4004].map(s.peek), [1, 1, 1, 1, 0], 'four queued, the fifth refused');
    assert.equal(s.peek(0x4005), 0x40, 'SOUND CHECK: no free place, head held, nothing playing');
    assert.deepEqual([s.peek(0x4007), s.peek(0x4008)], [1, 1], 'envelopes accepted');
    const env = s.peek(0x400A) | s.peek(0x400B) << 8;
    assert.deepEqual([0, 1, 2, 3].map(i => s.peek(env + i)), [1, 3, 0xFB, 2], 'SOUND A ADDRESS: the copied envelope');

    const writes = reg => log.filter(([, r]) => r === reg);
    const period = (ch, from = 0) => {        // tone period writes (low, high pairs) of a channel
        const out = [];
        for (let i = 0; i < log.length - 1; i++) {
            if (log[i][1] === 2 * ch && log[i + 1][1] === 2 * ch + 1 && log[i][0] >= from) out.push([log[i][0], log[i][2] | log[i + 1][2] << 8]);
        }
        return out;
    };
    const boot0 = log.findIndex(([, r, v]) => r === 7 && v === 0x3F);
    assert.ok(boot0 >= 0, 'mixer: everything off at start');
    // channel A, in order: 100 (held, then released), 150, 200 -> 250 -> 300, then 0 (noise only)
    const pa = period(0).map(([, p]) => p);
    assert.deepEqual(pa.filter((p, i) => p !== pa[i - 1]), [100, 150, 200, 250, 300, 0], 'channel A tone periods');
    const vols = writes(8).map(([, , v]) => v);
    // 15 for the held tone, 0 at its end; envelope 1 from 15: 10, 5, 0, then
    // the end; 12 for the toned sound, 0; 9 for the noise, 0
    assert.deepEqual(vols.filter((v, i) => v !== vols[i - 1]), [0, 15, 0, 10, 5, 0, 12, 0, 9, 0], 'channel A volumes');
    // timing: released after the 0.1 s pause, the held tone lasts 0.1 s
    const t15 = writes(8).find(([, , v]) => v === 15)[0];
    assert.ok(t15 >= 10, `the held sound waited for SOUND RELEASE (${t15})`);
    const t10 = writes(8).find(([, , v]) => v === 10)[0];
    assert.ok(Math.abs(t10 - t15 - 10) <= 1, `held tone: 0.1 s (${t10 - t15})`);
    const t250 = period(0).find(([, p]) => p === 250)[0], t300 = period(0).find(([, p]) => p === 300)[0];
    assert.ok(Math.abs(t300 - t250 - 3) <= 1, `tone envelope step every 0.03 s (${t300 - t250})`);
    // noise: register 6 = 20; the mixer enables noise and disables tone on A
    assert.ok(writes(6).some(([, , v]) => v === 20), 'noise period 20');
    const i20 = log.findIndex(([, r, v]) => r === 6 && v === 20);
    const mix = log.slice(i20).find(([, r]) => r === 7)[2];
    assert.equal(mix & 0x09, 0x01, 'noise on A, tone off on A');
    // B and C together, then a flush on C
    assert.ok(period(1).some(([, p]) => p === 300) && period(2).some(([, p]) => p === 300), 'B and C both play 300');
    assert.ok(period(2).some(([, p]) => p === 400), 'the flushing sound plays at once on C');
    assert.equal(s.peek(0x400C) & 0x87, 0x84, 'B still playing, queue empty');
    assert.equal(s.peek(0x400D) & 0x87, 0x84, 'C playing the flushing sound, queue empty');
});

test('the cursor blob follows the text cursor and goes away cleanly', async () => {
    const s = await boot({upper0: await fixture('cursor-rom'), frames: 10});
    const pens = (c, r) => s.cellPens(1, c, r);
    const solid = Array.from({length: 8}, () => Array(8).fill(1));
    assert.deepEqual(s.cellBits(1, 0, 0), glyph('A'));
    assert.deepEqual(pens(1, 0), solid, 'TXT CUR ON: the blob on the cell after A');
    s.M._bw_mem_write(s.h, 0x4001, 1);
    s.run(5);
    assert.deepEqual(s.cellBits(1, 1, 0), glyph('C'), 'C printed where the blob was');
    assert.deepEqual(pens(2, 0), solid, 'the blob moved on');
    s.M._bw_mem_write(s.h, 0x4002, 1);
    s.run(5);
    assert.deepEqual(s.cellBits(1, 2, 0), glyph('D'), 'D after TXT CUR OFF');
    assert.deepEqual(s.cellBits(1, 3, 0), glyph(' '), 'no blob');
});

test('KM READ CHAR returns &FC for ESC', async () => {
    const s = await boot({upper0: await fixture('cursor-rom'), frames: 10});
    s.M._bw_key_down(s.h, 0x03); // chips: ESC is key code 3
    s.run(5);
    s.M._bw_key_up(s.h, 0x03);
    s.run(5);
    assert.equal(s.peek(0x4000), 0xFC);
});
