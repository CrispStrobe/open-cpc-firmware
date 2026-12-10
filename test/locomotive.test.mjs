// SPDX-License-Identifier: BSD-3-Clause
// The entries Locomotive BASIC programs lean on: graphics origin and window,
// graphics paper and write modes, characters at the graphics cursor, user
// defined characters, text streams, flashing inks, GRA FILL, joystick,
// flyback, sound rendezvous and hold, and the remaining control codes. Each
// is driven through test/fixtures/call-rom.s and checked in screen RAM, on
// the rendered frame or in the sound chip writes.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {calls, script} from './calls.mjs';
import {boot, fixture, glyph, root, font} from './lib.mjs';

const MODE1 = ['SCR_SET_MODE', {a: 1}];

test('GRA SET ORIGIN: user coordinates are relative to the origin', async () => {
    const {s, results: r} = await calls([
        MODE1,
        ['GRA_SET_ORIGIN', {de: 320, hl: 200}],
        ['GRA_ASK_CURSOR'],
        ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['GRA_PLOT_RELATIVE', {de: 10, hl: 0}],
        ['GRA_LINE_ABSOLUTE', {de: -320, hl: -200}],
        ['GRA_GET_ORIGIN'],
        ['GRA_ASK_CURSOR'],
        ['GRA_TEST_ABSOLUTE', {de: 0, hl: 0}],
    ]);
    assert.deepEqual([r[2].sde, r[2].shl], [0, 0], 'the cursor moved to the origin');
    assert.equal(s.pixel(1, 160, 100), 1, 'PLOT 0,0 at the origin');
    assert.equal(s.pixel(1, 165, 100), 1, 'PLOT relative from there');
    assert.equal(s.pixel(1, 0, 0), 1, 'a line to the screen corner');
    assert.equal(s.pixel(1, 82, 50), 1, 'its middle');
    assert.deepEqual([r[6].de, r[6].hl], [320, 200], 'GRA GET ORIGIN');
    assert.deepEqual([r[7].sde, r[7].shl], [-320, -200], 'GRA ASK CURSOR, relative to the origin');
    assert.equal(r[8].a, 1, 'GRA TEST relative to the origin');
});

test('graphics window: clipping, GRA TEST, paper, clear, reset by SCR SET MODE', async () => {
    const {s, results: r} = await calls([
        MODE1,
        ['GRA_WIN_WIDTH', {de: 101, hl: 50}],
        ['GRA_WIN_HEIGHT', {de: 300, hl: 100}],
        ['GRA_GET_W_WIDTH'],
        ['GRA_GET_W_HEIGHT'],
        ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 200}],
        ['GRA_LINE_ABSOLUTE', {de: 639, hl: 200}],
        ['GRA_TEST_ABSOLUTE', {de: 0, hl: 200}],
        ['GRA_SET_PAPER', {a: 2}],
        ['GRA_TEST_ABSOLUTE', {de: 0, hl: 200}],
        ['GRA_GET_PAPER'],
        ['GRA_TEST_ABSOLUTE', {de: 60, hl: 200}],
    ]);
    assert.deepEqual([r[3].de, r[3].hl], [48, 103], 'GRA GET W WIDTH: widened to whole bytes');
    // the even coordinate of the top line, the odd one of the bottom line
    assert.deepEqual([r[4].de, r[4].hl], [300, 101], 'GRA GET W HEIGHT: top, bottom');
    for (const x of [24, 40, 51]) assert.equal(s.pixel(1, x, 100), 1, `line inside the window at ${x}`);
    for (const x of [0, 23, 52, 300]) assert.equal(s.pixel(1, x, 100), 0, `line clipped at ${x}`);
    assert.equal(r[7].a, 0, 'GRA TEST outside the window: the paper (0)');
    assert.equal(r[9].a, 2, 'GRA TEST outside the window: the graphics paper (2)');
    assert.equal(r[10].a, 2, 'GRA GET PAPER');
    assert.equal(r[11].a, 1, 'GRA TEST inside the window');

    const {s: t, results: q} = await calls([
        MODE1,
        ['GRA_SET_ORIGIN', {de: 10, hl: 10}],
        ['GRA_WIN_WIDTH', {de: 48, hl: 103}],
        ['GRA_WIN_HEIGHT', {de: 301, hl: 100}],
        ['GRA_SET_PAPER', {a: 3}],
        ['GRA_MOVE_ABSOLUTE', {de: 5, hl: 5}],
        ['GRA_CLEAR_WINDOW'],
        ['GRA_ASK_CURSOR'],
        MODE1,
        ['GRA_GET_W_WIDTH'],
        ['GRA_GET_W_HEIGHT'],
        ['GRA_GET_ORIGIN'],
    ]);
    assert.deepEqual([q[7].de, q[7].hl], [0, 0], 'GRA CLEAR WINDOW: cursor to the origin');
    assert.deepEqual([q[9].de, q[9].hl, q[10].de, q[10].hl], [0, 639, 398, 1], 'SCR SET MODE: window reset');
    assert.deepEqual([q[11].de, q[11].hl], [10, 10], 'the origin stays');
    // the mode change cleared the screen, so check GRA CLEAR WINDOW separately
    const {s: u} = await calls([
        MODE1,
        ['GRA_WIN_WIDTH', {de: 48, hl: 103}],
        ['GRA_WIN_HEIGHT', {de: 301, hl: 100}],
        ['GRA_SET_PAPER', {a: 3}],
        ['GRA_CLEAR_WINDOW'],
    ]);
    for (const [x, y] of [[24, 50], [51, 150], [30, 100]]) assert.equal(u.pixel(1, x, y), 3, `cleared at ${x},${y}`);
    for (const [x, y] of [[23, 100], [52, 100], [30, 49], [30, 151]]) assert.equal(u.pixel(1, x, y), 0, `untouched at ${x},${y}`);
    void t;
});

test('SCR ACCESS: XOR, AND and OR plotting', async () => {
    const {s} = await calls([
        MODE1,
        ['GRA_SET_PEN', {a: 3}],
        ['SCR_ACCESS', {a: 1}],
        ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['GRA_PLOT_ABSOLUTE', {de: 2, hl: 0}],
        ['SCR_ACCESS', {a: 2}],
        ['GRA_SET_PEN', {a: 1}],
        ['GRA_PLOT_ABSOLUTE', {de: 2, hl: 0}],
        ['SCR_ACCESS', {a: 3}],
        ['GRA_SET_PEN', {a: 2}],
        ['GRA_PLOT_ABSOLUTE', {de: 4, hl: 0}],
        ['GRA_SET_PEN', {a: 1}],
        ['GRA_PLOT_ABSOLUTE', {de: 4, hl: 0}],
    ]);
    assert.equal(s.pixel(1, 0, 0), 0, 'XOR twice: back to paper');
    assert.equal(s.pixel(1, 1, 0), 1, 'XOR 3 then AND 1 gives 1');
    assert.equal(s.pixel(1, 2, 0), 3, 'OR 2 then OR 1 gives 3');
});

const rowBits = (s, mode, x0, line, pen) => Array.from({length: 8}, (_, i) => s.pixelTop(mode, x0 + i, line) === pen ? 0x80 >> i : 0)
    .reduce((a, b) => a | b, 0);

test('GRA WR CHAR, GRA SET BACK and TXT SET GRAPHIC', async () => {
    const {s, results: r} = await calls([
        MODE1,
        ['GRA_SET_PEN', {a: 2}],
        ['GRA_SET_PAPER', {a: 1}],
        ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 399}],
        ['GRA_WR_CHAR', {a: 'A'.charCodeAt(0)}],
        ['GRA_ASK_CURSOR'],
        ['GRA_SET_BACK', {a: 1}],
        ['GRA_MOVE_ABSOLUTE', {de: 300, hl: 399}],
        ['GRA_WR_CHAR', {a: 'B'.charCodeAt(0)}],
        ['TXT_SET_GRAPHIC', {a: 1}],
        ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 199}],
        ['TXT_OUTPUT', {a: 'C'.charCodeAt(0)}],
        ['TXT_OUTPUT', {a: 13}],
        ['TXT_SET_GRAPHIC', {a: 0}],
        ['TXT_OUTPUT', {a: 'D'.charCodeAt(0)}],
    ]);
    const A = glyph('A'), B = glyph('B'), C = glyph('C');
    for (let l = 0; l < 8; l++) {
        assert.equal(rowBits(s, 1, 50, l, 2), A[l], `A line ${l} in pen 2`);
        assert.equal(rowBits(s, 1, 50, l, 1), ~A[l] & 0xFF, `A line ${l} on paper 1`);
        assert.equal(rowBits(s, 1, 150, l, 2), B[l], `B line ${l} in pen 2`);
        assert.equal(rowBits(s, 1, 150, l, 0), ~B[l] & 0xFF, `B line ${l}: background left alone`);
        assert.equal(rowBits(s, 1, 0, 100 + l, 2), C[l], `C at the graphics cursor, line ${l}`);
    }
    assert.deepEqual([r[5].sde, r[5].shl], [116, 399], 'the cursor moved one character right');
    const cr = glyph('\r');
    for (let l = 0; l < 8; l++) assert.equal(rowBits(s, 1, 8, 100 + l, 2), cr[l], `code 13 drawn as a symbol, line ${l}`);
    assert.deepEqual(s.cellBits(1, 0, 0), glyph('D'), 'TXT SET GRAPHIC 0: back to the text cursor');
});

test('user defined characters: TXT SET M TABLE, SET MATRIX, GET MATRIX', async () => {
    const shape = [0x18, 0x3C, 0x7E, 0xFF, 0xFF, 0x7E, 0x3C, 0x18];
    const ram = {};
    shape.forEach((b, i) => { ram[0x4F00 + i] = b; });
    const {s, results: r} = await calls([
        MODE1,
        ['TXT_SET_M_TABLE', {de: 240, hl: 0x5000}],
        ['TXT_GET_M_TABLE'],
        ['TXT_SET_MATRIX', {a: 241, hl: 0x4F00}],
        ['TXT_SET_MATRIX', {a: 65, hl: 0x4F00}],
        ['TXT_GET_MATRIX', {a: 241}],
        ['TXT_GET_MATRIX', {a: 65}],
        ['TXT_OUTPUT', {a: 241}],
        ['TXT_OUTPUT', {a: 240}],
        ['TXT_OUTPUT', {a: 25}], ['TXT_OUTPUT', {a: 242}],
        ...shape.map(b => ['TXT_OUTPUT', {a: b ^ 0xFF}]),
        ['TXT_OUTPUT', {a: 242}],
        ['TXT_SET_M_TABLE', {de: 0x100, hl: 0}],
        ['TXT_OUTPUT', {a: 241}],
    ], {ram});
    assert.equal(r[1].carry, 0, 'no table before');
    assert.deepEqual([r[2].carry, r[2].a, r[2].hl], [1, 240, 0x5000], 'TXT GET M TABLE');
    assert.deepEqual(Array.from({length: 8}, (_, i) => s.peek(0x5000 + i)), Array.from(font.slice(240 * 8, 240 * 8 + 8)),
        'the table starts with the current matrices');
    assert.equal(r[3].carry, 1, 'TXT SET MATRIX: 241 is user definable');
    assert.equal(r[4].carry, 0, 'TXT SET MATRIX: 65 is not');
    assert.deepEqual([r[5].carry, r[5].hl], [1, 0x5008], 'TXT GET MATRIX 241');
    assert.equal(r[6].carry, 0, 'TXT GET MATRIX 65: the font');
    assert.deepEqual(s.cellBits(1, 0, 0), shape, 'the new matrix on the screen');
    assert.deepEqual(s.cellBits(1, 1, 0), Array.from(font.slice(240 * 8, 240 * 8 + 8)), 'an unchanged one');
    assert.deepEqual(s.cellBits(1, 2, 0), shape.map(b => b ^ 0xFF), 'control code 25 sets a matrix');
    const last = r[r.length - 2];
    assert.deepEqual([last.carry, last.a, last.hl], [1, 240, 0x5000], 'TXT SET M TABLE: the old table returned');
    assert.deepEqual(s.cellBits(1, 3, 0), Array.from(font.slice(241 * 8, 241 * 8 + 8)), 'no table: the font again');
});

test('TXT STR SELECT: each stream has its own window, cursor and pen', async () => {
    const {s, results: r} = await calls([
        MODE1,
        ['TXT_STR_SELECT', {a: 1}],
        ['TXT_WIN_ENABLE', {h: 10, d: 19, l: 10, e: 12}],
        ['TXT_SET_PEN', {a: 2}],
        ['TXT_OUTPUT', {a: 'S'.charCodeAt(0)}],
        ['TXT_STR_SELECT', {a: 0}],
        ['TXT_OUTPUT', {a: 'Z'.charCodeAt(0)}],
        ['TXT_GET_PEN'],
        ['TXT_STR_SELECT', {a: 1}],
        ['TXT_OUTPUT', {a: 'T'.charCodeAt(0)}],
        ['TXT_GET_WINDOW'],
        MODE1,
        ['TXT_GET_WINDOW'],
        ['TXT_STR_SELECT', {a: 0}],
    ]);
    assert.equal(r[1].a, 0, 'stream 0 was selected');
    assert.equal(r[5].a, 1, 'stream 1 was selected');
    assert.equal(r[7].a, 1, 'stream 0 keeps pen 1');
    assert.deepEqual([r[10].h, r[10].l, r[10].d, r[10].e], [10, 10, 19, 12], 'stream 1 keeps its window');
    assert.deepEqual([r[12].carry, r[12].d], [0, 39], 'SCR SET MODE: the whole screen again');
    assert.equal(r[13].a, 1, 'stream 1 still selected after the mode change');
    void s;
    const {s: t} = await calls([
        MODE1,
        ['TXT_STR_SELECT', {a: 1}],
        ['TXT_WIN_ENABLE', {h: 10, d: 19, l: 10, e: 12}],
        ['TXT_SET_PEN', {a: 2}],
        ['TXT_OUTPUT', {a: 'S'.charCodeAt(0)}],
        ['TXT_STR_SELECT', {a: 0}],
        ['TXT_OUTPUT', {a: 'Z'.charCodeAt(0)}],
        ['TXT_STR_SELECT', {a: 1}],
        ['TXT_OUTPUT', {a: 'T'.charCodeAt(0)}],
    ]);
    assert.deepEqual(t.cellBits(1, 10, 10), glyph('S'), 'S in stream 1\'s window');
    assert.deepEqual(t.cellBits(1, 11, 10), glyph('T'), 'T follows it');
    assert.deepEqual(t.cellBits(1, 0, 0), glyph('Z'), 'Z at stream 0\'s cursor');
    assert.deepEqual([...new Set(t.cellPens(1, 10, 10).flat())].sort(), [0, 2], 'S in pen 2');
    assert.deepEqual([...new Set(t.cellPens(1, 0, 0).flat())].sort(), [0, 1], 'Z in pen 1');
});

test('flashing inks: SCR SET INK with two colours, SCR SET FLASHING', async () => {
    const hw = [0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D, 0x16, 0x06, 0x17, 0x1E, 0x00,
        0x1F, 0x0E, 0x07, 0x0F, 0x12, 0x02, 0x13, 0x1A, 0x19, 0x1B, 0x0A, 0x03, 0x0B];
    const {s, results: r} = await calls([
        MODE1,
        ['SCR_GET_BORDER'],
        ['SCR_GET_INK', {a: 15}],
        ['SCR_SET_FLASHING', {h: 5, l: 5}],
        ['SCR_SET_INK', {a: 0, b: 6, c: 26}],
        ['SCR_GET_INK', {a: 0}],
        ['SCR_GET_FLASHING'],
    ]);
    assert.deepEqual([r[1].b, r[1].c], [1, 1], 'border: colour 1');
    assert.deepEqual([r[2].b, r[2].c], [16, 11], 'ink 15 flashes 16/11 by default');
    assert.deepEqual([r[5].b, r[5].c], [6, 26], 'SCR GET INK');
    assert.deepEqual([r[6].h, r[6].l], [5, 5], 'SCR GET FLASHING');
    const {M, h} = s;
    const mid = () => M.HEAPU8[M._bw_fb_ptr(h) + (M._bw_screen_y(h) + 100) * M._bw_fb_width(h) + M._bw_screen_x(h) + 300];
    const seen = [];
    for (let i = 0; i < 30; i++) { s.run(1); seen.push(mid()); }
    assert.ok(seen.includes(hw[6]) && seen.includes(hw[26]), `the paper flashes between colours 6 and 26 (${[...new Set(seen)]})`);
    const changes = seen.filter((v, i) => i && v !== seen[i - 1]).length;
    assert.ok(changes >= 4 && changes <= 7, `about every 0.1 s (${changes} changes in 0.6 s)`);
});

test('GRA FILL: an outlined area, a boundary start, the window, a small buffer', async () => {
    const box = [
        ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}],
        ['GRA_LINE_ABSOLUTE', {de: 300, hl: 100}],
        ['GRA_LINE_ABSOLUTE', {de: 300, hl: 300}],
        ['GRA_LINE_ABSOLUTE', {de: 200, hl: 200}],   // a notch
        ['GRA_LINE_ABSOLUTE', {de: 100, hl: 300}],
        ['GRA_LINE_ABSOLUTE', {de: 100, hl: 100}],
    ];
    const {s, results: r} = await calls([
        MODE1, ...box,
        ['GRA_MOVE_ABSOLUTE', {de: 200, hl: 150}],
        ['GRA_FILL', {a: 2, hl: 0x6000, de: 900}],
        ['GRA_ASK_CURSOR'],
        ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 200}],
        ['GRA_FILL', {a: 3, hl: 0x6000, de: 900}],
    ]);
    const fill = r[box.length + 2];
    assert.equal(fill.carry, 1, 'carry set: done');
    for (const [x, y] of [[51, 51], [149, 51], [145, 130], [55, 130], [100, 99], [75, 120], [125, 120]]) {
        assert.equal(s.pixel(1, x, y), 2, `filled at ${x},${y}`);
    }
    for (const [x, y] of [[50, 50], [150, 75], [50, 120], [75, 125], [125, 125], [100, 100]]) assert.equal(s.pixel(1, x, y), 1, `outline kept at ${x},${y}`);
    for (const [x, y] of [[49, 100], [151, 100], [100, 49], [100, 145], [100, 120], [10, 10]]) assert.equal(s.pixel(1, x, y), 0, `outside untouched at ${x},${y}`);
    assert.deepEqual([r[box.length + 3].de, r[box.length + 3].hl], [200, 150], 'the cursor stays');
    assert.ok(![...Array(200).keys()].some(y => s.pixel(1, 50, y) === 3), 'a start on the boundary fills nothing');

    const {s: t, results: q} = await calls([
        MODE1,
        ['GRA_WIN_WIDTH', {de: 0, hl: 63}],
        ['GRA_WIN_HEIGHT', {de: 0, hl: 99}],
        ['GRA_MOVE_ABSOLUTE', {de: 10, hl: 10}],
        ['GRA_FILL', {a: 1, hl: 0x6000, de: 300}],
        ['SCR_SET_MODE', {a: 2}],
        ['GRA_MOVE_ABSOLUTE', {de: 320, hl: 200}],
        ['GRA_FILL', {a: 1, hl: 0x6000, de: 3}],
    ]);
    void t;
    assert.equal(q[4].carry, 1, 'window fill done');
    const {s: u} = await calls([
        MODE1,
        ['GRA_WIN_WIDTH', {de: 0, hl: 63}],
        ['GRA_WIN_HEIGHT', {de: 0, hl: 99}],
        ['GRA_MOVE_ABSOLUTE', {de: 10, hl: 10}],
        ['GRA_FILL', {a: 1, hl: 0x6000, de: 300}],
    ]);
    for (const [x, y] of [[0, 0], [31, 49], [0, 49], [31, 0]]) assert.equal(u.pixel(1, x, y), 1, `window filled at ${x},${y}`);
    for (const [x, y] of [[32, 0], [0, 50], [32, 50]]) assert.equal(u.pixel(1, x, y), 0, `outside the window at ${x},${y}`);
    assert.equal(q[7].carry, 0, 'a 3-byte buffer runs out: carry clear');
});

test('KM GET JOYSTICK, MC WAIT FLYBACK and KM FLUSH', async () => {
    const {results: r} = await calls([
        ['WAIT', 10],
        ['KM_GET_JOYSTICK'],
        ['MC_WAIT_FLYBACK'],
        ['KM_FLUSH'],
        ['KM_READ_CHAR'],
    ], {before: m => m.M._bw_joystick(m.h, 1 | 8, 0)});
    assert.equal(r[1].h & 0x0F, 0x09, 'joystick 0: up and right');
    assert.equal(r[1].a, r[1].h, 'A = H');
    assert.equal(r[1].l, 0, 'joystick 1: nothing');
    assert.equal(r[4].carry, 0, 'KM FLUSH: no key waiting');
});

test('sound rendezvous, SOUND HOLD and SOUND CONTINUE', async () => {
    const listing = await readFile(new URL('build/firmware.lst', root), 'utf8');
    const psg = parseInt(listing.match(/^\s+([0-9A-F]{8})\s+\d+\s+psg_write::/m)[1], 16);
    const block = (a, ch, per, dur) => [ch, 0, 0, per & 255, per >> 8, 0, 15, dur & 255, dur >> 8].map((v, i) => [a + i, v]);
    const ram = Object.fromEntries([...block(0x5000, 0x01 | 0x10, 100, 100), ...block(0x5010, 0x02 | 0x08, 200, 100)]);
    const list = [
        ['SOUND_QUEUE', {hl: 0x5000}],
        ['WAIT', 20],
        ['SOUND_QUEUE', {hl: 0x5010}],
        ['WAIT', 10],
        ['SOUND_HOLD'],
        ['WAIT', 10],
        ['SOUND_CONTINUE'],
        ['WAIT', 10],
    ];
    const s = await boot({upper0: await fixture('call-rom'), ram: {...script(list), ...ram}, frames: 0});
    const {M, h} = s;
    M._bw_set_breakpoint(h, psg);
    const log = [];
    let us = 0;
    while (s.peek(0x40FF) !== 0xAA && us < 5e6) {
        M._bw_exec(h, 100);
        us += 100;
        if (M._bw_stopped(h)) log.push([Math.round(us / 1e4), M._bw_cpu_reg(h, 3) & 0xFF, M._bw_cpu_reg(h, 2) >> 8]);
    }
    assert.equal(s.peek(0x40FF), 0xAA);
    const first = (reg, v) => (log.find(([, r, x]) => r === reg && x === v) ?? [NaN])[0];
    const startA = first(8, 15), startB = first(9, 15);
    assert.ok(startA >= 35, `A waited for its rendezvous with B (${startA})`);
    assert.ok(Math.abs(startA - startB) <= 1, `A and B start together (${startA}, ${startB})`);
    const held = log.filter(([t, r, v]) => t > startA && r === 8 && v === 0)[0];
    assert.ok(held && held[0] - startA >= 15 && held[0] - startA <= 25, 'SOUND HOLD silences A');
    const resumed = log.filter(([t, r, v]) => t > held[0] && r === 8 && v === 15)[0];
    assert.ok(resumed && resumed[0] - held[0] >= 15 && resumed[0] - held[0] <= 25, 'SOUND CONTINUE restores its volume');
    const hold = s.peek(0x4800 + 8 * 4 + 1) & 1;
    assert.equal(hold, 1, 'SOUND HOLD: carry set, sounds were playing');
});

test('control codes 17-20, 22-24, 26, 28, 29 and 5', async () => {
    const out = text => [...text].map(c => ['TXT_OUTPUT', {a: typeof c === 'number' ? c : c.charCodeAt(0)}]);
    const codes = (...b) => b.map(a => ['TXT_OUTPUT', {a}]);
    const {s, results: r} = await calls([
        MODE1,
        ...out('ABCDEF'), ...codes(31, 3, 1, 18),          // row 1: AB then blanks
        ...codes(31, 1, 2), ...out('GHIJKL'), ...codes(31, 4, 2, 17),   // row 2: blanks then KL
        ...codes(31, 1, 4), ...out('XYZ'), ...codes(31, 2, 5), ...out('UVW'), ...codes(31, 2, 5, 20), // rows 4, 5
        ...codes(24), ['TXT_GET_PEN'], ['TXT_GET_PAPER'], ...codes(24),
        ...codes(28, 3, 6, 7), ['SCR_GET_INK', {a: 3}],
        ...codes(29, 4, 5), ['SCR_GET_BORDER'],
        ...codes(23, 1), ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}], ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}],
        ['GRA_MOVE_ABSOLUTE', {de: 320, hl: 15}], ...codes(5, 'Q'.charCodeAt(0)),
        ...codes(26, 2, 5, 3, 4), ['TXT_GET_WINDOW'],
    ]);
    assert.deepEqual([0, 1].map(c => s.cellBits(1, c, 0)), ['A', 'B'].map(glyph), 'code 18 keeps the line start');
    assert.deepEqual([2, 5].map(c => s.cellBits(1, c, 0)), [' ', ' '].map(glyph), 'and clears the rest');
    assert.deepEqual([0, 3, 4, 5].map(c => s.cellBits(1, c, 1)), [' ', ' ', 'K', 'L'].map(glyph), 'code 17 clears up to the cursor');
    assert.deepEqual([0, 1].map(c => s.cellBits(1, c, 3)), ['X', 'Y'].map(glyph), 'code 20 keeps rows above');
    assert.deepEqual([0, 1, 2].map(c => s.cellBits(1, c, 4)), [' ', ' ', ' '].map(glyph), 'code 20 clears from the cursor');
    const at = (i) => r[i];
    const base = 1 + 6 + 4 + 3 + 6 + 4 + 3 + 3 + 3 + 3 + 4 + 1;
    assert.deepEqual([at(base).a, at(base + 1).a], [0, 1], 'code 24 swaps pen and paper');
    const ink = at(base + 2 + 1 + 4);
    assert.deepEqual([ink.b, ink.c], [6, 7], 'code 28 sets an ink');
    const border = at(base + 2 + 1 + 4 + 1 + 3);
    assert.deepEqual([border.b, border.c], [4, 5], 'code 29 sets the border');
    assert.equal(s.pixel(1, 0, 0), 0, 'code 23: XOR plotting');
    const Q = glyph('Q');
    for (let l = 0; l < 8; l++) assert.equal(rowBits(s, 1, 160, 199 - 7 + l, 1), Q[l], `code 5: Q at the graphics cursor, line ${l}`);
    const win = r[r.length - 1];
    assert.deepEqual([win.h, win.d, win.l, win.e], [1, 4, 2, 3], 'code 26 sets the window');
});

test('TXT SET BACK and control code 22: a transparent text background', async () => {
    const {s} = await calls([
        MODE1,
        ['TXT_SET_PAPER', {a: 2}],
        ['TXT_CLEAR_WINDOW'],
        ['TXT_SET_PAPER', {a: 0}],
        ['TXT_SET_BACK', {a: 1}],
        ['TXT_OUTPUT', {a: 'A'.charCodeAt(0)}],
        ['TXT_SET_BACK', {a: 0}],
        ['TXT_OUTPUT', {a: 'B'.charCodeAt(0)}],
        ['TXT_OUTPUT', {a: 22}], ['TXT_OUTPUT', {a: 1}],
        ['TXT_OUTPUT', {a: 'C'.charCodeAt(0)}],
    ]);
    const pens = c => [...new Set(s.cellPens(1, c, 0).flat())].sort();
    assert.deepEqual(s.cellBits(1, 0, 0, 2), glyph('A'), 'A over the old paper');
    assert.deepEqual(pens(0), [1, 2], 'transparent: the background stays pen 2');
    assert.deepEqual(pens(1), [0, 1], 'opaque again: paper 0');
    assert.deepEqual(pens(2), [1, 2], 'code 22,1: transparent');
});

test('long lines and lines from negative coordinates are clipped, not wrapped', async () => {
    const {s} = await calls([
        MODE1,
        ['GRA_MOVE_ABSOLUTE', {de: -1000, hl: 200}],
        ['GRA_LINE_ABSOLUTE', {de: 2000, hl: 200}],
        ['GRA_MOVE_ABSOLUTE', {de: -6, hl: 0}],
        ['GRA_LINE_ABSOLUTE', {de: 6, hl: 0}],
        ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 30000}],
        ['GRA_LINE_ABSOLUTE', {de: 639, hl: -30000}],
        ['GRA_MOVE_ABSOLUTE', {de: -20000, hl: 30000}],
        ['GRA_LINE_ABSOLUTE', {de: 20000, hl: 30000}],
    ], {maxFrames: 200});
    for (const x of [0, 1, 160, 318, 319]) assert.equal(s.pixel(1, x, 100), 1, `the long line at x ${x}`);
    assert.deepEqual([0, 1, 2, 3, 4].map(x => s.pixel(1, x, 0)), [1, 1, 1, 1, 0], 'a short line crossing x = 0');
    assert.ok([...Array(200).keys()].filter(y => [...Array(320).keys()].some(x => s.pixel(1, x, y) === 1)).length > 150,
        'the steep line through the screen is drawn');
});

for (const mode of [0, 1, 2]) {
    test(`TXT RD CHAR reads characters back from the screen (mode ${mode})`, async () => {
        const shape = [0x18, 0x3C, 0x7E, 0xFF, 0xFF, 0x7E, 0x3C, 0x18];
        const ram = Object.fromEntries(shape.map((b, i) => [0x4F00 + i, b]));
        const at = (c, r = 1) => ['TXT_SET_CURSOR', {h: c, l: r}];
        const {results: r, s} = await calls([
            ['SCR_SET_MODE', {a: mode}],
            ['TXT_SET_M_TABLE', {de: 240, hl: 0x5000}],
            ['TXT_SET_MATRIX', {a: 241, hl: 0x4F00}],
            ['TXT_SET_PEN', {a: 1}],
            ['TXT_SET_PAPER', {a: 0}],
            ...['A', 'z', ' ', '#'].map(c => ['TXT_OUTPUT', {a: c.charCodeAt(0)}]),
            ['TXT_OUTPUT', {a: 241}],
            ['TXT_INVERSE'], ['TXT_OUTPUT', {a: 'Q'.charCodeAt(0)}], ['TXT_INVERSE'],
            ['TXT_CUR_ON'],
            at(1), ['TXT_RD_CHAR'], at(2), ['TXT_RD_CHAR'], at(3), ['TXT_RD_CHAR'], at(4), ['TXT_RD_CHAR'],
            at(5), ['TXT_RD_CHAR'], at(6), ['TXT_RD_CHAR'],
            ['TXT_GET_CURSOR'],
            ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 399}],
            at(1, 1), ['TXT_RD_CHAR'],
        ], {ram});
        const reads = [15, 17, 19, 21, 23, 25].map(i => [r[i].carry, r[i].a]);
        assert.deepEqual(reads, [[1, 65], [1, 122], [1, 32], [1, 35], [1, 241], [1, 81]],
            'A, z, space, #, a user-defined character, and Q printed inverted');
        assert.deepEqual([r[26].h, r[26].l], [6, 1], 'the cursor did not move');
        assert.deepEqual([r[29].carry, r[29].a], [0, 0], 'a stray pixel: not recognised');
        assert.deepEqual(s.cellBits(mode, 5, 0), Array.from(glyph('Q'), b => b ^ 0xFF), 'the blob was put back cleanly');
    });
}
