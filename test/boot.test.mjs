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

async function boot () {
    if (!chipsDir) throw new Error('Set BW_CHIPS to the chips dist/web directory.');
    const {default: create} = await import(pathToFileURL(path.join(chipsDir, 'bw-chips.mjs')).href);
    const M = await create();
    const rom = new Uint8Array(await readFile(new URL('build/cpc-firmware.rom', root)));
    const put = bytes => { const p = M._malloc(bytes.length); M.HEAPU8.set(bytes, p); return p; };
    const empty = new Uint8Array(0x4000);
    const h = M._bw_create(1, put(rom), rom.length, put(empty), empty.length, 0, 0, 44100);
    assert.ok(h, M.UTF8ToString(M._bw_last_error()));
    const run = frames => { for (let i = 0; i < frames; i++) M._bw_exec(h, 20000); };
    run(10);
    return {M, h, run};
}

// Screen RAM bytes of the character cell at (col, row), one pair per pixel line.
const cell = (M, h, col, row) => Array.from({length: 8}, (_, line) => {
    const base = 0xC000 + line * 0x800 + row * 80 + col * 2;
    // RAM under the upper ROM area: read the raw bank (screen is RAM bank 3).
    return [M._bw_mem_read(h, base), M._bw_mem_read(h, base + 1)];
});
const font = await readFile(new URL('font/charset.bin', root));
const expected = ch => Array.from({length: 8}, (_, line) => {
    const row = font[ch.charCodeAt(0) * 8 + line];
    return [row & 0xF0, (row << 4) & 0xF0];
});

test('boots to its banner in its own font', async () => {
    const {M, h} = await boot();
    for (const [i, ch] of [...'Open CPC'].entries()) assert.deepEqual(cell(M, h, i, 0), expected(ch), ch);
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
    for (const address of [0xBB06, 0xBB09, 0xBB5A, 0xBB5D, 0xBB6C, 0xBB75, 0xBC0E, 0xBC32, 0xBC38, 0xBB00, 0xBDFD]) {
        assert.equal(M._bw_mem_read(h, address), 0xC3, `JP at ${address.toString(16)}`);
    }
    const target = a => M._bw_mem_read(h, a + 1) | M._bw_mem_read(h, a + 2) << 8;
    assert.notEqual(target(0xBB5A), target(0xBB00), 'TXT OUTPUT is implemented');
    assert.equal(target(0xBB03), target(0xBB00), 'unimplemented entries share the stub');
});
