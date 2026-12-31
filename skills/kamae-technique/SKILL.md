---
name: kamae-technique
description: Tight loop for tuning kamae technique scripts (IK rig) — encoded contact/orientation probes (`expect`), named `METRIC` lines, two-pass `point`, preflight before full renders. Use when tuning, fixing or creating a technique JSON, or when a hand/wrist alignment or contact probe is at stake.
whenToUse: Activate on requests to tune or fix a kamae technique, on alignment/contact complaints about a rendered animation, or before any parameter iteration on techniques/*.json.
---

# Kamae technique loop

The maintainer's acceptance criteria live in the technique's `expect` block, not in chat
history. The loop is: read the contract, verify cheaply, render once, present.

## Steps

1. Read `techniques/<slug>.json`: the `expect` entries of the phase under work are the
   contract (`contact` = from/to/offset/max, `align_wrist` = max degrees). If a criterion the
   user states has no `expect` entry, encode it before iterating.
2. After any GDScript edit, run `--check-only` on the edited script first (seconds); a parse
   error costs a full failed build otherwise.
3. Headless build, no renders:
   `XDG_DATA_HOME=/tmp/godotdata MOTION=0 FLOOR=0 SMOOTH=0 $GODOT --headless -s tools/build_technique.gd -- techniques/<slug>.json`
   Read only the `METRIC` and `EXPECT` lines; non-zero exit = contract broken.
4. Iterate on the move parameters. Never add throwaway debug prints: if a measurement is
   missing, add a named `METRIC` line in `src/posing/TechniqueScript.gd` and keep it.
5. `point` is stale after any geometry change (forearm axis moves with elev/out/elbow).
   Two-pass: build, read the forearm axis the solver ended with, set `point` to it, rebuild.
6. When every `EXPECT` is PASS (or the maintainer has accepted a named excess), present the
   animation **in JavaScript, on a temporary HTTP server**, and wait for the maintainer's
   validation before committing:
   - `GALLERY_ONLY=<slug> GALLERY_OUT=<tmp-dir> PYTHONPATH=<dir with PIL> python3 tools/gallery.py`
     (ffmpeg for the posters; slim_glb needs PIL);
   - `python3 -m http.server <port> --directory <tmp-dir>` in the background;
   - send the maintainer the URL `http://127.0.0.1:<port>/` (orbit, phase buttons, playback
     speeds come with it) and wait for the modelling to be validated. Stills and mp4 are
     supplementary only.
   - Commit only after validation.

## Reference (consult on demand)

- Knob effects on the wrist: `elev`/`out`/`elbow` place the wrist by FK; `out` (abduction)
  couples into wrist alignment — a straight arm (`out` 0) aligns, a large `out` bends the
  wrist against its ranges. `wrist_neutral` is an assertion (dominant cost term); whatever
  the ranges still refuse shows up as `neutral_excess` on the METRIC line.
- Full script format: `docs/technique-scripts.md`. Ranges and cost terms: `docs/joints.md`.
- Setup, tests, conventions: `CLAUDE.md`.
- Catalog runs: `tools/export_site_media.py` (preflights GDScript, exits non-zero on any
  failed technique).