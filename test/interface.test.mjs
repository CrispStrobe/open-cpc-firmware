// SPDX-License-Identifier: BSD-3-Clause
// Documented behaviour that the conformance run (test/conformance/) showed
// missing or different, checked here without the original firmware: the
// default key tables, the control code table and the cursor's validation,
// the roll count, lines drawn alike from either end and the line mask's
// paper, the indirections, the break event, SOUND ARM EVENT, TXT OUTPUT
// through TXT OUT ACTION, the tape record entries' break and the end of a
// headerless file.
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls} from './calls.mjs';
import {fileHost} from './hostfiles.mjs';

const E = {
    KM_GET_TRANSLATE: 0xBB2A, KM_GET_SHIFT: 0xBB30, KM_GET_CONTROL: 0xBB36, KM_GET_REPEAT: 0xBB3C,
    KM_ARM_BREAK: 0xBB45, KM_BREAK_EVENT: 0xBB4B, KL_POLL_SYNCHRONOUS: 0xB921, KL_INIT_EVENT: 0xBCEF,
    TXT_GET_CONTROLS: 0xBBB1, TXT_RESET: 0xBB51, SOUND_ARM_EVENT: 0xBCB0, CAS_READ: 0xBCA1,
    GRA_SET_LINE_MASK: 0xBD4C, GRA_SET_BACK: 0xBD46, TXT_STR_SELECT: 0xBBB4,
};
const bytesAt = (addr, list) => Object.fromEntries(list.map((b, i) => [addr + i, b]));
// count the calls of an event routine in the word at &5180
const evt = bytesAt(0x5100, [0x2A, 0x80, 0x51, 0x23, 0x22, 0x80, 0x51, 0xC9]);
// a RAM routine calling an indirection with the lower ROM on and the upper
// ROM off, through the high kernel (KL U ROM DISABLE, KL L ROM ENABLE, KL ROM
// RESTORE), registers passed through
const tramp = (at, target) => bytesAt(at, [0xF5, 0xC5, 0xD5, 0xE5, 0xCD, 0x03, 0xB9, 0x32, (at + 0x3F) & 255, (at + 0x3F) >> 8,
    0xCD, 0x06, 0xB9, 0xE1, 0xD1, 0xC1, 0xF1, 0xCD, target & 255, target >> 8, 0xF5, 0xC5, 0xD5, 0xE5,
    0x3A, (at + 0x3F) & 255, (at + 0x3F) >> 8, 0xCD, 0x0C, 0xB9, 0xE1, 0xD1, 0xC1, 0xF1, 0xC9]);

test('the published default key tables', async () => {
    const keys = [0, 1, 2, 8, 9, 15, 6, 16, 66, 70];
    const list = [E.KM_GET_TRANSLATE, E.KM_GET_SHIFT, E.KM_GET_CONTROL].flatMap(e => keys.map(a => [e, {a}]));
    const {results: r} = await calls([...list, [E.KM_GET_REPEAT, {a: 18}], [E.KM_GET_REPEAT, {a: 69}], [E.KM_GET_REPEAT, {a: 3}]]);
    const n = keys.length;
    assert.deepEqual(r.slice(0, n).map(x => x.a), [0xF0, 0xF3, 0xF1, 0xF2, 0xE0, 0x80, 0x8B, 0x10, 0xFC, 0xFD], 'normal');
    assert.deepEqual(r.slice(n, 2 * n).map(x => x.a), [0xF4, 0xF7, 0xF5, 0xF6, 0xE0, 0x80, 0x8B, 0x10, 0xFC, 0xFD], 'shifted');
    assert.deepEqual(r.slice(2 * n, 3 * n).map(x => x.a), [0xF8, 0xFB, 0xF9, 0xFA, 0xE0, 0x80, 0x8C, 0x10, 0xFC, 0xFE], 'with Control');
    assert.deepEqual(r.slice(3 * n).map(x => x.zero), [1, 0, 1], 'RETURN and the keypad do not repeat, A does');
});

test('the control code table: counts, flags, a replaced routine, TXT RESET', async () => {
    const {s, results: r} = await calls([
        [E.TXT_GET_CONTROLS], [0x5B20], [0xBB5A, {a: 28}], [0xBB5A, {a: 5}], [0xBB5A, {a: 6}], [0xBB5A, {a: 7}],
        [E.TXT_RESET], [0xBB5A, {a: 28}], [0xBB5A, {a: 1}], [0xBB5A, {a: 9}], [0xBB5A, {a: 9}], [0xBC35, {a: 1}],
    ], {ram: {
        ...bytesAt(0x5B20, [0xCD, 0xB1, 0xBB, 0x11, 0x55, 0x00, 0x19, 0x36, 0x00, 0x23, 0x36, 0x5B, 0xC9]),
        ...bytesAt(0x5B00, [0x32, 0x40, 0x5B, 0x78, 0x32, 0x41, 0x5B, 0x79, 0x32, 0x42, 0x5B, 0x22, 0x43, 0x5B, 0xC9]),
    }});
    const t = r[0].hl;
    const counts = Array.from({length: 32}, (_, i) => s.peek(t + 3 * i));
    assert.deepEqual(counts.map(c => c & 15), [0, 1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 1, 1, 0, 9, 4, 0, 3, 2, 0, 2]);
    assert.deepEqual(counts.map((c, i) => c >> 7 ? '' : i).filter(x => x !== ''), [6, 27], 'all but 6 and 27 ignored with the VDU off');
    const buf = s.peek(0x5B43) | s.peek(0x5B44) << 8;
    // (the buffer holds the later 28, 1, 9, 9 by the end)
    assert.deepEqual([s.peek(0x5B40), s.peek(0x5B41), s.peek(0x5B42), ...[0, 1, 2, 3].map(i => s.peek(buf + i))], [7, 4, 7, 28, 1, 9, 9],
        'A = C = the last parameter, B = 4 characters, HL = the buffer, code first');
    assert.deepEqual([r[11].b, r[11].c], [9, 9], 'after TXT RESET code 28 sets an ink again');
});

test('the cursor: validated before the cursor-moving codes; the roll count per stream', async () => {
    const {results: r} = await calls([
        [0xBC0E, {a: 1}], [0xBB75, {h: 1, l: 25}], [0xBB5A, {a: 10}], [0xBB78],
        [0xBB5A, {a: 10}], [0xBB78], [0xBB5A, {a: 0x41}], [0xBB78],
        [E.TXT_STR_SELECT, {a: 1}], [0xBB78], [E.TXT_STR_SELECT, {a: 0}],
        [0xBB75, {h: 1, l: 1}], [0xBB5A, {a: 11}], [0xBB5A, {a: 0}], [0xBB78],
    ]);
    assert.deepEqual([r[3].h, r[3].l, r[3].a], [1, 26, 0], 'LF on the last row: below the window, no scroll yet');
    assert.deepEqual([r[5].h, r[5].l, r[5].a], [1, 26, 255], 'a second LF scrolls first');
    assert.deepEqual([r[7].h, r[7].l, r[7].a], [2, 25, 254], 'the character scrolls again');
    assert.equal(r[9].a, 0, 'stream 1 has its own roll count');
    assert.deepEqual([r[14].h, r[14].l, r[14].a], [1, 1, 255], 'up from the top, then NUL: scrolled down');
});

test('a line is the same points from either end; mask 0 bits in the graphics paper', async () => {
    const pix = s => Array.from({length: 0x4000}, (_, i) => s.peek(0xC000 + i));
    const a = await calls([[0xBC0E, {a: 1}], [0xBBC0, {de: 512, hl: 144}], [0xBBF6, {de: 256, hl: 368}]]);
    const b = await calls([[0xBC0E, {a: 1}], [0xBBC0, {de: 256, hl: 368}], [0xBBF6, {de: 512, hl: 144}]]);
    assert.deepEqual(pix(a.s), pix(b.s));
    const m = await calls([[0xBC0E, {a: 1}], [0xBBC0, {de: 20, hl: 20}], [0xBBF6, {de: 40, hl: 20}],
        [E.GRA_SET_LINE_MASK, {a: 0x0F}], [0xBBE4, {a: 2}], [0xBBC0, {de: 20, hl: 20}], [0xBBF6, {de: 40, hl: 20}]]);
    assert.deepEqual(Array.from({length: 11}, (_, x) => m.s.pixel(1, 10 + x, 10)), [2, 2, 2, 2, 1, 1, 1, 1, 2, 2, 2]);
});

test('the indirections: TXT WRITE CHAR / UNWRITE, GRA PLOT / TEST / LINE, the cursor blob', async () => {
    const ram = {...tramp(0x6800, 0xBDD3), ...tramp(0x6840, 0xBDD6), ...tramp(0x6880, 0xBDDC), ...tramp(0x68C0, 0xBDDF),
        ...tramp(0x6900, 0xBDE2), ...tramp(0x6940, 0xBDCD)};
    const {s, results: r} = await calls([
        [0xBC0E, {a: 1}], [0x6800, {a: 0x51, h: 5, l: 3}], [0x6840, {h: 5, l: 3}], [0xBB78],
        [0x6880, {de: 101, hl: 51}], [0xBBC6], [0x68C0, {de: 101, hl: 51}], [0x6900, {de: 300, hl: 51}], [0xBBC6],
        [0xBB81], [0x6940],
    ], {ram});
    assert.deepEqual([r[2].a, r[2].carry], [0x51, 1], 'TXT UNWRITE reads what TXT WRITE CHAR wrote');
    assert.deepEqual([r[3].h, r[3].l], [1, 1], 'the cursor did not move');
    assert.deepEqual([r[5].de, r[5].hl, r[6].a], [101, 51, 1], 'GRA PLOT moves there and plots; GRA TEST reads it');
    assert.deepEqual([r[8].de, r[8].hl, s.pixel(1, 150, 25)], [300, 51, 1], 'GRA LINE to the end');
    assert.ok(s.cellBits(1, 0, 0).every(b => b === 0), 'TXT DRAW CURSOR over the shown blob takes it away');
});

test('the break event, SOUND ARM EVENT, TXT OUTPUT through TXT OUT ACTION', async () => {
    const {s, results: r} = await calls([
        [E.KM_ARM_BREAK, {de: 0x5100, c: 0}], [E.KM_BREAK_EVENT], [0xBB09], [E.KL_POLL_SYNCHRONOUS],
        [E.KL_INIT_EVENT, {hl: 0x5520, b: 0x81, c: 0, de: 0x5100}], [E.SOUND_ARM_EVENT, {a: 1, hl: 0x5520}],
        [0x5D60], [0xBB5A, {a: 0x41}], [0xBB5A, {a: 0x42}],
    ], {ram: {...evt, ...bytesAt(0x5D60, [0x3E, 0xC3, 0x32, 0xD9, 0xBD, 0x21, 0x80, 0x5D, 0x22, 0xDA, 0xBD, 0x21, 0x00, 0x70, 0x22, 0xFE, 0x5D, 0xC9]),
        ...bytesAt(0x5D80, [0xE5, 0x2A, 0xFE, 0x5D, 0x77, 0x23, 0x22, 0xFE, 0x5D, 0xE1, 0xC9])}});
    assert.deepEqual([r[2].a, r[2].carry, r[3].carry], [0xEF, 1, 1], 'the break marker, the break event pending');
    assert.equal(s.peek(0x5180), 1, 'the sound event kicked at once (room in the queue)');
    assert.deepEqual([s.peek(0x7000), s.peek(0x7001), s.peek(0x5DFE)], [0x41, 0x42, 0x02], 'TXT OUTPUT went to the replaced TXT OUT ACTION');
});

test('the tape record entries: no tape, so ESC ends them (the break)', async () => {
    const {results: r} = await calls([[E.CAS_READ, {hl: 0x7000, de: 16, a: 0x2C}]], {
        before: s => { s.cnt = 0; }, every: s => { if (++s.cnt === 20) s.M._bw_key_down(s.h, 0x03); },
    });
    assert.deepEqual([r[0].carry, r[0].zero, r[0].a], [0, 1, 0]);
});

test('a headerless file of whole 128-byte records ends with &0F', async () => {
    const files = new Map([['R.TXT', new Uint8Array(128).fill(0x41)]]);
    let host;
    const {s, results: r} = await calls([[0xBC77, {b: 5, hl: 0x5F00, de: 0x6000}], [0x5100]], {
        ram: {...bytesAt(0x5F00, [...'R.TXT'].map(c => c.charCodeAt(0))),
            // CAS IN CHAR 129 times, the last result at &5FF0
            ...bytesAt(0x5100, [0x06, 0x81, 0xC5, 0xCD, 0x80, 0xBC, 0xC1, 0x10, 0xF9, 0x32, 0xF0, 0x5F, 0xC9])},
        maxFrames: 3000,
        before: s => { host = fileHost(s.peek, (a, v) => s.M._bw_mem_write(s.h, a, v), files); },
        every: () => host.serve(),
    });
    assert.equal(r[0].carry, 1);
    assert.equal(s.peek(0x5FF0), 0x0F, 'the hard end of the file');
});
