// SPDX-License-Identifier: BSD-3-Clause
// Conformance scenarios for every documented CPC 6128 firmware entry: the
// main jumpblock (&BB00-&BD5B), the firmware indirections (&BDCD-&BDF4) and
// the high kernel jumpblock (&B900-&B92A). Addresses, entry and exit
// conditions follow the published firmware interface (SOFT 968, section 15
// onwards). Each scenario is a script of calls run by test/fixtures/call-rom.s
// on both firmwares; its outputs name exactly what is compared, and only
// what the interface documents (registers and flags named in the exit
// conditions, state read back through documented getters, screen memory in
// the published layout, and hardware state the entry is documented to set).
// Text is compared through TXT RD CHAR or user-defined characters, never
// through font pixels, since the two firmwares have different fonts.
import {withHeader} from '../hostfiles.mjs';

const A = {};
const entries = [];
const add = (addr, name, group, scenarios, note) => {
    A[name] = addr;
    entries.push({addr, name, group, scenarios: scenarios ?? [], note});
};
export {entries, A as ADDR};

// ---- helpers ----------------------------------------------------------------
const M1 = ['SCR_SET_MODE', {a: 1}];
const s = (calls, out, extra = {}) => ({calls, out, ...extra});
const o = (label, fn) => [label, fn];
// shown in the report, not scored (an undocumented detail worth seeing)
const info = (label, fn) => [label, fn, {info: true}];
const reg = (tag, ...k) => m => k.length === 1 ? m.t[tag]?.[k[0]] : k.map(x => m.t[tag]?.[x]);
const near = (v, want, tol) => Math.abs(v - want) <= tol;
// RAM areas used by scenarios (the firmwares keep &4000-&7FFF untouched)
const EVT = 0x5100;         // routine: count calls in the word at &5180
const COUNT = 0x5180;
const evtCode = [EVT, [0x2A, 0x80, 0x51, 0x23, 0x22, 0x80, 0x51, 0xC9]];
const bytes = (addr, list) => [addr, list];
const str = t => [...t].map(c => c.charCodeAt(0));
// a solid user-defined character 255 (matrix table at &5800, from char 255)
const solid255 = [
    ['TXT_SET_M_TABLE', {de: 255, hl: 0x5800}],
    ['TXT_SET_MATRIX', {a: 255, hl: 0x5810}],
];
const solidRam = [bytes(0x5810, [0xFF, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0xFF])];
const scr = m => m.hash(m.screen());
const scrLabel = 'screen memory &C000-&FFFF (published layout)';
const KEY_A = 0x61;         // emulator key code of the A key (key number 69)
const KEY_ESC = 0x03;

// ---- Key Manager ------------------------------------------------------------
add(0xBB00, 'KM_INITIALISE', 'KM', [
    s([['KM_SET_DELAY', {h: 5, l: 9}], ['KM_CHAR_RETURN', {a: 0x41}], ['KM_INITIALISE'],
        ['KM_GET_DELAY', {}, 'd'], ['KM_READ_CHAR', {}, 'r'], ['KM_GET_TRANSLATE', {a: 69}, 't'], ['KM_GET_STATE', {}, 'st']], [
        o('KM GET DELAY H,L back to the defaults', reg('d', 'h', 'l')),
        o('key buffer empty (KM READ CHAR carry false)', reg('r', 'carry')),
        o('translation table default (key 69)', reg('t', 'a')),
        o('shift and caps lock off (KM GET STATE)', reg('st', 'h', 'l')),
    ]),
]);
add(0xBB03, 'KM_RESET', 'KM', [
    s([['KM_CHAR_RETURN', {a: 0x41}], ['KM_RESET'], ['KM_READ_CHAR', {}, 'r']], [
        o('key buffer emptied (KM READ CHAR carry false)', reg('r', 'carry')),
    ]),
]);
add(0xBB06, 'KM_WAIT_CHAR', 'KM', [
    s([['KM_CHAR_RETURN', {a: 0x58}], ['KM_WAIT_CHAR', {}, 'w']], [
        o('returned character: A, carry true', reg('w', 'a', 'carry')),
    ]),
    s([['KM_FLUSH'], ['KM_WAIT_CHAR', {}, 'w']], [
        o('typed key "a": A, carry true', reg('w', 'a', 'carry')),
    ], {keys: [[40, KEY_A, true], [44, KEY_A, false]]}),
]);
add(0xBB09, 'KM_READ_CHAR', 'KM', [
    s([['KM_FLUSH'], ['KM_READ_CHAR', {a: 0x55}, 'r']], [o('empty buffer: carry false', reg('r', 'carry'))]),
    s([['KM_CHAR_RETURN', {a: 0x51}], ['KM_READ_CHAR', {}, 'r']], [o('returned character: A, carry', reg('r', 'a', 'carry'))]),
]);
add(0xBB0C, 'KM_CHAR_RETURN', 'KM', [
    s([['KM_CHAR_RETURN', {a: 0x7A}], ['KM_READ_CHAR', {}, 'r'], ['KM_READ_CHAR', {}, 'r2']], [
        o('character read back once: A, carry', reg('r', 'a', 'carry')),
        o('then the buffer is empty', reg('r2', 'carry')),
    ]),
]);
const expRam = [bytes(0x5900, str('ok!'))];
add(0xBB0F, 'KM_SET_EXPAND', 'KM', [
    s([['KM_SET_EXPAND', {b: 0x80, c: 3, hl: 0x5900}, 'x'], ['KM_CHAR_RETURN', {a: 0x80}],
        ['KM_READ_CHAR', {}, 'c1'], ['KM_READ_CHAR', {}, 'c2'], ['KM_READ_CHAR', {}, 'c3'], ['KM_READ_CHAR', {}, 'c4']], [
        o('carry true (expansion set)', reg('x', 'carry')),
        o('expansion token read as its string (A of three reads)', m => [m.t.c1.a, m.t.c2.a, m.t.c3.a]),
        o('then the buffer is empty', reg('c4', 'carry')),
    ], {ram: expRam}),
]);
add(0xBB12, 'KM_GET_EXPAND', 'KM', [
    s([['KM_SET_EXPAND', {b: 0x81, c: 3, hl: 0x5900}], ['KM_GET_EXPAND', {a: 0x81, l: 1}, 'g'], ['KM_GET_EXPAND', {a: 0x81, l: 5}, 'g2']], [
        o('character 1 of the expansion: A, carry true', reg('g', 'a', 'carry')),
        o('past the end: carry false', reg('g2', 'carry')),
    ], {ram: expRam}),
]);
add(0xBB15, 'KM_EXP_BUFFER', 'KM', [
    s([['KM_EXP_BUFFER', {de: 0x5A00, hl: 100}, 'b'], ['KM_SET_EXPAND', {b: 0x82, c: 3, hl: 0x5900}, 'x'], ['KM_GET_EXPAND', {a: 0x82, l: 0}, 'g']], [
        o('carry true (buffer accepted)', reg('b', 'carry')),
        o('expansions usable in the new buffer', m => [m.t.x.carry, m.t.g.a, m.t.g.carry]),
    ], {ram: expRam}),
]);
add(0xBB18, 'KM_WAIT_KEY', 'KM', [
    s([['KM_FLUSH'], ['KM_WAIT_KEY', {}, 'w']], [o('typed key "a": A, carry true', reg('w', 'a', 'carry'))],
        {keys: [[40, KEY_A, true], [44, KEY_A, false]]}),
]);
add(0xBB1B, 'KM_READ_KEY', 'KM', [
    s([['KM_FLUSH'], ['KM_READ_KEY', {}, 'r']], [o('empty: carry false', reg('r', 'carry'))]),
    s([['KM_CHAR_RETURN', {a: 0x52}], ['KM_READ_KEY', {}, 'r']], [o('A, carry true', reg('r', 'a', 'carry'))]),
]);
add(0xBB1E, 'KM_TEST_KEY', 'KM', [
    s([['WAIT', 3], ['KM_TEST_KEY', {a: 69}, 'k'], ['KM_TEST_KEY', {a: 50}, 'n']], [
        o('held key: zero false; C bits 5 and 7 (shift, control)', m => [m.t.k.zero, m.t.k.c & 0xA0]),
        o('key up: zero true', reg('n', 'zero')),
    ], {keys: [[30, KEY_A, true]]}),
]);
add(0xBB21, 'KM_GET_STATE', 'KM', [
    s([['KM_GET_STATE', {}, 'a'], ['KM_SET_LOCKS', {h: 0xFF, l: 0}], ['KM_GET_STATE', {}, 'b']], [
        o('default H (caps lock), L (shift lock)', reg('a', 'h', 'l')),
        o('after KM SET LOCKS', reg('b', 'h', 'l')),
    ]),
]);
add(0xBB24, 'KM_GET_JOYSTICK', 'KM', [
    s([['WAIT', 3], ['KM_GET_JOYSTICK', {}, 'j']], [
        o('H (joystick 0), A (= H)', m => [m.t.j.h, m.t.j.a]),
    ], {joystick: [[30, 0x11]]}),
    s([['KM_GET_JOYSTICK', {}, 'j']], [o('nothing pressed: H, L', reg('j', 'h', 'l'))]),
]);
// every key number (0-79): the defaults are the published tables
const keys = Array.from({length: 80}, (_, k) => k);
const keysLabel = 'keys 0-79';
add(0xBB27, 'KM_SET_TRANSLATE', 'KM', [
    s([['KM_SET_TRANSLATE', {a: 69, b: 0x5A}], ['KM_GET_TRANSLATE', {a: 69}, 'g'], ['KM_FLUSH'], ['WAIT', 3], ['KM_READ_CHAR', {}, 'r']], [
        o('KM GET TRANSLATE reads it back', reg('g', 'a')),
        o('typing the key gives it', reg('r', 'a', 'carry')),
    ], {keys: [[36, KEY_A, true], [40, KEY_A, false]]}),
]);
add(0xBB2A, 'KM_GET_TRANSLATE', 'KM', [
    s(keys.map(k => ['KM_GET_TRANSLATE', {a: k}, 'k' + k]), [
        o(`default translations of ${keysLabel}`, m => keys.map(k => m.t['k' + k].a)),
    ]),
]);
add(0xBB2D, 'KM_SET_SHIFT', 'KM', [
    s([['KM_SET_SHIFT', {a: 69, b: 0x23}], ['KM_GET_SHIFT', {a: 69}, 'g']], [o('KM GET SHIFT reads it back', reg('g', 'a'))]),
]);
add(0xBB30, 'KM_GET_SHIFT', 'KM', [
    s(keys.map(k => ['KM_GET_SHIFT', {a: k}, 'k' + k]), [
        o(`default shifted translations of ${keysLabel}`, m => keys.map(k => m.t['k' + k].a)),
    ]),
]);
add(0xBB33, 'KM_SET_CONTROL', 'KM', [
    s([['KM_SET_CONTROL', {a: 69, b: 0x19}], ['KM_GET_CONTROL', {a: 69}, 'g']], [o('KM GET CONTROL reads it back', reg('g', 'a'))]),
]);
add(0xBB36, 'KM_GET_CONTROL', 'KM', [
    s(keys.map(k => ['KM_GET_CONTROL', {a: k}, 'k' + k]), [
        o(`default control translations of ${keysLabel}`, m => keys.map(k => m.t['k' + k].a)),
    ]),
]);
add(0xBB39, 'KM_SET_REPEAT', 'KM', [
    s([['KM_SET_REPEAT', {a: 69, b: 0}], ['KM_GET_REPEAT', {a: 69}, 'g'], ['KM_SET_REPEAT', {a: 69, b: 0xFF}], ['KM_GET_REPEAT', {a: 69}, 'g2']], [
        o('repeat off: zero true', reg('g', 'zero')),
        o('repeat on: zero false', reg('g2', 'zero')),
    ]),
]);
add(0xBB3C, 'KM_GET_REPEAT', 'KM', [
    s(keys.map(k => ['KM_GET_REPEAT', {a: k}, 'k' + k]), [
        o(`default repeat flags (zero) of ${keysLabel}`, m => keys.map(k => m.t['k' + k].zero)),
    ]),
]);
add(0xBB3F, 'KM_SET_DELAY', 'KM', [
    s([['KM_SET_DELAY', {h: 20, l: 4}], ['KM_GET_DELAY', {}, 'g']], [o('KM GET DELAY H, L', reg('g', 'h', 'l'))]),
]);
add(0xBB42, 'KM_GET_DELAY', 'KM', [
    s([['KM_GET_DELAY', {}, 'g']], [o('defaults H (start delay), L (repeat period)', reg('g', 'h', 'l'))]),
]);
add(0xBB45, 'KM_ARM_BREAK', 'KM', [
    s([['KM_ARM_BREAK', {de: EVT, c: 0}], ['KM_FLUSH'], ['WAIT', 6], ['KM_READ_CHAR', {}, 'r1'], ['KM_READ_CHAR', {}, 'r2']], [
        o('ESC while armed: the characters read (A, carry of two reads)', m => [m.t.r1.a, m.t.r1.carry, m.t.r2.a, m.t.r2.carry]),
    ], {keys: [[40, KEY_ESC, true], [43, KEY_ESC, false]], ram: [evtCode]}),
]);
add(0xBB48, 'KM_DISARM_BREAK', 'KM', [
    s([['KM_ARM_BREAK', {de: EVT, c: 0}], ['KM_DISARM_BREAK'], ['KM_FLUSH'], ['WAIT', 6], ['KM_READ_CHAR', {}, 'r1'], ['KM_READ_CHAR', {}, 'r2']], [
        o('ESC while disarmed: the characters read', m => [m.t.r1.a, m.t.r1.carry, m.t.r2.carry]),
    ], {keys: [[40, KEY_ESC, true], [43, KEY_ESC, false]], ram: [evtCode]}),
]);
add(0xBB4B, 'KM_BREAK_EVENT', 'KM', [
    s([['KM_ARM_BREAK', {de: EVT, c: 0}], ['KM_FLUSH'], ['KM_BREAK_EVENT'], ['KM_READ_CHAR', {}, 'r'], ['KM_READ_CHAR', {}, 'r2'],
        ['KL_POLL_SYNCHRONOUS', {}, 'p'], ['KM_BREAK_EVENT'], ['KM_READ_CHAR', {}, 'r3']], [
        o('armed: the break marker is put in the buffer (A, carry), once', m => [m.t.r.a, m.t.r.carry, m.t.r2.carry]),
        o('the break event is pending (KL POLL SYNCHRONOUS carry true)', reg('p', 'carry')),
        o('and break is disarmed: a second call does nothing', reg('r3', 'carry')),
    ], {ram: [evtCode]}),
    s([['KM_ARM_BREAK', {de: EVT, c: 0}], ['KM_FLUSH'], ['KM_WAIT_CHAR', {}, 'r1'], ['KM_READ_CHAR', {}, 'r2'], ['KL_POLL_SYNCHRONOUS', {}, 'p']], [
        o('ESC typed with break armed: ESC then the break marker (A, carry of two reads); the event pending',
            m => [m.t.r1.a, m.t.r1.carry, m.t.r2.a, m.t.r2.carry, m.t.p.carry]),
    ], {keys: [[40, KEY_ESC, true], [43, KEY_ESC, false]], ram: [evtCode]}),
    s([['KM_DISARM_BREAK'], ['KM_FLUSH'], ['KM_BREAK_EVENT'], ['KM_READ_CHAR', {}, 'r']], [
        o('disarmed: nothing happens (carry false)', reg('r', 'carry')),
    ]),
]);

// ---- Text VDU -----------------------------------------------------------------
add(0xBB4E, 'TXT_INITIALISE', 'TXT', [
    s([M1, ['TXT_SET_PEN', {a: 3}], ['TXT_SET_PAPER', {a: 2}], ['TXT_SET_CURSOR', {h: 5, l: 5}], ['TXT_INITIALISE'],
        ['TXT_GET_PEN', {}, 'p'], ['TXT_GET_PAPER', {}, 'q'], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_GET_WINDOW', {}, 'w'], ['TXT_GET_M_TABLE', {}, 'm']], [
        o('pen, paper back to 1, 0', m => [m.t.p.a, m.t.q.a]),
        o('cursor home (H, L)', reg('c', 'h', 'l')),
        o('window is the whole screen (H, L, D, E, carry)', reg('w', 'h', 'l', 'd', 'e', 'carry')),
        o('no user matrix table (carry false)', reg('m', 'carry')),
    ]),
]);
add(0xBB51, 'TXT_RESET', 'TXT', [
    s([M1, ['TXT_RESET'], ['TXT_GET_CONTROLS', {}, 'g'], ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'c']], [
        o('control code table: parameter counts of codes 0-31', m => Array.from({length: 32}, (_, i) => m.peek(m.t.g.hl + 3 * i) & 0x0F)),
        o('printing still works (cursor moved, H, L)', reg('c', 'h', 'l')),
    ]),
]);
add(0xBB54, 'TXT_VDU_ENABLE', 'TXT', [
    s([M1, ['TXT_VDU_DISABLE'], ['TXT_VDU_ENABLE'], ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_ASK_STATE', {}, 's']], [
        o('characters print again (cursor H, L)', reg('c', 'h', 'l')),
        o('TXT ASK STATE bit 7 clear', m => m.t.s.a & 0x80),
    ]),
]);
add(0xBB57, 'TXT_VDU_DISABLE', 'TXT', [
    s([M1, ['TXT_VDU_DISABLE'], ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_ASK_STATE', {}, 's'], ['TXT_VDU_ENABLE'], ['TXT_RD_CHAR', {}, 'rd']], [
        o('characters are not printed (cursor H, L)', reg('c', 'h', 'l')),
        o('TXT ASK STATE bit 7 set', m => m.t.s.a & 0x80),
        o('the cell stays blank (TXT RD CHAR A)', reg('rd', 'a')),
    ]),
    s([M1, ['TXT_VDU_DISABLE'], ['TXT_OUTPUT', {a: 31}], ['TXT_OUTPUT', {a: 5}], ['TXT_OUTPUT', {a: 5}], ['TXT_OUTPUT', {a: 9}], ['TXT_GET_CURSOR', {}, 'c'],
        ['TXT_OUTPUT', {a: 6}], ['TXT_ASK_STATE', {}, 's'], ['TXT_OUTPUT', {a: 21}], ['TXT_ASK_STATE', {}, 't'], ['TXT_VDU_ENABLE']], [
        o('control codes marked in the table are not obeyed either (cursor H, L after 31 and 9)', reg('c', 'h', 'l')),
        o('code 6 enables the VDU, code 21 disables it (TXT ASK STATE bit 7)', m => [m.t.s.a & 0x80, m.t.t.a & 0x80]),
    ]),
]);
add(0xBB5A, 'TXT_OUTPUT', 'TXT', [
    s([M1, ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('cursor after one character (H, L)', reg('c', 'h', 'l')),
        o('character read back (A, carry)', reg('rd', 'a', 'carry')),
    ]),
    s([M1, ['TXT_OUTPUT', {a: 31}], ['TXT_OUTPUT', {a: 7}], ['TXT_OUTPUT', {a: 4}], ['TXT_GET_CURSOR', {}, 'c']], [
        o('control code 31 (LOCATE 7,4)', reg('c', 'h', 'l')),
    ]),
    s([M1, ['TXT_SET_CURSOR', {h: 40, l: 1}], ['TXT_OUTPUT', {a: 0x41}], ['TXT_OUTPUT', {a: 0x42}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 2}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('wrap to the next line (cursor H, L)', reg('c', 'h', 'l')),
        o('second character on the next line', reg('rd', 'a')),
    ]),
    s([M1, ['TXT_SET_CURSOR', {h: 1, l: 25}], ['TXT_OUTPUT', {a: 0x41}], ['TXT_OUTPUT', {a: 13}], ['TXT_OUTPUT', {a: 10}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 24}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('LF on the last line scrolls: cursor H, L', reg('c', 'h', 'l')),
        o('the text moved up a line', reg('rd', 'a')),
    ]),
    s([M1, ...solid255, ['TXT_SET_CURSOR', {h: 3, l: 2}], ['TXT_OUTPUT', {a: 255}], ['TXT_OUTPUT', {a: 24}], ['TXT_OUTPUT', {a: 255}]], [
        o(scrLabel + ': user character, then inverse (code 24)', scr),
    ], {ram: solidRam}),
    s([M1, ['TXT_OUTPUT', {a: 0x41}], ['TXT_OUTPUT', {a: 12}], ['TXT_GET_CURSOR', {}, 'c']], [
        o('code 12 clears the window and homes the cursor', m => [m.t.c.h, m.t.c.l, m.lit(1)]),
    ]),
    // which codes bring a cursor left below the window back in first (a
    // scroll: the roll count) before they act
    ...[0, 7, 8, 9, 10, 11, 13, 16, 18, 24, 2].map(code => s([M1, ['TXT_SET_CURSOR', {h: 1, l: 25}], ['TXT_OUTPUT', {a: 10}], ['TXT_OUTPUT', {a: code}], ['TXT_GET_CURSOR', {}, 'c']], [
        o(`code ${code} with the cursor below the window: H, L, roll count A`, reg('c', 'h', 'l', 'a')),
    ])),
]);
add(0xBB5D, 'TXT_WR_CHAR', 'TXT', [
    s([M1, ['TXT_WR_CHAR', {a: 7}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('control code drawn as a character: cursor moved (H, L)', reg('c', 'h', 'l')),
        o('read back (A, carry)', reg('rd', 'a', 'carry')),
    ]),
]);
add(0xBB60, 'TXT_RD_CHAR', 'TXT', [
    s([M1, ['TXT_RD_CHAR', {}, 'b'], ['TXT_OUTPUT', {a: 0x5A}], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_RD_CHAR', {}, 'z']], [
        o('blank cell: A, carry', reg('b', 'a', 'carry')),
        o('printed Z: A, carry', reg('z', 'a', 'carry')),
    ]),
    s([M1, ['TXT_SET_PEN', {a: 2}], ['TXT_SET_PAPER', {a: 3}], ['TXT_OUTPUT', {a: 0x67}], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_RD_CHAR', {}, 'g']], [
        o('other pen and paper: A, carry', reg('g', 'a', 'carry')),
    ]),
]);
add(0xBB63, 'TXT_SET_GRAPHIC', 'TXT', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 200}], ['TXT_SET_GRAPHIC', {a: 1}], ['TXT_OUTPUT', {a: 0x41}], ['GRA_ASK_CURSOR', {}, 'g'], ['TXT_GET_CURSOR', {}, 't'], ['TXT_SET_GRAPHIC', {a: 0}]], [
        o('graphics cursor moved one character (DE, HL)', reg('g', 'de', 'hl')),
        o('text cursor unchanged (H, L)', reg('t', 'h', 'l')),
    ]),
]);
add(0xBB66, 'TXT_WIN_ENABLE', 'TXT', [
    s([M1, ['TXT_WIN_ENABLE', {h: 30, d: 5, l: 20, e: 2}], ['TXT_GET_WINDOW', {}, 'w'], ['TXT_GET_CURSOR', {}, 'c']], [
        o('window, corners in either order (H, L, D, E, carry)', reg('w', 'h', 'l', 'd', 'e', 'carry')),
        o('cursor at the window home (H, L)', reg('c', 'h', 'l')),
    ]),
    s([M1, ['TXT_WIN_ENABLE', {h: 0, d: 90, l: 0, e: 60}], ['TXT_GET_WINDOW', {}, 'w']], [
        o('limited to the screen (H, L, D, E, carry)', reg('w', 'h', 'l', 'd', 'e', 'carry')),
    ]),
]);
add(0xBB69, 'TXT_GET_WINDOW', 'TXT', [
    s([['SCR_SET_MODE', {a: 0}], ['TXT_GET_WINDOW', {}, 'w']], [o('mode 0 whole screen (H, L, D, E, carry)', reg('w', 'h', 'l', 'd', 'e', 'carry'))]),
]);
add(0xBB6C, 'TXT_CLEAR_WINDOW', 'TXT', [
    s([M1, ['TXT_WIN_ENABLE', {h: 2, d: 5, l: 2, e: 4}], ['TXT_SET_PAPER', {a: 2}], ['TXT_CLEAR_WINDOW'], ['TXT_GET_CURSOR', {}, 'c']], [
        o(scrLabel, scr),
        o('cursor at the window home (H, L)', reg('c', 'h', 'l')),
    ]),
]);
add(0xBB6F, 'TXT_SET_COLUMN', 'TXT', [
    s([M1, ['TXT_SET_COLUMN', {a: 12}], ['TXT_GET_CURSOR', {}, 'c']], [o('cursor H, L', reg('c', 'h', 'l'))]),
]);
add(0xBB72, 'TXT_SET_ROW', 'TXT', [
    s([M1, ['TXT_SET_ROW', {a: 9}], ['TXT_GET_CURSOR', {}, 'c']], [o('cursor H, L', reg('c', 'h', 'l'))]),
]);
add(0xBB75, 'TXT_SET_CURSOR', 'TXT', [
    s([M1, ['TXT_WIN_ENABLE', {h: 10, d: 20, l: 5, e: 10}], ['TXT_SET_CURSOR', {h: 3, l: 2}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_OUTPUT', {a: 0x41}], ['TXT_SET_CURSOR', {h: 3, l: 2}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('cursor H, L (window relative)', reg('c', 'h', 'l')),
        o('character printed there', reg('rd', 'a')),
    ]),
]);
add(0xBB78, 'TXT_GET_CURSOR', 'TXT', [
    s([M1, ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 25}], ['TXT_OUTPUT', {a: 10}], ['TXT_GET_CURSOR', {}, 'd']], [
        o('home: H, L', reg('c', 'h', 'l')),
        o('roll count changes by one after a scroll (A difference)', m => (m.t.d.a - m.t.c.a) & 0xFF),
    ]),
    s([M1, ['TXT_SET_CURSOR', {h: 1, l: 25}], ['TXT_OUTPUT', {a: 10}], ['TXT_OUTPUT', {a: 10}], ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'a'],
        ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_OUTPUT', {a: 11}], ['TXT_OUTPUT', {a: 0x42}], ['TXT_GET_CURSOR', {}, 'b'],
        ['TXT_STR_SELECT', {a: 1}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_STR_SELECT', {a: 0}], ['TXT_GET_CURSOR', {}, 'd']], [
        o('two scrolls up, then one down: H, L, roll count A', m => ['a', 'b'].map(t => [m.t[t].h, m.t[t].l, m.t[t].a])),
        o('each stream its own roll count (stream 1, then 0 again)', m => [m.t.c.a, m.t.d.a]),
    ]),
    s([M1, ['TXT_WIN_ENABLE', {h: 2, d: 10, l: 2, e: 5}], ['TXT_SET_CURSOR', {h: 1, l: 4}], ['TXT_OUTPUT', {a: 10}], ['TXT_GET_CURSOR', {}, 'a'],
        ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'b']], [
        o('a line feed on the last line of a window: the cursor below it, then the scroll when a character comes (H, L, A)',
            m => ['a', 'b'].map(t => [m.t[t].h, m.t[t].l, m.t[t].a])),
    ]),
]);
const askState = tag => m => m.t[tag].a & 0x03;
add(0xBB7B, 'TXT_CUR_ENABLE', 'TXT', [
    s([M1, ['TXT_CUR_DISABLE'], ['TXT_CUR_ENABLE'], ['TXT_ASK_STATE', {}, 's']], [o('TXT ASK STATE bits 0-1', askState('s'))]),
]);
add(0xBB7E, 'TXT_CUR_DISABLE', 'TXT', [
    s([M1, ['TXT_CUR_DISABLE'], ['TXT_ASK_STATE', {}, 's']], [o('TXT ASK STATE bits 0-1', askState('s'))]),
]);
add(0xBB81, 'TXT_CUR_ON', 'TXT', [
    s([M1, ['TXT_CUR_OFF'], ['TXT_CUR_ON'], ['TXT_ASK_STATE', {}, 's']], [o('TXT ASK STATE bits 0-1', askState('s'))]),
]);
add(0xBB84, 'TXT_CUR_OFF', 'TXT', [
    s([M1, ['TXT_CUR_ON'], ['TXT_CUR_OFF'], ['TXT_ASK_STATE', {}, 's']], [o('TXT ASK STATE bits 0-1', askState('s'))]),
]);
add(0xBB87, 'TXT_VALIDATE', 'TXT', [
    s([M1, ['TXT_VALIDATE', {h: 41, l: 1}, 'a'], ['TXT_VALIDATE', {h: 1, l: 26}, 'b'], ['TXT_VALIDATE', {h: 1, l: 0}, 'c'], ['TXT_VALIDATE', {h: 5, l: 5}, 'd']], [
        o('past the right edge: H, L, B, carry', reg('a', 'h', 'l', 'b', 'carry')),
        o('below the window: H, L, B (roll), carry', reg('b', 'h', 'l', 'b', 'carry')),
        o('above the window: H, L, B (roll), carry', reg('c', 'h', 'l', 'b', 'carry')),
        o('inside: H, L, B, carry', reg('d', 'h', 'l', 'b', 'carry')),
    ]),
]);
const cursorCell = m => m.cell(1, 0, 0);
add(0xBB8A, 'TXT_PLACE_CURSOR', 'TXT', [
    s([M1, ['TXT_CUR_OFF'], ['TXT_PLACE_CURSOR']], [o('cursor blob drawn in cell (0,0): its pens', cursorCell)]),
]);
add(0xBB8D, 'TXT_REMOVE_CURSOR', 'TXT', [
    s([M1, ['TXT_CUR_OFF'], ['TXT_PLACE_CURSOR'], ['TXT_REMOVE_CURSOR']], [o('cell (0,0) blank again', cursorCell)]),
]);
add(0xBB90, 'TXT_SET_PEN', 'TXT', [
    s([M1, ['TXT_SET_PEN', {a: 6}], ['TXT_GET_PEN', {}, 'p'], ...solid255, ['TXT_OUTPUT', {a: 255}]], [
        o('pen masked to the mode (GET PEN A)', reg('p', 'a')),
        o(scrLabel, scr),
    ], {ram: solidRam}),
]);
add(0xBB93, 'TXT_GET_PEN', 'TXT', [s([M1, ['TXT_GET_PEN', {}, 'p']], [o('default A', reg('p', 'a'))])]);
add(0xBB96, 'TXT_SET_PAPER', 'TXT', [
    s([M1, ['TXT_SET_PAPER', {a: 2}], ['TXT_GET_PAPER', {}, 'p'], ['TXT_OUTPUT', {a: 32}]], [
        o('GET PAPER A', reg('p', 'a')),
        o(scrLabel + ' (a space in paper 2)', scr),
    ]),
]);
add(0xBB99, 'TXT_GET_PAPER', 'TXT', [s([M1, ['TXT_GET_PAPER', {}, 'p']], [o('default A', reg('p', 'a'))])]);
add(0xBB9C, 'TXT_INVERSE', 'TXT', [
    s([M1, ['TXT_SET_PEN', {a: 3}], ['TXT_SET_PAPER', {a: 2}], ['TXT_INVERSE'], ['TXT_GET_PEN', {}, 'p'], ['TXT_GET_PAPER', {}, 'q']], [
        o('pen and paper swapped', m => [m.t.p.a, m.t.q.a]),
    ]),
]);
add(0xBB9F, 'TXT_SET_BACK', 'TXT', [
    s([M1, ...solid255, ['TXT_OUTPUT', {a: 255}], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_SET_BACK', {a: 1}], ['TXT_SET_PEN', {a: 2}], ['TXT_OUTPUT', {a: 0x20}],
        ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_SET_BACK', {a: 0}], ['TXT_GET_BACK', {}, 'b']], [
        o(scrLabel + ': a transparent space leaves the cell', scr),
        o('TXT GET BACK A = 0 after opaque', reg('b', 'a')),
    ], {ram: solidRam}),
]);
add(0xBBA2, 'TXT_GET_BACK', 'TXT', [
    s([M1, ['TXT_GET_BACK', {}, 'a'], ['TXT_SET_BACK', {a: 1}], ['TXT_GET_BACK', {}, 'b']], [
        o('default A = 0 (opaque)', reg('a', 'a')),
        o('transparent: A non-zero', m => m.t.b.a !== 0),
    ]),
]);
add(0xBBA5, 'TXT_GET_MATRIX', 'TXT', [
    s([M1, ['TXT_GET_MATRIX', {a: 0x41}, 'a'], ...solid255, ['TXT_GET_MATRIX', {a: 255}, 'u']], [
        o('ROM character: carry false', reg('a', 'carry')),
        o('user character: carry true, the 8 matrix bytes at HL', m => [m.t.u.carry, ...Array.from({length: 8}, (_, i) => m.peek(m.t.u.hl + i))]),
    ], {ram: solidRam}),
]);
add(0xBBA8, 'TXT_SET_MATRIX', 'TXT', [
    s([M1, ...solid255, ['TXT_SET_MATRIX', {a: 0x41, hl: 0x5810}, 'n'], ['TXT_SET_MATRIX', {a: 255, hl: 0x5810}, 'y'], ['TXT_OUTPUT', {a: 255}]], [
        o('not user-definable: carry false; user-definable: carry true', m => [m.t.n.carry, m.t.y.carry]),
        o(scrLabel, scr),
    ], {ram: solidRam}),
]);
add(0xBBAB, 'TXT_SET_M_TABLE', 'TXT', [
    s([M1, ['TXT_SET_M_TABLE', {de: 240, hl: 0x5800}, 'a'], ['TXT_SET_M_TABLE', {de: 250, hl: 0x5900}, 'b'], ['TXT_GET_M_TABLE', {}, 'g']], [
        o('first table: carry false (no previous table)', reg('a', 'carry')),
        o('second: carry true, A = previous first character, HL = previous table', reg('b', 'carry', 'a', 'hl')),
        o('TXT GET M TABLE: carry, A, HL', reg('g', 'carry', 'a', 'hl')),
    ]),
]);
add(0xBBAE, 'TXT_GET_M_TABLE', 'TXT', [
    s([M1, ['TXT_GET_M_TABLE', {}, 'n'], ['TXT_SET_M_TABLE', {de: 200, hl: 0x5000}], ['TXT_GET_M_TABLE', {}, 'g']], [
        o('no table: carry false', reg('n', 'carry')),
        o('table: carry true, A first character, HL address', reg('g', 'carry', 'a', 'hl')),
    ]),
]);
add(0xBBB1, 'TXT_GET_CONTROLS', 'TXT', [
    s([['TXT_GET_CONTROLS', {}, 'g']], [
        o('table of 32 three-byte entries: parameter counts', m => Array.from({length: 32}, (_, i) => m.peek(m.t.g.hl + 3 * i) & 0x0F)),
        o('bit 7 of each count (the code is not obeyed while the VDU is disabled)', m => Array.from({length: 32}, (_, i) => m.peek(m.t.g.hl + 3 * i) >> 7)),
    ]),
    // code 28 (three parameters) pointed at &5B00, which keeps A, B, C and the
    // buffer it is given: the routine's entry conditions
    s([M1, [0x5B20], ['TXT_OUTPUT', {a: 28}], ['TXT_OUTPUT', {a: 5}], ['TXT_OUTPUT', {a: 6}], ['TXT_OUTPUT', {a: 7}], ['TXT_RESET'], ['TXT_OUTPUT', {a: 28}],
        ['TXT_OUTPUT', {a: 1}], ['TXT_OUTPUT', {a: 9}], ['TXT_OUTPUT', {a: 9}], ['SCR_GET_INK', {a: 1}, 'i']], [
        o('a replaced routine is entered with A = C = the last parameter, B = the characters, HL = the buffer (code first)',
            m => [m.peek(0x5B40), m.peek(0x5B41), m.peek(0x5B42), ...Array.from({length: 4}, (_, i) => m.peek(m.peek16(0x5B43) + i))]),
        o('TXT RESET puts the documented table back (code 28 sets an ink again: B, C)', reg('i', 'b', 'c')),
    ], {ram: [
        // &5B20: TXT GET CONTROLS, entry 28's address := &5B00
        bytes(0x5B20, [0xCD, 0xB1, 0xBB, 0x11, 0x55, 0x00, 0x19, 0x36, 0x00, 0x23, 0x36, 0x5B, 0xC9]),
        // &5B00: keep A, B, C, HL at &5B40-&5B44
        bytes(0x5B00, [0x32, 0x40, 0x5B, 0x78, 0x32, 0x41, 0x5B, 0x79, 0x32, 0x42, 0x5B, 0x22, 0x43, 0x5B, 0xC9]),
    ]}),
]);
add(0xBBB4, 'TXT_STR_SELECT', 'TXT', [
    s([M1, ['TXT_STR_SELECT', {a: 2}, 'a'], ['TXT_SET_PEN', {a: 3}], ['TXT_STR_SELECT', {a: 0}, 'b'], ['TXT_GET_PEN', {}, 'p'], ['TXT_STR_SELECT', {a: 2}], ['TXT_GET_PEN', {}, 'q']], [
        o('previous stream in A', m => [m.t.a.a, m.t.b.a]),
        o('each stream keeps its pen', m => [m.t.p.a, m.t.q.a]),
    ]),
]);
add(0xBBB7, 'TXT_SWAP_STREAMS', 'TXT', [
    s([M1, ['TXT_SET_PEN', {a: 2}], ['TXT_STR_SELECT', {a: 1}], ['TXT_SET_PEN', {a: 3}], ['TXT_STR_SELECT', {a: 0}], ['TXT_SWAP_STREAMS', {b: 0, c: 1}],
        ['TXT_GET_PEN', {}, 'p'], ['TXT_STR_SELECT', {a: 1}], ['TXT_GET_PEN', {}, 'q']], [
        o('pens of streams 0 and 1 swapped', m => [m.t.p.a, m.t.q.a]),
    ]),
]);

// ---- Graphics VDU -----------------------------------------------------------
add(0xBBBA, 'GRA_INITIALISE', 'GRA', [
    s([M1, ['GRA_SET_ORIGIN', {de: 10, hl: 10}], ['GRA_SET_PEN', {a: 3}], ['GRA_WIN_WIDTH', {de: 100, hl: 200}], ['GRA_INITIALISE'],
        ['GRA_GET_ORIGIN', {}, 'o'], ['GRA_GET_PEN', {}, 'p'], ['GRA_GET_PAPER', {}, 'q'], ['GRA_GET_W_WIDTH', {}, 'w'], ['GRA_GET_W_HEIGHT', {}, 'h'], ['GRA_ASK_CURSOR', {}, 'c']], [
        o('origin DE, HL', reg('o', 'de', 'hl')),
        o('pen, paper', m => [m.t.p.a, m.t.q.a]),
        o('window DE, HL (width), DE, HL (height)', m => [m.t.w.de, m.t.w.hl, m.t.h.de, m.t.h.hl]),
        o('cursor DE, HL', reg('c', 'de', 'hl')),
    ]),
]);
add(0xBBBD, 'GRA_RESET', 'GRA', [
    s([M1, ['GRA_RESET'], ['GRA_PLOT_ABSOLUTE', {de: 20, hl: 20}], ['GRA_TEST_ABSOLUTE', {de: 20, hl: 20}, 't']], [
        o('plotting still works (GRA TEST A)', reg('t', 'a')),
    ]),
]);
add(0xBBC0, 'GRA_MOVE_ABSOLUTE', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 123, hl: -45}], ['GRA_ASK_CURSOR', {}, 'c']], [o('cursor DE, HL', reg('c', 'sde', 'shl'))]),
]);
add(0xBBC3, 'GRA_MOVE_RELATIVE', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}], ['GRA_MOVE_RELATIVE', {de: -30, hl: 7}], ['GRA_ASK_CURSOR', {}, 'c']], [o('cursor DE, HL', reg('c', 'sde', 'shl'))]),
]);
add(0xBBC6, 'GRA_ASK_CURSOR', 'GRA', [
    s([M1, ['GRA_ASK_CURSOR', {}, 'c']], [o('after SCR SET MODE: DE, HL', reg('c', 'sde', 'shl'))]),
]);
add(0xBBC9, 'GRA_SET_ORIGIN', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 50, hl: 50}], ['GRA_SET_ORIGIN', {de: 320, hl: 200}], ['GRA_ASK_CURSOR', {}, 'c'], ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 0}]], [
        o('cursor moved to the new origin (DE, HL)', reg('c', 'sde', 'shl')),
        o('point at user 0,0 is screen pixel 160,100 (mode 1)', m => m.pixel(1, 160, 100)),
    ]),
]);
add(0xBBCC, 'GRA_GET_ORIGIN', 'GRA', [
    s([M1, ['GRA_GET_ORIGIN', {}, 'a'], ['GRA_SET_ORIGIN', {de: -5, hl: 600}], ['GRA_GET_ORIGIN', {}, 'b']], [
        o('default DE, HL', reg('a', 'de', 'hl')),
        o('after a set', reg('b', 'sde', 'shl')),
    ]),
]);
add(0xBBCF, 'GRA_WIN_WIDTH', 'GRA', [
    s([M1, ['GRA_WIN_WIDTH', {de: 301, hl: 103}], ['GRA_GET_W_WIDTH', {}, 'w']], [o('edges ordered and widened to whole bytes (DE, HL)', reg('w', 'sde', 'shl'))]),
    s([M1, ['GRA_WIN_WIDTH', {de: -50, hl: 900}], ['GRA_GET_W_WIDTH', {}, 'w']], [o('limited to the screen (DE, HL)', reg('w', 'sde', 'shl'))]),
]);
add(0xBBD2, 'GRA_WIN_HEIGHT', 'GRA', [
    s([M1, ['GRA_WIN_HEIGHT', {de: 101, hl: 301}], ['GRA_GET_W_HEIGHT', {}, 'h']], [o('edges ordered (DE top, HL bottom)', reg('h', 'sde', 'shl'))]),
    s([M1, ['GRA_WIN_HEIGHT', {de: -20, hl: 999}], ['GRA_GET_W_HEIGHT', {}, 'h']], [o('limited to the screen (DE, HL)', reg('h', 'sde', 'shl'))]),
]);
add(0xBBD5, 'GRA_GET_W_WIDTH', 'GRA', [
    s([['SCR_SET_MODE', {a: 0}], ['GRA_GET_W_WIDTH', {}, 'w']], [o('mode 0 default DE, HL', reg('w', 'de', 'hl'))]),
]);
add(0xBBD8, 'GRA_GET_W_HEIGHT', 'GRA', [
    s([M1, ['GRA_GET_W_HEIGHT', {}, 'h']], [o('default DE, HL', reg('h', 'de', 'hl'))]),
]);
add(0xBBDB, 'GRA_CLEAR_WINDOW', 'GRA', [
    s([M1, ['GRA_WIN_WIDTH', {de: 64, hl: 200}], ['GRA_WIN_HEIGHT', {de: 300, hl: 100}], ['GRA_SET_PAPER', {a: 2}], ['GRA_MOVE_ABSOLUTE', {de: 5, hl: 5}], ['GRA_CLEAR_WINDOW'], ['GRA_ASK_CURSOR', {}, 'c']], [
        o(scrLabel, scr),
        o('cursor at the origin (DE, HL)', reg('c', 'de', 'hl')),
    ]),
]);
add(0xBBDE, 'GRA_SET_PEN', 'GRA', [
    s([M1, ['GRA_SET_PEN', {a: 7}], ['GRA_GET_PEN', {}, 'p'], ['GRA_PLOT_ABSOLUTE', {de: 2, hl: 2}]], [
        o('pen masked to the mode (A)', reg('p', 'a')),
        o(scrLabel, scr),
    ]),
]);
add(0xBBE1, 'GRA_GET_PEN', 'GRA', [s([M1, ['GRA_GET_PEN', {}, 'p']], [o('default A', reg('p', 'a'))])]);
add(0xBBE4, 'GRA_SET_PAPER', 'GRA', [
    s([M1, ['GRA_SET_PAPER', {a: 6}], ['GRA_GET_PAPER', {}, 'p'], ['GRA_WIN_WIDTH', {de: 0, hl: 100}], ['GRA_TEST_ABSOLUTE', {de: 300, hl: 10}, 't']], [
        o('paper masked to the mode (A)', reg('p', 'a')),
        o('GRA TEST outside the window gives the paper', reg('t', 'a')),
    ]),
]);
add(0xBBE7, 'GRA_GET_PAPER', 'GRA', [s([M1, ['GRA_GET_PAPER', {}, 'p']], [o('default A', reg('p', 'a'))])]);
add(0xBBEA, 'GRA_PLOT_ABSOLUTE', 'GRA', [
    s([M1, ['GRA_SET_PEN', {a: 3}], ['GRA_PLOT_ABSOLUTE', {de: 101, hl: 51}], ['GRA_ASK_CURSOR', {}, 'c'], ['GRA_PLOT_ABSOLUTE', {de: 700, hl: 10}]], [
        o(scrLabel + ' (one point; one outside the window)', scr),
        o('cursor at the point (DE, HL)', reg('c', 'de', 'hl')),
    ]),
    s([['SCR_SET_MODE', {a: 0}], ['GRA_SET_PEN', {a: 9}], ['GRA_PLOT_ABSOLUTE', {de: 333, hl: 222}]], [o(scrLabel + ' (mode 0)', scr)]),
    s([['SCR_SET_MODE', {a: 2}], ['GRA_PLOT_ABSOLUTE', {de: 333, hl: 222}]], [o(scrLabel + ' (mode 2)', scr)]),
]);
add(0xBBED, 'GRA_PLOT_RELATIVE', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}], ['GRA_PLOT_RELATIVE', {de: 20, hl: -10}], ['GRA_ASK_CURSOR', {}, 'c']], [
        o(scrLabel, scr), o('cursor (DE, HL)', reg('c', 'de', 'hl')),
    ]),
]);
add(0xBBF0, 'GRA_TEST_ABSOLUTE', 'GRA', [
    s([M1, ['GRA_SET_PEN', {a: 2}], ['GRA_PLOT_ABSOLUTE', {de: 40, hl: 40}], ['GRA_TEST_ABSOLUTE', {de: 40, hl: 40}, 'a'], ['GRA_TEST_ABSOLUTE', {de: 41, hl: 41}, 'b'], ['GRA_TEST_ABSOLUTE', {de: 44, hl: 40}, 'c'], ['GRA_ASK_CURSOR', {}, 'k']], [
        o('pens at the point, the same pixel, the next pixel', m => [m.t.a.a, m.t.b.a, m.t.c.a]),
        o('cursor moved to the last tested point', reg('k', 'de', 'hl')),
    ]),
]);
add(0xBBF3, 'GRA_TEST_RELATIVE', 'GRA', [
    s([M1, ['GRA_PLOT_ABSOLUTE', {de: 40, hl: 40}], ['GRA_MOVE_ABSOLUTE', {de: 30, hl: 30}], ['GRA_TEST_RELATIVE', {de: 10, hl: 10}, 'a']], [o('pen A', reg('a', 'a'))]),
]);
const lineOut = [o('pixels lit, mode 1', m => m.lit(1)), o('end points lit', m => [m.pixel(1, 5, 7), m.pixel(1, 150, 60)]), o('cursor at the end (DE, HL)', reg('c', 'de', 'hl'))];
add(0xBBF6, 'GRA_LINE_ABSOLUTE', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 10, hl: 14}], ['GRA_LINE_ABSOLUTE', {de: 300, hl: 120}], ['GRA_ASK_CURSOR', {}, 'c']], lineOut),
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 600, hl: 10}], ['GRA_LINE_ABSOLUTE', {de: 600, hl: 380}]], [o('vertical line: pixels lit', m => m.lit(1)), o(scrLabel, scr)]),
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 300}], ['GRA_LINE_ABSOLUTE', {de: 639, hl: 300}]], [o('horizontal line: ' + scrLabel, scr)]),
    // the same lines given from either end, in each mode
    ...[0, 1, 2].flatMap(mode => [[200, 300, 100, 100], [100, 100, 200, 300], [300, 160, 100, 100], [100, 160, 300, 100], [512, 144, 256, 368]].map(([x0, y0, x1, y1]) =>
        s([['SCR_SET_MODE', {a: mode}], ['GRA_MOVE_ABSOLUTE', {de: x0, hl: y0}], ['GRA_LINE_ABSOLUTE', {de: x1, hl: y1}]], [o(`mode ${mode}, ${x0},${y0} to ${x1},${y1}: ${scrLabel}`, scr)]))),
    // forty lines between fixed pseudo-random points, in each mode
    ...[0, 1, 2].map(mode => {
        let seed = 12345 + mode;
        const rnd = n => { seed = (seed * 1664525 + 1013904223) >>> 0; return (seed >>> 8) % n; };
        const lines = Array.from({length: 40}, () => [['GRA_MOVE_ABSOLUTE', {de: rnd(640), hl: rnd(400)}], ['GRA_LINE_ABSOLUTE', {de: rnd(640), hl: rnd(400)}]]).flat();
        return s([['SCR_SET_MODE', {a: mode}], ...lines], [o(`mode ${mode}, 40 lines: ${scrLabel}`, scr)], {maxFrames: 400});
    }),
]);
add(0xBBF9, 'GRA_LINE_RELATIVE', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 10, hl: 14}], ['GRA_LINE_RELATIVE', {de: 290, hl: 106}], ['GRA_ASK_CURSOR', {}, 'c']], lineOut),
]);
add(0xBBFC, 'GRA_WR_CHAR', 'GRA', [
    s([M1, ...solid255, ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 199}], ['GRA_WR_CHAR', {a: 255}], ['GRA_ASK_CURSOR', {}, 'c']], [
        o(scrLabel + ' (user character at the graphics cursor)', scr),
        o('cursor moved one character right (DE, HL)', reg('c', 'de', 'hl')),
    ], {ram: solidRam}),
]);

// ---- Screen pack --------------------------------------------------------------
const inks = tagPrefix => m => Array.from({length: 16}, (_, i) => [m.t[tagPrefix + i].b, m.t[tagPrefix + i].c]);
const getInks = p => Array.from({length: 16}, (_, i) => ['SCR_GET_INK', {a: i}, p + i]);
add(0xBBFF, 'SCR_INITIALISE', 'SCR', [
    s([['SCR_SET_MODE', {a: 2}], ['SCR_SET_INK', {a: 0, b: 3, c: 3}], ['SCR_INITIALISE'], ['SCR_GET_MODE', {}, 'm'], ['SCR_GET_LOCATION', {}, 'l'], ...getInks('i'), ['WAIT', 1]], [
        o('mode (A)', reg('m', 'a')),
        o('screen base and offset (A, HL)', reg('l', 'a', 'hl')),
        o('inks 0-15 (B, C)', inks('i')),
        o('screen cleared (pixels lit)', m => m.lit(1)),
        o('gate array mode, CRTC R12/R13', m => [m.gaMode(), m.crtc(12), m.crtc(13)]),
    ]),
]);
add(0xBC02, 'SCR_RESET', 'SCR', [
    s([['SCR_SET_INK', {a: 1, b: 3, c: 4}], ['SCR_SET_BORDER', {b: 9, c: 9}], ['SCR_SET_FLASHING', {h: 3, l: 4}], ['SCR_RESET'], ...getInks('i'), ['SCR_GET_BORDER', {}, 'b'], ['SCR_GET_FLASHING', {}, 'f']], [
        o('inks 0-15 (B, C)', inks('i')),
        o('border (B, C)', reg('b', 'b', 'c')),
        o('flashing periods (H, L)', reg('f', 'h', 'l')),
    ]),
]);
add(0xBC05, 'SCR_SET_OFFSET', 'SCR', [
    s([M1, ['SCR_SET_OFFSET', {hl: 0x0123}], ['SCR_GET_LOCATION', {}, 'l']], [
        o('SCR GET LOCATION (A, HL)', reg('l', 'a', 'hl')),
        o('CRTC R12, R13', m => [m.crtc(12), m.crtc(13)]),
    ]),
]);
add(0xBC08, 'SCR_SET_BASE', 'SCR', [
    s([M1, ['SCR_SET_BASE', {a: 0x40}], ['SCR_GET_LOCATION', {}, 'l'], ['SCR_SET_BASE', {a: 0xC0}]], [
        o('SCR GET LOCATION (A, HL)', reg('l', 'a', 'hl')),
    ]),
]);
add(0xBC0B, 'SCR_GET_LOCATION', 'SCR', [
    s([M1, ['SCR_GET_LOCATION', {}, 'l']], [o('A (base), HL (offset)', reg('l', 'a', 'hl'))]),
]);
add(0xBC0E, 'SCR_SET_MODE', 'SCR', [
    ...[0, 1, 2].map(mode => s([['TXT_OUTPUT', {a: 0x41}], ['SCR_SET_MODE', {a: mode}], ['SCR_GET_MODE', {}, 'm'], ['TXT_GET_WINDOW', {}, 'w'], ['TXT_GET_CURSOR', {}, 'c'], ['GRA_GET_W_WIDTH', {}, 'g'], ['WAIT', 1]], [
        o('SCR GET MODE A', reg('m', 'a')),
        o('gate array mode bits', m => m.gaMode()),
        o('screen cleared', m => m.lit(mode)),
        o('text window (H, L, D, E)', reg('w', 'h', 'l', 'd', 'e')),
        o('text cursor home (H, L)', reg('c', 'h', 'l')),
        o('graphics window width (DE, HL)', reg('g', 'de', 'hl')),
    ])),
]);
add(0xBC11, 'SCR_GET_MODE', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['SCR_GET_MODE', {}, 'm']], [o(`mode ${mode}: A, carry, zero`, reg('m', 'a', 'carry', 'zero'))])),
]);
add(0xBC14, 'SCR_CLEAR', 'SCR', [
    s([M1, ['SCR_SET_OFFSET', {hl: 0x50}], ['TXT_OUTPUT', {a: 0x41}], ['SCR_CLEAR'], ['SCR_GET_LOCATION', {}, 'l']], [
        o('screen cleared', m => m.lit(1)),
        o('offset reset (HL)', reg('l', 'hl')),
    ]),
]);
add(0xBC17, 'SCR_CHAR_LIMITS', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['SCR_CHAR_LIMITS', {}, 'l']], [o(`mode ${mode}: B (last column), C (last row)`, reg('l', 'b', 'c'))])),
]);
add(0xBC1A, 'SCR_CHAR_POSITION', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['SCR_CHAR_POSITION', {h: 3, l: 2}, 'p'], ['SCR_SET_OFFSET', {hl: 0x20}], ['SCR_CHAR_POSITION', {h: 3, l: 2}, 'q']], [
        o(`mode ${mode}: HL (address), B (bytes across a character)`, reg('p', 'hl', 'b')),
        o('with a screen offset: HL', reg('q', 'hl')),
    ])),
]);
add(0xBC1D, 'SCR_DOT_POSITION', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['SCR_DOT_POSITION', {de: 13, hl: 7}, 'p']], [
        o(`mode ${mode}: HL (address), C (pixel mask), B (pixels in a byte - 1)`, reg('p', 'hl', 'c', 'b')),
    ])),
]);
const nav = (name, start) => s([M1, [name, {hl: start}, 'n']], [o(`HL from &${start.toString(16).toUpperCase()}`, reg('n', 'hl'))]);
add(0xBC20, 'SCR_NEXT_BYTE', 'SCR', [nav('SCR_NEXT_BYTE', 0xC000), nav('SCR_NEXT_BYTE', 0xC04F), nav('SCR_NEXT_BYTE', 0xC7FF)]);
add(0xBC23, 'SCR_PREV_BYTE', 'SCR', [nav('SCR_PREV_BYTE', 0xC001), nav('SCR_PREV_BYTE', 0xC050), nav('SCR_PREV_BYTE', 0xC000)]);
add(0xBC26, 'SCR_NEXT_LINE', 'SCR', [nav('SCR_NEXT_LINE', 0xC000), nav('SCR_NEXT_LINE', 0xF800), nav('SCR_NEXT_LINE', 0xFF80)]);
add(0xBC29, 'SCR_PREV_LINE', 'SCR', [nav('SCR_PREV_LINE', 0xC800), nav('SCR_PREV_LINE', 0xC050), nav('SCR_PREV_LINE', 0xC000)]);
add(0xBC2C, 'SCR_INK_ENCODE', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ...[0, 1, 2, 3, 5, 15].map(p => ['SCR_INK_ENCODE', {a: p}, 'e' + p])], [
        o(`mode ${mode}: encoded bytes of pens 0, 1, 2, 3, 5, 15`, m => [0, 1, 2, 3, 5, 15].map(p => m.t['e' + p].a)),
    ])),
]);
add(0xBC2F, 'SCR_INK_DECODE', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ...[0x00, 0x88, 0x80, 0x08, 0xC0, 0xFF, 0x0A].map(v => ['SCR_INK_DECODE', {a: v}, 'd' + v])], [
        o(`mode ${mode}: pens of bytes &00, &88, &80, &08, &C0, &FF, &0A`, m => [0x00, 0x88, 0x80, 0x08, 0xC0, 0xFF, 0x0A].map(v => m.t['d' + v].a)),
    ])),
]);
add(0xBC32, 'SCR_SET_INK', 'SCR', [
    s([['SCR_SET_INK', {a: 2, b: 6, c: 6}], ['SCR_SET_INK', {a: 17, b: 24, c: 24}], ['SCR_GET_INK', {a: 2}, 'g'], ['WAIT', 2]], [
        o('SCR GET INK B, C', reg('g', 'b', 'c')),
        o('gate array colour of pen 2 and pen 1 (pen masked to 0-15)', m => [m.ink(2), m.ink(1)]),
    ]),
]);
add(0xBC35, 'SCR_GET_INK', 'SCR', [
    s([...getInks('i')], [o('start-up inks 0-15 (B, C)', inks('i'))]),
    s([['SCR_SET_INK', {a: 3, b: 5, c: 9}], ['SCR_GET_INK', {a: 3}, 'g']], [o('two colours read back in order (B, C)', reg('g', 'b', 'c'))]),
]);
add(0xBC38, 'SCR_SET_BORDER', 'SCR', [
    s([['SCR_SET_BORDER', {b: 26, c: 26}], ['SCR_GET_BORDER', {}, 'g'], ['WAIT', 2]], [
        o('SCR GET BORDER B, C', reg('g', 'b', 'c')),
        o('gate array border colour', m => m.border()),
    ]),
]);
add(0xBC3B, 'SCR_GET_BORDER', 'SCR', [s([['SCR_GET_BORDER', {}, 'g']], [o('start-up border B, C', reg('g', 'b', 'c'))])]);
add(0xBC3E, 'SCR_SET_FLASHING', 'SCR', [
    s([['SCR_SET_FLASHING', {h: 7, l: 3}], ['SCR_GET_FLASHING', {}, 'g']], [o('SCR GET FLASHING H, L', reg('g', 'h', 'l'))]),
]);
add(0xBC41, 'SCR_GET_FLASHING', 'SCR', [s([['SCR_GET_FLASHING', {}, 'g']], [o('defaults H, L', reg('g', 'h', 'l'))])]);
add(0xBC44, 'SCR_FILL_BOX', 'SCR', [
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 2, d: 6, l: 1, e: 3}]], [o(scrLabel, scr)]),
    // (corners given the wrong way round are outside the documented entry
    // conditions: the original then writes far outside the box, so that is
    // not compared)
    s([['SCR_SET_MODE', {a: 0}], ['SCR_FILL_BOX', {a: 0x3C, h: 0, d: 19, l: 24, e: 24}], ['SCR_FILL_BOX', {a: 0xC3, h: 7, d: 7, l: 0, e: 24}]], [o(scrLabel + ' (mode 0)', scr)]),
    s([['SCR_SET_MODE', {a: 2}], ['SCR_FILL_BOX', {a: 0xFF, h: 70, d: 79, l: 20, e: 22}]], [o(scrLabel + ' (mode 2)', scr)]),
]);
add(0xBC47, 'SCR_FLOOD_BOX', 'SCR', [
    s([M1, ['SCR_FLOOD_BOX', {c: 0xFF, hl: 0xC0A2, d: 5, e: 12}]], [o(scrLabel, scr)]),
]);
add(0xBC4A, 'SCR_CHAR_INVERT', 'SCR', [
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 0, d: 4, l: 0, e: 0}], ['SCR_CHAR_INVERT', {b: 0x00, c: 0xF0, h: 2, l: 0}], ['SCR_CHAR_INVERT', {b: 0x00, c: 0xF0, h: 3, l: 1}]], [o(scrLabel, scr)]),
]);
add(0xBC4D, 'SCR_HW_ROLL', 'SCR', [
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 0, d: 39, l: 0, e: 24}], ['SCR_HW_ROLL', {b: 0, a: 0x0F}], ['SCR_GET_LOCATION', {}, 'l']], [
        o('offset after rolling down (HL)', reg('l', 'hl')), o(scrLabel, scr),
    ]),
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 0, d: 39, l: 0, e: 24}], ['SCR_HW_ROLL', {b: 1, a: 0x0F}], ['SCR_GET_LOCATION', {}, 'l']], [
        o('offset after rolling up (HL)', reg('l', 'hl')), o(scrLabel, scr),
    ]),
]);
add(0xBC50, 'SCR_SW_ROLL', 'SCR', [
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 2, d: 5, l: 2, e: 2}], ['SCR_SW_ROLL', {b: 0, a: 0x0F, h: 1, d: 8, l: 1, e: 6}]], [o(scrLabel + ' (down)', scr)]),
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 2, d: 5, l: 4, e: 4}], ['SCR_SW_ROLL', {b: 1, a: 0x0F, h: 1, d: 8, l: 1, e: 6}]], [o(scrLabel + ' (up)', scr)]),
]);
add(0xBC53, 'SCR_UNPACK', 'SCR', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['SCR_UNPACK', {hl: 0x5810, de: 0x5900}]], [
        o(`mode ${mode}: the expanded matrix at DE`, m => Array.from({length: 32}, (_, i) => m.peek(0x5900 + i)).slice(0, [32, 16, 8][mode])),
    ], {ram: [bytes(0x5810, [0x81, 0x42, 0x24, 0x18, 0xF0, 0x0F, 0xAA, 0x55])]})),
]);
add(0xBC56, 'SCR_REPACK', 'SCR', [
    s([M1, ['SCR_FILL_BOX', {a: 0xF0, h: 0, d: 0, l: 0, e: 0}], ['SCR_REPACK', {a: 0xF0, h: 0, l: 0, de: 0x5900}], ['SCR_REPACK', {a: 0x00, h: 1, l: 0, de: 0x5908}]], [
        o('matrix of a filled cell and of a blank cell (pen 0)', m => Array.from({length: 16}, (_, i) => m.peek(0x5900 + i))),
    ]),
]);
add(0xBC59, 'SCR_ACCESS', 'SCR', [
    s([M1, ['SCR_ACCESS', {a: 1}], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}], ['GRA_PLOT_ABSOLUTE', {de: 60, hl: 50}], ['SCR_ACCESS', {a: 0}]], [
        o('XOR: plotted twice cancels, once sets', m => [m.pixel(1, 25, 25), m.pixel(1, 30, 25)]),
    ]),
    s([M1, ['GRA_SET_PEN', {a: 3}], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}], ['SCR_ACCESS', {a: 2}], ['GRA_SET_PEN', {a: 1}], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}],
        ['SCR_ACCESS', {a: 3}], ['GRA_SET_PEN', {a: 2}], ['GRA_PLOT_ABSOLUTE', {de: 60, hl: 50}], ['SCR_ACCESS', {a: 0}]], [
        o('AND and OR modes', m => [m.pixel(1, 25, 25), m.pixel(1, 30, 25)]),
    ]),
]);
add(0xBC5C, 'SCR_PIXELS', 'SCR', [
    s([M1, ['SCR_PIXELS', {b: 0xFF, c: 0x88, hl: 0xC000}], ['SCR_ACCESS', {a: 1}], ['SCR_PIXELS', {b: 0xFF, c: 0x44, hl: 0xC001}], ['SCR_PIXELS', {b: 0xFF, c: 0x44, hl: 0xC001}], ['SCR_ACCESS', {a: 0}]], [
        o('bytes at &C000, &C001', m => [m.peek(0xC000), m.peek(0xC001)]),
    ]),
]);
add(0xBC5F, 'SCR_HORIZONTAL', 'SCR', [
    s([M1, ['SCR_HORIZONTAL', {a: 0xF0, de: 3, bc: 200, hl: 50}]], [o(scrLabel, scr)]),
]);
add(0xBC62, 'SCR_VERTICAL', 'SCR', [
    s([M1, ['SCR_VERTICAL', {a: 0xF0, de: 77, hl: 10, bc: 150}]], [o(scrLabel, scr)]),
]);

// ---- Cassette manager (no tape is present) -----------------------------------
// The file entries are compared on files: the original 6128 with AMSDOS in
// upper ROM 7 and the files on a disc in drive A (as a 6128 is used), this
// firmware with the same files on the host (its &B580 doorbell); see
// test/conformance/disc.mjs. Text a firmware prints is caught through the TXT
// OUT ACTION indirection (TXT OUTPUT goes through it), from &7000, count at
// &5DFE. Neither machine has a tape: the record entries (CAS READ, WRITE,
// CHECK) are compared on their ESC (break) exit, and CAS SET SPEED, whose
// only effect is the signal written to a tape, on leaving the files alone.
const CBUF = 0x6000, CBUF2 = 0x7800, CNAME = 0x5F00, CAP = 0x7000, CAPN = 0x5DFE;
const casNames = ['DATA.BIN', 'TEXT.TXT', 'NEW.TXT', 'NONE.BIN', 'OUT.BIN'];
const nameAt = n => CNAME + 16 * casNames.indexOf(n);
const binData = [0x41, 0x42, 0x43, 0x44, 0x00, 0xFF];
const casFiles = [
    ['DATA.BIN', [...withHeader('DATA.BIN', 2, 0x4000, 0x4010, Uint8Array.from(binData))]],
    ['TEXT.TXT', str('HELLO\r\nCPC\r\n')],
];
const capture = [
    // &5D60: point TXT OUT ACTION at &5D80, which keeps the character
    bytes(0x5D60, [0x3E, 0xC3, 0x32, 0xD9, 0xBD, 0x21, 0x80, 0x5D, 0x22, 0xDA, 0xBD, 0x21, 0x00, 0x70, 0x22, 0xFE, 0x5D, 0xC9]),
    bytes(0x5D80, [0xE5, 0x2A, 0xFE, 0x5D, 0x77, 0x23, 0x22, 0xFE, 0x5D, 0xE1, 0xC9]),
];
const casRam = [...casNames.map(n => bytes(nameAt(n), str(n))), bytes(0x5D00, [1, 2, 3, 4]), ...capture];
const fileSc = (calls, out, extra = {}) => s(calls, out, {files: casFiles, ram: casRam, maxFrames: 1500, ...extra});
const inOpen = (n, tag) => ['CAS_IN_OPEN', {b: n.length, hl: nameAt(n), de: CBUF}, tag];
const outOpen = (n, tag) => ['CAS_OUT_OPEN', {b: n.length, hl: nameAt(n), de: CBUF2}, tag];
const captured = m => String.fromCharCode(...Array.from({length: m.peek16(CAPN) - CAP}, (_, i) => m.peek(CAP + i)));
const capturing = [0x5D60];
// the header at HL: name (bytes 0-11, AMSDOS: user, name, extension), type,
// data location, first block flag, logical length, entry (18, 21-27)
const header = tag => m => [...Array.from({length: 12}, (_, i) => m.peek(m.t[tag].hl + i)),
    ...[18, 21, 22, 23, 24, 25, 26, 27].map(i => m.peek(m.t[tag].hl + i))];
const ok = tag => o('carry true, zero false', reg(tag, 'carry', 'zero'));
const chars = (...tags) => m => tags.map(t => [m.t[t].a, m.t[t].carry]);
const escKeys = {keys: [[60, KEY_ESC, true], [64, KEY_ESC, false]]};
add(0xBC65, 'CAS_INITIALISE', 'CAS', [
    s([['CAS_START_MOTOR'], ['CAS_INITIALISE'], ['WAIT', 1]], [o('motor off (PPI port C bit 4)', m => m.ppiC() & 0x10)], {maxFrames: 600}),
]);
add(0xBC68, 'CAS_SET_SPEED', 'CAS', [
    fileSc([['CAS_SET_SPEED', {hl: 167, a: 50}], outOpen('NEW.TXT', 'o'), ['CAS_OUT_CHAR', {a: 0x5A}], ['CAS_OUT_CLOSE', {}, 'c'],
        inOpen('NEW.TXT', 'i'), ['CAS_IN_CHAR', {}, 'a']], [
        o('a file is still written and read back (carry of each, the character)', m => [m.t.o.carry, m.t.c.carry, m.t.i.carry, m.t.a.a]),
    ]),
]);
add(0xBC6B, 'CAS_NOISY', 'CAS', [
    ...[0, 0xFF].map(a => fileSc([capturing, ['CAS_NOISY', {a}], inOpen('TEXT.TXT', 'i'), ['CAS_IN_CHAR'], ['CAS_IN_CLOSE']], [
        o(`messages ${a ? 'off' : 'on'}: what reading a file prints`, captured),
    ])),
]);
add(0xBC6E, 'CAS_START_MOTOR', 'CAS', [
    s([['CAS_START_MOTOR', {a: 0x55}, 's'], ['CAS_START_MOTOR', {a: 0x55}, 't'], ['WAIT', 1]], [
        o('carry true; A = previous motor state (bit 4) twice', m => [m.t.s.carry, m.t.s.a & 0x10, m.t.t.a & 0x10]),
        o('PPI port C bit 4 set', m => m.ppiC() & 0x10),
    ], {maxFrames: 600}),
]);
add(0xBC71, 'CAS_STOP_MOTOR', 'CAS', [
    s([['CAS_START_MOTOR'], ['CAS_STOP_MOTOR', {a: 0x55}, 's'], ['WAIT', 1]], [
        o('carry true; A = previous state (bit 4)', m => [m.t.s.carry, m.t.s.a & 0x10]),
        o('PPI port C bit 4 clear', m => m.ppiC() & 0x10),
    ], {maxFrames: 600}),
]);
add(0xBC74, 'CAS_RESTORE_MOTOR', 'CAS', [
    s([['CAS_START_MOTOR', {}, 's'], ['CAS_RESTORE_MOTOR', {a: 0}], ['WAIT', 1]], [o('motor back to off (port C bit 4)', m => m.ppiC() & 0x10)], {maxFrames: 600}),
]);
add(0xBC77, 'CAS_IN_OPEN', 'CAS', [
    fileSc([inOpen('DATA.BIN', 'o')], [
        ok('o'), o('binary file: A = type, DE = data location, BC = logical length', reg('o', 'a', 'de', 'bc')),
        o('its header at HL (bytes 0-11, 18, 21-27)', header('o')),
    ]),
    fileSc([inOpen('TEXT.TXT', 'o')], [
        ok('o'), o('ASCII file (no header): A = type, DE = the buffer, BC = logical length', reg('o', 'a', 'de', 'bc')),
        o('the header made up for it at HL (bytes 0-11, 18, 21-27)', header('o')),
    ]),
    fileSc([inOpen('NONE.BIN', 'o'), ['CAS_IN_CLOSE', {}, 'c']], [
        o('no such file: carry false, zero false', reg('o', 'carry', 'zero')),
        o('and no file is open (CAS IN CLOSE carry false)', reg('c', 'carry')),
    ]),
    fileSc([inOpen('DATA.BIN'), inOpen('TEXT.TXT', 'o')], [o('a file already open: carry false', reg('o', 'carry'))]),
]);
add(0xBC7A, 'CAS_IN_CLOSE', 'CAS', [
    s([['CAS_IN_CLOSE', {a: 0x55}, 'c']], [o('no file open: carry false', reg('c', 'carry'))]),
    fileSc([inOpen('TEXT.TXT'), ['CAS_IN_CLOSE', {}, 'c'], ['CAS_IN_CLOSE', {}, 'd']], [
        o('open file: carry true; then none is open (carry false)', m => [m.t.c.carry, m.t.d.carry]),
    ]),
]);
add(0xBC7D, 'CAS_IN_ABANDON', 'CAS', [
    s([['CAS_IN_ABANDON'], ['CAS_IN_CLOSE', {}, 'c']], [o('afterwards no file is open (CAS IN CLOSE carry false)', reg('c', 'carry'))]),
    fileSc([inOpen('TEXT.TXT'), ['CAS_IN_ABANDON'], ['CAS_IN_CLOSE', {}, 'c'], inOpen('DATA.BIN', 'o')], [
        o('an open file abandoned: none open, another can be opened', m => [m.t.c.carry, m.t.o.carry]),
    ]),
]);
add(0xBC80, 'CAS_IN_CHAR', 'CAS', [
    s([['CAS_IN_CHAR', {a: 0x55}, 'c']], [o('no file open: carry false, zero false, A = error code', reg('c', 'carry', 'zero', 'a'))]),
    fileSc([inOpen('TEXT.TXT'), ...'abcdefghijklm'.split('').map(t => ['CAS_IN_CHAR', {}, t])], [
        o('the characters of an ASCII file (A, carry)', chars(...'abcdefghijkl')),
        o('then the end: carry false, zero false, A = error code', reg('m', 'carry', 'zero', 'a')),
    ]),
]);
add(0xBC83, 'CAS_IN_DIRECT', 'CAS', [
    s([['CAS_IN_DIRECT', {a: 0x55, hl: 0x5000}, 'c']], [o('no file open: carry false, A = error code', reg('c', 'carry', 'a'))]),
    fileSc([inOpen('DATA.BIN'), ['CAS_IN_DIRECT', {hl: 0x7400}, 'd']], [
        ok('d'), o('HL = the entry address', reg('d', 'hl')),
        o('the data read to &7400', m => Array.from({length: binData.length + 2}, (_, i) => m.peek(0x7400 + i))),
    ]),
]);
add(0xBC86, 'CAS_RETURN', 'CAS', [
    fileSc([inOpen('TEXT.TXT'), ['CAS_IN_CHAR', {}, 'a'], ['CAS_RETURN'], ['CAS_IN_CHAR', {}, 'b'], ['CAS_IN_CHAR', {}, 'c']], [
        o('the character put back is read again, then the next', chars('a', 'b', 'c')),
    ]),
]);
add(0xBC89, 'CAS_TEST_EOF', 'CAS', [
    s([['CAS_TEST_EOF', {a: 0x55}, 'c']], [o('no file open: carry false, A = error code', reg('c', 'carry', 'a'))]),
    fileSc([inOpen('TEXT.TXT'), ['CAS_TEST_EOF', {}, 'a'], ...Array.from({length: 12}, () => ['CAS_IN_CHAR']), ['CAS_TEST_EOF', {}, 'b']], [
        o('before the end: carry true', reg('a', 'carry')),
        o('at the end: carry false, A = error code', reg('b', 'carry', 'a')),
    ]),
]);
add(0xBC8C, 'CAS_OUT_OPEN', 'CAS', [
    fileSc([outOpen('NEW.TXT', 'o'), ['CAS_OUT_CHAR', {a: 0x51}], ['CAS_OUT_CLOSE'], inOpen('NEW.TXT', 'i'), ['CAS_IN_CHAR', {}, 'a']], [
        ok('o'), o('the header it will write at HL (bytes 0-11, 18, 21-27)', header('o')),
        o('the file written can be opened and read (carry, A = type; the character)', m => [m.t.i.carry, m.t.i.a, m.t.a.a]),
    ]),
    fileSc([outOpen('NEW.TXT'), outOpen('OUT.BIN', 'o')], [o('a file already open: carry false', reg('o', 'carry'))]),
]);
add(0xBC8F, 'CAS_OUT_CLOSE', 'CAS', [
    s([['CAS_OUT_CLOSE', {a: 0x55}, 'c']], [o('no file open: carry false', reg('c', 'carry'))]),
    fileSc([outOpen('NEW.TXT'), ['CAS_OUT_CHAR', {a: 0x51}], ['CAS_OUT_CLOSE', {}, 'c'], ['CAS_OUT_CLOSE', {}, 'd']], [
        o('open file: carry true; then none is open (carry false)', m => [m.t.c.carry, m.t.d.carry]),
    ]),
]);
add(0xBC92, 'CAS_OUT_ABANDON', 'CAS', [
    s([['CAS_OUT_ABANDON'], ['CAS_OUT_CLOSE', {}, 'c']], [o('afterwards no file is open', reg('c', 'carry'))]),
    fileSc([outOpen('NEW.TXT'), ['CAS_OUT_CHAR', {a: 0x51}], ['CAS_OUT_ABANDON'], ['CAS_OUT_CLOSE', {}, 'c'], inOpen('NEW.TXT', 'i')], [
        o('abandoned: none open, and the file was not written (CAS IN OPEN carry false)', m => [m.t.c.carry, m.t.i.carry]),
    ]),
]);
add(0xBC95, 'CAS_OUT_CHAR', 'CAS', [
    s([['CAS_OUT_CHAR', {a: 0x41}, 'c']], [o('no file open: carry false, A = error code', reg('c', 'carry', 'a'))]),
    fileSc([outOpen('NEW.TXT'), ...[0x41, 0x0D, 0x0A, 0x42].map((a, k) => ['CAS_OUT_CHAR', {a}, 'w' + k]), ['CAS_OUT_CLOSE'],
        inOpen('NEW.TXT'), ...[0, 1, 2, 3, 4].map(k => ['CAS_IN_CHAR', {}, 'r' + k])], [
        o('each write: carry true', m => [0, 1, 2, 3].map(k => m.t['w' + k].carry)),
        o('read back (A, carry), then the end', chars('r0', 'r1', 'r2', 'r3', 'r4')),
    ]),
]);
add(0xBC98, 'CAS_OUT_DIRECT', 'CAS', [
    s([['CAS_OUT_DIRECT', {a: 2, hl: 0x5000, de: 16, bc: 0x5000}, 'c']], [o('no file open: carry false, A = error code', reg('c', 'carry', 'a'))]),
    fileSc([outOpen('OUT.BIN'), ['CAS_OUT_DIRECT', {hl: 0x5D00, de: 4, bc: 0x1234, a: 2}, 'w'], ['CAS_OUT_CLOSE', {}, 'c'],
        inOpen('OUT.BIN', 'i'), ['CAS_IN_DIRECT', {hl: 0x7400}, 'd']], [
        ok('w'), o('closed: carry true', reg('c', 'carry')),
        o('read back: A = type, DE = location, BC = length; entry (CAS IN DIRECT HL)', m => [m.t.i.a, m.t.i.de, m.t.i.bc, m.t.d.hl]),
        o('the data', m => Array.from({length: 4}, (_, i) => m.peek(0x7400 + i))),
    ]),
]);
add(0xBC9B, 'CAS_CATALOG', 'CAS', [
    fileSc([capturing, ['CAS_CATALOG', {de: CBUF}, 'c']], [
        ok('c'),
        o('the file names it prints', m => [...new Set(captured(m).toUpperCase().match(/[A-Z0-9]+ *\.[A-Z0-9]*/g)?.map(x => x.replace(/ /g, '')) ?? [])].sort()),
    ]),
    fileSc([inOpen('TEXT.TXT'), ['CAS_CATALOG', {de: CBUF}, 'c']], [o('a file open for reading: carry false', reg('c', 'carry'))]),
]);
add(0xBC9E, 'CAS_WRITE', 'CAS', [
    s([['WAIT', 2], ['CAS_WRITE', {hl: 0x5D00, de: 4, a: 0x2C}, 'w']], [
        o('ESC pressed: carry false, zero true, A = 0 (break)', reg('w', 'carry', 'zero', 'a')),
    ], {keys: [[20, KEY_ESC, true], [200, KEY_ESC, false]], maxFrames: 600}),
]);
add(0xBCA1, 'CAS_READ', 'CAS', [
    s([['CAS_READ', {hl: 0x7400, de: 0x100, a: 0x2C}, 'r'], ['WAIT', 1]], [
        o('no tape; ESC pressed: carry false, zero true, A = 0 (break)', reg('r', 'carry', 'zero', 'a')),
        o('motor off again (PPI port C bit 4)', m => m.ppiC() & 0x10),
    ], {...escKeys, maxFrames: 600}),
]);
add(0xBCA4, 'CAS_CHECK', 'CAS', [
    s([['CAS_CHECK', {hl: 0x7400, de: 0x100, a: 0x2C}, 'r'], ['WAIT', 1]], [
        o('no tape; ESC pressed: carry false, zero true, A = 0 (break)', reg('r', 'carry', 'zero', 'a')),
        o('motor off again (PPI port C bit 4)', m => m.ppiC() & 0x10),
    ], {...escKeys, maxFrames: 600}),
]);

// ---- Sound manager ----------------------------------------------------------
const snd = (addr, list) => bytes(addr, list);
// channel A, no envelopes, period 284 (middle C), volume 12, 2 s
const toneA = snd(0x5600, [0x01, 0, 0, 0x1C, 0x01, 0, 12, 200, 0]);
const toneAHold = snd(0x5610, [0x41, 0, 0, 0x1C, 0x01, 0, 12, 200, 0]);
const psgA = m => [m.psg(0), m.psg(1) & 0x0F, m.psg(8) & 0x0F, m.psg(7) & 0x09];
const psgLabel = 'sound chip: channel A period (R0, R1), volume (R8), mixer bits for A (R7 & 9)';
add(0xBCA7, 'SOUND_RESET', 'SOUND', [
    s([['SOUND_QUEUE', {hl: 0x5600}], ['WAIT', 2], ['SOUND_RESET'], ['SOUND_CHECK', {a: 1}, 'c'], ['WAIT', 2]], [
        o('SOUND CHECK A: queue empty, nothing playing', reg('c', 'a')),
        o('channel A silent (R8)', m => m.psg(8) & 0x0F),
    ], {ram: [toneA]}),
]);
add(0xBCAA, 'SOUND_QUEUE', 'SOUND', [
    s([['SOUND_QUEUE', {hl: 0x5600}, 'q'], ['WAIT', 3], ['SOUND_CHECK', {a: 1}, 'c']], [
        o('carry true (queued)', reg('q', 'carry')),
        o(psgLabel, psgA),
        o('SOUND CHECK A: active bit and free spaces', m => m.t.c.a & 0x87),
    ], {ram: [toneA]}),
    s([['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5600}, 'f']], [
        o('a full queue refuses the sound (carry false)', reg('f', 'carry')),
    ], {ram: [toneA]}),
]);
add(0xBCAD, 'SOUND_CHECK', 'SOUND', [
    s([['SOUND_CHECK', {a: 1}, 'a'], ['SOUND_CHECK', {a: 4}, 'c']], [o('idle channels A and C: A', m => [m.t.a.a, m.t.c.a])]),
    s([['SOUND_QUEUE', {hl: 0x5610}], ['SOUND_CHECK', {a: 1}, 'a']], [o('a held sound at the head: A', reg('a', 'a'))], {ram: [toneAHold]}),
]);
add(0xBCB0, 'SOUND_ARM_EVENT', 'SOUND', [
    s([['KL_INIT_EVENT', {hl: 0x5520, b: 0x81, c: 0, de: EVT}], ['SOUND_ARM_EVENT', {a: 1, hl: 0x5520}], ['WAIT', 3]], [
        o('event kicked at once when the queue has space (calls counted)', m => m.peek16(COUNT) > 0),
    ], {ram: [evtCode]}),
    s([['SOUND_QUEUE', {hl: 0x5600}], ['SOUND_QUEUE', {hl: 0x5620}], ['SOUND_QUEUE', {hl: 0x5620}], ['SOUND_QUEUE', {hl: 0x5620}], ['SOUND_QUEUE', {hl: 0x5620}],
        ['KL_INIT_EVENT', {hl: 0x5520, b: 0x81, c: 0, de: EVT}], ['SOUND_ARM_EVENT', {a: 1, hl: 0x5520}], [0x5140], ['WAIT', 50]], [
        o('a full queue: not kicked at once; kicked once when a sound has left it (calls at the arming, after 1 s)', m => [m.peek(0x5190), m.peek16(COUNT)]),
    ], {ram: [evtCode, snd(0x5600, [0x01, 0, 0, 0x1C, 0x01, 0, 12, 20, 0]), snd(0x5620, [0x01, 0, 0, 0x1C, 0x01, 0, 12, 20, 0]),
        bytes(0x5140, [0x3A, 0x80, 0x51, 0x32, 0x90, 0x51, 0xC9])]}),
]);
add(0xBCB3, 'SOUND_RELEASE', 'SOUND', [
    s([['SOUND_QUEUE', {hl: 0x5610}], ['WAIT', 2], ['SOUND_CHECK', {a: 1}, 'a'], ['SOUND_RELEASE', {a: 1}], ['WAIT', 3], ['SOUND_CHECK', {a: 1}, 'b']], [
        o('held, then playing after the release (SOUND CHECK A bits 6, 7)', m => [m.t.a.a & 0xC0, m.t.b.a & 0xC0]),
        o(psgLabel, psgA),
    ], {ram: [toneAHold]}),
]);
add(0xBCB6, 'SOUND_HOLD', 'SOUND', [
    s([['SOUND_QUEUE', {hl: 0x5600}], ['WAIT', 3], ['SOUND_HOLD', {}, 'h'], ['WAIT', 2]], [
        o('carry true (a sound was playing)', reg('h', 'carry')),
        o('channel A silent (R8)', m => m.psg(8) & 0x0F),
    ], {ram: [toneA]}),
    s([['SOUND_HOLD', {}, 'h']], [o('nothing playing: carry false', reg('h', 'carry'))]),
]);
add(0xBCB9, 'SOUND_CONTINUE', 'SOUND', [
    s([['SOUND_QUEUE', {hl: 0x5600}], ['WAIT', 3], ['SOUND_HOLD'], ['WAIT', 2], ['SOUND_CONTINUE'], ['WAIT', 3]], [o(psgLabel, psgA)], {ram: [toneA]}),
]);
// amplitude envelope: 2 sections (5 steps of +2 every 2/100 s, 5 steps of -1)
const aenv = bytes(0x5700, [2, 5, 2, 2, 5, 0xFF, 2]);
add(0xBCBC, 'SOUND_AMPL_ENVELOPE', 'SOUND', [
    s([['SOUND_AMPL_ENVELOPE', {a: 3, hl: 0x5700}, 'e'], ['SOUND_A_ADDRESS', {a: 3}, 'g']], [
        o('carry true', reg('e', 'carry')),
        o('stored envelope read back through SOUND A ADDRESS (sections and their bytes)', m => Array.from({length: 7}, (_, i) => m.peek(m.t.g.hl + i))),
    ], {ram: [aenv]}),
    s([['SOUND_AMPL_ENVELOPE', {a: 0, hl: 0x5700}, 'e'], ['SOUND_AMPL_ENVELOPE', {a: 16, hl: 0x5700}, 'f']], [o('envelopes 0 and 16 refused (carry false)', m => [m.t.e.carry, m.t.f.carry])], {ram: [aenv]}),
    s([['SOUND_AMPL_ENVELOPE', {a: 1, hl: 0x5700}], ['SOUND_QUEUE', {hl: 0x5620}], ['WAIT', 25]], [o('volume after the envelope ran (R8)', m => m.psg(8) & 0x0F)], {ram: [aenv, snd(0x5620, [0x01, 1, 0, 0x1C, 0x01, 0, 0, 0, 0])]}),
]);
// tone envelope: 1 section, 10 steps of +5 period every 1/100 s
const tenv = bytes(0x5740, [1, 10, 5, 1]);
add(0xBCBF, 'SOUND_TONE_ENVELOPE', 'SOUND', [
    s([['SOUND_TONE_ENVELOPE', {a: 2, hl: 0x5740}, 'e'], ['SOUND_T_ADDRESS', {a: 2}, 'g']], [
        o('carry true', reg('e', 'carry')),
        o('stored envelope read back through SOUND T ADDRESS', m => Array.from({length: 4}, (_, i) => m.peek(m.t.g.hl + i))),
    ], {ram: [tenv]}),
    s([['SOUND_TONE_ENVELOPE', {a: 1, hl: 0x5740}], ['SOUND_QUEUE', {hl: 0x5630}], ['WAIT', 10]], [o('period after the envelope ran (R0, R1)', m => [m.psg(0), m.psg(1)])], {ram: [tenv, snd(0x5630, [0x01, 0, 1, 0x00, 0x01, 0, 12, 200, 0])]}),
]);
add(0xBCC2, 'SOUND_A_ADDRESS', 'SOUND', [
    s([['SOUND_AMPL_ENVELOPE', {a: 5, hl: 0x5700}], ['SOUND_A_ADDRESS', {a: 5}, 'g'], ['SOUND_A_ADDRESS', {a: 0}, 'z']], [
        o('carry true, BC (length)', reg('g', 'carry', 'bc')),
        o('envelope 0: carry false', reg('z', 'carry')),
    ], {ram: [aenv]}),
]);
add(0xBCC5, 'SOUND_T_ADDRESS', 'SOUND', [
    s([['SOUND_TONE_ENVELOPE', {a: 5, hl: 0x5740}], ['SOUND_T_ADDRESS', {a: 5}, 'g'], ['SOUND_T_ADDRESS', {a: 16}, 'z']], [
        o('carry true, BC (length)', reg('g', 'carry', 'bc')),
        o('envelope 16: carry false', reg('z', 'carry')),
    ], {ram: [tenv]}),
]);

// ---- Kernel -------------------------------------------------------------------
const rsx = [bytes(0x5400, [0x08, 0x54, 0xC3, 0x10, 0x54, 0, 0, 0, ...str('TES'), 0x54 | 0x80, 0, 0, 0, 0, 0, 0, 0xC9]),
    bytes(0x5430, [...str('TES'), 0x54 | 0x80]), bytes(0x5438, [...str('NON'), 0x45 | 0x80])];
add(0xBCC8, 'KL_CHOKE_OFF', 'KL', [
    s([['KL_NEW_FRAME_FLY', {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['KL_CHOKE_OFF', {}, 'k'], ['WAIT', 1], ['KL_TIME_PLEASE', {}, 'x']], [
        o('frame flyback events stopped (calls during the wait after it)', m => m.peek16(COUNT) <= 2),
        o('B = ROM select of the foreground program', reg('k', 'b')),
    ], {ram: [evtCode]}),
]);
add(0xBCCB, 'KL_ROM_WALK', 'KL', [
    s([['KL_ROM_WALK', {de: 0x0040, hl: 0xABFF}, 'w']], [o('no background ROMs: DE, HL unchanged', reg('w', 'de', 'hl'))]),
]);
add(0xBCCE, 'KL_INIT_BACK', 'KL', [
    s([['KL_INIT_BACK', {c: 7, de: 0x0040, hl: 0xABFF}, 'w']], [o('slot 7 is not a background ROM: DE, HL unchanged', reg('w', 'de', 'hl'))]),
]);
add(0xBCD1, 'KL_LOG_EXT', 'KL', [
    s([['KL_LOG_EXT', {bc: 0x5400, hl: 0x5420}], ['KL_FIND_COMMAND', {hl: 0x5430}, 'f']], [
        o('the command is found: carry, HL (routine), C (ROM select)', reg('f', 'carry', 'hl', 'c')),
    ], {ram: rsx}),
]);
add(0xBCD4, 'KL_FIND_COMMAND', 'KL', [
    // (an unknown name is not tried: the search then goes on into the
    // foreground ROMs, which the empty slots of this machine make unusable)
    s([['KL_LOG_EXT', {bc: 0x5400, hl: 0x5420}], ['KL_FIND_COMMAND', {hl: 0x5430}, 'f']], [
        o('a logged command: carry true, HL (its jumpblock entry), C (&FF: RAM)', reg('f', 'carry', 'hl', 'c')),
    ], {ram: rsx}),
]);
const counted = (lo, hi) => m => { const n = m.peek16(COUNT); return n >= lo && n <= hi; };
add(0xBCD7, 'KL_NEW_FRAME_FLY', 'KL', [
    s([['KL_NEW_FRAME_FLY', {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['WAIT', 10]], [o('routine runs every frame (about 10 calls in 10/50 s)', counted(8, 12))], {ram: [evtCode]}),
]);
add(0xBCDA, 'KL_ADD_FRAME_FLY', 'KL', [
    s([['KL_INIT_EVENT', {hl: 0x5502, b: 0x81, c: 0, de: EVT}], ['KL_ADD_FRAME_FLY', {hl: 0x5500}], ['WAIT', 10]], [o('about 10 calls in 10/50 s', counted(8, 12))], {ram: [evtCode]}),
]);
add(0xBCDD, 'KL_DEL_FRAME_FLY', 'KL', [
    s([['KL_NEW_FRAME_FLY', {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['KL_DEL_FRAME_FLY', {hl: 0x5500}], ['WAIT', 10]], [o('no calls after the removal', m => m.peek16(COUNT) <= 1)], {ram: [evtCode]}),
]);
// (the fast ticker counts go on until the run stops, a few ticks after the
// wait: the original reaches 69 on the current emulator core)
add(0xBCE0, 'KL_NEW_FAST_TICKER', 'KL', [
    s([['KL_NEW_FAST_TICKER', {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['WAIT', 10]], [o('routine runs 300 times a second (about 60 calls in 10/50 s)', counted(54, 72))], {ram: [evtCode]}),
]);
add(0xBCE3, 'KL_ADD_FAST_TICKER', 'KL', [
    s([['KL_INIT_EVENT', {hl: 0x5502, b: 0x81, c: 0, de: EVT}], ['KL_ADD_FAST_TICKER', {hl: 0x5500}], ['WAIT', 10]], [o('about 60 calls in 10/50 s', counted(54, 72))], {ram: [evtCode]}),
]);
add(0xBCE6, 'KL_DEL_FAST_TICKER', 'KL', [
    s([['KL_NEW_FAST_TICKER', {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['KL_DEL_FAST_TICKER', {hl: 0x5500}], ['WAIT', 10]], [o('no calls after the removal', m => m.peek16(COUNT) <= 1)], {ram: [evtCode]}),
]);
// The original firmware does not count its ticker list down during its first
// 0.8-0.9 s after reset on this emulator core (about 20 frames into a
// script): a ticker added then is first counted at about frame 44 of the run,
// whatever its count, while frame flyback and fast ticker events run from the
// start. From then on it counts once every 1/50 s, as documented and as this
// firmware does from reset. The cause was not found from the interface (it is
// not in the documented behaviour, nor attributable to the emulator on the
// evidence), so the ticker scenarios measure the steady state: they start
// after 30/50 s.
const settle = ['WAIT', 30];
add(0xBCE9, 'KL_ADD_TICKER', 'KL', [
    s([settle, ['KL_INIT_EVENT', {hl: 0x5506, b: 0x81, c: 0, de: EVT}], ['KL_ADD_TICKER', {hl: 0x5500, de: 5, bc: 10}], ['WAIT', 50]], [
        o('first after 5/50 s, then every 10/50 s: 5 calls in 1 s', counted(4, 5)),
    ], {ram: [evtCode]}),
]);
add(0xBCEC, 'KL_DEL_TICKER', 'KL', [
    s([settle, ['KL_INIT_EVENT', {hl: 0x5506, b: 0x81, c: 0, de: EVT}], ['KL_ADD_TICKER', {hl: 0x5500, de: 200, bc: 10}], ['WAIT', 10], ['KL_DEL_TICKER', {hl: 0x5500}, 'd'], ['KL_DEL_TICKER', {hl: 0x5500}, 'e']], [
        o('found: carry true, DE = count left (about 190)', m => [m.t.d.carry, near(m.t.d.de, 190, 3)]),
        o('not in the list: carry false', reg('e', 'carry')),
    ], {ram: [evtCode]}),
]);
add(0xBCEF, 'KL_INIT_EVENT', 'KL', [
    s([['KL_INIT_EVENT', {hl: 0x5520, b: 0x81, c: 0, de: EVT}, 'i'], ['KL_EVENT', {hl: 0x5520}], ['WAIT', 1]], [
        o('HL = address after the 7-byte block', m => m.t.i.hl - 0x5520),
        o('the kicked event runs (one call)', m => m.peek16(COUNT)),
    ], {ram: [evtCode]}),
]);
const syncInit = ['KL_INIT_EVENT', {hl: 0x5520, b: 0x03, c: 0, de: EVT}];
add(0xBCF2, 'KL_EVENT', 'KL', [
    s([syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n'], ['WAIT', 1]], [
        o('a synchronous event waits for KL NEXT SYNC: carry, HL', reg('n', 'carry', 'hl')),
        o('and has not run on its own', m => m.peek16(COUNT)),
    ], {ram: [evtCode]}),
]);
add(0xBCF5, 'KL_SYNC_RESET', 'KL', [
    s([syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_SYNC_RESET'], ['KL_NEXT_SYNC', {}, 'n']], [o('queue emptied: KL NEXT SYNC carry false', reg('n', 'carry'))], {ram: [evtCode]}),
]);
add(0xBCF8, 'KL_DEL_SYNCHRONOUS', 'KL', [
    s([syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_DEL_SYNCHRONOUS', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n']], [o('event removed: KL NEXT SYNC carry false', reg('n', 'carry'))], {ram: [evtCode]}),
]);
add(0xBCFB, 'KL_NEXT_SYNC', 'KL', [
    s([['KL_NEXT_SYNC', {}, 'n']], [o('nothing pending: carry false', reg('n', 'carry'))]),
]);
add(0xBCFE, 'KL_DO_SYNC', 'KL', [
    s([syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n'], ['KL_DO_SYNC', {hl: 0x5520}], ['KL_DONE_SYNC', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'm']], [
        o('the routine ran once', m => m.peek16(COUNT)),
        o('the queue is empty afterwards', reg('m', 'carry')),
    ], {ram: [evtCode]}),
]);
add(0xBD01, 'KL_DONE_SYNC', 'KL', [
    s([syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_EVENT', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n'], ['KL_DO_SYNC', {hl: 0x5520}], ['KL_DONE_SYNC', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'm']], [
        o('kicked twice: still pending after one run (carry, HL)', reg('m', 'carry', 'hl')),
    ], {ram: [evtCode]}),
]);
add(0xBD04, 'KL_EVENT_DISABLE', 'KL', [
    s([syncInit, ['KL_EVENT_DISABLE'], ['KL_EVENT', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n'], ['KL_EVENT_ENABLE']], [o('normal synchronous events held back: KL NEXT SYNC carry', reg('n', 'carry'))], {ram: [evtCode]}),
]);
add(0xBD07, 'KL_EVENT_ENABLE', 'KL', [
    s([syncInit, ['KL_EVENT_DISABLE'], ['KL_EVENT', {hl: 0x5520}], ['KL_EVENT_ENABLE'], ['KL_NEXT_SYNC', {}, 'n']], [o('released: KL NEXT SYNC carry, HL', reg('n', 'carry', 'hl'))], {ram: [evtCode]}),
]);
add(0xBD0A, 'KL_DISARM_EVENT', 'KL', [
    s([syncInit, ['KL_DISARM_EVENT', {hl: 0x5520}], ['KL_EVENT', {hl: 0x5520}], ['KL_NEXT_SYNC', {}, 'n']], [o('disarmed events are not kicked: carry false', reg('n', 'carry'))], {ram: [evtCode]}),
]);
add(0xBD0D, 'KL_TIME_PLEASE', 'KL', [
    s([['KL_TIME_PLEASE', {}, 'a'], ['WAIT', 50], ['KL_TIME_PLEASE', {}, 'b']], [
        o('DEHL counts 300 a second (difference over 1 s)', m => near(((m.t.b.de << 16 | m.t.b.hl) - (m.t.a.de << 16 | m.t.a.hl)), 300, 8)),
    ]),
]);
add(0xBD10, 'KL_TIME_SET', 'KL', [
    s([['KL_TIME_SET', {de: 0x0001, hl: 0xFFF0}], ['KL_TIME_PLEASE', {}, 'a']], [o('KL TIME PLEASE close to the value set', m => near((m.t.a.de << 16 | m.t.a.hl) - 0x1FFF0, 3, 3))]),
]);

// ---- Machine pack -------------------------------------------------------------
const marker = bytes(0x5000, [0x3E, 0xAA, 0x32, 0xFF, 0x40, 0x18, 0xFE]);   // LD A,&AA: LD (&40FF),A: JR $
add(0xBD13, 'MC_BOOT_PROGRAM', 'MC', [
    s([['MC_BOOT_PROGRAM', {hl: 0x5020}]], [o('loader returns the entry (carry true): the program runs', m => !m.timeout)],
        {ram: [marker, bytes(0x5020, [0x21, 0x00, 0x50, 0x37, 0xC9])], maxFrames: 200}),
]);
add(0xBD16, 'MC_START_PROGRAM', 'MC', [
    s([['MC_START_PROGRAM', {hl: 0x5000, c: 0}]], [o('the program at HL runs', m => !m.timeout)], {ram: [marker], maxFrames: 200}),
]);
add(0xBD19, 'MC_WAIT_FLYBACK', 'MC', [
    s([[0x5200, {}, 'f']], [o('returns during frame flyback (PPI port B bit 0 read right after)', m => m.t.f.a & 1)],
        {ram: [bytes(0x5200, [0xCD, 0x19, 0xBD, 0x06, 0xF5, 0xED, 0x78, 0xC9])]}),
]);
add(0xBD1C, 'MC_SET_MODE', 'MC', [
    s([M1, ['MC_SET_MODE', {a: 2}], ['SCR_GET_MODE', {}, 'm'], ['WAIT', 1]], [
        o('gate array mode', m => m.gaMode()),
        o('the screen pack is not told (SCR GET MODE A)', reg('m', 'a')),
    ]),
]);
add(0xBD1F, 'MC_SCREEN_OFFSET', 'MC', [
    s([M1, ['MC_SCREEN_OFFSET', {a: 0x40, hl: 0x0100}], ['SCR_GET_LOCATION', {}, 'l']], [
        o('CRTC R12, R13', m => [m.crtc(12), m.crtc(13)]),
        o('the screen pack is not told (SCR GET LOCATION A, HL)', reg('l', 'a', 'hl')),
    ]),
]);
const inkVec = bytes(0x5B00, [0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D, 0x16, 0x06, 0x17, 0x1E, 0x00, 0x1F, 0x0E, 0x07]);
const devInks = m => [m.border(), ...Array.from({length: 16}, (_, i) => m.ink(i))];
add(0xBD22, 'MC_CLEAR_INKS', 'MC', [
    s([['MC_CLEAR_INKS', {de: 0x5B00}]], [o('gate array border and all 16 inks', devInks)], {ram: [inkVec]}),
]);
add(0xBD25, 'MC_SET_INKS', 'MC', [
    s([['MC_SET_INKS', {de: 0x5B00}]], [o('gate array border and inks 0-15', devInks)], {ram: [inkVec]}),
]);
// MC WAIT PRINTER pointed at &5C40, which counts its calls in &5C50 and
// reports the printer busy (carry false); &5C20 does the pointing
const prnPatch = [
    bytes(0x5C20, [0x3E, 0xC3, 0x32, 0xF1, 0xBD, 0x21, 0x40, 0x5C, 0x22, 0xF2, 0xBD, 0xC9]),
    bytes(0x5C40, [0xE5, 0x2A, 0x50, 0x5C, 0x23, 0x22, 0x50, 0x5C, 0xE1, 0xB7, 0xC9]),
];
add(0xBD28, 'MC_RESET_PRINTER', 'MC', [
    s([[0x5C20], ['MC_PRINT_CHAR', {a: 0x41}, 'a'], ['MC_RESET_PRINTER'], ['MC_PRINT_CHAR', {a: 0x41}, 'b']], [
        o('MC PRINT CHAR through a replaced MC WAIT PRINTER, then through the default one again: carry each, calls of the replacement',
            m => [m.t.a.carry, m.t.b.carry, m.peek16(0x5C50)]),
    ], {ram: prnPatch}),
]);
add(0xBD2B, 'MC_PRINT_CHAR', 'MC', [
    s([['MC_PRINT_CHAR', {a: 0x41}, 'p']], [o('printer not busy: carry true', reg('p', 'carry'))]),
]);
add(0xBD2E, 'MC_BUSY_PRINTER', 'MC', [
    s([['MC_BUSY_PRINTER', {}, 'b']], [o('carry (busy) as the port reads', reg('b', 'carry'))]),
]);
add(0xBD31, 'MC_SEND_PRINTER', 'MC', [
    // (the emulator's printer port is never busy; the byte itself only shows
    // on the port, which the emulator does not keep)
    s([['MC_SEND_PRINTER', {a: 0x41}, 'p'], ['MC_SEND_PRINTER', {a: 0xC1}, 'q']], [o('printer not busy: carry true (each)', m => [m.t.p.carry, m.t.q.carry])]),
]);
add(0xBD34, 'MC_SOUND_REGISTER', 'MC', [
    s([['MC_SOUND_REGISTER', {a: 2, c: 0x77}], ['MC_SOUND_REGISTER', {a: 3, c: 0x05}]], [o('sound chip R2, R3', m => [m.psg(2), m.psg(3) & 0x0F])]),
]);
add(0xBD37, 'JUMP_RESTORE', 'MC', [
    s([M1, ['JUMP_RESTORE'], ['TXT_OUTPUT', {a: 0x41}], ['TXT_GET_CURSOR', {}, 'c']], [o('the jumpblock works after it (cursor H, L)', reg('c', 'h', 'l'))],
        {ram: [bytes(0xBB5A, [0xC9, 0xC9, 0xC9])]}),
]);

// ---- 664/6128 additions ---------------------------------------------------------
add(0xBD3A, 'KM_SET_LOCKS', 'KM', [
    s([['KM_SET_LOCKS', {h: 0xFF, l: 0xFF}], ['KM_GET_STATE', {}, 'g']], [o('KM GET STATE H, L', reg('g', 'h', 'l'))]),
]);
add(0xBD3D, 'KM_FLUSH', 'KM', [
    s([['KM_CHAR_RETURN', {a: 0x41}], ['KM_FLUSH'], ['KM_READ_CHAR', {}, 'r']], [o('buffer empty: carry false', reg('r', 'carry'))]),
]);
add(0xBD40, 'TXT_ASK_STATE', 'TXT', [
    s([M1, ['TXT_ASK_STATE', {}, 'a']], [o('after SCR SET MODE: A', reg('a', 'a'))]),
]);
add(0xBD43, 'GRA_DEFAULT', 'GRA', [
    s([M1, ['SCR_ACCESS', {a: 1}], ['GRA_SET_BACK', {a: 1}], ['GRA_SET_FIRST', {a: 0}], ['GRA_DEFAULT'], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}], ['GRA_PLOT_ABSOLUTE', {de: 50, hl: 50}],
        ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}], ['GRA_LINE_ABSOLUTE', {de: 140, hl: 100}]], [
        o('fill mode again (point plotted twice stays)', m => m.pixel(1, 25, 25)),
        o('first point plotted again', m => m.pixel(1, 50, 50)),
    ]),
]);
add(0xBD46, 'GRA_SET_BACK', 'GRA', [
    s([M1, ...solid255, ['GRA_SET_PEN', {a: 2}], ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 399}], ['GRA_WR_CHAR', {a: 255}], ['GRA_SET_BACK', {a: 1}], ['GRA_SET_PEN', {a: 1}],
        ['TXT_SET_MATRIX', {a: 255, hl: 0x5818}], ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 399}], ['GRA_WR_CHAR', {a: 255}]], [o(scrLabel + ' (transparent second character)', scr)],
    {ram: [...solidRam, bytes(0x5818, [0x18, 0x18, 0, 0, 0, 0, 0x18, 0x18])]}),
]);
add(0xBD49, 'GRA_SET_FIRST', 'GRA', [
    s([M1, ['GRA_SET_FIRST', {a: 0}], ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}], ['GRA_LINE_ABSOLUTE', {de: 140, hl: 100}]], [
        o('first point left out', m => [m.pixel(1, 50, 50), m.lit(1)]),
    ]),
]);
add(0xBD4C, 'GRA_SET_LINE_MASK', 'GRA', [
    s([M1, ['GRA_SET_LINE_MASK', {a: 0xF0}], ['GRA_MOVE_ABSOLUTE', {de: 0, hl: 100}], ['GRA_LINE_ABSOLUTE', {de: 62, hl: 100}]], [o(scrLabel + ' (dashed line)', scr)]),
    ...[0, 1].map(back => s([M1, ['GRA_MOVE_ABSOLUTE', {de: 20, hl: 20}], ['GRA_LINE_ABSOLUTE', {de: 80, hl: 20}], ['GRA_SET_LINE_MASK', {a: 0x0F}], ['GRA_SET_PAPER', {a: 2}],
        ['GRA_SET_BACK', {a: back}], ['GRA_MOVE_ABSOLUTE', {de: 80, hl: 20}], ['GRA_LINE_ABSOLUTE', {de: 20, hl: 20}], ['GRA_LINE_ABSOLUTE', {de: 40, hl: 90}]], [
        o(`${back ? 'transparent' : 'opaque'} background: the 0 bits ${back ? 'leave the screen alone' : 'in the graphics paper'}; ${scrLabel}`, scr),
    ])),
]);
add(0xBD4F, 'GRA_FROM_USER', 'GRA', [
    ...[0, 1, 2].map(mode => s([['SCR_SET_MODE', {a: mode}], ['GRA_SET_ORIGIN', {de: 10, hl: 20}], ['GRA_FROM_USER', {de: 101, hl: 51}, 'f']], [
        o(`mode ${mode}: base coordinates DE, HL`, reg('f', 'sde', 'shl')),
    ])),
]);
add(0xBD52, 'GRA_FILL', 'GRA', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 100, hl: 100}], ['GRA_LINE_ABSOLUTE', {de: 300, hl: 100}], ['GRA_LINE_ABSOLUTE', {de: 200, hl: 300}], ['GRA_LINE_ABSOLUTE', {de: 100, hl: 100}],
        ['GRA_MOVE_ABSOLUTE', {de: 200, hl: 150}], ['GRA_FILL', {a: 2, hl: 0x6000, de: 0x400}, 'f']], [
        o('carry true', reg('f', 'carry')), o(scrLabel, scr),
    ]),
]);
add(0xBD55, 'SCR_SET_POSITION', 'SCR', [
    s([M1, ['SCR_SET_POSITION', {a: 0x40, hl: 0x0010}], ['SCR_GET_LOCATION', {}, 'l'], ['WAIT', 1]], [
        o('SCR GET LOCATION A, HL', reg('l', 'a', 'hl')),
        o('the CRTC is not told (R12, R13)', m => [m.crtc(12), m.crtc(13)]),
    ]),
]);
add(0xBD58, 'MC_PRINT_TRANSLATION', 'MC', [
    s([['MC_PRINT_TRANSLATION', {hl: 0x5C00}, 't']], [o('table accepted: carry true', reg('t', 'carry'))], {ram: [bytes(0x5C00, [1, 0x41, 0x42])]}),
]);
add(0xBD5B, 'KL_BANK_SWITCH', 'KL', [
    // from a RAM routine at &8000 (the script itself lives at &4100)
    s([[0x8000, {}, 'r'], ['WAIT', 1]], [
        o('A = previous configuration, twice (0, then 4)', m => [m.t.r.a, m.peek(0x8101)]),
        o('gate array RAM configuration at the end', m => m.ramConfig()),
    ], {ram: [bytes(0x8000, [0x3E, 0x04, 0xCD, 0x5B, 0xBD, 0xF5, 0x3E, 0x00, 0xCD, 0x5B, 0xBD, 0x32, 0x01, 0x81, 0xF1, 0xC9])]}),
]);

// ---- Indirections -------------------------------------------------------------
add(0xBDCD, 'TXT_DRAW_CURSOR', 'IND', [
    s([M1, ['TXT_CUR_ON'], ['TXT_DRAW_CURSOR']], [o('cursor blob in cell (0,0)', cursorCell)]),
]);
add(0xBDD0, 'TXT_UNDRAW_CURSOR', 'IND', [
    s([M1, ['TXT_CUR_ON'], ['TXT_DRAW_CURSOR'], ['TXT_UNDRAW_CURSOR']], [o('cell (0,0) after drawing and undrawing', cursorCell)]),
]);
add(0xBDD3, 'TXT_WRITE_CHAR', 'IND', [
    s([M1, ...solid255, ['TXT_WRITE_CHAR', {a: 255, h: 5, l: 3}], ['TXT_GET_CURSOR', {}, 'c']], [
        o(scrLabel + ' (character at physical column 5, row 3)', scr),
        o('cursor not moved (H, L)', reg('c', 'h', 'l')),
    ], {ram: solidRam}),
]);
add(0xBDD6, 'TXT_UNWRITE', 'IND', [
    s([M1, ['TXT_SET_CURSOR', {h: 4, l: 2}], ['TXT_OUTPUT', {a: 0x51}], ['TXT_UNWRITE', {h: 3, l: 1}, 'u'], ['TXT_UNWRITE', {h: 9, l: 9}, 'v']], [
        o('character at physical 3,1: A, carry', reg('u', 'a', 'carry')),
        o('blank cell: A, carry', reg('v', 'a', 'carry')),
    ]),
]);
add(0xBDD9, 'TXT_OUT_ACTION', 'IND', [
    s([M1, ['TXT_OUT_ACTION', {a: 0x41}], ['TXT_OUT_ACTION', {a: 9}], ['TXT_GET_CURSOR', {}, 'c'], ['TXT_SET_CURSOR', {h: 1, l: 1}], ['TXT_RD_CHAR', {}, 'rd']], [
        o('cursor after a character and code 9 (H, L)', reg('c', 'h', 'l')),
        o('character read back', reg('rd', 'a')),
    ]),
]);
add(0xBDDC, 'GRA_PLOT', 'IND', [
    s([M1, ['GRA_SET_PEN', {a: 2}], ['GRA_PLOT', {de: 101, hl: 51}]], [o(scrLabel, scr)]),
]);
add(0xBDDF, 'GRA_TEST', 'IND', [
    s([M1, ['GRA_SET_PEN', {a: 3}], ['GRA_PLOT_ABSOLUTE', {de: 20, hl: 20}], ['GRA_TEST', {de: 20, hl: 20}, 't'], ['GRA_TEST', {de: 30, hl: 20}, 'u']], [
        o('pens A', m => [m.t.t.a, m.t.u.a]),
    ]),
]);
add(0xBDE2, 'GRA_LINE', 'IND', [
    s([M1, ['GRA_MOVE_ABSOLUTE', {de: 10, hl: 14}], ['GRA_LINE', {de: 300, hl: 120}]], [
        o('pixels lit, mode 1', m => m.lit(1)), o('end points lit', m => [m.pixel(1, 5, 7), m.pixel(1, 150, 60)]),
    ]),
]);
add(0xBDE5, 'SCR_READ', 'IND', [
    s([M1, ['GRA_SET_PEN', {a: 2}], ['GRA_PLOT_ABSOLUTE', {de: 0, hl: 399}], ['SCR_READ', {hl: 0xC000, c: 0x88}, 'a'], ['SCR_READ', {hl: 0xC000, c: 0x44}, 'b']], [
        o('pens of pixels 0 and 1 (A)', m => [m.t.a.a, m.t.b.a]),
    ]),
]);
add(0xBDE8, 'SCR_WRITE', 'IND', [
    s([M1, ['SCR_WRITE', {hl: 0xC000, c: 0x88, b: 0xFF}], ['SCR_ACCESS', {a: 1}], ['SCR_WRITE', {hl: 0xC000, c: 0x22, b: 0xFF}], ['SCR_ACCESS', {a: 0}]], [
        o('byte at &C000', m => m.peek(0xC000)),
    ]),
]);
add(0xBDEB, 'SCR_MODE_CLEAR', 'IND', [
    s([M1, ['TXT_OUTPUT', {a: 0x41}], ['SCR_MODE_CLEAR']], [o('screen cleared', m => m.lit(1))]),
]);
add(0xBDEE, 'KM_TEST_KEY_IND', 'IND', [
    s([['WAIT', 3], ['KM_TEST_KEY_IND', {a: 69}, 'k'], ['KM_TEST_KEY_IND', {a: 50}, 'n']], [
        o('held key: zero false', reg('k', 'zero')), o('key up: zero true', reg('n', 'zero')),
    ], {keys: [[30, KEY_A, true]]}),
]);
add(0xBDF1, 'MC_WAIT_PRINTER', 'IND', [
    s([['MC_WAIT_PRINTER', {a: 0x41}, 'p']], [o('printer not busy: carry true', reg('p', 'carry'))]),
]);
add(0xBDF4, 'KM_SCAN_KEYS', 'IND', [
    s([['KM_SCAN_KEYS'], ['WAIT', 1], ['KM_READ_CHAR', {}, 'r']], [o('returns; no key appears from nothing (carry false)', reg('r', 'carry'))]),
]);

// ---- High kernel jumpblock -----------------------------------------------------
// Calls that switch ROMs go through RAM routines at &5300; each stores what
// the CPU reads at &C006 (upper ROM: a JP in the test ROM, else screen RAM)
// or &3FFF (lower ROM, else RAM holding &5A) while the state applies.
const ROMV = 0x519F;
const hk = [
    bytes(0x3FFF, [0x5A]),
    bytes(0x5300, [0xCD, 0x03, 0xB9, 0xF5, 0x3A, 0x06, 0xC0, 0x32, 0x9F, 0x51, 0xCD, 0x00, 0xB9, 0xF1, 0xC9]),
    bytes(0x5320, [0xCD, 0x03, 0xB9, 0xCD, 0x00, 0xB9, 0xF5, 0x3A, 0x06, 0xC0, 0x32, 0x9F, 0x51, 0xF1, 0xC9]),
    bytes(0x5340, [0xCD, 0x06, 0xB9, 0xF5, 0x3A, 0xFF, 0x3F, 0x32, 0x9F, 0x51, 0xCD, 0x09, 0xB9, 0xF1, 0xC9]),
    bytes(0x5360, [0xCD, 0x06, 0xB9, 0xCD, 0x09, 0xB9, 0xF5, 0x3A, 0xFF, 0x3F, 0x32, 0x9F, 0x51, 0xF1, 0xC9]),
    bytes(0x5380, [0xCD, 0x06, 0xB9, 0xCD, 0x0C, 0xB9, 0x3A, 0xFF, 0x3F, 0x32, 0x9F, 0x51, 0xC9]),
    bytes(0x53A0, [0xCD, 0x0F, 0xB9, 0xC5, 0x3A, 0x06, 0xC0, 0x32, 0x9F, 0x51, 0xCD, 0x18, 0xB9, 0xED, 0x43, 0x90, 0x51, 0xC1, 0xC9]),
];
const hs = (routine, label, fn) => s([M1, [routine, {c: 7}, 'x']], [o(label, fn)], {ram: hk});
add(0xB900, 'KL_U_ROM_ENABLE', 'HK', [hs(0x5320, 'upper ROM visible again at &C006 after disable + enable', m => m.peek(ROMV))]);
add(0xB903, 'KL_U_ROM_DISABLE', 'HK', [hs(0x5300, 'screen RAM visible at &C006 while disabled', m => m.peek(ROMV))]);
add(0xB906, 'KL_L_ROM_ENABLE', 'HK', [hs(0x5340, 'lower ROM visible at &3FFF (not the RAM marker)', m => m.peek(ROMV) !== 0x5A)]);
add(0xB909, 'KL_L_ROM_DISABLE', 'HK', [hs(0x5360, 'RAM marker visible at &3FFF after enable + disable', m => m.peek(ROMV) === 0x5A)]);
add(0xB90C, 'KL_ROM_RESTORE', 'HK', [hs(0x5380, 'restoring the state KL L ROM ENABLE returned hides the lower ROM again', m => m.peek(ROMV) === 0x5A)]);
add(0xB90F, 'KL_ROM_SELECT', 'HK', [s([M1, [0x53A0, {c: 6}, 'x']], [
    o('C = previous ROM select (0)', m => m.t.x.c),
    o('ROM 6 (blank here; slot 7 holds this firmware\'s extension ROM) visible at &C006', m => m.peek(ROMV)),
], {ram: hk})]);
add(0xB912, 'KL_CURR_SELECTION', 'HK', [s([['KL_CURR_SELECTION', {}, 'c']], [o('A = ROM select of this ROM', reg('c', 'a'))])]);
add(0xB915, 'KL_PROBE_ROM', 'HK', [s([['KL_PROBE_ROM', {c: 0}, 'p']], [o('A (class), L (mark), H (version) of ROM 0', reg('p', 'a', 'l', 'h'))])]);
add(0xB918, 'KL_ROM_DESELECT', 'HK', [s([M1, [0x53A0, {c: 6}, 's']], [o('C = the ROM that was selected (6)', m => m.peek(0x5190))], {ram: hk})]);
add(0xB91B, 'KL_LDIR', 'HK', [s([['KL_LDIR', {hl: 0x5D00, de: 0x5E00, bc: 6}, 'l']], [
    o('bytes copied', m => Array.from({length: 6}, (_, i) => m.peek(0x5E00 + i))),
    o('HL, DE, BC as after LDIR', reg('l', 'hl', 'de', 'bc')),
], {ram: [bytes(0x5D00, [1, 2, 3, 4, 5, 6])]})]);
add(0xB91E, 'KL_LDDR', 'HK', [s([['KL_LDDR', {hl: 0x5D05, de: 0x5E05, bc: 6}, 'l']], [
    o('bytes copied', m => Array.from({length: 6}, (_, i) => m.peek(0x5E00 + i))),
    o('HL, DE, BC as after LDDR', reg('l', 'hl', 'de', 'bc')),
], {ram: [bytes(0x5D00, [1, 2, 3, 4, 5, 6])]})]);
add(0xB921, 'KL_POLL_SYNCHRONOUS', 'HK', [
    s([['KL_POLL_SYNCHRONOUS', {}, 'a'], syncInit, ['KL_EVENT', {hl: 0x5520}], ['KL_POLL_SYNCHRONOUS', {}, 'b']], [
        o('carry false with none pending, true with one', m => [m.t.a.carry, m.t.b.carry]),
    ], {ram: [evtCode]}),
]);
// &5A00, interrupts off: wait until the A key (key 69: line 8, bit 5) is
// down at the keyboard itself (the published hardware: PPI and sound chip
// register 14), then KL SCAN NEEDED, then one interrupt (HALT): KM TEST KEY
// must then see the key, scanned at that interrupt rather than at the next
// 1/50 s one.
const scanWait = call => bytes(0x5A00, [0xF3,
    0x01, 0x82, 0xF7, 0xED, 0x49, 0x01, 0x0E, 0xF4, 0xED, 0x49, 0x01, 0xC0, 0xF6, 0xED, 0x49, 0x01, 0x00, 0xF6, 0xED, 0x49,
    0x01, 0x92, 0xF7, 0xED, 0x49, 0x01, 0x48, 0xF6, 0xED, 0x49, 0x06, 0xF4, 0xED, 0x78,
    0x01, 0x82, 0xF7, 0xED, 0x49, 0x01, 0x00, 0xF6, 0xED, 0x49,
    0xCB, 0x6F, 0x20, 0xD0,
    ...(call ? [0xCD, 0x2A, 0xB9] : [0, 0, 0]), 0xFB, 0x76, 0xC9]);
add(0xB92A, 'KL_SCAN_NEEDED', 'HK', [
    s([[0x5A00], ['KM_TEST_KEY', {a: 69}, 't']], [o('a key pressed just before: seen at the next interrupt (KM TEST KEY zero false)', reg('t', 'zero'))],
        {ram: [scanWait(true)], keys: [[40, KEY_A, true], [80, KEY_A, false]], maxFrames: 300}),
    // the same without KL SCAN NEEDED: the key waits for the 1/50 s scan
    s([[0x5A00], ['KM_TEST_KEY', {a: 69}, 't']], [o('without it: not yet seen (zero true)', reg('t', 'zero'))],
        {ram: [scanWait(false)], keys: [[40, KEY_A, true], [80, KEY_A, false]], maxFrames: 300}),
]);

// ---- Maths (664/6128 table, &BD61-&BDBE) ------------------------------------
// Reals: 4 mantissa bytes (least significant first, sign in the top bit of the
// fourth), then the exponent. Operands: 1.5 at &5E00 (HL), 2.25 at &5E08 (DE).
const R1 = 0x5E00, R2 = 0x5E08;
const opsRam = [bytes(R1, [0, 0, 0, 0x40, 0x81]), bytes(R2, [0, 0, 0, 0x10, 0x82])];
const r5 = a => m => Array.from({length: 5}, (_, i) => m.peek(a + i));
const math = (addr, name, label, extra = [], regs = {}) => add(addr, name, 'MATH', [
    s([[name, {hl: R1, de: R2, a: 0, ...regs}, 'x']], [
        o(label, r5(R1)),
        ...extra,
    ], {ram: opsRam}),
]);
const carry = o('carry (true: no overflow / valid)', reg('x', 'carry'));
math(0xBD61, 'REAL_MOVE', 'the real from DE copied to HL', [carry, o('HL', reg('x', 'hl'))]);
add(0xBD64, 'INTEGER_TO_REAL', 'MATH', [s([['INTEGER_TO_REAL', {hl: 1234, de: R2, a: 0x80}, 'x']], [
    o('-1234 as a real at DE', r5(R2)), o('HL = the real', reg('x', 'hl'))], {ram: opsRam})]);
add(0xBD67, 'BINARY_TO_REAL', 'MATH', [s([['BINARY_TO_REAL', {hl: R1, a: 0}, 'x']], [o('the 4-byte binary at HL as a real', r5(R1))],
    {ram: [bytes(R1, [0x39, 0x30, 0, 0, 0])]})]);
math(0xBD6A, 'REAL_TO_INTEGER', 'operand unchanged', [carry, o('HL = rounded integer', reg('x', 'hl'))]);
math(0xBD6D, 'REAL_TO_BINARY', 'the 4-byte binary at HL', [carry, o('B = sign', reg('x', 'b'))]);
math(0xBD70, 'REAL_FIX', 'the real truncated towards zero, as a binary at HL', [o('B = sign', reg('x', 'b'))]);
math(0xBD73, 'REAL_INT', 'the real rounded down, as a binary at HL', [o('B = sign', reg('x', 'b'))]);
add(0xBD76, 'REAL_PREPARE', 'MATH', [], 'not part of the published interface: an internal subroutine of the BASIC number formatter, with no published entry and exit conditions to compare (comparing what the original happens to do would copy undocumented internals)');
math(0xBD79, 'REAL_TIMES_10_A', 'the real times 10^A (A = 2)', [carry], {a: 2});
math(0xBD7C, 'REAL_ADD', '1.5 + 2.25 at HL', [carry]);
add(0xBD7F, 'REAL_RND', 'MATH', [s([['REAL_RND', {hl: 0x5E20}, 'a'], ['REAL_RND', {hl: 0x5E28}, 'b'], ['REAL_RND', {hl: 0x5E30}, 'c'], ['REAL_RND0', {hl: 0x5E38}, 'z']], [
    o('carry true and HL kept, each call', m => ['a', 'b', 'c'].map(k => [m.t[k].carry, m.t[k].hl])),
    o('each result is a real in [0, 1): sign clear, exponent <= &80', m => [0x5E20, 0x5E28, 0x5E30].every(a => (m.peek(a + 3) & 0x80) === 0 && m.peek(a + 4) <= 0x80)),
    o('three calls give three different values', m => new Set([0x5E20, 0x5E28, 0x5E30].map(a => r5(a)(m).join())).size),
    o('A = the result\'s top mantissa byte (the interface says A corrupt; programs use it as a random byte)', m => [['a', 0x5E20], ['b', 0x5E28], ['c', 0x5E30]].every(([k, a]) => m.t[k].a === m.peek(a + 3))),
    o('REAL RND(0) then gives the last value again', m => r5(0x5E38)(m).join() === r5(0x5E30)(m).join()),
])]);
math(0xBD82, 'REAL_REVERSE_SUB', '2.25 - 1.5 at HL', [carry]);
math(0xBD85, 'REAL_MULT', '1.5 x 2.25 at HL', [carry]);
math(0xBD88, 'REAL_DIV', '1.5 / 2.25 at HL', [carry]);
add(0xBD8B, 'REAL_RND0', 'MATH', [s([['REAL_RND', {hl: 0x5E20}], ['REAL_RND0', {hl: 0x5E28}, 'z']], [
    o('the last random value again, carry', m => [r5(0x5E28)(m).join() === r5(0x5E20)(m).join(), m.t.z.carry])])]);
math(0xBD8E, 'REAL_COMPARE', 'operands unchanged', [o('A = -1, 0, 1 (1.5 against 2.25)', reg('x', 'a'))]);
math(0xBD91, 'REAL_NEG', '-1.5 at HL');
math(0xBD94, 'REAL_SGN', 'operand unchanged', [o('A = signum', reg('x', 'a'))]);
// The functions: the interface gives the function, not how its last bits
// are rounded (the two firmwares compute them differently), so each result is
// compared with the exact value of the function at the (5-byte) argument: it
// must agree to 8 significant figures (a relative error of at most 5e-8; a
// 5-byte real holds about 9.6 figures). The result's bytes are shown as well,
// not scored, with the error of each in units of the last mantissa bit.
const realValue = b => {
    if (!b[4]) return 0;
    const m = (b[0] | b[1] << 8 | b[2] << 16) + (b[3] | 0x80) * 16777216;
    return (b[3] & 0x80 ? -1 : 1) * m / 2 ** 32 * 2 ** (b[4] - 128);
};
const toReal = v => {
    if (v === 0) return [0, 0, 0, 0, 0];
    const neg = v < 0;
    let e = Math.floor(Math.log2(Math.abs(v))) + 1, m = Math.round(Math.abs(v) / 2 ** e * 2 ** 32);
    if (m >= 2 ** 32) { m /= 2; e++; }
    return [m & 255, (m >>> 8) & 255, (m >>> 16) & 255, ((m >>> 24) & 0x7F) | (neg ? 0x80 : 0), e + 128];
};
const ulps = (v, exact) => exact === 0 ? v / 2 ** -160 : (v - exact) / 2 ** (Math.floor(Math.log2(Math.abs(exact))) + 1 - 32);
const accurate = (label, at, exact) => [
    o(`${label}: to 8 significant figures`, m => Math.abs(realValue(r5(at)(m)) - exact) <= 5e-8 * Math.abs(exact)),
    info(`${label}: the result's bytes (error in last-bit units)`, m => {
        const b = r5(at)(m);
        return `${b.join(',')} (${ulps(realValue(b), exact).toFixed(2)})`;
    }),
];
// one scenario per argument: name(x) (and name(x, y) for REAL POWER)
const mathFn = (addr, name, what, fn, args) => add(addr, name, 'MATH', args.map(a => {
    const [x, y] = Array.isArray(a) ? a : [a];
    const ram = [bytes(R1, toReal(x))];
    if (y !== undefined) ram.push(bytes(R2, toReal(y)));
    const xv = realValue(toReal(x)), yv = y === undefined ? 0 : realValue(toReal(y));
    return s([[name, {hl: R1, de: R2}, 'x']], [...accurate(`${what}(${a})`, R1, fn(xv, yv)), carry], {ram});
}));
const deg = Math.PI / 180;
add(0xBD97, 'SET_ANGLE_MODE', 'MATH', [
    s([['SET_ANGLE_MODE', {a: 1}], ['REAL_SIN', {hl: R1}, 'x']], accurate('SIN in degrees afterwards (sin 1.5 degrees)', R1, Math.sin(1.5 * deg)), {ram: opsRam}),
    s([['SET_ANGLE_MODE', {a: 1}], ['REAL_ARCTAN', {hl: R1}, 'x']], accurate('ATN in degrees (atn 1.5)', R1, Math.atan(1.5) / deg), {ram: opsRam}),
    s([['SET_ANGLE_MODE', {a: 1}], ['SET_ANGLE_MODE', {a: 0}], ['REAL_COS', {hl: R1}, 'x']], accurate('radians again (cos 1.5)', R1, Math.cos(1.5)), {ram: opsRam}),
]);
math(0xBD9A, 'REAL_PI', 'pi at HL', [carry]);
mathFn(0xBD9D, 'REAL_SQR', 'sqr', Math.sqrt, [0.01, 0.5, 1.5, 2, 12345]);
mathFn(0xBDA0, 'REAL_POWER', 'power', Math.pow, [[1.5, 2.25], [2, 10], [10, -2], [0.5, 0.5], [7, 3]]);
mathFn(0xBDA3, 'REAL_LOG', 'log', Math.log, [0.01, 0.5, 1.5, 10, 12345]);
mathFn(0xBDA6, 'REAL_LOG10', 'log10', Math.log10, [0.01, 0.5, 1.5, 1000.5, 7]);
mathFn(0xBDA9, 'REAL_EXP', 'exp', Math.exp, [-3, -0.01, 0.5, 1.5, 10]);
mathFn(0xBDAC, 'REAL_SIN', 'sin', Math.sin, [0.3, 1.5, -2.5, 7.25, 100]);
mathFn(0xBDAF, 'REAL_COS', 'cos', Math.cos, [0.3, 1.5, -2.5, 7.25, 100]);
mathFn(0xBDB2, 'REAL_TAN', 'tan', Math.tan, [0.3, 1, 1.5, -2.5, 7.25]);
mathFn(0xBDB5, 'REAL_ARCTAN', 'atn', Math.atan, [0.3, 1.5, -2.5, 7.25, 1000]);
add(0xBDB8, 'REAL_INTERNAL_1', 'MATH', [], 'not part of the published interface: an internal subroutine with no published entry and exit conditions to compare');
add(0xBDBB, 'REAL_INTERNAL_2', 'MATH', [], 'not part of the published interface: an internal subroutine with no published entry and exit conditions to compare');
add(0xBDBE, 'REAL_INTERNAL_3', 'MATH', [], 'not part of the published interface: an internal subroutine with no published entry and exit conditions to compare');
