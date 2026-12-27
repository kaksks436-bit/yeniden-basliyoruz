const luaparse = require('luaparse');
const fs = require('fs');
let bad = 0;
for (const f of process.argv.slice(2)) {
  const src = fs.readFileSync(f, 'utf8');
  try { luaparse.parse(src, {luaVersion: '5.3'}); console.log('OK   ' + f); }
  catch (e) { bad = 1; console.log('FAIL ' + f + ' :: ' + e.message); }
}
process.exit(bad);
