// SPDX-License-Identifier: BSD-3-Clause
// The maths entries of the 664/6128 table that this firmware has: REAL RND
// (&BD7F) and REAL RND(0) (&BD8B), REAL MOVE, unary minus, signum and pi.
// Reals are 4 mantissa bytes (least significant first, the top bit of the
// fourth is the sign) and an exponent (&80 + n for 0.1mmm.. x 2^n).
import test from 'node:test';
import assert from 'node:assert/strict';
import {calls} from './calls.mjs';

const RND = 0xBD7F, RND0 = 0xBD8B, MOVE = 0xBD61, NEG = 0xBD91, SGN = 0xBD94, PI = 0xBD9A;
const real = (s, a) => Array.from({length: 5}, (_, i) => s.peek(a + i));
const value = r => r[4] === 0 ? 0 : (r[3] & 0x80 ? -1 : 1) *
    ((r[3] | 0x80) * 2 ** 24 + r[2] * 2 ** 16 + r[1] * 2 ** 8 + r[0]) / 2 ** 32 * 2 ** (r[4] - 0x80);

test('REAL RND: random reals in [0, 1), A a random byte, RND(0) repeats the last', async () => {
    const n = 40;
    const list = Array.from({length: n}, (_, i) => [RND, {hl: 0x5000 + 8 * i}]);
    list.push([RND0, {hl: 0x5800}]);
    const {s, results: r} = await calls(list, {maxFrames: 2000});
    const vals = list.slice(0, n).map((_, i) => real(s, 0x5000 + 8 * i));
    for (const [i, v] of vals.entries()) {
        assert.equal(r[i].carry, 1, 'carry set');
        assert.equal(r[i].hl, 0x5000 + 8 * i, 'HL kept');
        const x = value(v);
        assert.ok(x >= 0 && x < 1, `${x} in [0, 1)`);
        assert.equal(r[i].a, v[3], 'A = the top mantissa byte');
    }
    assert.equal(new Set(vals.map(v => v.join())).size, n, 'all different');
    // a 10 PRINT maze picks / or \ from a bit of A: both must turn up
    const bits = new Set(r.slice(0, n).map(x => x.a & 1));
    assert.deepEqual([...bits].sort(), [0, 1], 'A bit 0 takes both values');
    const mean = vals.reduce((t, v) => t + value(v), 0) / n;
    assert.ok(mean > 0.3 && mean < 0.7, `mean ${mean}`);
    assert.deepEqual(real(s, 0x5800), vals[n - 1], 'RND(0) gives the last value again');
});

test('REAL MOVE, unary minus, signum and pi', async () => {
    const ram = {};
    [0, 0, 0, 0x40, 0x81].forEach((b, i) => { ram[0x5E08 + i] = b; });   // 1.5
    const {s, results: r} = await calls([
        [MOVE, {hl: 0x5E00, de: 0x5E08}],
        [NEG, {hl: 0x5E00}],
        [SGN, {hl: 0x5E00}],
        [SGN, {hl: 0x5E08}],
        [SGN, {hl: 0x5E20}],
        [PI, {hl: 0x5E10}],
    ], {ram});
    assert.equal(r[0].carry, 1);
    assert.equal(value(real(s, 0x5E00)), -1.5, 'moved, then negated');
    assert.deepEqual([r[2].a, r[3].a, r[4].a], [0xFF, 1, 0], 'signum of -1.5, 1.5, 0');
    assert.ok(Math.abs(value(real(s, 0x5E10)) - Math.PI) < 1e-8, 'pi');
});
