// Compose + run drivers inside the real Luau VM (luau-web), against mock.luau.
//
//   node .tools/compose.mjs              luau-drive.lua  -> the facade + UI module
//   node .tools/compose.mjs --integrate  integrate.lua   -> real Presentation/Startup/Neon
//   node .tools/compose.mjs --boot       boot.lua        -> the whole script, Bootstrap-style
//
// Roblox executors provide loadstring; luau-web does not, so every embedded module
// is wrapped in a function and handed a Bootstrap-shaped requireModule instead.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "..");
const portDir = path.join(root, "menu-port");
const argv = process.argv.slice(2);
const mode = argv.includes("--boot") ? "boot" : argv.includes("--integrate") ? "integrate" : "drive";

function sourcesFromLoader(file) {
  const text = fs.readFileSync(file, "utf8");
  const open = /^sources\.([A-Za-z_][A-Za-z_0-9]*) = \[====\[$/gm;
  const out = {};
  let match;
  while ((match = open.exec(text))) {
    const start = match.index + match[0].length;
    const end = text.indexOf("\n]====]\n", start);
    if (end < 0) throw new Error("unterminated module " + match[1]);
    out[match[1]] = text.slice(start, end).replace(/\n$/, "");
    open.lastIndex = end + 1;
  }
  return out;
}

const MODULES = {
  drive: ["Valkyrie"],
  integrate: ["Valkyrie", "Presentation", "Startup", "Neon", "ThemeManager", "SaveManager"],
  boot: ["Valkyrie", "ThemeManager", "SaveManager", "Icons", "Presentation", "Startup", "Neon", "Main"],
}[mode];

const fromLoader = mode !== "drive";
const loaderSources = fromLoader ? sourcesFromLoader(path.join(root, "ana-script.lua")) : null;
const modules = MODULES.map((name) => {
  const body = fromLoader ? loaderSources[name]
    : fs.readFileSync(path.join(portDir, "valkyrie.lua"), "utf8").replace(/\n$/, "");
  if (typeof body !== "string") throw new Error("module not found in ana-script.lua: " + name);
  if (body.includes("]====]")) throw new Error(name + " contains a long-bracket terminator");
  return [name, body];
});

const mock = fs.readFileSync(path.join(portDir, "mock.luau"), "utf8")
  .replace(/\nreturn true\s*$/, "\n-- trailing return stripped by the runner");
const driverFile = { drive: "luau-drive.lua", integrate: "integrate.lua", boot: "boot.lua" }[mode];
const driver = fs.readFileSync(path.join(portDir, driverFile), "utf8");

const parts = [["mock.luau", mock]];
for (const [name, body] of modules) {
  parts.push([`sources.${name}`, `local function __mod_${name}(...)\n${body}\nend`]);
}
const dispatch = modules.map(([name]) =>
  `      if name == "${name}" then local value = __mod_${name}(__requireModule, reloadPath, registerCleanup) cache[name] = value return value end`).join("\n");
parts.push(["loader", [
  "local cache = {}",
  "local cleanup",
  "local function registerCleanup(fn) cleanup = fn end",
  "local reloadPath",
  "local __requireModule",
  "__requireModule = function(name)",
  "  if cache[name] then return cache[name] end",
  dispatch,
  '  error("module not wired: " .. tostring(name))',
  "end",
].join("\n")]);
parts.push([driverFile, `local function __driver(requireModule, registerCleanup, getCleanup)\n${driver}\nend`]);
parts.push(["call", "__driver(__requireModule, registerCleanup, function() return cleanup end)"]);

const composed = parts.map(([, text]) => text).join("\n");
const origins = [];
let line = 1;
for (const [name, text] of parts) {
  const count = text.split("\n").length;
  const offset = text.startsWith("local function ") ? 1 : 0;
  origins.push({ name, start: line + offset, end: line + count - 1 });
  line += count;
}

const mapLine = (text) => String(text).replace(/(\D)(\d+):/g, (all, pre, raw) => {
  const n = Number(raw);
  for (const o of origins) {
    if (n >= o.start && n <= o.end) return `${pre}${o.name}:${n - o.start}:`;
  }
  return all;
});

const { LuauState } = await import("luau-web");
const state = await LuauState.createAsync({});
fs.writeFileSync("/tmp/composed-" + mode + ".lua", composed);
try {
  const chunk = state.loadstring(composed, "@composed");
  if (typeof chunk !== "function") throw new Error(String(chunk));
  const results = await chunk();
  // every driver reports its failure count (boot: 0/1 status) as its first return value,
  // so a printed FAIL is not the only thing that can stop a ship
  const list = Array.isArray(results) ? results : [results];
  const reported = list.find((value) => typeof value === "number");
  console.log(`[luau:${mode}] driver returned`, JSON.stringify(results));
  if (typeof reported === "number" && reported !== 0) {
    console.error(`[luau:${mode}] driver reported ${reported} failed check(s)`);
    process.exit(1);
  }
} catch (error) {
  console.error("[luau:" + mode + "] " + String(error && error.message || error).split("\n").slice(0,8).join("\n"));
  process.exit(1);
}
