// Run the generated VALKYRIE module inside the real Luau VM against mock.luau.
//   node run-luau.mjs [module-file]
// The composed chunk mirrors how the loader embeds modules: mock env, then the
// module wrapped in a function, then the driver receiving it as a parameter.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const portDir = path.resolve(here, "../menu-port");
const moduleFile = process.argv[2] || path.join(portDir, "valkyrie.lua");

let mock = fs.readFileSync(path.join(portDir, "mock.luau"), "utf8");
// the mock is loadable on its own too, so it ends with a return; strip a
// trailing top-level return because mid-chunk statements must not.
mock = mock.replace(/\nreturn [A-Za-z_%"]+\s*$/, "\n-- trailing return stripped by the runner");
const driver = fs.readFileSync(path.join(portDir, "luau-drive.lua"), "utf8");
let source = fs.readFileSync(moduleFile, "utf8");
if (source.endsWith("\n")) source = source.slice(0, -1);
if (source.includes("]====]")) throw new Error("module contains a long-bracket terminator");

const parts = [
  ["mock.luau", mock],
  ["valkyrie.lua", "local function __valkyrie(require)\n" + source + "\nend"],
  ["luau-drive.lua", "local function __driver(MODULE_CHUNK, MODULE_SOURCE)\n" + driver + "\nend\n__driver(__valkyrie, nil)\n"],
];
const origins = [];
let line = 1;
for (const [name, text] of parts) {
  origins.push({ name, start: line, end: line + text.split("\n").length - 1 });
  line += text.split("\n").length;
}
const composed = parts.map(([, text]) => text).join("\n");

const { LuauState } = await import("luau-web");
const state = await LuauState.createAsync({});
const mapLine = (text) =>
  String(text).replace(/composed:(\d+)/g, (all, raw) => {
    const n = Number(raw);
    for (const origin of origins) {
      if (n >= origin.start && n <= origin.end) {
        if (origin.name === "valkyrie.lua") return origin.name + ":" + (n - origin.start + 2);
        return origin.name + ":" + (n - origin.start + 1);
      }
    }
    return all;
  });

let exitCode = 0;
try {
  const chunk = await state.loadstring(composed, "@composed");
  const results = await chunk();
  console.log("[luau] driver returned", JSON.stringify(results));
} catch (error) {
  exitCode = 1;
  console.error("[luau] " + mapLine(error && error.message ? error.message : String(error)));
}
process.exit(exitCode);
