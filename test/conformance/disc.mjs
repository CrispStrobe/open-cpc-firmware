// SPDX-License-Identifier: BSD-3-Clause
// A virtual disc for the original firmware's side of the cassette scenarios:
// the original 6128 has AMSDOS in upper ROM 7, which takes over the CAS file
// entries and works on files on a disc; this firmware keeps its files on the
// host (the &B580 doorbell, test/hostfiles.mjs). Both get the same files, in
// the same AMSDOS form (a 128-byte header record before anything but ASCII).
//
// dataDisc(files) builds a standard .dsk image (the published CPCEMU format)
// in the published DATA format: 40 tracks, one side, 9 sectors of 512 bytes
// (&C1-&C9), 1K blocks, the 64-entry directory in blocks 0 and 1, CP/M 2.2
// directory entries (user 0). No ROM or disc data is involved.

const TRACKS = 40, SECTORS = 9, SECTOR = 512, TRACK = 0x100 + SECTORS * SECTOR;

// a file with a valid AMSDOS header record (the sum of bytes 0-66 at 67-68)
const hasHeader = d => {
    if (d.length < 128) return false;
    let sum = 0;
    for (let i = 0; i < 67; i++) sum += d[i];
    return (sum & 0xFFFF) === (d[67] | d[68] << 8);
};

export function dataDisc (files = new Map()) {
    const blocks = new Uint8Array(TRACKS * SECTORS * SECTOR);     // the disc in logical order
    blocks.fill(0xE5, 0, 2048);                                    // an empty directory
    let next = 2, entry = 0;
    for (let [name, data] of files) {
        // a file without a header is filled out to its last 128-byte record
        // with &1A, as AMSDOS writes one
        if (!hasHeader(data) && data.length % 128) {
            const padded = new Uint8Array(data.length + 128 - data.length % 128).fill(0x1A);
            padded.set(data);
            data = padded;
        }
        const [base, ext = ''] = name.toUpperCase().split('.');
        const nblocks = Math.ceil(data.length / 1024);
        const records = Math.ceil(data.length / 128);
        for (let x = 0; x * 16 < Math.max(nblocks, 1); x++) {       // one entry per 16K extent
            const d = entry++ * 32;
            blocks[d] = 0;
            [...base.padEnd(8).slice(0, 8), ...ext.padEnd(3).slice(0, 3)].forEach((c, i) => { blocks[d + 1 + i] = c.charCodeAt(0); });
            blocks[d + 12] = x;
            blocks[d + 13] = 0;
            blocks[d + 14] = 0;
            blocks[d + 15] = Math.min(128, records - x * 128);
            for (let k = 0; k < 16; k++) blocks[d + 16 + k] = x * 16 + k < nblocks ? next + x * 16 + k : 0;
        }
        blocks.set(data, next * 1024);
        next += nblocks;
    }
    const img = new Uint8Array(0x100 + TRACKS * TRACK);
    const put = (at, text) => [...text].forEach((c, i) => { img[at + i] = c.charCodeAt(0); });
    put(0, 'MV - CPCEMU Disk-File\r\nDisk-Info\r\n');
    put(0x22, 'conformance');
    img[0x30] = TRACKS; img[0x31] = 1;
    img[0x32] = TRACK & 0xFF; img[0x33] = TRACK >> 8;
    for (let t = 0; t < TRACKS; t++) {
        const at = 0x100 + t * TRACK;
        put(at, 'Track-Info\r\n');
        img[at + 0x10] = t; img[at + 0x11] = 0;
        img[at + 0x14] = 2; img[at + 0x15] = SECTORS; img[at + 0x16] = 0x4E; img[at + 0x17] = 0xE5;
        for (let s = 0; s < SECTORS; s++) {
            const si = at + 0x18 + 8 * s;
            img[si] = t; img[si + 1] = 0; img[si + 2] = 0xC1 + s; img[si + 3] = 2;
            img.set(blocks.subarray((t * SECTORS + s) * SECTOR, (t * SECTORS + s + 1) * SECTOR), at + 0x100 + s * SECTOR);
        }
    }
    return img;
}
