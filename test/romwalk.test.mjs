// SPDX-License-Identifier: BSD-3-Clause
// Background ROMs (KL ROM WALK, KL INIT BACK, KL FIND COMMAND over their
// command tables), the cassette motor bit, and the drawn characters 128-159.
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls} from './calls.mjs';

// a background ROM: type 1, mark 2, version 3; command table at &C004 with
// the names "HELLO" and "BYE"; its initialisation entry takes 16 bytes from
// the top of the memory pool (HL - 16) and returns carry true
function backgroundRom () {
    const r = new Uint8Array(0x4000);
    const name = t => [...t].map((c, i, a) => c.charCodeAt(0) | (i === a.length - 1 ? 0x80 : 0));
    r.set([1, 2, 3, 0, 0x20, 0xC0]);                     // header, name table at &C020
    r.set([0xC3, 0x40, 0xC0, 0xC3, 0x50, 0xC0, 0xC3, 0x60, 0xC0], 6);   // init, HELLO, BYE
    r.set([...name('INIT'), ...name('HELLO'), ...name('BYE'), 0], 0x20);
    r.set([0x01, 0xF0, 0xFF, 0x09, 0x37, 0xC9], 0x40);   // ld bc,-16 / add hl,bc / scf / ret
    return r;
}
const NAME = 0x5F00;
const nameRam = (t, a = NAME) => Object.fromEntries([...t].map((c, i, s) =>
    [a + i, c.charCodeAt(0) | (i === s.length - 1 ? 0x80 : 0)]));

test('KL ROM WALK starts a background ROM, which takes memory; KL FIND COMMAND finds its commands', async () => {
    const rom = backgroundRom();
    const {results: r} = await calls([
        [0xBCCB, {de: 0x0040, hl: 0xABFF}],                // KL ROM WALK
        [0xBCD4, {hl: NAME}],                              // HELLO
        [0xBCD4, {hl: NAME + 0x10}],                       // BYE
        [0xBCD4, {hl: NAME + 0x20}],                       // HELL: none
        [0xBCCE, {c: 6, de: 0x0040, hl: 0xABFF}],          // KL INIT BACK of an empty slot
    ], {ram: {...nameRam('HELLO'), ...nameRam('BYE', NAME + 0x10), ...nameRam('HELL', NAME + 0x20)},
        before: s => {
            const p = s.M._malloc(rom.length);
            s.M.HEAPU8.set(rom, p);
            assert.equal(s.M._bw_cpc_set_upper_rom(s.h, 5, p, rom.length), 1);
        }});
    assert.deepEqual([r[0].de, r[0].hl], [0x0040, 0xABEF], 'its initialisation took 16 bytes');
    assert.deepEqual([r[1].carry, r[1].c, r[1].hl], [1, 5, 0xC009], 'HELLO: ROM 5, its jumpblock entry');
    assert.deepEqual([r[2].carry, r[2].c, r[2].hl], [1, 5, 0xC00C], 'BYE');
    assert.equal(r[3].carry, 0, 'HELL is not a command');
    assert.deepEqual([r[4].de, r[4].hl], [0x0040, 0xABFF], 'no background ROM in slot 6');
});

test('the cassette motor: PPI port C bit 4, kept across keyboard scans', async () => {
    const {s, results: r} = await calls([
        [0xBC6E], ['WAIT', 5], [0xBC6E], [0xBC71], [0xBC74, {a: 0x10}], ['WAIT', 2],
    ]);
    assert.deepEqual([r[0].carry, r[0].a, r[2].a, r[3].a], [1, 0, 0x10, 0x10], 'previous states: off, on, on');
    assert.equal(r[4].a, 0, 'CAS RESTORE MOTOR: it was off');
    // sampled through two frames: whenever the PPI is idle (port A output,
    // control &82) port C has the motor bit, also after the keyboard scans
    const dp = s.M._malloc(64);
    const idle = [];
    for (let i = 0; i < 80; i++) {
        s.M._bw_exec(s.h, 500);
        s.M._bw_dev_state(s.h, dp, 64);
        if (s.M.HEAPU8[dp + 44] === 0x82) idle.push(s.M.HEAPU8[dp + 43] & 0x10);
    }
    assert.ok(idle.length > 10, 'idle samples');
    assert.ok(idle.every(b => b === 0x10), `motor bit in every idle sample (${idle.join()})`);
});

test('characters 128-159 are drawn: blocks and lines', async () => {
    const {s, results: r} = await calls([[0xBBA5, {a: 129}], [0xBBA5, {a: 159}], [0xBBA5, {a: 65}]]);
    const m = a => Array.from({length: 8}, (_, i) => s.peek(a + i));
    // TXT GET MATRIX of 159 overwrote the drawn buffer: check it, then 129's rule
    assert.deepEqual(m(r[1].hl), [0x18, 0x18, 0x18, 0xFF, 0xFF, 0x18, 0x18, 0x18], '159: a cross');
    assert.equal(r[0].hl, r[1].hl, 'both drawn into the same buffer');
    assert.equal(r[2].carry, 0, 'A from the font');
});

test('GRA SET LINE MASK draws dashed lines; GRA SET FIRST leaves out the first point', async () => {
    const {s} = await calls([
        ['SCR_SET_MODE', {a: 1}],
        [0xBD4C, {a: 0xF0}],                                        // GRA SET LINE MASK
        ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 0}], ['GRA_LINE_ABSOLUTE', {de: 30, hl: 0}],
        [0xBD4C, {a: 0xFF}], [0xBD49, {a: 0}],                      // solid; no first point
        ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 20}], ['GRA_LINE_ABSOLUTE', {de: 30, hl: 20}],
        [0xBD49, {a: 1}],
    ]);
    const row = y => Array.from({length: 16}, (_, x) => s.pixel(1, x, y)).join('');
    assert.equal(row(0), '1111000011110000', 'mask &F0: four on, four off');
    assert.equal(row(10), '0111111111111111', 'the first point left out');
});

test('the extension ROM: key expansions (KM SET / GET EXPAND, EXP BUFFER, expanded keys)', async () => {
    const str = {0x5F00: 0x48, 0x5F01: 0x49};                         // "HI"
    const {results: r} = await calls([
        [0xBB12, {a: 0x8C, l: 0}],                                     // KM GET EXPAND: "RUN"..
        [0xBB12, {a: 0x8C, l: 4}],
        [0xBB12, {a: 0x8C, l: 5}],
        [0xBB0F, {b: 0x80, c: 2, hl: 0x5F00}],                         // token 0 = "HI"
        [0xBB12, {a: 0x80, l: 1}],
        [0xBB12, {a: 0x81, l: 0}],                                     // token 1 still "1"
        [0xBB0C, {a: 0x80}],                                           // KM CHAR RETURN: token 0
        [0xBB09], [0xBB09], [0xBB09],                                  // KM READ CHAR: H, I, none
        [0xBB15, {de: 0x5000, hl: 20}],                                // too short
        [0xBB15, {de: 0x5000, hl: 100}],
        [0xBB12, {a: 0x80, l: 0}],                                     // back to the default
    ], {ram: str});
    assert.deepEqual([r[0].a, r[1].a, r[1].carry, r[2].carry], [0x52, 13, 1, 0], 'default 12: RUN" and RETURN');
    assert.equal(r[3].carry, 1, 'KM SET EXPAND');
    assert.deepEqual([r[4].a, r[5].a], [0x49, 0x31], 'HI; token 1 unchanged');
    assert.deepEqual([r[7].a, r[7].carry, r[8].a, r[9].carry], [0x48, 1, 0x49, 0], 'the token read gives H, then I, then nothing');
    assert.deepEqual([r[10].carry, r[11].carry, r[12].a], [0, 1, 0x30], 'KM EXP BUFFER: too short; a new buffer with the defaults');
});
