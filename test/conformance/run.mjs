// SPDX-License-Identifier: BSD-3-Clause
// Differential conformance run: every scenario in entries.mjs on the original
// 6128 firmware (read from CPC_REAL_ROMS, never stored here) and on
// build/cpc-firmware.rom; only the outputs each scenario names are compared.
//   CPC_REAL_ROMS=dir BW_CHIPS=dir node test/conformance/run.mjs [--report] [--only NAME,...] [--verbose]
// --report rewrites docs/CONFORMANCE.md and docs/conformance.json.
import {readFile, writeFile, mkdir, readdir} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import path from 'node:path';
import {entries, ADDR} from './entries.mjs';
import {runScenario} from './machine.mjs';

const args = process.argv.slice(2);
const only = args.includes('--only') ? args[args.indexOf('--only') + 1].split(',') : null;
const verbose = args.includes('--verbose');
const root = new URL('../../', import.meta.url);

export async function realLowerRom () {
    const dir = process.env.CPC_REAL_ROMS;
    if (!dir) return null;
    for (const name of ['os6128.rom', 'OS6128.ROM', 'cpc6128os.rom', 'cpc6128.rom', 'CPC6128.ROM']) {
        try {
            const b = new Uint8Array(await readFile(path.join(dir, name)));
            if (b.length === 0x4000 || b.length === 0x8000) return {name, bytes: b.slice(0, 0x4000)};
        } catch {}
    }
    throw new Error(`No 6128 firmware image (os6128.rom or cpc6128.rom) in ${dir}`);
}

// The indirections (&BDCD-&BDF6) jump into the lower ROM, which the firmware
// enables before it calls them; a program calling one directly must do the
// same. Both firmwares run a foreground ROM with the lower ROM off, so each is
// reached through a RAM routine that tells the firmware: KL U ROM DISABLE (the
// state before kept), KL L ROM ENABLE, the call, then KL ROM RESTORE, every
// register passed through both ways. (Switching the ROMs at the gate array
// behind the firmware's back fails as soon as an interrupt puts back the
// state the firmware knows of, and with the upper ROM on, screen reads at
// &C000-&FFFF would see the test ROM.)
const isIndirection = a => a >= 0xBDCD && a <= 0xBDF6;
const trampoline = (at, target) => {
    const save = at + 0x3F;
    return [at, [0xF5, 0xC5, 0xD5, 0xE5,                    // push af, bc, de, hl
        0xCD, 0x03, 0xB9, 0x32, save & 0xFF, save >> 8,     // KL U ROM DISABLE; ld (save),a
        0xCD, 0x06, 0xB9,                                   // KL L ROM ENABLE
        0xE1, 0xD1, 0xC1, 0xF1,                             // pop hl, de, bc, af
        0xCD, target & 0xFF, target >> 8,                   // call the indirection
        0xF5, 0xC5, 0xD5, 0xE5,
        0x3A, save & 0xFF, save >> 8, 0xCD, 0x0C, 0xB9,     // ld a,(save); KL ROM RESTORE
        0xE1, 0xD1, 0xC1, 0xF1, 0xC9]];
};
export const resolve = (sc, gate) => {
    const ram = Array.isArray(sc.ram) ? [...sc.ram] : Object.entries(sc.ram ?? {}).map(([a, v]) => [+a, [v]]);
    const tramp = new Map();
    const calls = sc.calls.map(([e, r, tag]) => {
        if (e === 'WAIT' || typeof e === 'number') return [e, r, tag];
        if (!(e in ADDR)) throw new Error(`unknown entry ${e}`);
        let a = ADDR[e];
        if (gate && isIndirection(a)) {
            if (!tramp.has(a)) { const at = 0x6800 + 0x40 * tramp.size; tramp.set(a, at); ram.push(trampoline(at, a)); }
            a = tramp.get(a);
        }
        return [a, r ?? {}, tag];
    });
    return {...sc, calls, ram};
};

const show = v => JSON.stringify(v);

// AMSDOS for the original firmware's side of the cassette scenarios (read
// from CPC_REAL_ROMS like the firmware, never stored here)
export async function realAmsdos () {
    const dir = process.env.CPC_REAL_ROMS;
    for (const name of ['amsdos.rom', 'AMSDOS.ROM']) {
        try { return new Uint8Array(await readFile(path.join(dir, name))).slice(0, 0x4000); } catch {}
    }
    return null;
}

export async function compareAll ({real, ours, oursExt, amsdos, filter = only}) {
    const results = [];
    for (const entry of entries) {
        if (filter && !filter.includes(entry.name)) continue;
        if (!entry.scenarios.length) {
            results.push({...entry, status: 'untestable', scenarios: [], compared: []});
            continue;
        }
        const scs = [];
        for (const [i, sc0] of entry.scenarios.entries()) {
            const sc = resolve(sc0, true);
            if (sc0.files && !amsdos) throw new Error(`${entry.name}: the cassette scenarios need amsdos.rom in CPC_REAL_ROMS`);
            const a = await runScenario(real, {...resolve(sc0, true), amsdos: sc0.files ? amsdos : undefined});
            const b = await runScenario(ours, {...sc, ext: oursExt});
            const outs = sc.out.map(([label, fn, flags]) => {
                let ra, rb;
                try { ra = a.timeout ? 'timeout' : fn(a); } catch (e) { ra = 'error: ' + e.message; }
                try { rb = b.timeout ? 'timeout' : fn(b); } catch (e) { rb = 'error: ' + e.message; }
                return {label, same: show(ra) === show(rb), real: ra, ours: rb, info: !!flags?.info};
            });
            // informational outputs (not documented, shown only) do not count
            const scored = outs.filter(x => !x.info);
            const n = scored.filter(x => x.same).length;
            let status = n === scored.length ? 'pass' : n ? 'partial' : 'fail';
            if (a.timeout) status = 'harness';
            scs.push({index: i, status, realTimeout: a.timeout, oursTimeout: b.timeout, outs});
        }
        const st = scs.map(x => x.status).filter(x => x !== 'harness');
        const status = !st.length ? 'harness' : st.every(x => x === 'pass') ? 'pass' : st.every(x => x === 'fail') ? 'fail' : 'partial';
        results.push({...entry, status, scenarios: scs, compared: [...new Set(entry.scenarios.flatMap(sc => sc.out.filter(x => !x[2]?.info).map(([l]) => l)))]});
        if (verbose || process.env.CONF_TRACE) {
            console.log(`${status.padEnd(9)} ${entry.name}`);
            for (const sc of scs) for (const x of sc.outs) if (!x.same) console.log(`    [${sc.index}]${x.info ? ' (not scored)' : ''} ${x.label}: real ${show(x.real)} ours ${show(x.ours)}`);
        }
    }
    return results;
}

export function score (results) {
    const t = results.filter(r => r.status !== 'untestable' && r.status !== 'harness');
    const c = k => results.filter(r => r.status === k).length;
    const points = c('pass') + 0.5 * c('partial');
    return {entries: results.length, testable: t.length, pass: c('pass'), partial: c('partial'), fail: c('fail'),
        untestable: c('untestable'), harness: c('harness'), score: t.length ? points / t.length : 0};
}

const sha256 = b => createHash('sha256').update(b).digest('hex');
const hex = (a, w = 4) => '&' + a.toString(16).toUpperCase().padStart(w, '0');
const brief = v => { const s = show(v); return s.length > 60 ? s.slice(0, 57) + '...' : s; };

function report (results, sc, meta) {
    const groups = {KM: 'Key Manager', TXT: 'Text VDU', GRA: 'Graphics VDU', SCR: 'Screen pack', CAS: 'Cassette manager',
        SOUND: 'Sound manager', KL: 'Kernel', MC: 'Machine pack', IND: 'Indirections', HK: 'High kernel jumpblock', MATH: 'Maths (664/6128 table)'};
    const L = [];
    L.push('# Firmware conformance (generated)', '');
    L.push('Generated by `test/conformance/run.mjs --report`. Do not edit by hand.', '');
    L.push('Every documented CPC 6128 firmware entry (main jumpblock &BB00-&BD5B, the maths',
        'table &BD61-&BDBE, the',
        'indirections &BDCD-&BDF4 and the high kernel jumpblock &B900-&B92A) is driven',
        'through `test/fixtures/call-rom.s` on the original firmware and on this one, in',
        'the same emulator, with the same inputs. Only the outputs listed for an entry',
        'are compared, and only outputs the published interface documents: registers and',
        'flags named in its exit conditions, state read back through documented getters,',
        'screen memory in the published layout, and hardware state the entry is documented',
        'to set. Text is compared through TXT RD CHAR or user-defined characters, never',
        'through font pixels. The original ROM is read from `CPC_REAL_ROMS` on the',
        'maintainer\'s machine; it is not part of this repository and nothing here is',
        'derived from its contents, only from the behaviour observed at the interface.', '',
        'The cassette manager\'s file entries are compared on files, as a 6128 uses',
        'them: the original with AMSDOS (also read from `CPC_REAL_ROMS`) in upper ROM 7',
        'and the files on a disc in drive A (`test/conformance/disc.mjs` builds it), this',
        'firmware with the same files served through its `&B580` doorbell. Neither',
        'machine has a tape (the emulator has no cassette deck): the tape record entries',
        'are compared on their ESC exit. Outputs marked *(not scored)* are shown for',
        'information only (undocumented details: the last bits of the maths functions,',
        'which are compared with the exact values instead).', '');
    L.push(`- Firmware: \`build/cpc-firmware.rom\` sha256 \`${meta.ours}\`, extension ROM \`build/cpc-ext.rom\` sha256 \`${meta.ext}\``);
    L.push(`- Reference: original 6128 firmware image, sha256 \`${meta.real}\` (not distributed)`);
    if (meta.amsdos) L.push(`- Reference for the file entries: AMSDOS image, sha256 \`${meta.amsdos}\` (not distributed)`);
    L.push(`- Emulator: bw-chips ${meta.chips}`);
    L.push('');
    L.push('## Score', '');
    L.push(`**${(sc.score * 100).toFixed(1)}%** over ${sc.testable} testable entries (pass = 1, partial = 0.5, fail = 0).`, '');
    L.push('| Entries | Pass | Partial | Fail | Not testable | Harness |', '|---:|---:|---:|---:|---:|---:|');
    L.push(`| ${sc.entries} | ${sc.pass} | ${sc.partial} | ${sc.fail} | ${sc.untestable} | ${sc.harness} |`, '');
    L.push('| Group | Pass | Partial | Fail | Not testable |', '|---|---:|---:|---:|---:|');
    for (const [g, gname] of Object.entries(groups)) {
        const r = results.filter(x => x.group === g);
        const c = k => r.filter(x => x.status === k).length;
        L.push(`| ${gname} | ${c('pass')} | ${c('partial')} | ${c('fail')} | ${c('untestable')} |`);
    }
    L.push('');
    for (const [g, gname] of Object.entries(groups)) {
        L.push(`## ${gname}`, '');
        L.push('| Entry | Address | Result | Compared | Differences |', '|---|---|---|---|---|');
        for (const r of results.filter(x => x.group === g)) {
            const diffs = r.scenarios.flatMap(sc => sc.outs.filter(x => !x.same).map(x =>
                `${x.info ? '(not scored) ' : ''}${x.label}: original ${x.info ? show(x.real) : brief(x.real)}, this ${x.info ? show(x.ours) : brief(x.ours)}`));
            if (r.scenarios.some(sc => sc.oursTimeout)) diffs.unshift('did not return (timed out)');
            const compared = r.status === 'untestable' ? r.note : r.compared.join('; ');
            L.push(`| ${r.name.replace(/_/g, ' ')} | ${hex(r.addr)} | ${r.status} | ${compared.replace(/\|/g, '/')} | ${diffs.join('<br>').replace(/\|/g, '/')} |`);
        }
        L.push('');
    }
    return L.join('\n');
}

if (import.meta.url === `file://${process.argv[1]}`) {
    const real = await realLowerRom();
    if (!real) { console.log('CPC_REAL_ROMS not set: nothing to compare against.'); process.exit(0); }
    const ours = new Uint8Array(await readFile(new URL('build/cpc-firmware.rom', root)));
    const oursExt = new Uint8Array(await readFile(new URL('build/cpc-ext.rom', root)));
    const amsdos = await realAmsdos();
    const results = await compareAll({real: real.bytes, ours, oursExt, amsdos});
    const sc = score(results);
    console.log(`score ${(sc.score * 100).toFixed(1)}%: ${sc.pass} pass, ${sc.partial} partial, ${sc.fail} fail, ${sc.untestable} not testable, ${sc.harness} harness (${sc.entries} entries)`);
    if (args.includes('--report')) {
        let chips = 'unknown';
        try { chips = JSON.parse(await readFile(path.join(process.env.BW_CHIPS, 'manifest.json'), 'utf8')).files['bw-chips.wasm'].sha256.slice(0, 12); } catch {}
        const meta = {ours: sha256(ours), ext: sha256(oursExt), real: sha256(real.bytes), amsdos: amsdos && sha256(amsdos), chips: 'wasm sha256 ' + chips};
        await mkdir(new URL('docs/', root), {recursive: true});
        await writeFile(new URL('docs/CONFORMANCE.md', root), report(results, sc, meta) + '\n');
        const json = results.map(r => ({name: r.name, addr: r.addr, group: r.group, status: r.status, compared: r.compared, note: r.note,
            scenarios: r.scenarios.map(s => ({status: s.status, outs: s.outs.map(x => ({label: x.label, same: x.same, original: x.real, this: x.ours, ...(x.info ? {scored: false} : {})}))}))}));
        await writeFile(new URL('docs/conformance.json', root), JSON.stringify({score: sc, meta, results: json}, null, 1) + '\n');
        console.log('wrote docs/CONFORMANCE.md, docs/conformance.json');
    }
}
