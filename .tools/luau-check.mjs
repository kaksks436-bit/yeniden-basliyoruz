// Compile-check Lua/Luau sources with the real Luau compiler (luau-web).
// usage: node luau-check.mjs <file> <chunkName> [<file> <chunkName>] ...
// NOTE: LuauState.loadstring does NOT throw on a compile error — it returns the
// diagnostic as a string. Anything that is not a function counts as a failure.
import fs from "node:fs";
const { LuauState } = await import("luau-web");

const state = await LuauState.createAsync({});
let bad = 0;
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i += 2) {
  const file = args[i];
  const name = args[i + 1] || file;
  let src;
  try {
    src = fs.readFileSync(file, "utf8");
  } catch (error) {
    console.log("MISS    " + name + " :: " + error.message);
    bad = 1;
    continue;
  }
  try {
    const chunk = state.loadstring(src, "@" + name);
    if (typeof chunk !== "function") {
      bad = 1;
      console.log("ERROR   " + name + " :: " + String(chunk).split("\n").slice(0, 3).join(" | ").slice(0, 200));
      continue;
    }
    console.log("OK      " + name + "  (" + src.length + " bytes)");
  } catch (error) {
    bad = 1;
    const msg = String(error && error.message ? error.message : error).split("\n").slice(0, 3).join(" | ");
    console.log("ERROR   " + name + " :: " + msg.slice(0, 200));
  }
}
process.exit(bad);
