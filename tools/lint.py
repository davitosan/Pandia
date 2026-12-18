#!/usr/bin/env python3
"""Static checks for the Pandia addons (no WoW client, no luacheck needed).

Run from the repo root:  pip install lupa && python3 tools/lint.py

1. Every addon .lua file compiles (Lua 5.1 / LuaJIT, like the client).
2. No accidental globals: a file may only assign the globals listed in ALLOWED_GLOBAL_WRITES.
3. No read of a global that the same file also defines as a local (a local used before it is
   declared, which silently reads nil at runtime).
4. Shared files are byte-identical in every addon that ships them (see SHARED).
5. Sources are UTF-8 without BOM (UTF-16 breaks the client loader).
6. Forever rules: no SetRaidTarget, combat log or slash commands in code, and every .toc has the
   Forever load gate.
7. PandiaPlateSlots.lua changed since origin/main must raise its VERSION (newest loaded copy wins).
"""
import hashlib
import pathlib
import re
import subprocess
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

FOREVER_GATE = ["## Interface: 16001", "## AllowLoadGameType: forever", "## ExcludeLoadGameType: standard, classic"]
# Code (comments stripped) that breaks a Forever rule -> why.
FORBIDDEN = [
    (re.compile(r"\bSetRaidTarget\s*\("), "calls SetRaidTarget, which is protected on Forever (Quest Markers marks through the secure /tm !N macro)"),
    (re.compile(r"COMBAT_LOG_EVENT_UNFILTERED"), "uses COMBAT_LOG_EVENT_UNFILTERED, which Forever forbids for addons"),
    (re.compile(r"\bSlashCmdList\b|\bSLASH_\w+"), "registers a slash command (Pandia addons are options-UI only)"),
]
PLATE_SLOTS = "PandiaNameplates/PandiaPlateSlots.lua"


def lua_version(src):
    m = re.search(rb"^local VERSION = (\d+)", src, re.M)
    return int(m.group(1)) if m else None


def check_plate_slots_version(problems):
    try:
        base = subprocess.run(["git", "show", f"origin/main:{PLATE_SLOTS}"], cwd=ROOT,
                              capture_output=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        print(f"note: no origin/main to compare {PLATE_SLOTS} with; VERSION bump not checked")
        return
    head = (ROOT / PLATE_SLOTS).read_bytes()
    if base.replace(b"\r\n", b"\n") == head.replace(b"\r\n", b"\n"):
        return
    old, new = lua_version(base), lua_version(head)
    if new is None or (old is not None and new <= old):
        problems.append(f"{PLATE_SLOTS}: changed since origin/main but VERSION is {new} (was {old}); bump it")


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
            for n, line in enumerate(src.splitlines(), 1):
                code = line.split("--", 1)[0]
                for pattern, why in FORBIDDEN:
                    if pattern.search(code):
                        problems.append(f"{rel}:{n}: {why}")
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
    for addon in ADDONS:
        toc = ROOT / addon / f"{addon}.toc"
        lines = {l.strip() for l in toc.read_text(encoding="utf-8").splitlines()}
        for gate in FOREVER_GATE:
            if gate not in lines:
                problems.append(f"{toc.relative_to(ROOT)}: missing Forever load gate line '{gate}'")
    check_plate_slots_version(problems)
    for p in problems:
        print(p)
    if problems:
        print(f"{len(problems)} problem(s)")
        return 1
    print("lint ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
