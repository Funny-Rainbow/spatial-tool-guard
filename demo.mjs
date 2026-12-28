// Bundle the compiled MoonBit function and the local demo into a single HTML file.
import { readFileSync, writeFileSync } from 'node:fs';
import { Buffer } from 'node:buffer';
const compiled = readFileSync('_build/js/release/build/spatial_tool_guard.js');
const template = readFileSync('demo.html', 'utf8');
const source = 'data:text/javascript;base64,' + Buffer.from(compiled).toString('base64');
const {validate} = await import(source);
const page = template.replace('./_build/js/release/build/spatial_tool_guard.js', source);
if (page === template || typeof validate !== 'function') throw Error('Missing MoonBit export or import.');
writeFileSync('_build/spatial-tool-guard.html', page);
console.log('Open _build/spatial-tool-guard.html in your browser.');
