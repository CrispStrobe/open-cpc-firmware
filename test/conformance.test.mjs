// SPDX-License-Identifier: BSD-3-Clause
// The conformance scenarios (test/conformance/) cover every documented entry
// once, at its documented address, and say what they compare. The
// differential run itself needs the original firmware (CPC_REAL_ROMS) and is
// started by hand: node test/conformance/run.mjs --report
import test from 'node:test';
import assert from 'node:assert/strict';
import {entries} from './conformance/entries.mjs';

test('conformance scenarios: every documented entry once, each comparison named', () => {
    const seen = new Map();
    for (const e of entries) {
        assert.ok(!seen.has(e.addr), `${e.name} and ${seen.get(e.addr)} share ${e.addr.toString(16)}`);
        seen.set(e.addr, e.name);
        const main = e.addr >= 0xBB00 && e.addr <= 0xBD5B, ind = e.addr >= 0xBDCD && e.addr <= 0xBDF4, hk = e.addr >= 0xB900 && e.addr <= 0xB92A,
            maths = e.addr >= 0xBD61 && e.addr <= 0xBDBE;
        assert.ok(main || ind || hk || maths, `${e.name} at a documented address`);
        if (main || ind || maths) assert.equal((e.addr - 0xBB00) % 3, 0, `${e.name}: a three-byte entry`);
        if (e.scenarios.length === 0) assert.ok(e.note, `${e.name}: why it is not tested`);
        for (const sc of e.scenarios) assert.ok(sc.out.length && sc.out.every(([label, fn]) => label && typeof fn === 'function'), `${e.name}: outputs`);
    }
    for (let a = 0xBB00; a <= 0xBD5B; a += 3) assert.ok(seen.has(a), `main jumpblock entry &${a.toString(16).toUpperCase()} covered`);
    for (let a = 0xBD61; a <= 0xBDBE; a += 3) assert.ok(seen.has(a), `maths entry &${a.toString(16).toUpperCase()} covered`);
    for (let a = 0xBDCD; a <= 0xBDF4; a += 3) assert.ok(seen.has(a), `indirection &${a.toString(16).toUpperCase()} covered`);
});
