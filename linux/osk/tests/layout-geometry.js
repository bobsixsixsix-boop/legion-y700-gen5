// node linux/osk/tests/layout-geometry.js [Layouts.js]: checks qml/Layouts.js's key geometry (2026-11-20).
// Every layout: no two keys of a row overlap, every key stays inside the canvas with at least 4 units to spare.
// The whole-row layouts (main, float, portrait, num) also have the same margin left and right; the split ones
// are two halves by design and are not checked for that. Caught: the portrait qwertyuiop row started at 8 and
// p touched the right edge (margins 8 / 0) until 11-20. Runs anywhere with node; nothing on the tablet.
'use strict';
const fs = require('fs'), path = require('path');
const file = process.argv[2] || path.join(__dirname, '..', 'qml', 'Layouts.js');
const src = fs.readFileSync(file, 'utf8').replace('.pragma library', '');
const L = new Function(src + '\n;return { rows };')();

let fails = 0, checked = 0;
function fail(msg) { fails++; console.log('FAIL  ' + msg); }
const cases = [];
for (const zh of [true, false]) for (const ja of (zh ? [false, true] : [false])) {
    cases.push(['main', 'abc', zh, false, ja, true], ['split', 'abc', zh, false, ja, false],
               ['float', 'abc', zh, false, ja, true], ['normal', 'abc', zh, true, ja, true],
               ['split', 'abc', zh, true, ja, false]);
}
cases.push(['main', 'num', true, false, false, true]);
for (const [mode, layout, zh, portrait, ja, sym] of cases) {
    const R = L.rows(mode, layout, zh, portrait, ja);
    const name = `${layout === 'num' ? 'num' : mode}${portrait ? '/portrait' : ''}${ja ? '/ja' : zh ? '/zh' : '/en'}`;
    for (let r = 0; r < R.ry.length; r++) {
        // a key with rs (row span, the number pad's list key) sits in every row it covers
        const k = R.defs.filter(d => d.r <= r && r < d.r + (d.rs || 1)).sort((a, b) => a.x - b.x);
        if (!k.length) continue;
        checked++;
        for (let i = 1; i < k.length; i++)
            if (k[i].x < k[i - 1].x + k[i - 1].w) fail(`${name} row ${r}: ${k[i - 1].k} and ${k[i].k} overlap`);
        const lm = k[0].x, rm = R.cw - (k[k.length - 1].x + k[k.length - 1].w);
        if (lm < 4 || rm < 4) fail(`${name} row ${r}: margins ${lm} / ${rm}, a key at the canvas edge`);
        if (sym && Math.abs(lm - rm) > 0.001) fail(`${name} row ${r}: margins ${lm} / ${rm} are not even`);
    }
}
console.log(fails ? `LAYOUT_FAIL ${fails} (${checked} rows)` : `LAYOUT_OK ${checked} rows`);
process.exit(fails ? 1 : 0);
