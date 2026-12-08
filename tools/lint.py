#!/usr/bin/env python3
"""Static checks for the Pandia addons (no WoW client, no luacheck needed).

Run from the repo root:  pip install lupa && python3 tools/lint.py

1. Every addon .lua file compiles (Lua 5.1 / LuaJIT, like the client).
2. No accidental globals: a file may only assign the globals listed in ALLOWED_GLOBAL_WRITES.
3. No read of a global that the same file also defines as a local (a local used before it is
   declared, which silently reads nil at runtime).
4. Shared files are byte-identical in every addon that ships them (see SHARED).
5. Sources are UTF-8 without BOM (UTF-16 breaks the client loader).
"""
import hashlib
import pathlib
import re
import sys

from lupa import luajit21

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDONS = ["PandiaChat", "PandiaLavaJump", "PandiaNameplates", "PandiaQuestLinks", "PandiaQuestMarkers"]
# Shared file -> addons that must ship an identical copy.
SHARED = {
    "Launcher.lua": ADDONS,
    "PandiaKit.lua": ADDONS,
    "PandiaPlateSlots.lua": ["PandiaNameplates", "PandiaQuestMarkers"],
}
ALLOWED_GLOBAL_WRITES = {
    # SavedVariables
    "PandiaChatDB", "PandiaChatHistoryDB", "PandiaNameplatesDB", "PandiaQuestLinksDB", "PandiaQuestMarkersDB", "PandiaLavaJumpDB",
    # Addon Compartment callbacks named in the .toc files
    "PandiaChat_OnAddonCompartmentClick", "PandiaNameplates_OnAddonCompartmentClick",
    "PandiaQuestLinks_OnAddonCompartmentClick", "PandiaQuestMarkers_OnAddonCompartmentClick",
    "PandiaLavaJump_OnAddonCompartmentClick",
    # Module tables shared between files / tests
    "PandiaLauncher", "PandiaKit", "PandiaPlateSlots", "PandiaChatHistory", "PandiaChatHistoryCodec",
    "PandiaQuestLinksLinkLogic", "PandiaQuestMarkersQuestLogic", "PandiaQuestMarkersToastLogic", "PandiaQuestMarkersCustomLogic",
    "PandiaLavaJumpLogic",
    "PandiaChatLocale", "PandiaNameplatesLocale", "PandiaQuestLinksLocale", "PandiaQuestMarkersLocale", "PandiaLavaJumpLocale",
}

LUA = r'''
local ju = require("jit.util")
local bit = require("bit")
local function first_op(src)
  return bit.band(ju.funcbc(loadstring(src), 1), 0xff)
end
local GGET = first_op("return y")
local GSET = bit.band(ju.funcbc(loadstring("x = 1"), 2), 0xff)
function scan(src, name)
  local f, err = loadstring(src, "@" .. name)
  if not f then return nil, err end
  local out = {}
  local function walk(fn)
    local pc = 1
    while true do
      local ins = ju.funcbc(fn, pc)
      if not ins then break end
      local op = bit.band(ins, 0xff)
      if op == GGET or op == GSET then
        local k = ju.funck(fn, -bit.rshift(ins, 16) - 1)
        out[#out + 1] = { op == GSET and "SET" or "GET", k, ju.funcinfo(fn, pc).currentline }
      end
      pc = pc + 1
    end
    local i = 0
    while true do
      local k = ju.funck(fn, -i - 1)
      if k == nil then break end
      if type(k) == "proto" then walk(k) end
      i = i + 1
    end
  end
  walk(f)
  return out, false
end
'''


def main():
    rt = luajit21.LuaRuntime(unpack_returned_tuples=True)
    rt.execute(LUA)
    scan = rt.globals().scan
    problems = []
    for addon in ADDONS:
        for path in sorted((ROOT / addon).glob("*.lua")):
            rel = path.relative_to(ROOT)
            raw = path.read_bytes()
            if raw.startswith(b"\xef\xbb\xbf") or raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
                problems.append(f"{rel}: must be UTF-8 without BOM")
                continue
            src = raw.decode("utf-8")
            result, err = scan(src, str(rel))
            if result is None:
                problems.append(f"{rel}: does not compile: {err}")
                continue
            local_names = set(re.findall(r"^\s*local\s+function\s+([A-Za-z_]\w*)", src, re.M))
            for m in re.finditer(r"^\s*local\s+([A-Za-z_][\w,\s]*?)\s*=", src, re.M):
                local_names.update(n.strip() for n in m.group(1).split(","))
            for entry in result.values():
                kind, name, line = entry[1], entry[2], entry[3]
                if kind == "SET" and name not in ALLOWED_GLOBAL_WRITES:
                    problems.append(f"{rel}:{line}: assigns global '{name}' (missing 'local'?)")
                if kind == "GET" and name in local_names:
                    problems.append(f"{rel}:{line}: reads global '{name}' but the file declares a local of that name (used before its declaration?)")
    for shared, owners in SHARED.items():
        digests = {}
        for addon in owners:
            p = ROOT / addon / shared
            if p.exists():
                digests[addon] = hashlib.sha256(p.read_bytes()).hexdigest()
            else:
                problems.append(f"{addon}/{shared}: missing (shared file must exist in {", ".join(owners)})")
        if len(set(digests.values())) > 1:
            problems.append(f"{shared} differs between addons: copy one version to {", ".join(owners)}")
    for p in problems:
        print(p)
    if problems:
        print(f"{len(problems)} problem(s)")
        return 1
    print("lint ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
