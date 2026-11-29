"""Generate a luacheck std describing every global the WoW Forever client exposes.

Sources (both have a `forever` branch tracking the live client build):
  * Ketho/BlizzardInterfaceResources -- in-game dumps of _G: C API, FrameXML
    functions, named frames, mixins, Enum, GlobalStrings.
  * Gethe/wow-ui-source -- Blizzard's own UI code, scanned for top-level
    globals the dumps do not list (constants such as NUM_BAG_SLOTS, tables such
    as ITEM_QUALITY_COLORS) and for frames named in XML.

C_* namespaces and Enum are emitted strictly, so luacheck flags a call to a
function that does not exist in this client (W143). Everything else allows any
field, because Lua-defined tables gain fields at runtime.

Usage: python -I gen_std.py <bir-dir> <wow-ui-source-dir> <out.lua>
"""

import re
import sys
from pathlib import Path

IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

# Blizzard tables that addons are meant to add entries to.
WRITABLE = {"SlashCmdList", "StaticPopupDialogs", "UISpecialFrames", "UIPanelWindows"}


def quoted_list(path: Path, table: str) -> list[str]:
    """Strings inside `local <table> = { ... }` of a BIR resource file."""
    text = path.read_text(encoding="utf-8")
    m = re.search(rf"^local {table} = \{{\n(.*?)^\}}", text, re.S | re.M)
    if not m:
        raise SystemExit(f"{path.name}: table {table} not found")
    return re.findall(r'^\s*"([^"]+)",', m.group(1), re.M)


def parse_enum(path: Path) -> dict[str, set[str]]:
    """Enum.<Name>.<Field> from LuaEnum.lua (top level `Enum = { ... }`)."""
    enums: dict[str, set[str]] = {}
    current = None
    in_enum = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("Enum = {"):
            in_enum = True
            continue
        if in_enum and line.startswith("}"):
            in_enum = False
            continue
        if not in_enum:
            continue
        if m := re.match(r"^\t([A-Za-z_]\w*) = \{", line):
            current = m.group(1)
            enums[current] = set()
        elif current and (m := re.match(r"^\t\t([A-Za-z_]\w*) = ", line)):
            enums[current].add(m.group(1))
    return enums


def long_path(p: Path) -> Path:
    """Blizzard's UI tree nests deep enough to pass Windows' 260-char MAX_PATH."""
    p = p.resolve()
    if sys.platform == "win32" and not str(p).startswith("\\\\?\\"):
        return Path("\\\\?\\" + str(p))
    return p


def scan_ui_source(root: Path) -> set[str]:
    """Top-level globals assigned or declared in Blizzard's Lua and XML."""
    names: set[str] = set()
    assign = re.compile(r"^﻿?(?:_G\.|_G\[\")?([A-Za-z_]\w*)(?:\"\])?\s*=[^=]")
    func = re.compile(r"^﻿?function\s+([A-Za-z_]\w*)\s*[(.:]")
    xml_name = re.compile(r'\bname="([A-Za-z_]\w*)"')  # $parent-relative names never match
    counts = {"lua": 0, "xml": 0}
    for ext in counts:
        for p in long_path(root).rglob(f"*.{ext}"):
            text = p.read_text(encoding="utf-8", errors="replace")  # fail loudly, never skip
            counts[ext] += 1
            if ext == "xml":
                names.update(xml_name.findall(text))
                continue
            for line in text.splitlines():
                if m := assign.match(line) or func.match(line):
                    names.add(m.group(1))
    if counts["lua"] < 1000:
        raise SystemExit(f"only {counts['lua']} Lua files under {root}; is the wow-ui-source clone complete?")
    print(f"scanned {counts['lua']} Lua and {counts['xml']} XML files")
    return names


def lua_str(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main() -> None:
    bir = Path(sys.argv[1]) / "Resources"
    ui = Path(sys.argv[2]) / "Interface"
    out = Path(sys.argv[3])

    strict: dict[str, set[str]] = {}   # namespace -> known fields (only these allowed)
    loose: set[str] = set()            # globals whose fields are not checked

    def add_dotted(name: str, strict_ns: bool) -> None:
        head, _, rest = name.partition(".")
        if not IDENT.match(head):
            return
        if rest and strict_ns:
            strict.setdefault(head, set()).add(rest.split(".")[0])
        else:
            loose.add(head)

    for name in quoted_list(bir / "GlobalAPI.lua", "GlobalAPI"):
        add_dotted(name, strict_ns=name.startswith("C_"))
    for name in quoted_list(bir / "GlobalAPI.lua", "LuaAPI"):
        add_dotted(name, strict_ns=False)
    for file, table in (("FrameXML", "FrameXML"), ("FrameXML", "LoadOnDemand"),
                        ("Frames", "Frames"), ("Frames", "LoadOnDemand"),
                        ("Mixins", "Mixins")):
        for name in quoted_list(bir / f"{file}.lua", table):
            add_dotted(name, strict_ns=False)

    # Most lines are `NAME = "..."`; names that are not identifiers use `_G["..."] = "..."`.
    strings = re.findall(r'^(?:_G\["([^"]+)"\]|([A-Za-z_]\w*)) = ', (bir / "GlobalStrings" / "enUS.lua").read_text(encoding="utf-8"), re.M)
    strings = [a or b for a, b in strings]
    if len(strings) < 10000:
        raise SystemExit(f"only {len(strings)} GlobalStrings parsed; has the enUS.lua format changed?")
    loose.update(s for s in strings if IDENT.match(s))

    source_names = scan_ui_source(ui)
    # A C_ namespace that Blizzard's Lua also extends must not become loose.
    loose.update(n for n in source_names if n not in strict)

    enums = parse_enum(bir / "LuaEnum.lua")
    loose -= set(strict) | {"Enum"}

    version = (Path(sys.argv[2]) / "version.txt").read_text(encoding="utf-8").strip() if (Path(sys.argv[2]) / "version.txt").exists() else "?"

    lines = [
        f"-- Generated by tools/forever-api/gen_std.py for WoW Forever {version}. Do not edit.",
        "return {",
        "\tread_globals = {",
    ]
    for ns in sorted(strict):
        fields = ", ".join(f"[{lua_str(f)}] = {{}}" for f in sorted(strict[ns]))
        lines.append(f"\t\t{ns} = {{ fields = {{ {fields} }} }},")
    enum_parts = []
    for name in sorted(enums):
        fields = ", ".join(f"{f} = {{}}" for f in sorted(enums[name]))
        enum_parts.append(f"{name} = {{ fields = {{ {fields} }} }}")
    lines.append("\t\tEnum = { fields = { " + ", ".join(enum_parts) + " } },")
    for name in sorted(loose - WRITABLE):
        lines.append(f"\t\t{name} = {{ other_fields = true }},")
    lines += ["\t},", "\tglobals = {"]
    for name in sorted(WRITABLE & loose):
        lines.append(f"\t\t{name} = {{ other_fields = true, read_only = false }},")
    lines += ["\t},", "}", ""]
    if missing := WRITABLE - loose:
        raise SystemExit(f"registry tables not found in client sources: {sorted(missing)}")
    out.write_text("\n".join(lines), encoding="utf-8")
    print(f"{out.name}: {len(strict)} C_ namespaces "
          f"({sum(map(len, strict.values()))} functions), {len(enums)} enums, "
          f"{len(loose)} other globals; client {version}")


if __name__ == "__main__":
    main()
