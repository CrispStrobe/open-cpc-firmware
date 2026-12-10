// SPDX-License-Identifier: BSD-3-Clause
// Run a script of firmware calls through test/fixtures/call-rom.s:
//   const r = await calls([['GRA_SET_ORIGIN', {de: 100, hl: 50}], ...], {ram, frames})
// Each call is [entry name or address, registers {a, bc, de, hl, b, c, d, e,
// h, l}]; ['WAIT', n] waits n/50 s; [address, regs] calls any address. Returns the machine (lib.mjs boot()) and
// results[i] = {a, f, carry, zero, bc, de, hl, b, c, d, e, h, l}. every(s) runs after each frame.
import assert from 'node:assert/strict';
import {boot, fixture} from './lib.mjs';

export const FW = {
    KM_READ_CHAR: 0xBB09, KM_TEST_KEY: 0xBB1E, KM_GET_JOYSTICK: 0xBB24, TXT_OUTPUT: 0xBB5A,
    TXT_WR_CHAR: 0xBB5D, TXT_SET_GRAPHIC: 0xBB63, TXT_WIN_ENABLE: 0xBB66, TXT_GET_WINDOW: 0xBB69,
    TXT_CLEAR_WINDOW: 0xBB6C, TXT_SET_CURSOR: 0xBB75, TXT_GET_CURSOR: 0xBB78, TXT_SET_PEN: 0xBB90,
    TXT_GET_PEN: 0xBB93, TXT_SET_PAPER: 0xBB96, TXT_GET_PAPER: 0xBB99, TXT_SET_BACK: 0xBB9F,
    TXT_GET_MATRIX: 0xBBA5, TXT_SET_MATRIX: 0xBBA8, TXT_SET_M_TABLE: 0xBBAB, TXT_GET_M_TABLE: 0xBBAE,
    TXT_STR_SELECT: 0xBBB4, GRA_MOVE_ABSOLUTE: 0xBBC0, GRA_MOVE_RELATIVE: 0xBBC3, GRA_ASK_CURSOR: 0xBBC6,
    GRA_SET_ORIGIN: 0xBBC9, GRA_GET_ORIGIN: 0xBBCC, GRA_WIN_WIDTH: 0xBBCF, GRA_WIN_HEIGHT: 0xBBD2,
    GRA_GET_W_WIDTH: 0xBBD5, GRA_GET_W_HEIGHT: 0xBBD8, GRA_CLEAR_WINDOW: 0xBBDB, GRA_SET_PEN: 0xBBDE,
    GRA_GET_PEN: 0xBBE1, GRA_SET_PAPER: 0xBBE4, GRA_GET_PAPER: 0xBBE7, GRA_PLOT_ABSOLUTE: 0xBBEA,
    GRA_PLOT_RELATIVE: 0xBBED, GRA_TEST_ABSOLUTE: 0xBBF0, GRA_TEST_RELATIVE: 0xBBF3,
    GRA_LINE_ABSOLUTE: 0xBBF6, GRA_LINE_RELATIVE: 0xBBF9, GRA_WR_CHAR: 0xBBFC, SCR_SET_MODE: 0xBC0E,
    SCR_SET_INK: 0xBC32, SCR_GET_INK: 0xBC35, SCR_SET_BORDER: 0xBC38, SCR_GET_BORDER: 0xBC3B,
    SCR_SET_FLASHING: 0xBC3E, SCR_GET_FLASHING: 0xBC41, SCR_ACCESS: 0xBC59, SOUND_QUEUE: 0xBCAA,
    SOUND_CHECK: 0xBCAD, SOUND_RELEASE: 0xBCB3, SOUND_HOLD: 0xBCB6, SOUND_CONTINUE: 0xBCB9,
    MC_WAIT_FLYBACK: 0xBD19, KM_FLUSH: 0xBD3D, GRA_SET_BACK: 0xBD46, GRA_FILL: 0xBD52,
    KM_INITIALISE: 0xBB00, KM_RESET: 0xBB03, KM_WAIT_KEY: 0xBB18, KM_READ_KEY: 0xBB1B, KM_ARM_BREAK: 0xBB45,
    KM_DISARM_BREAK: 0xBB48, TXT_INITIALISE: 0xBB4E, TXT_RESET: 0xBB51, TXT_INVERSE: 0xBB9C,
    GRA_INITIALISE: 0xBBBA, GRA_RESET: 0xBBBD, SCR_INITIALISE: 0xBBFF, SCR_RESET: 0xBC02, SCR_GET_MODE: 0xBC11,
    CAS_INITIALISE: 0xBC65, CAS_NOISY: 0xBC6B, CAS_START_MOTOR: 0xBC6E, CAS_STOP_MOTOR: 0xBC71,
    MC_JUMP_RESTORE: 0xBD37, MC_SET_MODE: 0xBD1C, MC_SET_INKS: 0xBD25, TXT_RD_CHAR: 0xBB60, TXT_CUR_ON: 0xBB81,
};

const s16 = v => v & 0xFFFF;

export function script (list) {
    const ram = {};
    let a = 0x4100;
    const put = v => { ram[a++] = v & 0xFF; };
    for (const [name, r = {}] of list) {
        if (name === 'WAIT') { put(1); put(0); put(r); for (let i = 0; i < 6; i++) put(0); continue; }
        const addr = typeof name === 'number' ? name : FW[name];
        assert.ok(addr, `unknown entry ${name}`);
        const bc = r.bc ?? ((r.b ?? 0) << 8 | (r.c ?? 0));
        const de = r.de ?? ((r.d ?? 0) << 8 | (r.e ?? 0));
        const hl = r.hl ?? ((r.h ?? 0) << 8 | (r.l ?? 0));
        put(addr); put(addr >> 8); put(r.a ?? 0);
        put(s16(bc)); put(s16(bc) >> 8); put(s16(de)); put(s16(de) >> 8); put(s16(hl)); put(s16(hl) >> 8);
    }
    put(0); put(0);
    return ram;
}

// before(s) runs after the machine is created, before the first frame; the
// machine then runs until the script ends (at most maxFrames 1/50 s).
export async function calls (list, {ram = {}, maxFrames = 1000, before, every} = {}) {
    const s = await boot({upper0: await fixture('call-rom'), ram: {...script(list), ...ram}, frames: 0});
    if (before) await before(s);
    for (let i = 0; i < maxFrames && s.peek(0x40FF) !== 0xAA; i++) { s.run(1); every?.(s); }
    assert.equal(s.peek(0x40FF), 0xAA, 'the script ran to its end');
    const results = list.map((_, i) => {
        const b = k => s.peek(0x4800 + 8 * i + k);
        const r = {a: b(0), f: b(1), c: b(2), b: b(3), e: b(4), d: b(5), l: b(6), h: b(7)};
        return {...r, carry: r.f & 1, zero: (r.f >> 6) & 1, bc: r.b << 8 | r.c, de: r.d << 8 | r.e, hl: r.h << 8 | r.l,
            sde: ((r.d << 8 | r.e) << 16) >> 16, shl: ((r.h << 8 | r.l) << 16) >> 16};
    });
    return {s, results};
}
