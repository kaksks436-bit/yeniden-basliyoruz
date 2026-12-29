// Compile every Lua/Luau file the repository tracks, so a file cannot sit around broken
// (the archived ana-menu.lua taught us that: someone ran it and got a parser error at :68).
//
//   node .tools/parse-all.mjs
//
// BROKEN is an explicit, reasoned allowlist. Anything not listed must compile.
import fs from "node:fs";
import { execFileSync } from "node:child_process";
const { LuauState } = await import("luau-web");

const BROKEN = new Map([
  // the archived interface layer: a sha256/__bvcLoading blob was pasted into a button
  // constructor at line 68. kept only for comparison; the deliverable is ana-script.lua.
  ["menu-port/legacy/ana-menu.lua", "archive: spliced auth blob at line 68"],
]);

// git ls-files answers relative to the current directory, so anchor on the toplevel
const root = execFileSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8" }).trim();
const files = execFileSync("git", ["ls-files", "-z"], { cwd: root, encoding: "utf8" })
  .split("\0").filter((f) => /\.(lua|luau)$/.test(f));

const state = await LuauState.createAsync({});
let bad = 0;
for (const file of files) {
  const src = readFileSyncSafe(root + "/" + file);
  if (src === null) continue;
  const known = BROKEN.get(file);
  const chunk = state.loadstring(src, "@" + file);
  const ok = typeof chunk === "function";
  if (ok && known) {
    console.log("FIXED   " + file + " :: listed as broken but compiles -- drop it from BROKEN");
    bad = 1;
  } else if (!ok && !known) {
    console.log("ERROR   " + file + " :: " + firstLine(chunk));
    bad = 1;
  } else if (!ok) {
    console.log("SKIP    " + file + " :: " + known);
  }
}
console.log((bad ? "FAILED" : "OK") + "  " + files.length + " tracked lua/luau files");
process.exit(bad);

function readFileSyncSafe(path) {
  try {
    return fs.readFileSync(path, "utf8");
  } catch {
    return null;
  }
}
function firstLine(value) {
  return String(value).split("\n").slice(0, 2).join(" | ").slice(0, 200);
}
