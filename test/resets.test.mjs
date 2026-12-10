// SPDX-License-Identifier: BSD-3-Clause
// Reset and machine-level entries that BASIC programs CALL directly: SCR
// RESET / INITIALISE, TXT and GRA INITIALISE / RESET, TXT INVERSE, KM WAIT
// KEY, KM RESET, the break arming, the (absent) cassette, MC JUMP RESTORE,
// MC SET MODE and MC SET INKS; and every one of them called with the
// registers a BASIC CALL leaves behind.
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls, script, FW} from './calls.mjs';
import {boot, fixture} from './lib.mjs';

test('SCR RESET and SCR INITIALISE', async () => {
    const {s, results: r} = await calls([
        ['SCR_SET_INK', {a: 0, b: 6, c: 6}],
        ['SCR_SET_BORDER', {b: 3, c: 3}],
        ['SCR_SET_FLASHING', {h: 3, l: 4}],
        ['SCR_ACCESS', {a: 1}],
        ['SCR_RESET'],
        ['SCR_GET_INK', {a: 0}],
        ['SCR_GET_INK', {a: 14}],
        ['SCR_GET_BORDER'],
        ['SCR_GET_FLASHING'],
        ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['SCR_SET_MODE', {a: 2}],
        ['TXT_OUTPUT', {a: 65}],
        ['SCR_INITIALISE'],
        ['SCR_GET_MODE'],
    ]);
    assert.deepEqual([r[5].b, r[5].c], [1, 1], 'ink 0 back to colour 1');
    assert.deepEqual([r[6].b, r[6].c], [24, 1], 'ink 14 flashes 24/1 (B, C as the original firmware gives them)');
    assert.deepEqual([r[7].b, r[7].c], [1, 1], 'border colour 1');
    assert.deepEqual([r[8].h, r[8].l], [10, 10], 'flashing periods 10, 10');
    assert.equal(s.peek(0xB159), 0, 'graphics write mode back to fill');
    assert.equal(r[14].a, 1, 'SCR INITIALISE: mode 1');
    assert.deepEqual(s.cellBits(1, 0, 0), Array(8).fill(0), 'and a clear screen');
});

test('TXT INITIALISE, TXT RESET, TXT INVERSE, GRA INITIALISE, GRA RESET', async () => {
    const {results: r} = await calls([
        ['SCR_SET_MODE', {a: 1}],
        ['TXT_SET_PEN', {a: 3}],
        ['TXT_SET_PAPER', {a: 2}],
        ['TXT_INVERSE'],
        ['TXT_GET_PEN'],
        ['TXT_GET_PAPER'],
        ['TXT_STR_SELECT', {a: 2}],
        ['TXT_WIN_ENABLE', {h: 5, d: 9, l: 5, e: 9}],
        ['TXT_OUTPUT', {a: 31}],          // a control code waiting for parameters
        ['TXT_RESET'],
        ['TXT_INITIALISE'],
        ['TXT_STR_SELECT', {a: 0}],
        ['TXT_GET_PEN'],
        ['TXT_GET_PAPER'],
        ['TXT_GET_WINDOW'],
        ['TXT_GET_M_TABLE'],
        ['GRA_SET_ORIGIN', {de: 100, hl: 100}],
        ['GRA_SET_PEN', {a: 3}],
        ['GRA_SET_PAPER', {a: 2}],
        ['GRA_WIN_WIDTH', {de: 0, hl: 100}],
        ['GRA_INITIALISE'],
        ['GRA_GET_ORIGIN'],
        ['GRA_GET_PEN'],
        ['GRA_GET_PAPER'],
        ['GRA_GET_W_WIDTH'],
        ['GRA_RESET'],
    ]);
    assert.deepEqual([r[4].a, r[5].a], [2, 3], 'TXT INVERSE swaps pen and paper');
    assert.equal(r[11].a, 0, 'TXT INITIALISE selects stream 0');
    assert.deepEqual([r[12].a, r[13].a], [1, 0], 'pen 1, paper 0');
    assert.equal(r[14].carry, 0, 'the whole screen');
    assert.equal(r[15].carry, 0, 'no user matrix table');
    assert.deepEqual([r[21].de, r[21].hl, r[22].a, r[23].a], [0, 0, 1, 0], 'GRA INITIALISE: origin, pen, paper');
    assert.deepEqual([r[24].de, r[24].hl], [0, 639], 'and the whole screen as window');
});

test('KM WAIT KEY, KM RESET, the breaks, the cassette, MC SET MODE, MC SET INKS', async () => {
    const inks = [0x0C, ...Array(16).fill(0x14)];
    const ram = Object.fromEntries(inks.map((v, i) => [0x5000 + i, v]));
    const {s, results: r} = await calls([
        ['KM_WAIT_KEY'],
        ['KM_RESET'],
        ['KM_INITIALISE'],
        ['KM_READ_KEY'],
        ['KM_ARM_BREAK'],
        ['KM_DISARM_BREAK'],
        ['CAS_INITIALISE'],
        ['CAS_NOISY', {a: 1}],
        ['CAS_START_MOTOR'],
        ['CAS_STOP_MOTOR'],
        ['SCR_SET_FLASHING', {h: 0, l: 0}],
        ['MC_SET_MODE', {a: 2}],
        ['SCR_GET_MODE'],
        ['MC_SET_INKS', {de: 0x5000}],
    ], {ram, before: m => m.M._bw_key_down(m.h, 'a'.charCodeAt(0))});
    assert.equal(r[0].a, 'a'.charCodeAt(0), 'KM WAIT KEY: the character');
    assert.equal(r[3].carry, 0, 'KM RESET: nothing waiting');
    assert.equal(s.peek(0xB17F), 0, 'break disarmed');
    assert.deepEqual([r[8].carry, r[8].a, r[9].carry, r[9].a], [1, 0, 1, 0x10], 'CAS START / STOP MOTOR: carry, the previous state (off, then on)');
    assert.equal(r[12].a, 1, 'MC SET MODE leaves the firmware\'s mode');
    assert.equal(s.peek(0xB102) & 3, 2, 'but sets the gate array mode');
    s.run(2);
    const {M, h} = s;
    assert.equal(M.HEAPU8[M._bw_fb_ptr(h) + (M._bw_screen_y(h) + 2) * M._bw_fb_width(h) + M._bw_screen_x(h) + 2], 0x0C,
        'MC SET INKS: the border in hardware colour &0C');
});

test('MC JUMP RESTORE puts back an entry that was overwritten', async () => {
    const s = await boot({upper0: await fixture('call-rom'), ram: script([['WAIT', 50], ['GRA_GET_PEN', {a: 5}],
        ['MC_JUMP_RESTORE'], ['GRA_GET_PEN', {a: 5}]]), frames: 20});
    s.M._bw_mem_write(s.h, FW.GRA_GET_PEN, 0xC9);     // RET
    for (let i = 0; i < 100 && s.peek(0x40FF) !== 0xAA; i++) s.run(1);
    assert.equal(s.peek(0x40FF), 0xAA);
    assert.deepEqual([s.peek(0x4808), s.peek(0x4818)], [5, 1], 'the broken entry, then the restored one');
});

test('every entry returns when called with the registers a BASIC CALL leaves', async () => {
    const skip = new Set(['KM_WAIT_KEY', 'KM_WAIT_CHAR', 'MC_JUMP_RESTORE', 'GRA_FILL', 'TXT_SET_M_TABLE', 'SOUND_HOLD']);
    const names = Object.keys(FW).filter(n => !skip.has(n));
    const regs = {a: 2, bc: 0x5678, de: 0x0004, hl: 0x6000};
    const {results} = await calls(names.map(n => [n, regs]));
    assert.equal(results.length, names.length);
});

test('the key buffer keeps keys pressed for one frame while the caller is busy', async () => {
    const keys = 'abA1aa?Z';
    const list = [['WAIT', 50], ...[...keys, 'x'].map(() => ['KM_READ_CHAR']), ['WAIT', 5], ['KM_FLUSH'], ['KM_READ_CHAR']];
    const s = await boot({upper0: await fixture('call-rom'), ram: script(list), frames: 20});   // booted, script waiting
    const {M, h} = s;
    for (const k of keys) {               // the ROM halts through WAIT meanwhile
        M._bw_key_down(h, k.charCodeAt(0)); s.run(1);
        M._bw_key_up(h, k.charCodeAt(0)); s.run(2);
    }
    for (let i = 0; i < 40 && s.peek(0x4800 + 8 * (keys.length + 1)) === 0; i++) s.run(1);
    // two keys while the script waits before KM FLUSH
    M._bw_key_down(h, 'q'.charCodeAt(0)); s.run(1); M._bw_key_up(h, 'q'.charCodeAt(0));
    for (let i = 0; i < 100 && s.peek(0x40FF) !== 0xAA; i++) s.run(1);
    assert.equal(s.peek(0x40FF), 0xAA);
    const r = i => ({a: s.peek(0x4800 + 8 * i), carry: s.peek(0x4801 + 8 * i) & 1});
    const got = [...keys].map((_, i) => r(i + 1));
    assert.deepEqual(got.map(x => x.carry), [...keys].map(() => 1), 'a character for every key');
    assert.equal(String.fromCharCode(...got.map(x => x.a)), keys, 'in order, with Shift');
    assert.equal(r(keys.length + 1).carry, 0, 'then the buffer is empty');
    assert.equal(r(keys.length + 4).carry, 0, 'KM FLUSH empties it');
});

test('a shifted key right after unshifted ones keeps its Shift (keys held 3 frames, Shift and key together)', async () => {
    const keys = 'PRINT "S a"B c"';
    const list = [['WAIT', 255], ...[...keys].map(() => ['KM_READ_CHAR'])];
    const s = await boot({upper0: await fixture('call-rom'), ram: script(list), frames: 20});
    const {M, h} = s;
    for (const k of keys) {                 // as the rom/cpc harness types
        M._bw_key_down(h, k.charCodeAt(0)); s.run(3);
        M._bw_key_up(h, k.charCodeAt(0)); s.run(3);
    }
    for (let i = 0; i < 300 && s.peek(0x40FF) !== 0xAA; i++) s.run(1);
    assert.equal(s.peek(0x40FF), 0xAA);
    const got = [...keys].map((_, i) => s.peek(0x4800 + 8 * (i + 1)));
    assert.equal(String.fromCharCode(...got), keys);
});
