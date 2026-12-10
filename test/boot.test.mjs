// SPDX-License-Identifier: BSD-3-Clause
// Boot the open firmware on the floooh/chips CPC 6128 core (no Amstrad ROMs):
// it draws its banner with its own font, echoes typed keys through the
// jumpblock and installs the documented entries.
//
// BW_CHIPS points at a directory with bw-chips.mjs (CrispStrobe/chips
// branch bw-web, dist/web).
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import path from 'node:path';

const chipsDir = process.env.BW_CHIPS;
const root = new URL('../', import.meta.url);

async function boot ({upper0} = {}) {
    if (!chipsDir) throw new Error('Set BW_CHIPS to the chips dist/web directory.');
    const {default: create} = await import(pathToFileURL(path.join(chipsDir, 'bw-chips.mjs')).href);
    const M = await create();
    const rom = new Uint8Array(await readFile(new URL('build/cpc-firmware.rom', root)));
    const put = bytes => { const p = M._malloc(bytes.length); M.HEAPU8.set(bytes, p); return p; };
    const empty = new Uint8Array(0x4000);
    const h = M._bw_create(1, put(rom), rom.length, put(empty), empty.length, 0, 0, 44100);
    assert.ok(h, M.UTF8ToString(M._bw_last_error()));
    if (upper0) assert.equal(M._bw_cpc_set_upper_rom(h, 0, put(upper0), upper0.length), 1);
    const run = frames => { for (let i = 0; i < frames; i++) M._bw_exec(h, 20000); };
    run(10);
    return {M, h, run};
}

// Screen RAM is bank 3 (&C000-&FFFF); read it raw, since the CPU sees the
// upper ROM there while a ROM runs.
const screenByte = (M, h, address) => M.HEAPU8[M._bw_ram_ptr(h) + 3 * 0x4000 + (address - 0xC000)];
// Screen RAM bytes of the character cell at (col, row), one pair per pixel line.
const cell = (M, h, col, row) => Array.from({length: 8}, (_, line) => {
    const base = 0xC000 + line * 0x800 + row * 80 + col * 2;
    return [screenByte(M, h, base), screenByte(M, h, base + 1)];
});
// Mode 1 pixel (x 0..319, y 0..199 from the bottom) -> pen.
const pixel = (M, h, x, y) => {
    const row = 199 - y;
    const byte = screenByte(M, h, 0xC000 + (row & 7) * 0x800 + (row >> 3) * 80 + (x >> 2));
    const i = x & 3;
    return ((byte >> (7 - i)) & 1) | (((byte >> (3 - i)) & 1) << 1);
};
const font = await readFile(new URL('font/charset.bin', root));
const expected = ch => Array.from({length: 8}, (_, line) => {
    const row = font[ch.charCodeAt(0) * 8 + line];
    return [row & 0xF0, (row << 4) & 0xF0];
});

test('boots to its banner in its own font', async () => {
    const {M, h} = await boot();
    for (const [i, ch] of [...'Open CPC'].entries()) assert.deepEqual(cell(M, h, i, 0), expected(ch), ch);
    assert.deepEqual(cell(M, h, 0, 2), expected(' '), 'CR LF leaves no blank line between banner rows');
    for (const [i, ch] of [...'Ready'].entries()) assert.deepEqual(cell(M, h, i, 1), expected(ch), ch);
});

test('typed keys are echoed through KM WAIT CHAR and TXT OUTPUT', async () => {
    const {M, h, run} = await boot();
    for (const key of ['h', 'i']) {
        M._bw_key_down(h, key.charCodeAt(0));
        run(3);
        M._bw_key_up(h, key.charCodeAt(0));
        run(3);
    }
    assert.deepEqual(cell(M, h, 0, 2), expected('h'));
    assert.deepEqual(cell(M, h, 1, 2), expected('i'));
    M._bw_key_down(h, 'H'.charCodeAt(0));
    run(3);
    M._bw_key_up(h, 'H'.charCodeAt(0));
    run(3);
    assert.deepEqual(cell(M, h, 2, 2), expected('H'), 'shift');
});

test('the documented jumpblock entries are installed, the rest return', async () => {
    const {M, h} = await boot();
    // the main jumpblock: LOW JUMPs (RST 1, low address with the upper ROM off)
    for (const address of [0xBB06, 0xBB09, 0xBB5A, 0xBB5D, 0xBB6C, 0xBB75, 0xBB90, 0xBB96, 0xBC0E, 0xBC32, 0xBC38, 0xBB00]) {
        assert.equal(M._bw_mem_read(h, address), 0xCF, `RST 1 at ${address.toString(16)}`);
        assert.equal(M._bw_mem_read(h, address + 2) & 0xC0, 0x80, `upper ROM off, lower ROM on at ${address.toString(16)}`);
    }
    // the envelope blocks may lie in ROM: those two leave the upper ROM alone
    for (const address of [0xBCBC, 0xBCBF]) assert.equal(M._bw_mem_read(h, address + 2) & 0xC0, 0, `ROM state kept at ${address.toString(16)}`);
    // the indirections: plain JPs
    for (const address of [0xBDCD, 0xBDD9, 0xBDF4]) assert.equal(M._bw_mem_read(h, address), 0xC3, `JP at ${address.toString(16)}`);
    const target = a => (M._bw_mem_read(h, a + 1) | M._bw_mem_read(h, a + 2) << 8) & 0x3FFF;
    const stub = target(0xBB0F);    // KM SET EXPAND: not implemented
    assert.notEqual(target(0xBB5A), stub, 'TXT OUTPUT is implemented');
    assert.notEqual(target(0xBB90), stub, 'TXT SET PEN is implemented');
    assert.notEqual(target(0xBB96), stub, 'TXT SET PAPER is implemented');
    assert.equal(target(0xBB12), stub, 'unimplemented entries share the stub');
});

test('a foreground ROM in slot 0 starts and drives text, graphics and time', async () => {
    const upper0 = new Uint8Array(await readFile(new URL('build/hello-rom.rom', root)));
    const {M, h, run} = await boot({upper0});
    run(20);
    for (const [i, ch] of [...'Hello from ROM 0'].entries()) assert.deepEqual(cell(M, h, i, 0), expected(ch), ch);
    // The diagonal from (0,0) to (639,399) in user coordinates covers the
    // pixel diagonal of the 320 x 200 mode 1 screen.
    for (const [x, y] of [[0, 0], [160, 100], [319, 199]]) assert.equal(pixel(M, h, x, y), 1, `pixel ${x},${y}`);
    assert.equal(pixel(M, h, 0, 199), 0, 'off the line');
    // SCR SET MODE cleared the screen although the upper ROM was switched in.
    assert.deepEqual(cell(M, h, 38, 2), expected(' '), 'cleared, not filled with ROM bytes');
    const ticks = [0, 1, 2, 3].reduce((t, i) => t + M._bw_mem_read(h, 0x4000 + i) * 256 ** i, 0);
    assert.ok(ticks > 0, 'the 300 Hz interrupt counted');
});

test('KM TEST KEY reports a held key and TXT GET CURSOR the cursor', async () => {
    const fixture = new Uint8Array(await readFile(new URL('build/testkey-rom.rom', root)));
    const {M, h, run} = await boot({upper0: fixture});
    run(5);
    assert.equal(M._bw_mem_read(h, 0x4000), 0, 'ESC up');
    M._bw_key_down(h, 0x03); // chips: ESC is key code 3
    run(5);
    assert.equal(M._bw_mem_read(h, 0x4000), 1, 'ESC down');
    M._bw_key_up(h, 0x03);
    run(5);
    assert.equal(M._bw_mem_read(h, 0x4000), 0, 'ESC up again');
    assert.deepEqual([M._bw_mem_read(h, 0x4001), M._bw_mem_read(h, 0x4002)], [4, 3], 'cursor column 4, row 3');
});

// A front end that taps ESC holds it for a frame or two. A program that
// looks at the key less often than that (BASIC between long statements)
// must still see the tap: KM TEST KEY reports a key that went down since it
// was last asked about that key once, even when the key is up again.
test('KM TEST KEY reports a short tap made between two polls, once', async () => {
    const fixture = new Uint8Array(await readFile(new URL('build/poll-rom.rom', root)));
    const {M, h, run} = await boot({upper0: fixture});
    const ask = request => {
        const done = M._bw_mem_read(h, 0x4001);
        M._bw_mem_write(h, 0x4003, request);
        run(1);
        assert.equal(M._bw_mem_read(h, 0x4001), (done + 1) & 255, 'the request was served');
        return M._bw_mem_read(h, 0x4000);
    };
    run(5);
    assert.equal(ask(1), 0, 'ESC up');
    M._bw_key_down(h, 0x03); // chips: ESC is key code 3
    run(1);
    M._bw_key_up(h, 0x03);
    run(10);
    assert.equal(ask(1), 1, 'the tap, released long ago, is reported');
    assert.equal(ask(1), 0, 'once');
    M._bw_key_down(h, 0x03);
    run(3);
    assert.equal(ask(1), 1, 'held: down');
    assert.equal(ask(1), 1, 'still down');
    M._bw_key_up(h, 0x03);
    run(5);
    assert.equal(ask(1), 0, 'released after it was reported: up');
    M._bw_key_down(h, 0x03);
    run(1);
    M._bw_key_up(h, 0x03);
    run(5);
    ask(2);
    assert.equal(ask(1), 0, 'KM FLUSH forgets an unreported tap');
    M._bw_key_down(h, 0x03);
    run(1);
    M._bw_key_up(h, 0x03);
    run(5);
    ask(3);
    assert.equal(M._bw_mem_read(h, 0x4002), 0xFC, 'KM WAIT CHAR reads the tap as &FC');
    assert.equal(ask(1), 0, 'a key KM WAIT CHAR has read is not reported as a tap as well');
});

test('SOUND QUEUE plays a tone for its duration and queues a second one behind it', async () => {
    const fixture = new Uint8Array(await readFile(new URL('build/sound-rom.rom', root)));
    const {M, h, run} = await boot({upper0: fixture});
    M._bw_audio_clear(h);
    run(5);
    assert.deepEqual([M._bw_mem_read(h, 0x4000), M._bw_mem_read(h, 0x4001)], [1, 1], 'both queued');
    const level = () => {
        const n = M._bw_audio_count(h);
        const ptr = M._bw_audio_ptr(h) >> 2;
        const samples = M.HEAPF32.subarray(ptr, ptr + n);
        const mean = samples.reduce((a, b) => a + b, 0) / Math.max(n, 1);
        const spread = Math.sqrt(samples.reduce((a, b) => a + (b - mean) ** 2, 0) / Math.max(n, 1));
        M._bw_audio_clear(h);
        return spread;
    };
    level();
    run(3);
    assert.ok(level() > 0.01, 'a tone while the first note lasts');
    run(2);
    level();
    run(3);
    assert.ok(level() > 0.01, 'the second note follows (after 0.2 s)');
    run(10);
    level();
    run(5);
    assert.ok(level() < 0.001, 'silent after 0.4 s');
});

test('TXT SET PEN and TXT SET PAPER colour text, clearing and scrolling', async () => {
    const fixture = new Uint8Array(await readFile(new URL('build/pen-rom.rom', root)));
    const {M, h, run} = await boot({upper0: fixture});
    run(25);    // a full-screen clear and a scroll take about 0.1 s each
    // mode 1 bytes of a character with its set pixels in `pen`, the rest in `paper`
    const penByte = p => (p & 1 ? 0xF0 : 0) | (p & 2 ? 0x0F : 0);
    const coloured = (ch, pen, paper) => expected(ch).map(pair => pair.map(b => {
        const bits = b | (b >> 4);     // the glyph's four pixels in both nibbles
        return (bits & penByte(pen)) | (~bits & 0xFF & penByte(paper));
    }));
    // row 3 (index 2) scrolled up to index 1
    assert.deepEqual(cell(M, h, 0, 1), coloured('A', 2, 1), 'A: pen 2 on paper 1');
    assert.deepEqual(cell(M, h, 1, 1), coloured('B', 3, 0), 'B: pen 3 on paper 0');
    assert.deepEqual(cell(M, h, 5, 1), coloured(' ', 1, 1), 'cleared in paper 1');
    assert.deepEqual(cell(M, h, 5, 23), coloured(' ', 1, 1), 'row above the new one still paper 1');
    assert.deepEqual(cell(M, h, 0, 24), coloured('C', 1, 0), 'C: pen 1 on paper 0');
    assert.deepEqual(cell(M, h, 5, 24), coloured(' ', 1, 0), 'scrolled-in row in paper 0');
});
