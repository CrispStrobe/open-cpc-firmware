// SPDX-License-Identifier: BSD-3-Clause
// Text and graphics in screen modes 0, 1 and 2 (test/fixtures/mode-rom.s):
// pixels and characters read back from screen RAM bank 3 with the published
// layout, and the colours the emulated gate array actually shows.
import test from 'node:test';
import assert from 'node:assert/strict';
import {boot, fixture, glyph} from './lib.mjs';

const inks = [1, 24, 20, 6, 26, 0, 2, 8, 10, 12, 14, 16, 18, 22, 3, 15];
// published firmware colour -> hardware colour table
const hw = [0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D, 0x16, 0x06, 0x17, 0x1E, 0x00,
    0x1F, 0x0E, 0x07, 0x0F, 0x12, 0x02, 0x13, 0x1A, 0x19, 0x1B, 0x0A, 0x03, 0x0B];

for (const mode of [0, 1, 2]) {
    test(`mode ${mode}: text, control codes, window and graphics`, async () => {
        const upper0 = await fixture('mode-rom');
        const gpen = 9;
        const s = await boot({upper0, ram: {0x4000: mode, 0x4001: gpen}, frames: 60});
        const mask = [15, 3, 1][mode];
        const cols = 20 << mode, width = 160 << mode;
        assert.equal(s.peek(0x4020), cols, 'columns');
        const cell = (c, r) => s.cellBits(mode, c, r);
        const pens = (c, r) => new Set(s.cellPens(mode, c, r).flat());
        assert.deepEqual(cell(1, 2), glyph('A'), 'A at column 2, row 3');
        assert.deepEqual(cell(2, 2), glyph('B'), 'B follows');
        assert.deepEqual([...pens(1, 2)].sort(), [0, 3 & mask].sort(), 'text pen 3 (masked to the mode)');
        assert.deepEqual(cell(cols - 1, 4), glyph('X'), 'X in the last column');
        assert.deepEqual(cell(0, 5), glyph('Y'), 'Y wrapped to the next row');
        for (const c of [0, cols >> 1, cols - 1]) assert.deepEqual(cell(c, 7), glyph('Z'), `Z at ${c}`);
        // as the original firmware: the cursor is left one past the full row,
        // and CR brings it back in (to the next row) before it acts
        assert.deepEqual(cell(0, 9), glyph('W'), 'a full row then CR LF: W two rows down');
        assert.deepEqual(cell(0, 8), glyph(' '), 'with an empty row between');
        assert.deepEqual(cell(4, 6), glyph('C'), 'control code 31 moves the cursor');
        if (2 & mask) assert.deepEqual(cell(5, 6), glyph('D'), 'control code 15 sets the pen');
        assert.deepEqual([...pens(5, 6)].sort(), [...new Set([0, 2 & mask])].sort(), 'D in pen 2');
        assert.deepEqual(cell(6, 6), glyph('\r'), 'control code 1 prints a symbol');
        // graphics: user 640 x 400 onto the mode's pixels
        const gp = gpen & mask;
        assert.equal(s.pixel(mode, 0, 0), gp, 'point (0,0)');
        assert.equal(s.pixel(mode, width - 1, 199), gp, 'point (639,399)');
        for (const x of [0, 1, width >> 1, width - 2, width - 1]) assert.equal(s.pixel(mode, x, 50), gp, `line at x ${x}`);
        assert.equal(s.pixel(mode, 1, 0), 0, 'next pixel untouched');
        assert.equal(s.pixel(mode, 0, 1), 0, 'pixel above untouched');
        assert.equal(s.peek(0x4010), gp, 'GRA TEST on the point');
        assert.equal(s.peek(0x4011), 0, 'GRA TEST beside it');
        // window: columns 1..3, rows 12..13; "abcdefgh" scrolled it once
        assert.deepEqual([1, 2, 3].map(c => cell(c, 12)), ['d', 'e', 'f'].map(glyph), 'window row 1 after the scroll');
        assert.deepEqual([1, 2, 3].map(c => cell(c, 13)), ['g', 'h', ' '].map(glyph), 'window row 2');
        for (const [c, r] of [[0, 12], [4, 12], [0, 13], [4, 13], [1, 11], [1, 14]]) {
            assert.deepEqual(cell(c, r), glyph(' '), `outside the window ${c},${r}`);
        }
        assert.deepEqual([s.peek(0x4013), s.peek(0x4012)], [3, 2], 'TXT GET CURSOR within the window');
        assert.equal(s.peek(0x4014), 1, 'TXT GET WINDOW: carry set for a window');
        // the gate array shows exactly the inks of the pens used
        const {M, h} = s;
        const fb = M._bw_fb_ptr(h), fw = M._bw_fb_width(h);
        const x0 = M._bw_screen_x(h), y0 = M._bw_screen_y(h), w = M._bw_screen_width(h), ht = M._bw_screen_height(h);
        const seen = new Set();
        for (let y = y0; y < y0 + ht; y++) for (let x = x0; x < x0 + w; x++) seen.add(M.HEAPU8[fb + y * fw + x]);
        const used = new Set([0, 3 & mask, 2 & mask, gp]);
        const expected = new Set([hw[1], ...[...used].map(p => hw[inks[p]])]);
        assert.deepEqual([...seen].sort((a, b) => a - b), [...expected].sort((a, b) => a - b), 'colours on the rendered frame');
    });

    test(`mode ${mode}: SCR SET MODE resets the window and homes the cursor`, async () => {
        const upper0 = await fixture('mode-rom');
        const s = await boot({upper0, ram: {0x4000: mode, 0x4001: 1, 0x4002: 1}, frames: 60});
        assert.deepEqual(s.cellBits(mode, 0, 0), glyph('Q'), 'Q at the top left of the screen');
        assert.deepEqual(s.cellBits(mode, 1, 2), glyph(' '), 'screen cleared');
        assert.equal(s.peek(0x4015), 0, 'TXT GET WINDOW: carry clear, whole screen');
        assert.deepEqual([s.peek(0x4017), s.peek(0x4016)], [2, 1], 'cursor after Q');
    });
}
