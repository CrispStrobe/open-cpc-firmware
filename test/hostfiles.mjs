// SPDX-License-Identifier: BSD-3-Clause
// A host for the firmware's file doorbell (src/cassette.s): the request
// block at &B580, served between frames as Brickwright serves CrispBASIC
// CPC's. `files` maps upper-case names to Uint8Arrays (as kept on the
// host: AMSDOS-style, a 128-byte header record before anything but ASCII).
//   +0 op +1 status (&FE pending) +2 name (CR-terminated) +4 address
//   +6 length +8 result +10 offset +12 file size +14 flags (bit 0: empty first)
// Ops: 1 LOAD, 2 SAVE, 3 CAT (CrispBASIC CPC's), 4 READ, 5 WRITE.
export const FH_BLK = 0xB580;

export function fileHost (peek, poke, files = new Map(), block = FH_BLK) {
    const w = a => peek(a) | peek(a + 1) << 8;
    const put16 = (a, v) => { poke(a, v & 255); poke(a + 1, (v >> 8) & 255); };
    const log = [];
    function serve () {
        if (peek(block + 1) !== 0xFE) return false;
        const op = peek(block), ptr = w(block + 2), addr = w(block + 4), len = w(block + 6), off = w(block + 10);
        let name = '';
        for (let i = 0; i < 64 && peek(ptr + i) !== 13; i++) name += String.fromCharCode(peek(ptr + i));
        name = name.trim().replace(/^"|"$/g, '').toUpperCase();
        let status = 3, result = 0;
        const data = files.get(name);
        if (op === 1) {                                     // LOAD
            status = !data ? 1 : data.length > len ? 2 : 0;
            if (status === 0) { data.forEach((b, i) => poke(addr + i, b)); result = data.length; }
        } else if (op === 2) {                              // SAVE
            files.set(name, Uint8Array.from({length: len}, (_, i) => peek(addr + i))); status = 0;
        } else if (op === 3) {                              // CAT
            const text = [...files.keys()].sort().join('  ').slice(0, Math.max(0, len - 1));
            [...text].forEach((ch, i) => poke(addr + i, ch.charCodeAt(0)));
            poke(addr + text.length, 13); status = 0;
        } else if (op === 4) {                              // READ
            if (!data) status = 1;
            else {
                const part = data.subarray(Math.min(off, data.length), Math.min(off + len, data.length));
                part.forEach((b, i) => poke(addr + i, b));
                result = part.length; put16(block + 12, Math.min(data.length, 0xFFFF)); status = 0;
            }
        } else if (op === 5) {                              // WRITE
            const old = peek(block + 14) & 1 ? new Uint8Array(0) : (data ?? new Uint8Array(0));
            const out = new Uint8Array(Math.max(old.length, off + len));
            out.set(old);
            for (let i = 0; i < len; i++) out[off + i] = peek(addr + i);
            files.set(name, out); result = len; status = 0;
        }
        log.push({op, name, addr, len, off, status});
        put16(block + 8, result);
        poke(block + 1, status);
        return true;
    }
    return {serve, files, log};
}

// AMSDOS header record for a host file: type, load address, entry, data
export function withHeader (name, type, addr, entry, data) {
    const h = new Uint8Array(128);
    const [base, ext = ''] = name.toUpperCase().split('.');
    h.set([...base.padEnd(8).slice(0, 8)].map(c => c.charCodeAt(0)), 1);
    h.set([...ext.padEnd(3).slice(0, 3)].map(c => c.charCodeAt(0)), 9);
    h[18] = type;
    h[19] = data.length & 255; h[20] = data.length >> 8;
    h[21] = addr & 255; h[22] = addr >> 8;
    h[23] = 0xFF;
    h[24] = data.length & 255; h[25] = data.length >> 8;
    h[26] = entry & 255; h[27] = entry >> 8;
    h[64] = data.length & 255; h[65] = data.length >> 8;
    let sum = 0;
    for (let i = 0; i < 67; i++) sum += h[i];
    h[67] = sum & 255; h[68] = sum >> 8;
    const f = new Uint8Array(128 + data.length);
    f.set(h); f.set(data, 128);
    return f;
}
