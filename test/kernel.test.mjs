// SPDX-License-Identifier: BSD-3-Clause
// The memory map of the 6128 and the kernel's ROM handling: how a foreground
// ROM is entered (the memory pool and static area it is given, which the
// firmware must leave alone), the high kernel jumpblock at &B900 and the
// low kernel restarts (test/fixtures/entry-rom.s, hk-rom.s).
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {boot, fixture, root} from './lib.mjs';

const fill = a => (a * 7 + (a >> 8)) & 0xFF;

test('a foreground ROM is entered as documented, and RAM below &B100 is left to it', async () => {
    // Every byte of the memory pool (&0040-&ABFF) and the static area
    // (&AC00-&B0FF) gets a pattern before the first instruction; only the
    // fixture's own result bytes (&4000-&40FF) may change.
    const ram = {0x3FFF: 0x5A};
    for (let a = 0x0040; a <= 0xB0FF; a++) if ((a & 0xFF00) !== 0x4000 && a !== 0x3FFF) ram[a] = fill(a);
    const s = await boot({upper0: await fixture('entry-rom'), ram, frames: 60});
    assert.equal(s.peek(0x40FF), 0xAA, 'the fixture ran to its end');
    const w = a => s.peek(a) | s.peek(a + 1) << 8;
    assert.equal(w(0x4000), 0xC000, 'SP = &C000');
    assert.equal(w(0x4002), 0xB0FF, 'BC = &B0FF, the highest usable byte');
    assert.equal(w(0x4004), 0x0040, 'DE = &0040, the lowest byte of the memory pool');
    assert.equal(w(0x4006), 0xABFF, 'HL = &ABFF, the highest byte of the memory pool');
    assert.equal(s.peek(0x4008), 0x5A, 'the lower ROM is off (RAM at &3FFF)');
    assert.equal(s.peek(0x4009), 0xC3, 'the upper ROM is on');
    const changed = [];
    for (let a = 0x0040; a <= 0xB0FF; a++) if (a in ram && s.peek(a) !== ram[a]) changed.push(a);
    assert.deepEqual(changed.slice(0, 8).map(a => a.toString(16)), [], 'the firmware wrote nothing below &B100');
});

test('the high kernel jumpblock and the low kernel restarts', async () => {
    const s = await boot({upper0: await fixture('hk-rom'), ram: {0x3FFF: 0x5A}, frames: 0});
    const rom1 = new Uint8Array(0x4000);
    rom1.set([1, 5, 6, 0]);
    const p = s.M._malloc(rom1.length);
    s.M.HEAPU8.set(rom1, p);
    assert.equal(s.M._bw_cpc_set_upper_rom(s.h, 1, p, rom1.length), 1);
    s.run(30);
    const r = n => s.peek(0x4000 + n), w = n => r(n) | r(n + 1) << 8;
    assert.equal(r(0xFF), 0xAA, 'the fixture ran to its end');
    const lower = new Uint8Array(await readFile(new URL('build/cpc-firmware.rom', root)));
    assert.equal(r(0), 0x5A, 'lower ROM off on entry');
    assert.equal(r(1) & 0x0C, 0x04, 'KL L ROM ENABLE: previous state, lower off and upper on');
    assert.equal(r(2), lower[0x3FFF], 'KL L ROM ENABLE: the ROM is read at &3FFF');
    assert.equal(r(3), 0x5A, 'KL ROM RESTORE: off again');
    assert.equal(r(4) & 0x0C, 0x04, 'KL L ROM DISABLE: previous state');
    assert.equal(r(5) & 0x0C, 0x04, 'KL U ROM DISABLE: previous state');
    assert.equal(r(6), 0, 'KL U ROM DISABLE: screen RAM at &C006');
    assert.equal(r(7) & 0x0C, 0x0C, 'KL U ROM ENABLE: previous state, both off');
    assert.equal(r(8), 0xC3, 'KL U ROM ENABLE: the ROM at &C006 again');
    assert.equal(r(9), 0, 'KL CURR SELECTION: ROM 0');
    assert.deepEqual([r(10), r(11), r(12), r(13)], [0, 7, 9, 0], 'KL PROBE ROM 0: class, mark, version; C kept');
    assert.deepEqual([r(14), r(15), r(16)], [1, 5, 6], 'KL PROBE ROM 1');
    assert.equal(r(17), 0, 'KL ROM SELECT: C = the previous ROM');
    assert.equal(r(18) & 0x0C, 0x04, 'KL ROM SELECT: B = the previous state');
    assert.equal(r(19), 5, 'KL ROM SELECT: ROM 1 at &C000');
    assert.equal(r(20), 1, 'KL CURR SELECTION after it');
    assert.equal(r(21), 1, 'KL ROM DESELECT: C = the ROM that was selected');
    assert.equal(r(22), 7, 'KL ROM DESELECT: ROM 0 again');
    assert.deepEqual([...Array(6)].map((_, i) => s.peek(0x5E00 + i)), [1, 2, 3, 4, 5, 6], 'KL LDIR copies');
    assert.deepEqual([w(23), w(25), w(27), r(37)], [0x5D06, 0x5E06, 0, 0x42], 'KL LDIR: HL, DE, BC as LDIR leaves them; A kept');
    assert.equal(r(29), 0x77, 'KL LDIR reads RAM under the upper ROM');
    assert.equal(r(30), 0x5A, 'KL LDIR reads RAM under the lower ROM');
    assert.deepEqual([...Array(6)].map((_, i) => s.peek(0x5E10 + i)), [1, 2, 3, 4, 5, 6], 'KL LDDR copies');
    assert.deepEqual([w(31), w(33), w(35)], [0x5CFF, 0x5E0F, 0], 'KL LDDR: HL, DE, BC as LDDR leaves them');
    assert.equal(r(38), 0, 'KL POLL SYNCHRONOUS: nothing pending');
    assert.equal(r(39), 1, 'KL SCAN NEEDED: the next tick scans the keyboard');
    assert.equal(r(40), 1, 'a LOW JUMP entry works with the lower ROM off');
    assert.equal(r(41), 0x5A, 'and turns it off again');
    assert.equal(r(42), 0xC3, 'and the upper ROM on again');
    assert.equal(r(43), 0x5A, 'KL LOW PCHL: the L bit runs the target with the lower ROM off');
    assert.equal(r(44), 0x5A, 'RST 1 LOW JUMP: the same');
    assert.ok(w(50) - w(48) >= 12, 'interrupts run while the lower ROM is off');
    assert.equal(r(46), 0x5A, 'RST 4 RAM LAM reads RAM under the lower ROM');
    assert.equal(r(47), 0x33, 'PCBC INSTRUCTION');
    assert.equal(r(52), 0x44, 'PCHL INSTRUCTION');
});
