// SPDX-License-Identifier: BSD-3-Clause
// The Kernel's events (frame flyback, fast ticker and ticker lists,
// synchronous events, KL CHOKE OFF), RSXs (KL LOG EXT, KL FIND COMMAND),
// the key translation tables, TXT SWAP STREAMS and the printer entries,
// driven through test/fixtures/call-rom.s.
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls} from './calls.mjs';

const EVT = 0x5100, COUNT = 0x5180;
// event routine: ld hl,(COUNT); inc hl; ld (COUNT),hl; ret
const counter = {0x5100: 0x2A, 0x5101: 0x80, 0x5102: 0x51, 0x5103: 0x23, 0x5104: 0x22, 0x5105: 0x80, 0x5106: 0x51, 0x5107: 0xC9};
const count = s => s.peek(COUNT) | s.peek(COUNT + 1) << 8;
const K = {
    KL_NEW_FRAME_FLY: 0xBCD7, KL_DEL_FRAME_FLY: 0xBCDD, KL_NEW_FAST_TICKER: 0xBCE0, KL_ADD_TICKER: 0xBCE9,
    KL_DEL_TICKER: 0xBCEC, KL_INIT_EVENT: 0xBCEF, KL_EVENT: 0xBCF2, KL_NEXT_SYNC: 0xBCFB, KL_DO_SYNC: 0xBCFE,
    KL_DONE_SYNC: 0xBD01, KL_POLL: 0xB921, KL_CHOKE_OFF: 0xBCC8, KL_LOG_EXT: 0xBCD1, KL_FIND_COMMAND: 0xBCD4,
    KL_EVENT_DISABLE: 0xBD04, KL_EVENT_ENABLE: 0xBD07,
};

test('frame flyback and fast ticker events run from the interrupt; removal and KL CHOKE OFF stop them', async () => {
    let {s} = await calls([[K.KL_NEW_FRAME_FLY, {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['WAIT', 10]], {ram: counter});
    assert.ok(count(s) >= 8 && count(s) <= 12, `frame flyback: ${count(s)} calls in 10/50 s`);
    ({s} = await calls([[K.KL_NEW_FAST_TICKER, {hl: 0x5500, b: 0x81, c: 0, de: EVT}], ['WAIT', 10]], {ram: counter}));
    assert.ok(count(s) >= 54 && count(s) <= 66, `fast ticker: ${count(s)} calls in 10/50 s`);
    ({s} = await calls([[K.KL_NEW_FRAME_FLY, {hl: 0x5500, b: 0x81, c: 0, de: EVT}], [K.KL_DEL_FRAME_FLY, {hl: 0x5500}], ['WAIT', 10]], {ram: counter}));
    assert.ok(count(s) <= 1, 'none after KL DEL FRAME FLY');
    const r = await calls([[K.KL_NEW_FRAME_FLY, {hl: 0x5500, b: 0x81, c: 0, de: EVT}], [K.KL_CHOKE_OFF], ['WAIT', 10]], {ram: counter});
    assert.ok(count(r.s) <= 1, 'none after KL CHOKE OFF');
    assert.deepEqual([r.results[1].b, r.results[1].c, r.results[1].de], [0, 0xFF, 0xC006], 'KL CHOKE OFF: B, C, DE');
});

test('ticker: first kick after the count, then every recharge; KL DEL TICKER returns the count left', async () => {
    const {s, results: r} = await calls([
        [K.KL_INIT_EVENT, {hl: 0x5506, b: 0x81, c: 0, de: EVT}],
        [K.KL_ADD_TICKER, {hl: 0x5500, de: 5, bc: 10}],
        ['WAIT', 50],
        [K.KL_DEL_TICKER, {hl: 0x5500}],
        [K.KL_DEL_TICKER, {hl: 0x5500}],
    ], {ram: counter});
    assert.ok(count(s) >= 4 && count(s) <= 6, `${count(s)} kicks in 1 s (5, 15, 25, 35, 45)`);
    assert.equal(r[3].carry, 1, 'found');
    assert.ok(r[3].de >= 1 && r[3].de <= 10, `count left ${r[3].de}`);
    assert.equal(r[4].carry, 0, 'no longer on the list');
});

test('synchronous events: queued by priority, polled, run and finished', async () => {
    // two synchronous near events: priority 1 at &5520, priority 3 at &5540
    const {s, results: r} = await calls([
        [K.KL_INIT_EVENT, {hl: 0x5520, b: 0x03, c: 0, de: EVT}],
        [K.KL_INIT_EVENT, {hl: 0x5540, b: 0x07, c: 0, de: EVT}],
        [K.KL_POLL],
        [K.KL_EVENT, {hl: 0x5520}],
        [K.KL_EVENT, {hl: 0x5540}],
        [K.KL_EVENT, {hl: 0x5540}],
        [K.KL_POLL],
        [K.KL_NEXT_SYNC],
        [K.KL_DO_SYNC, {hl: 0x5540}],
        [K.KL_DONE_SYNC, {a: 0, hl: 0x5540}],     // count 2 -> 1: queued again
        [K.KL_NEXT_SYNC],
        [K.KL_DO_SYNC, {hl: 0x5540}],
        [K.KL_DONE_SYNC, {a: 0, hl: 0x5540}],
        [K.KL_EVENT_DISABLE],
        [K.KL_POLL],                              // the normal priority 1 event is hidden
        [K.KL_EVENT_ENABLE],
        [K.KL_NEXT_SYNC],
        [K.KL_NEXT_SYNC],
    ], {ram: counter});
    assert.equal(r[2].carry, 0, 'nothing pending at first');
    assert.equal(count(s), 2, 'not run by the kicks themselves, then twice by KL DO SYNC');
    assert.equal(r[6].carry, 1, 'KL POLL SYNCHRONOUS sees them');
    assert.deepEqual([r[7].carry, r[7].hl, r[7].a], [1, 0x5540, 0], 'the higher priority first; previous priority 0');
    assert.deepEqual([r[10].carry, r[10].hl], [1, 0x5540], 'its second kick queued again');
    assert.equal(r[14].carry, 0, 'KL EVENT DISABLE hides normal events');
    assert.deepEqual([r[16].carry, r[16].hl], [1, 0x5520], 'then the lower one');
    assert.equal(r[17].carry, 0, 'nothing above its priority while it is current');
});

test('RSXs: KL LOG EXT and KL FIND COMMAND', async () => {
    // command table at &5400: name table address, two jumpblock entries;
    // names "HELLO" and "BYE" at &5410; the name to find at &5430
    const ram = {};
    const put = (a, list) => list.forEach((v, i) => { ram[a + i] = v; });
    put(0x5400, [0x10, 0x54, 0xC3, 0, 0x60, 0xC3, 0, 0x61]);
    put(0x5410, [...'HELL'].map(c => c.charCodeAt(0)).concat(0x4F | 0x80, 0x42, 0x59, 0x45 | 0x80, 0));
    put(0x5430, [0x42, 0x59, 0x45 | 0x80]);           // BYE
    put(0x5440, [0x48, 0x45, 0x4C | 0x80]);           // HEL: no such command
    const {results: r} = await calls([
        [K.KL_LOG_EXT, {bc: 0x5400, hl: 0x5450}],
        [K.KL_FIND_COMMAND, {hl: 0x5430}],
        [K.KL_FIND_COMMAND, {hl: 0x5440}],
    ], {ram});
    assert.deepEqual([r[1].carry, r[1].hl, r[1].c], [1, 0x5405, 0xFF], 'BYE: its jumpblock entry, in RAM');
    assert.equal(r[2].carry, 0, 'HEL is not a command');
});

test('key translation tables and repeat flags; TXT SWAP STREAMS; the printer', async () => {
    const {results: r} = await calls([
        [0xBB2A, {a: 69}],                        // KM GET TRANSLATE: 'a'
        [0xBB30, {a: 69}],                        // KM GET SHIFT: 'A'
        [0xBB36, {a: 69}],                        // KM GET CONTROL: 1
        [0xBB27, {a: 69, b: 0x5A}],               // KM SET TRANSLATE
        [0xBB2A, {a: 69}],
        [0xBB3C, {a: 66}],                        // KM GET REPEAT: ESC does not repeat
        [0xBB3C, {a: 69}],
        [0xBB39, {a: 69, b: 0}],                  // KM SET REPEAT
        [0xBB3C, {a: 69}],
        [0xBB90, {a: 2}],                         // TXT SET PEN 2 on stream 0
        [0xBBB4, {a: 1}],
        [0xBB90, {a: 3}],                         // pen 3 on stream 1
        [0xBBB4, {a: 0}],
        [0xBBB7, {b: 0, c: 1}],                   // TXT SWAP STREAMS
        [0xBB93],
        [0xBD2E],                                 // MC BUSY PRINTER
        [0xBD2B, {a: 0x41}],                      // MC PRINT CHAR
        [0xBD58, {hl: 0x5C00}],                   // MC PRINT TRANSLATION
    ], {ram: {0x5C00: 1, 0x5C01: 0x41, 0x5C02: 0x42}});
    assert.deepEqual([r[0].a, r[1].a, r[2].a, r[4].a], [0x61, 0x41, 1, 0x5A], 'translations');
    assert.deepEqual([r[5].zero, r[6].zero, r[8].zero], [1, 0, 1], 'repeat flags');
    assert.equal(r[14].a, 3, 'stream 0 now has stream 1\'s pen');
    assert.equal(r[15].carry, 0, 'printer not busy');
    assert.equal(r[16].carry, 1, 'character sent');
    assert.equal(r[17].carry, 1, 'translation table accepted');
});
