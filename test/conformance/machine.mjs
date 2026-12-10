// SPDX-License-Identifier: BSD-3-Clause
// Run one conformance scenario on a CPC 6128 with a given lower ROM
// (firmware) and test/fixtures/call-rom.s in upper ROM 0, then capture what
// the scenario's outputs need: per-call registers, RAM, screen RAM and the
// emulator's register snapshot of the CRTC, gate array, PPI and sound chip.
// The lower ROM image comes from the caller; this file holds no ROM data.
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import path from 'node:path';
import {script} from '../calls.mjs';
import {fileHost} from '../hostfiles.mjs';
import {dataDisc} from './disc.mjs';

let module;
async function chips () {
    if (module) return module;
    const dir = process.env.BW_CHIPS;
    if (!dir) throw new Error('Set BW_CHIPS to the chips dist/web directory.');
    const create = (await import(pathToFileURL(path.join(dir, 'bw-chips.mjs')).href)).default;
    module = await create();
    if (!module._bw_dev_state) throw new Error('This chips build has no bw_dev_state (CrispStrobe/chips#1 or later needed).');
    return module;
}

const callRom = new URL('../../build/call-rom.rom', import.meta.url);
let callRomBytes;

// scenario: {calls: [[entry|address, regs]...], ram: {addr: byte} or
// [[addr, bytes[]]...], keys: [[frame, chipsKey, down]], joystick: [[frame, mask]],
// maxFrames, files: [[name, bytes]...]}. With files, the original firmware
// gets AMSDOS (sc.amsdos) in upper ROM 7 and the files on a disc in drive A;
// this firmware gets them from a host serving its file doorbell.
export async function runScenario (lowerRom, sc) {
    const M = await chips();
    const ptrs = [];
    callRomBytes ??= new Uint8Array(await readFile(callRom));
    const put = bytes => { const p = M._malloc(bytes.length); M.HEAPU8.set(bytes, p); ptrs.push(p); return p; };
    const empty = new Uint8Array(0x4000);
    const h = M._bw_create(1, put(lowerRom), lowerRom.length, put(empty), empty.length, 0, 0, 44100);
    if (!h) throw new Error(M.UTF8ToString(M._bw_last_error()));
    M._bw_cpc_set_upper_rom(h, 0, put(callRomBytes), callRomBytes.length);
    // this firmware's extension ROM in slot 7 (the original gets none there);
    // call-rom.s starts it with KL ROM WALK
    if (sc.ext) M._bw_cpc_set_upper_rom(h, 7, put(sc.ext), sc.ext.length);
    let host = null;
    if (sc.files && sc.amsdos) {
        M._bw_cpc_set_upper_rom(h, 7, put(sc.amsdos), sc.amsdos.length);
        const dsk = dataDisc(new Map(sc.files));
        if (!M._bw_cpc_insert_disc(h, put(dsk), dsk.length)) throw new Error('the disc image was refused');
    } else if (sc.files) {
        host = fileHost(a => M._bw_mem_read(h, a), (a, v) => M._bw_mem_write(h, a, v), new Map(sc.files.map(([n, b]) => [n, Uint8Array.from(b)])));
    }
    const list = sc.calls.map(([e, r]) => [e, r]);
    for (const [a, v] of Object.entries(script(list))) M._bw_mem_write(h, +a, v);
    for (const [a, bytes] of ramList(sc.ram)) bytes.forEach((v, i) => M._bw_mem_write(h, a + i, v));
    const max = sc.maxFrames ?? 90 + sc.calls.reduce((n, [e, r]) => n + (e === 'WAIT' ? r : 0), 0);
    let frame = 0;
    const done = () => M._bw_mem_read(h, 0x40FF) === 0xAA;
    for (; frame < max && !done(); frame++) {
        for (const [f, key, down] of sc.keys ?? []) if (f === frame) (down ? M._bw_key_down : M._bw_key_up)(h, key);
        for (const [f, mask] of sc.joystick ?? []) if (f === frame) M._bw_joystick(h, mask, 0);
        M._bw_exec(h, 20000);
        host?.serve();
    }
    // let the machine settle a frame (sound chip writes happen in the interrupt)
    for (let i = 0; i < (sc.settle ?? 1); i++) M._bw_exec(h, 20000);
    const timeout = !done();
    const ram = M.HEAPU8.slice(M._bw_ram_ptr(h), M._bw_ram_ptr(h) + 0x10000);
    const dp = M._malloc(64);
    ptrs.push(dp);
    M._bw_dev_state(h, dp, 64);
    const dev = M.HEAPU8.slice(dp, dp + 64);
    const r = list.map((_, i) => {
        const b = k => ram[0x4800 + 8 * i + k];
        const x = {a: b(0), f: b(1), c: b(2), b: b(3), e: b(4), d: b(5), l: b(6), h: b(7)};
        const w = (hi, lo) => hi << 8 | lo;
        return {...x, carry: x.f & 1, zero: (x.f >> 6) & 1, bc: w(x.b, x.c), de: w(x.d, x.e), hl: w(x.h, x.l),
            sde: (w(x.d, x.e) << 16) >> 16, shl: (w(x.h, x.l) << 16) >> 16};
    });
    M._bw_destroy(h);
    for (const p of ptrs) M._free(p);
    const t = {};
    sc.calls.forEach(([, , tag], i) => { if (tag) t[tag] = r[i]; });
    return {timeout, frames: frame, r, t, ram, dev, files: host?.files, ...view(ram, dev)};
}

function ramList (ram = []) {
    if (Array.isArray(ram)) return ram;
    return Object.entries(ram).map(([a, v]) => [+a, [v]]);
}

// Screen helpers over the captured RAM (screen at &C000, the published layout).
function view (ram, dev) {
    const peek = a => ram[a & 0xFFFF];
    const peek16 = a => ram[a] | ram[a + 1] << 8;
    const screen = () => ram.subarray(0xC000, 0x10000);
    const pixelTop = (mode, x, line) => {
        const base = 0xC000 + (line & 7) * 0x800 + (line >> 3) * 80;
        if (mode === 2) return (ram[base + (x >> 3)] >> (7 - (x & 7))) & 1;
        if (mode === 1) {
            const b = ram[base + (x >> 2)], i = x & 3;
            return ((b >> (7 - i)) & 1) | (((b >> (3 - i)) & 1) << 1);
        }
        const b = ram[base + (x >> 1)], i = x & 1;
        return ((b >> (7 - i)) & 1) | (((b >> (3 - i)) & 1) << 1) |
            (((b >> (5 - i)) & 1) << 2) | (((b >> (1 - i)) & 1) << 3);
    };
    const pixel = (mode, x, y) => pixelTop(mode, x, 199 - y);
    // count of pixels (whole screen, given mode) that are not pen 0
    const lit = mode => {
        const w = [160, 320, 640][mode];
        let n = 0;
        for (let y = 0; y < 200; y++) for (let x = 0; x < w; x++) if (pixelTop(mode, x, y)) n++;
        return n;
    };
    const cell = (mode, col, row) => Array.from({length: 8}, (_, l) =>
        Array.from({length: 8}, (_, i) => pixelTop(mode, col * 8 + i, row * 8 + l)).join('')).join('/');
    const hash = bytes => { let x = 2166136261; for (const b of bytes) { x ^= b; x = Math.imul(x, 16777619) >>> 0; } return x.toString(16); };
    return {peek, peek16, screen, pixel, pixelTop, lit, cell, hash,
        crtc: i => dev[i], gaMode: () => dev[20] & 3, border: () => dev[21], ink: i => dev[22 + i],
        romSelect: () => dev[39], ramConfig: () => dev[40], ppiC: () => dev[43], psg: i => dev[48 + i]};
}
