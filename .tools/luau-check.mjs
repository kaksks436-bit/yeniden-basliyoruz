// Compile-check Lua/Luau sources with the real Luau compiler (luau-web WASM).
// usage: node luau-check.mjs <file> <chunkName> [<file> <chunkName>] ...
import fs from "node:fs";
const { LuauState } = await import("luau-web");

const state = await LuauState.createAsync({ string: {}, table: {}, math: {} });
let bad = 0;
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i += 2) {
  const file = args[i];
  const name = args[i + 1] || file;
  const src = fs.readFileSync(file, "utf8");
  try {
    state.loadstring(src, "@" + name);
    console.log("OK    " + name + "  (" + src.length + " bytes)");
  } catch (e) {
    bad = 1;
    const msg = String(e && e.message ? e.message : e).split("\n").slice(0, 3).join(" | ");
    console.log("ERROR " + name + " :: " + msg.slice(0, 240));
  }
}
process.exit(bad);
