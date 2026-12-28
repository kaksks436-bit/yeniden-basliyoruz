#!/usr/bin/env python3
"""Run menu-port/smoke.lua on real Lua 5.5 through lupa.

    python3 -m venv /tmp/luav && /tmp/luav/bin/pip install lupa
    cd menu-port && /tmp/luav/bin/python3 ../.tools/runsmoke.py

smoke.lua loads ./valkyrie.lua, so it has to run from menu-port/.  Both files are guarded
so a syntax error is reported instead of the harness dying on an assert deep inside.
"""

import os
import sys

try:
    import lupa
except ImportError:  # pragma: no cover
    print("lupa is missing: python3 -m venv /tmp/luav && /tmp/luav/bin/pip install lupa")
    sys.exit(3)

HERE = os.path.dirname(os.path.abspath(__file__))
HARNESS = os.environ.get("SMOKE_HARNESS", os.path.join(HERE, "..", "menu-port", "smoke.lua"))

lua = lupa.LuaRuntime(unpack_returned_tuples=True)
lua.execute(
    """
function unpack(t, i) return table.unpack(t, i or 1) end
arg = { [0] = "smoke.lua" }
-- smoke.lua builds its own mock DOM and loads ./valkyrie.lua itself, so only the harness
-- is run here; loading the module on its own would fail on the missing `game` global.
local chunk, err = loadfile(%r)
if not chunk then
    print("!! load smoke.lua: " .. tostring(err))
else
    local ran, failure = pcall(chunk)
    if ran then
        __smoke_ok = true
        print("SMOKE PASSED")
    else
        print("!! run smoke.lua: " .. tostring(failure))
    end
end
"""
    % HARNESS
)

if not lua.eval("__smoke_ok and true or false"):
    sys.exit(1)
