// Met la page web (index.html) dans le programme : ecrit esp32-ballon-ecojoko/page_web.h.
// A relancer apres chaque modification de index.html :  node index/generer_page.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const html = readFileSync(fileURLToPath(new URL('./index.html', import.meta.url)));
const out = fileURLToPath(new URL('../esp32-ballon-ecojoko/page_web.h', import.meta.url));
const sha = createHash('sha256').update(html).digest('hex').slice(0, 16);
const gz = gzipSync(html, { level: 9 });
let s = '// Fichier genere par index/generer_page.mjs : ne pas modifier a la main.\n#pragma once\n#include <Arduino.h>\n';
s += `static const char PAGE_ETAG[] = "\\"${sha}\\"";\nconstexpr size_t PAGE_GZ_LEN = ${gz.length};\nstatic const uint8_t PAGE_GZ[] PROGMEM = {\n`;
for (let i = 0; i < gz.length; i += 32) s += [...gz.subarray(i, i + 32)].join(',') + ',\n';
writeFileSync(out, s + '};\n');
console.log(`page_web.h : ${html.length} octets -> ${gz.length} octets compresses`);
