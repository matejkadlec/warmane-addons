"""Check names that addons pass around as strings, which luacheck cannot see.

  * RegisterEvent("X") / RegisterUnitEvent("X") -- X must be a Forever event.
  * function obj:X() where X looks like an event (ALL_CAPS) -- dispatch-by-name
    handlers; a renamed event leaves them silently dead.
  * hooksecurefunc("X", ...) and _G["X"] / _G.X -- X must be a Forever global.

Usage: python -I check_names.py <events.lua> <forever_std.lua> <path>...
Exit status 1 when anything is reported.
"""

import re
import sys
from pathlib import Path

EVENT_CALL = re.compile(r"""Register(?:Unit)?Event\(\s*["']([A-Z0-9_]+)["']""")
EVENT_HANDLER = re.compile(r"^\s*function\s+[\w.]+[:.]([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)\s*\(", re.M)
HOOK = re.compile(r"""hooksecurefunc\(\s*["']([A-Za-z_]\w*)["']""")
G_INDEX = re.compile(r"""_G\[\s*["']([A-Za-z_]\w*)["']\s*\]|_G\.([A-Za-z_]\w*)""")


def main() -> int:
    events = set(re.findall(r'^\s*"([A-Z0-9_]+)",', Path(sys.argv[1]).read_text(encoding="utf-8"), re.M))
    std_text = Path(sys.argv[2]).read_text(encoding="utf-8")
    globals_ = set(re.findall(r"^\t\t([A-Za-z_]\w*) = \{", std_text, re.M))
    if len(events) < 1000 or len(globals_) < 10000:
        raise SystemExit("event or global list looks truncated; re-run update.sh")

    files: list[Path] = []
    for arg in sys.argv[3:]:
        p = Path(arg)
        files += sorted(f for f in p.rglob("*.lua") if "Libs" not in f.parts) if p.is_dir() else [p]

    problems = 0
    for f in files:
        text = f.read_text(encoding="utf-8", errors="replace")
        line_of = lambda pos: text.count("\n", 0, pos) + 1  # noqa: E731

        def report(pos: int, msg: str) -> None:
            nonlocal problems
            problems += 1
            print(f"{f.as_posix()}:{line_of(pos)}: {msg}")

        for m in EVENT_CALL.finditer(text):
            if m.group(1) not in events:
                report(m.start(1), f"(E001) event '{m.group(1)}' does not exist in Forever")
        for m in EVENT_HANDLER.finditer(text):
            if m.group(1) not in events:
                report(m.start(1), f"(E002) handler '{m.group(1)}' is named after an event Forever does not have")
        for m in HOOK.finditer(text):
            if m.group(1) not in globals_:
                report(m.start(1), f"(E003) hooksecurefunc target '{m.group(1)}' is not a Forever global")
        for m in G_INDEX.finditer(text):
            name = m.group(1) or m.group(2)
            if name not in globals_:
                report(m.start(), f"(E004) _G lookup of '{name}' is not a Forever global (fine if the addon defines it)")

    print(f"Total: {problems} name problems in {len(files)} files")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
