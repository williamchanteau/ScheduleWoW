#!/usr/bin/env python3
"""Build dist/ScheduleWoW-<version>.zip by hand (the GitHub release workflow does this on tags).

The zip contains a single ScheduleWoW/ folder with the .toc, every file it lists, and LICENSE,
which is the layout WoW, CurseForge and Wago expect. Usage: python3 tools/package.py
"""
import pathlib
import re
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAME = "ScheduleWoW"


def main() -> int:
    toc = ROOT / f"{NAME}.toc"
    text = toc.read_text(encoding="utf-8")
    match = re.search(r"^## Version:\s*(\S+)", text, re.M)
    if not match:
        print("No '## Version:' line in the .toc", file=sys.stderr)
        return 1
    version = match.group(1)

    core = ROOT / "Core.lua"
    core_match = re.search(r'^ns\.VERSION\s*=\s*"([^"]+)"', core.read_text(encoding="utf-8"), re.M)
    if not core_match or core_match.group(1) != version:
        found = core_match.group(1) if core_match else "missing"
        print(f"Version mismatch: .toc has {version}, Core.lua has {found}", file=sys.stderr)
        return 1

    junk_names = {".DS_Store", "Thumbs.db", "desktop.ini"}
    raw_files = [toc.name, "LICENSE"]
    if (ROOT / "Bindings.xml").is_file():
        raw_files.append("Bindings.xml")
    raw_files += sorted(
        p.relative_to(ROOT).as_posix()
        for p in (ROOT / "Media").rglob("*")
        if p.is_file() and not p.name.startswith(".") and p.name not in junk_names
    )
    for line in text.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            raw_files.append(line.replace("\\", "/"))

    files = list(dict.fromkeys(raw_files))

    missing = [f for f in files if not (ROOT / f).is_file()]
    if missing:
        print("Missing files: " + ", ".join(missing), file=sys.stderr)
        return 1

    out = ROOT / "dist" / f"{NAME}-{version}.zip"
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
        for f in files:
            zf.write(ROOT / f, f"{NAME}/{f}")
    print(f"{out.relative_to(ROOT)} ({len(files)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
