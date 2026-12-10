// SPDX-License-Identifier: BSD-3-Clause
// The maths entries of the 664/6128 table (&BD61-&BDB5): REAL RND, REAL
// RND(0), REAL MOVE, unary minus, signum and pi; arithmetic, comparison,
// conversions and the functions, checked against the values they compute.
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

const f5 = v => {
    if (v === 0) return [0, 0, 0, 0, 0];
    const neg = v < 0;
    v = Math.abs(v);
    let e = 0;
    while (v >= 1) { v /= 2; e++; }
    while (v < 0.5) { v *= 2; e--; }
    let m = Math.round(v * 2 ** 32);
    if (m === 2 ** 32) { m = 2 ** 31; e++; }
    m = ((m & 0x7FFFFFFF) | (neg ? 0x80000000 : 0)) >>> 0;
    return [m & 255, (m >>> 8) & 255, (m >>> 16) & 255, m >>> 24, e + 128];
};
const A = 0x5E00, B = 0x5E08;
// run one entry on x at HL (and y at DE): the result at HL and the registers
async function op (addr, x, y = 0, regs = {}) {
    const ram = {};
    f5(x).forEach((b, i) => { ram[A + i] = b; });
    f5(y).forEach((b, i) => { ram[B + i] = b; });
    const {s, results: [r]} = await calls([[addr, {hl: A, de: B, ...regs}]], {ram});
    return {r, v: value(real(s, A)), bytes: real(s, A), s};
}
const close = (got, want, rel = 1e-8) => Math.abs(got - want) <= rel * Math.max(1, Math.abs(want));

test('REAL ADD, REVERSE SUB, MULT, DIV, COMPARE; overflow and division by zero', async () => {
    let t = await op(0xBD7C, 1.5, 2.25);
    assert.deepEqual([t.v, t.r.carry], [3.75, 1], '1.5 + 2.25');
    t = await op(0xBD82, 1.5, 2.25);
    assert.equal(t.v, 0.75, '2.25 - 1.5 (reverse)');
    t = await op(0xBD85, -1.5, 2.25);
    assert.equal(t.v, -3.375, '-1.5 x 2.25');
    t = await op(0xBD88, 1.5, 2.25);
    assert.deepEqual(t.bytes, [0xAB, 0xAA, 0xAA, 0x2A, 0x80], '1.5 / 2.25 rounded to nearest');
    t = await op(0xBD7C, 1e38, 1e38);
    assert.deepEqual([t.r.carry, t.bytes], [0, [255, 255, 255, 127, 255]], 'overflow: carry false, the largest real');
    t = await op(0xBD88, 1, 0);
    assert.equal(t.r.carry, 0, 'division by zero: carry false');
    for (const [x, y, want] of [[1.5, 2.25, 0xFF], [2.25, 1.5, 1], [-3, -3, 0], [0, -1, 1]]) {
        t = await op(0xBD8E, x, y);
        assert.equal(t.r.a, want, `compare ${x} with ${y}`);
    }
});

test('conversions between reals and integers', async () => {
    const {s, results: r} = await calls([[0xBD64, {hl: 1234, de: B, a: 0x80}]]);
    assert.deepEqual([value(real(s, B)), r[0].hl], [-1234, B], 'INTEGER TO REAL: -1234, HL = the real');
    const ram = {};
    [0x39, 0x30, 0, 0].forEach((b, i) => { ram[A + i] = b; });
    const b = await calls([[0xBD67, {hl: A, a: 0}]], {ram});
    assert.equal(value(real(b.s, A)), 12345, 'BINARY TO REAL');
    for (const [x, hl, carry] of [[1.5, 2, 1], [-2.5, 3, 1], [0.4, 0, 1], [40000, 40000, 1], [65535.6, null, 0]]) {
        const t = await op(0xBD6A, x);
        assert.equal(t.r.carry, carry, `REAL TO INTEGER ${x}: carry`);
        if (carry) assert.equal(t.r.hl, hl, `REAL TO INTEGER ${x}: rounded magnitude`);
    }
    const bin = t => t.bytes.slice(0, 4).reduce((v, x, i) => v + x * 256 ** i, 0);
    for (const [addr, x, want] of [[0xBD6D, -1.5, 2], [0xBD6D, 3e9, 3e9], [0xBD70, -1.5, 1], [0xBD70, -0.5, 0],
        [0xBD73, -1.5, 2], [0xBD73, -2, 2], [0xBD73, 1.5, 1], [0xBD73, -0.25, 1]]) {
        const t = await op(addr, x);
        assert.deepEqual([bin(t), t.r.b, t.r.carry], [want, x < 0 ? 0x80 : 0, 1], `${addr.toString(16)} ${x}`);
    }
    assert.equal((await op(0xBD6D, 5e9)).r.carry, 0, 'REAL TO BINARY: 5e9 does not fit');
    const t = await op(0xBD79, 1.5, 0, {a: 2});
    assert.equal(t.v, 150, 'REAL TIMES 10 A: 1.5 x 10^2');
    assert.equal((await op(0xBD79, 150, 0, {a: 0xFE})).v, 1.5, '150 x 10^-2');
});

test('SQR, POWER, LOG, LOG10, EXP, SIN, COS, TAN, ARCTAN and the angle mode', async () => {
    for (const [addr, name, x, y, want] of [
        [0xBD9D, 'SQR', 1.5, 0, Math.sqrt(1.5)], [0xBD9D, 'SQR', 1e20, 0, 1e10],
        [0xBDA0, 'POWER', 1.5, 2.25, 1.5 ** 2.25], [0xBDA0, 'POWER', -2, 3, -8], [0xBDA0, 'POWER', 2, -2, 0.25],
        [0xBDA3, 'LOG', 1.5, 0, Math.log(1.5)], [0xBDA3, 'LOG', 1000, 0, Math.log(1000)],
        [0xBDA6, 'LOG10', 1.5, 0, Math.log10(1.5)], [0xBDA9, 'EXP', 1.5, 0, Math.exp(1.5)],
        [0xBDA9, 'EXP', -20, 0, Math.exp(-20)], [0xBDAC, 'SIN', 1.5, 0, Math.sin(1.5)],
        [0xBDAC, 'SIN', 100, 0, Math.sin(100)], [0xBDAF, 'COS', 1.5, 0, Math.cos(1.5)],
        [0xBDB2, 'TAN', 1.5, 0, Math.tan(1.5)], [0xBDB5, 'ARCTAN', 1.5, 0, Math.atan(1.5)],
        [0xBDB5, 'ARCTAN', -0.3, 0, Math.atan(-0.3)]]) {
        const t = await op(addr, x, y);
        assert.equal(t.r.carry, 1, `${name} ${x}: carry`);
        assert.ok(close(t.v, want, 1e-8), `${name} ${x}: ${t.v} vs ${want}`);
    }
    for (const [addr, x] of [[0xBD9D, -1], [0xBDA3, 0], [0xBDA3, -2], [0xBDA9, 200]]) {
        assert.equal((await op(addr, x)).r.carry, 0, `${addr.toString(16)} ${x}: carry false`);
    }
    const ram = {};
    f5(30).forEach((b, i) => { ram[A + i] = b; });
    const {s} = await calls([[0xBD97, {a: 1}], [0xBDAC, {hl: A}], [0xBD97, {a: 0}]], {ram});
    assert.ok(close(value(real(s, A)), 0.5), 'SIN 30 in degrees');
});
