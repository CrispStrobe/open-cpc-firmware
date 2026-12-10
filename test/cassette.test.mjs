// SPDX-License-Identifier: BSD-3-Clause
// The Cassette Manager's file entries on host files (src/cassette.s), served
// through the doorbell by test/hostfiles.mjs as Brickwright serves them.
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls} from './calls.mjs';
import {fileHost, withHeader} from './hostfiles.mjs';

const C = {IN_OPEN: 0xBC77, IN_CLOSE: 0xBC7A, IN_ABANDON: 0xBC7D, IN_CHAR: 0xBC80, IN_DIRECT: 0xBC83, RETURN: 0xBC86,
    TEST_EOF: 0xBC89, OUT_OPEN: 0xBC8C, OUT_CLOSE: 0xBC8F, OUT_ABANDON: 0xBC92, OUT_CHAR: 0xBC95, OUT_DIRECT: 0xBC98,
    CATALOG: 0xBC9B};
const BUF = 0x6000, NAME = 0x5F00;
const bytes = t => [...t].map(c => c.charCodeAt(0));
const text = a => String.fromCharCode(...a);
// RAM for a run: the names at NAME + 16 n, extra code and data
function ram (names, extra = {}) {
    const r = {...extra};
    names.forEach((n, k) => bytes(n).forEach((b, i) => { r[NAME + 16 * k + i] = b; }));
    return r;
}
const open = (entry, k, len) => [entry, {b: len, hl: NAME + 16 * k, de: BUF}];
async function go (list, {files = new Map(), extra = {}, names = []} = {}) {
    let host;
    const r = await calls(list, {ram: ram(names, extra), maxFrames: 3000,
        before: s => { host = fileHost(s.peek, (a, v) => s.M._bw_mem_write(s.h, a, v), files); },
        every: () => host.serve()});
    return {...r, files, host};
}

// a RAM routine: CAS OUT CHAR for the characters '0'..'o' (64 of them)
// repeated N times
const writer = n => {
    const code = [0x01, n & 255, n >> 8,         // ld bc, n
        0x79, 0xE6, 0x3F, 0xC6, 0x30,                // ld a,c / and &3F / add a,'0'
        0xC5, 0xCD, 0x95, 0xBC, 0xC1,                // push bc / call CAS OUT CHAR / pop bc
        0x0B, 0x78, 0xB1, 0x20, 0xF1, 0xC9];         // dec bc / ld a,b / or c / jr nz / ret
    return Object.fromEntries(code.map((b, i) => [0x5000 + i, b]));
};
// a RAM routine: CAS IN CHAR until carry false, the characters from &7000,
// the count in &5FF0, the last A (the error) in &5FF2
const reader = (() => {
    const code = [0x21, 0x00, 0x70,              // ld hl, &7000
        0xE5, 0xCD, 0x80, 0xBC, 0xE1,                // push hl / call CAS IN CHAR / pop hl
        0x30, 0x04,                                  // jr nc, done
        0x77, 0x23, 0x18, 0xF5,                      // ld (hl),a / inc hl / jr loop
        0x32, 0xF2, 0x5F,                            // done: ld (&5FF2),a
        0x11, 0x00, 0x90, 0x19,                      // ld de,-&7000 / add hl,de
        0x22, 0xF0, 0x5F, 0xC9];                     // ld (&5FF0),hl / ret
    return Object.fromEntries(code.map((b, i) => [0x5100 + i, b]));
})();

test('a text file written character by character (over 2K) and read back', async () => {
    const n = 3000;
    const {s, files, results: r} = await go([
        open(C.OUT_OPEN, 0, 8), [0x5000], [C.OUT_CLOSE],
        open(C.IN_OPEN, 0, 8), [0x5100], [C.IN_CLOSE], [C.IN_CLOSE],
    ], {names: ['TEXT.TXT'], extra: {...writer(n), ...reader}});
    const want = Array.from({length: n}, (_, i) => 0x30 + ((n - i) & 0x3F));
    assert.deepEqual([...files.get('TEXT.TXT')], want, 'the host file: just the characters (ASCII: no header)');
    assert.deepEqual([r[0].carry, r[0].zero, r[2].carry], [1, 0, 1], 'CAS OUT OPEN, CLOSE');
    assert.deepEqual([r[3].carry, r[3].a, r[3].bc], [1, 0x16, 0], 'CAS IN OPEN: unprotected ASCII, logical length 0 (unknown, as AMSDOS)');
    assert.equal(s.peek(0x5FF0) | s.peek(0x5FF1) << 8, n, 'every character read back');
    assert.deepEqual(Array.from({length: n}, (_, i) => s.peek(0x7000 + i)), want, 'in order');
    assert.equal(s.peek(0x5FF2), 0x1A, 'then the end of the file: &1A (3000 is no whole number of records; on a disc the last is filled with &1A)');
    assert.equal(r[5].carry, 1, 'CAS IN CLOSE');
    assert.deepEqual([r[6].carry, r[6].a], [0, 0x0E], 'closing again: not open');
});

test('the characters read back, end of file, CAS RETURN, CAS TEST EOF, &1A', async () => {
    const files = new Map([['A.TXT', Uint8Array.from(bytes('HI\x1aZ'))]]);
    const {results: r} = await go([
        open(C.IN_OPEN, 0, 5), [C.TEST_EOF], [C.IN_CHAR], [C.RETURN], [C.IN_CHAR], [C.IN_CHAR],
        [C.TEST_EOF], [C.IN_CHAR], [C.IN_CHAR], [C.IN_CHAR], [C.IN_DIRECT, {hl: 0x7000}], [C.IN_CLOSE],
        open(C.IN_OPEN, 1, 4), [C.OUT_CLOSE],
    ], {files, names: ['A.TXT', 'NONE']});
    assert.equal(r[1].carry, 1, 'not at the end');
    assert.deepEqual([r[2].a, r[4].a, r[5].a], [0x48, 0x48, 0x49], 'H, H again after CAS RETURN, I');
    assert.deepEqual([r[6].carry, r[6].zero, r[6].a], [0, 0, 0x1A], 'CAS TEST EOF before &1A');
    assert.deepEqual([r[7].carry, r[7].a], [0, 0x1A], 'CAS IN CHAR at &1A: soft end of file');
    assert.deepEqual([r[8].carry, r[8].a], [1, 0x5A], 'reading on past it');
    assert.deepEqual([r[9].carry, r[9].zero, r[9].a], [0, 0, 0x1A], 'the end, as &1A (4 bytes: on a disc the record is filled with &1A)');
    assert.deepEqual([r[10].carry, r[10].a], [0, 0x0E], 'no CAS IN DIRECT after characters');
    assert.deepEqual([r[12].carry, r[12].zero, r[12].a], [0, 1, 0x92], 'a file that is not there: reported as AMSDOS does (carry false, zero true, A = &92)');
    assert.deepEqual([r[13].carry, r[13].a], [0, 0x0E], 'the write stream is not open');
});

test('a binary file: CAS OUT DIRECT with a header record, CAS IN DIRECT', async () => {
    const data = Array.from({length: 300}, (_, i) => (i * 7) & 255);
    const extra = Object.fromEntries(data.map((b, i) => [0x5200 + i, b]));
    const files = new Map();
    const {results: r} = await go([
        open(C.OUT_OPEN, 0, 7), [C.OUT_DIRECT, {hl: 0x5200, de: 300, bc: 0x1234, a: 2}], [C.OUT_CHAR, {a: 65}], [C.OUT_CLOSE],
        open(C.IN_OPEN, 0, 7), [C.IN_DIRECT, {hl: 0x7000}], [C.IN_CLOSE],
        open(C.IN_OPEN, 1, 7), [C.IN_DIRECT, {hl: 0x7400}], [C.IN_CLOSE],
        [C.CATALOG, {de: BUF}],
    ], {files, extra, names: ['PIC.BIN', 'ROM.BIN']});
    const f = files.get('PIC.BIN');
    assert.equal(f.length, 128 + 300, 'a header record and the data');
    const sum = f.slice(0, 67).reduce((a, b) => a + b, 0);
    assert.deepEqual([f[67] | f[68] << 8, f[18], f[21] | f[22] << 8, f[24] | f[25] << 8, f[26] | f[27] << 8, f[64] | f[65] << 8],
        [sum, 2, 0x5200, 300, 0x1234, 300], 'checksum, type, location, logical length, entry, length');
    assert.equal(text(f.slice(1, 12)), 'PIC     BIN', 'the AMSDOS name');
    assert.deepEqual([...f.slice(128)], data);
    assert.deepEqual([r[2].carry, r[2].a], [0, 0x0E], 'no characters after CAS OUT DIRECT');
    assert.deepEqual([r[4].carry, r[4].a, r[4].de, r[4].bc], [1, 2, 0x5200, 300], 'CAS IN OPEN: type, location, length');
    assert.deepEqual([r[5].carry, r[5].hl], [1, 0x1234], 'CAS IN DIRECT: the entry address');
    assert.deepEqual([r[8].carry], [0], 'ROM.BIN is not there');
    assert.deepEqual([r[10].carry, r[10].zero], [0, 0], 'CAS CATALOG: carry false, zero false, as AMSDOS returns');
});

test('a file with a header record from the host, loaded where asked', async () => {
    const data = Uint8Array.from({length: 1000}, (_, i) => i & 255);
    const files = new Map([['SCREEN.SCR', withHeader('SCREEN.SCR', 2, 0xC000, 0, data)]]);
    const {s, results: r} = await go([
        open(C.IN_OPEN, 0, 10), [C.IN_DIRECT, {hl: 0x7000}], [C.IN_CLOSE],
    ], {files, names: ['screen.scr']});
    assert.deepEqual([r[0].carry, r[0].a, r[0].de, r[0].bc], [1, 2, 0xC000, 1000]);
    assert.deepEqual(Array.from({length: 1000}, (_, i) => s.peek(0x7000 + i)), [...data]);
});
