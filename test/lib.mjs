// SPDX-License-Identifier: BSD-3-Clause
// Shared test helpers: boot the firmware (and an upper ROM) on the
// floooh/chips CPC 6128 core and read the screen in any mode.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import path from 'node:path';

const chipsDir = process.env.BW_CHIPS;
export const root = new URL('../', import.meta.url);
export const font = await readFile(new URL('font/charset.bin', root));
export const extRom = new Uint8Array(await readFile(new URL('build/cpc-ext.rom', root)));
export const fixture = async name => new Uint8Array(await readFile(new URL(`build/${name}.rom`, root)));

// boot({upper0, ram: {address: byte}}): RAM bytes are written before the
// first instruction runs (the firmware leaves &4000 alone).
export async function boot ({upper0, ram = {}, frames = 10, ext = true} = {}) {
    if (!chipsDir) throw new Error('Set BW_CHIPS to the chips dist/web directory.');
    const {default: create} = await import(pathToFileURL(path.join(chipsDir, 'bw-chips.mjs')).href);
    const M = await create();
    const rom = new Uint8Array(await readFile(new URL('build/cpc-firmware.rom', root)));
    const put = bytes => { const p = M._malloc(bytes.length); M.HEAPU8.set(bytes, p); return p; };
    const empty = new Uint8Array(0x4000);
    const h = M._bw_create(1, put(rom), rom.length, put(empty), empty.length, 0, 0, 44100);
    assert.ok(h, M.UTF8ToString(M._bw_last_error()));
    if (upper0) assert.equal(M._bw_cpc_set_upper_rom(h, 0, put(upper0), upper0.length), 1);
    // the extension ROM (build/cpc-ext.rom) in slot 7, as the firmware is meant to be used
    if (ext) assert.equal(M._bw_cpc_set_upper_rom(h, 7, put(extRom), extRom.length), 1);
    for (const [a, v] of Object.entries(ram)) M._bw_mem_write(h, +a, v);
    const run = n => { for (let i = 0; i < n; i++) M._bw_exec(h, 20000); };
    run(frames);
    const peek = a => M._bw_mem_read(h, a);
    return {M, h, run, peek, ...screen(M, h)};
}

// Screen RAM is bank 3 (&C000-&FFFF), read raw (the CPU sees the upper ROM
// there while a ROM runs). Pixel decoding follows the published screen
// layout, written out bit by bit here independently of the firmware:
//   mode 2: pixel i of a byte is bit 7-i
//   mode 1: pixel i: pen bit 0 = bit 7-i, pen bit 1 = bit 3-i
//   mode 0: pixel i (0 left, 1 right): pen bits 0,1,2,3 = bits 7-i, 3-i, 5-i, 1-i
export function screen (M, h) {
    const byte = address => M.HEAPU8[M._bw_ram_ptr(h) + 3 * 0x4000 + (address - 0xC000)];
    // pixel (x, line from the top) in the given mode -> pen
    const pixelTop = (mode, x, line) => {
        const base = 0xC000 + (line & 7) * 0x800 + (line >> 3) * 80;
        if (mode === 2) return (byte(base + (x >> 3)) >> (7 - (x & 7))) & 1;
        if (mode === 1) {
            const b = byte(base + (x >> 2)), i = x & 3;
            return ((b >> (7 - i)) & 1) | (((b >> (3 - i)) & 1) << 1);
        }
        const b = byte(base + (x >> 1)), i = x & 1;
        return ((b >> (7 - i)) & 1) | (((b >> (3 - i)) & 1) << 1) |
            (((b >> (5 - i)) & 1) << 2) | (((b >> (1 - i)) & 1) << 3);
    };
    // pixel (x, y from the bottom, 0..199)
    const pixel = (mode, x, y) => pixelTop(mode, x, 199 - y);
    // pens of the 8x8 cell at (col, row), from 0; every mode has 8 pixels a cell
    const cellPens = (mode, col, row) => Array.from({length: 8}, (_, l) =>
        Array.from({length: 8}, (_, i) => pixelTop(mode, col * 8 + i, row * 8 + l)));
    // the glyph rows of a cell: set where the pixel is not `paper`
    const cellBits = (mode, col, row, paper = 0) => cellPens(mode, col, row).map(r =>
        r.reduce((v, p, i) => v | (p !== paper ? 0x80 >> i : 0), 0));
    return {byte, pixel, pixelTop, cellPens, cellBits};
}

export const glyph = ch => Array.from(font.slice(ch.charCodeAt(0) * 8, ch.charCodeAt(0) * 8 + 8));
