#!/usr/bin/env python3
"""Single source of truth for the generation environment (godot, PIL, XDG).

Every tool that shells out to Godot or needs PIL resolves it through here, so no caller has to
remember an env var: GODOT=... , PYTHONPATH=... and XDG_DATA_HOME=... are conveniences, not
requirements. Run `python3 tools/kamae_env.py doctor` to see what resolves and what is missing.
"""
import glob
import os
import shutil
import sys

GODOT_GLOBS = ("/tmp/Godot_v*", "/usr/local/bin/Godot_v*", os.path.expanduser("~/Godot_v*"))
PIL_CANDIDATES = ("/tmp/pylibs",)


def resolve_godot(explicit: str | None = None) -> str:
    """The Godot binary: explicit arg > $GODOT > PATH > known locations."""
    for cand in (explicit, os.environ.get("GODOT"), shutil.which("godot")):
        if cand:
            return cand
    for pat in GODOT_GLOBS:
        hits = sorted(glob.glob(pat))
        if hits:
            return hits[-1]
    raise SystemExit(
        "kamae_env: no Godot binary found (tried $GODOT, PATH, " + ", ".join(GODOT_GLOBS) + "). "
        "Set GODOT=/path/to/godot or pass --godot."
    )


def ensure_pil() -> None:
    """Make PIL importable from this process, adding known lib dirs if the system python lacks it."""
    try:
        import PIL  # noqa: F401
        return
    except ImportError:
        pass
    for cand in list(os.environ.get("PYTHONPATH", "").split(os.pathsep)) + list(PIL_CANDIDATES):
        if cand and os.path.isdir(cand) and cand not in sys.path:
            sys.path.insert(0, cand)
    try:
        import PIL  # noqa: F401
    except ImportError:
        raise SystemExit(
            "kamae_env: PIL not importable (tried PYTHONPATH and " + ", ".join(PIL_CANDIDATES) + "). "
            "Install Pillow or set PYTHONPATH to a dir containing it."
        )


def xdg() -> str:
    """Godot's data dir, created if missing."""
    d = os.environ.get("XDG_DATA_HOME") or "/tmp/godotdata"
    os.makedirs(d, exist_ok=True)
    return d


def env_for_children() -> dict:
    """Env dict for subprocesses: XDG set, PYTHONPATH extended with the PIL candidates."""
    env = dict(os.environ)
    env["XDG_DATA_HOME"] = xdg()
    extra = [c for c in PIL_CANDIDATES if os.path.isdir(c) and c not in env.get("PYTHONPATH", "")]
    if extra:
        env["PYTHONPATH"] = os.pathsep.join(extra + [env["PYTHONPATH"]] if env.get("PYTHONPATH") else extra)
    return env


def doctor() -> int:
    ok = True
    try:
        g = resolve_godot()
        print(f"godot : {g}")
    except SystemExit as e:
        print(f"godot : MISSING — {e}"); ok = False; g = None
    try:
        ensure_pil()
        import PIL
        print(f"pil   : ok (Pillow {getattr(PIL, '__version__', '?')})")
    except SystemExit as e:
        print(f"pil   : MISSING — {e}"); ok = False
    print(f"xdg   : {xdg()}")
    ff = shutil.which("ffmpeg")
    print(f"ffmpeg: {'ok ' + ff if ff else 'missing (only needed for video, which this project abandoned)'}")
    if g:
        r = shutil.which("xvfb-run")
        print(f"xvfb  : {'ok ' + r if r else 'missing (still renders need a display; headless checks do not)'}")
    print("doctor: " + ("OK" if ok else "INCOMPLETE"))
    return 0 if ok else 1


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else "doctor"
    if arg == "doctor":
        sys.exit(doctor())
    if arg == "--godot":
        print(resolve_godot(sys.argv[2] if len(sys.argv) > 2 else None))
    elif arg == "--python":
        ensure_pil(); print(sys.executable)
    else:
        raise SystemExit(f"usage: kamae_env.py [doctor | --godot [path] | --python]")